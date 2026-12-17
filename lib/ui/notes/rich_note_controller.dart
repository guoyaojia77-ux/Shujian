import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../contracts/note_text.dart';
import '../theme/tokens.dart';

/// 普通便签富文本编辑控制器：
/// - 持有与正文对齐的样式区间列表 [marks]（加粗 / 下划线 / 字色）；
/// - 正文变动时通过 [NoteText.remap] 自动搬移区间，避免样式错位；
/// - 无选区（光标折叠）时点击样式按钮，记下待用样式并在后续输入的新字上自动生效；
/// - 重写 [buildTextSpan] 按 [marks] 与家族深浅色板切成带样式的 [TextSpan]；
/// - 撤回 / 重做：正文、样式、光标一起记快照。打字、改样式、自动排版走同一条历史；
///   连续打字（间隔 < [_typingGap]、没换行）合成一步，不会一个字退一次。
class RichNoteEditingController extends TextEditingController {
  List<NoteMark> _marks;
  String _lastText;

  // 光标折叠时的待用样式（对接下来输入的字生效）
  bool? _pendingBold;
  bool? _pendingUnderline;
  bool _hasPendingInk = false;
  NoteInk? _pendingInk;
  int? _pendingAnchorOffset;

  bool _suppressSync = false;

  // ---- 撤回 / 重做 ----
  static const _typingGap = Duration(milliseconds: 900);
  static const _maxHistory = 200;
  final List<_Snap> _undo = [];
  final List<_Snap> _redo = [];
  DateTime? _lastTypingAt; // 非 null = 正在一段连续输入里
  final DateTime Function() _now;

  RichNoteEditingController({
    super.text,
    List<NoteMark> marks = const [],
    @visibleForTesting DateTime Function()? clock,
  })  : _marks = NoteText.normalize(marks),
        _lastText = text ?? '',
        _now = clock ?? DateTime.now;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// 历史深度：外部（如「已排版 · 撤销」提示条）用来确认栈顶还是自己那一步。
  int get undoDepth => _undo.length;

  _Snap _snap() => _Snap(_lastText, List<NoteMark>.of(_marks), value.selection);

  /// 在改动**之前**调用，把当前状态压栈。[typing] 为真时与上一段连续输入合并。
  void _record({bool typing = false, bool breakAfter = false}) {
    final now = _now();
    final joined = typing && _lastTypingAt != null && now.difference(_lastTypingAt!) < _typingGap;
    if (!joined) {
      _undo.add(_snap());
      if (_undo.length > _maxHistory) _undo.removeAt(0);
    }
    _redo.clear();
    _lastTypingAt = typing && !breakAfter ? now : null;
  }

  void _restore(_Snap s) {
    _lastTypingAt = null;
    setContent(s.text, s.marks, selection: s.selection);
  }

  /// 撤回一步。没有可撤回的返回 false。
  bool undo() {
    if (_undo.isEmpty) return false;
    _redo.add(_snap());
    _restore(_undo.removeLast());
    return true;
  }

  /// 重做一步。没有可重做的返回 false。
  bool redo() {
    if (_redo.isEmpty) return false;
    _undo.add(_snap());
    _restore(_redo.removeLast());
    return true;
  }

  /// 附件怎么画：编辑页给出（按附件 id 找到附件，画成图片/表格/文件卡片）。没给时附件位置留空。
  Widget Function(BuildContext context, String ref)? embedBuilder;

  /// 在光标处（有选区则替换选区）插入一个附件，独占一行。进撤回历史。
  void insertEmbed(String ref) {
    final text = _lastText;
    final sel = value.selection;
    final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    final before = text.substring(0, start);
    final after = text.substring(end);
    final lead = (before.isEmpty || before.endsWith('\n')) ? '' : '\n';
    final trail = after.startsWith('\n') ? '' : '\n';
    final newText = '$before$lead$kEmbedChar$trail$after';
    final at = before.length + lead.length;
    final moved = NoteText.remap(text, newText, _marks);
    // 占位字本身不带加粗/字色，免得附件卡片被染色
    final cleaned = <NoteMark>[];
    for (final m in moved) {
      if (m.type != NoteMarkType.embed && m.start <= at && m.end > at) {
        if (m.start < at) cleaned.add(NoteMark(m.type, m.start, at, ink: m.ink));
        if (m.end > at + 1) cleaned.add(NoteMark(m.type, at + 1, m.end, ink: m.ink));
      } else {
        cleaned.add(m);
      }
    }
    final cursor = (at + 2).clamp(0, newText.length);
    setContent(newText, [...cleaned, NoteMark.embed(at, ref)],
        selection: TextSelection.collapsed(offset: cursor), recordUndo: true);
  }

  /// 当前与正文对齐的样式区间（只读视图）。
  List<NoteMark> get marks => List<NoteMark>.unmodifiable(_marks);

  void _clearPending() {
    _pendingBold = null;
    _pendingUnderline = null;
    _hasPendingInk = false;
    _pendingInk = null;
    _pendingAnchorOffset = null;
  }

  /// 原子设置正文与样式（用于初始加载、自动排版、撤回重做，不走 remap）。
  /// [recordUndo] 为真时这一步进撤回历史（自动排版）；初始加载不进。
  void setContent(
    String newText,
    List<NoteMark> newMarks, {
    TextSelection? selection,
    bool recordUndo = false,
  }) {
    if (recordUndo) _record();
    _clearPending();
    _marks = _clampMarks(newText.length, NoteText.normalize(newMarks));
    _lastText = newText;
    final safeSel = selection != null
        ? TextSelection(
            baseOffset: selection.baseOffset.clamp(0, newText.length),
            extentOffset: selection.extentOffset.clamp(0, newText.length),
            affinity: selection.affinity,
            isDirectional: selection.isDirectional,
          )
        : TextSelection.collapsed(offset: newText.length);
    _suppressSync = true;
    try {
      super.value = TextEditingValue(text: newText, selection: safeSel);
    } finally {
      _suppressSync = false;
    }
  }

  /// 当前选区（或光标处）是否处于「加粗」按下状态。
  bool get isBoldActive => _isToggleActive(NoteMarkType.bold, _pendingBold);

  /// 当前选区（或光标处）是否处于「下划线」按下状态。
  bool get isUnderlineActive => _isToggleActive(NoteMarkType.underline, _pendingUnderline);

  /// 当前选区（或光标处）的字色；默认色或混合色时为 null。
  NoteInk? get activeInk {
    final sel = _normalizedSelection();
    if (sel == null) {
      return _hasPendingInk ? _pendingInk : null;
    }
    if (sel.$1 == sel.$2) {
      if (_hasPendingInk) return _pendingInk;
      if (sel.$1 <= 0) return null;
      return _inkAt(sel.$1 - 1);
    }
    for (final ink in NoteInk.values) {
      if (NoteText.covers(_marks, NoteMarkType.ink, sel.$1, sel.$2, ink: ink)) {
        return ink;
      }
    }
    return null;
  }

  bool _isToggleActive(NoteMarkType type, bool? pending) {
    final sel = _normalizedSelection();
    if (sel == null) {
      return pending ?? false;
    }
    if (sel.$1 == sel.$2) {
      if (pending != null) return pending;
      if (sel.$1 <= 0) return false;
      return NoteText.covers(_marks, type, sel.$1 - 1, sel.$1);
    }
    return NoteText.covers(_marks, type, sel.$1, sel.$2);
  }

  NoteInk? _inkAt(int index) {
    for (final m in _marks) {
      if (m.type == NoteMarkType.ink && m.start <= index && m.end > index) {
        return m.ink;
      }
    }
    return null;
  }

  (int, int)? _normalizedSelection() {
    final sel = selection;
    if (!sel.isValid) return null;
    final len = text.length;
    final start = sel.start.clamp(0, len);
    final end = sel.end.clamp(0, len);
    return start <= end ? (start, end) : (end, start);
  }

  /// 切换加粗。返回是否修改了 [marks]（用于外部决定是否触发保存）。
  bool toggleBold() => _toggleMark(NoteMarkType.bold);

  /// 切换下划线。返回是否修改了 [marks]。
  bool toggleUnderline() => _toggleMark(NoteMarkType.underline);

  bool _toggleMark(NoteMarkType type) {
    final sel = _normalizedSelection();
    if (sel != null && sel.$1 < sel.$2) {
      _clearPending();
      final next = NoteText.toggle(_marks, type, sel.$1, sel.$2);
      final changed = !listEquals(_marks, next);
      if (changed) _record();
      _marks = next;
      notifyListeners();
      return changed;
    }

    // 无选区：切换待用样式，对接下来输入的字生效
    final current = type == NoteMarkType.bold ? isBoldActive : isUnderlineActive;
    final nextVal = !current;
    if (type == NoteMarkType.bold) {
      _pendingBold = nextVal;
    } else {
      _pendingUnderline = nextVal;
    }
    _pendingAnchorOffset = sel?.$1 ?? text.length;
    notifyListeners();
    return false;
  }

  /// 设置字色（[ink] 为 null 表示恢复默认色）。返回是否修改了 [marks]。
  bool setInk(NoteInk? ink) {
    final sel = _normalizedSelection();
    if (sel != null && sel.$1 < sel.$2) {
      _clearPending();
      final next = NoteText.setInk(_marks, sel.$1, sel.$2, ink);
      final changed = !listEquals(_marks, next);
      if (changed) _record();
      _marks = next;
      notifyListeners();
      return changed;
    }

    // 无选区：记下待用字色，对接下来输入的字生效
    _hasPendingInk = true;
    _pendingInk = ink;
    _pendingAnchorOffset = sel?.$1 ?? text.length;
    notifyListeners();
    return false;
  }

  @override
  set value(TextEditingValue newValue) {
    if (_suppressSync) {
      super.value = newValue;
      return;
    }

    final oldText = _lastText;
    final newText = newValue.text;
    final hasPending = _pendingBold != null || _pendingUnderline != null || _hasPendingInk;

    if (newText != oldText) {
      // 打一个换行就收住这一段，下一步另起一组
      final brokeLine = '\n'.allMatches(newText).length > '\n'.allMatches(oldText).length;
      _record(typing: true, breakAfter: brokeLine);
      // 找出公共前缀与公共后缀，确定本次新插入区间 [p, insEnd)
      var p = 0;
      final minLen = oldText.length < newText.length ? oldText.length : newText.length;
      while (p < minLen && oldText.codeUnitAt(p) == newText.codeUnitAt(p)) {
        p++;
      }
      var s = 0;
      while (s < minLen - p &&
          oldText.codeUnitAt(oldText.length - 1 - s) == newText.codeUnitAt(newText.length - 1 - s)) {
        s++;
      }
      final insEnd = newText.length - s;

      var updated = NoteText.remap(oldText, newText, _marks);

      if (hasPending) {
        final anchorOk = _pendingAnchorOffset == null || p == _pendingAnchorOffset;
        if (insEnd > p && anchorOk) {
          if (_pendingBold != null) {
            updated = _applyRangeFlag(updated, NoteMarkType.bold, p, insEnd, _pendingBold!);
          }
          if (_pendingUnderline != null) {
            updated = _applyRangeFlag(updated, NoteMarkType.underline, p, insEnd, _pendingUnderline!);
          }
          if (_hasPendingInk) {
            updated = NoteText.setInk(updated, p, insEnd, _pendingInk);
          }
          _pendingAnchorOffset = insEnd;
        } else if (!anchorOk) {
          _clearPending();
        } else {
          // 在原锚点删除了字符，同步锚点位置
          _pendingAnchorOffset = newValue.selection.isValid && newValue.selection.isCollapsed
              ? newValue.selection.baseOffset.clamp(0, newText.length)
              : null;
        }
      }

      _marks = _clampMarks(newText.length, updated);
      _lastText = newText;
    } else if (hasPending) {
      // 正文没变，若用户选了文字或移动了光标位置，清除待用样式
      final sel = newValue.selection;
      if (!sel.isValid || !sel.isCollapsed || sel.baseOffset != _pendingAnchorOffset) {
        _clearPending();
      }
    }

    super.value = newValue;
  }

  /// 强制把 [start, end) 设为带/不带 [type]（复用 [NoteText.toggle] 与 [NoteText.normalize]）。
  List<NoteMark> _applyRangeFlag(
    List<NoteMark> marks,
    NoteMarkType type,
    int start,
    int end,
    bool enabled,
  ) {
    if (start >= end) return marks;
    if (enabled) {
      return NoteText.normalize([...marks, NoteMark(type, start, end)]);
    }
    // 先把目标段补齐为全覆盖，再调 toggle 精准挖掉该段，避免部分重叠残留
    final full = NoteText.normalize([...marks, NoteMark(type, start, end)]);
    return NoteText.toggle(full, type, start, end);
  }

  List<NoteMark> _clampMarks(int len, List<NoteMark> marks) {
    if (len <= 0 || marks.isEmpty) return const [];
    final out = <NoteMark>[];
    for (final m in marks) {
      final s = m.start.clamp(0, len);
      final e = m.end.clamp(0, len);
      if (s < e) {
        out.add(NoteMark(m.type, s, e, ink: m.ink, ref: m.ref));
      }
    }
    return NoteText.normalize(out);
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final currentText = value.text;
    final composingValid = withComposing && value.isComposingRangeValid;
    if (currentText.isEmpty || (_marks.isEmpty && !currentText.contains(kEmbedChar))) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final tok = Tok.of(context);
    final len = currentText.length;
    final cuts = <int>{0, len};
    for (final m in _marks) {
      final s = m.start.clamp(0, len);
      final e = m.end.clamp(0, len);
      if (s < e) {
        cuts.add(s);
        cuts.add(e);
      }
    }
    // 每个占位字单独成一段，才能换成附件小部件
    final embedAt = <int, String>{
      for (final m in _marks)
        if (m.type == NoteMarkType.embed && m.start < len) m.start: m.ref!,
    };
    for (var i = currentText.indexOf(kEmbedChar); i >= 0; i = currentText.indexOf(kEmbedChar, i + 1)) {
      cuts.add(i);
      cuts.add(i + 1);
    }
    final compStart = composingValid ? value.composing.start.clamp(0, len) : -1;
    final compEnd = composingValid ? value.composing.end.clamp(0, len) : -1;
    if (composingValid && compStart < compEnd) {
      cuts.add(compStart);
      cuts.add(compEnd);
    }

    final points = cuts.toList()..sort();
    final spans = <InlineSpan>[];

    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      if (a >= b) continue;

      if (b == a + 1 && currentText[a] == kEmbedChar) {
        final ref = embedAt[a];
        final builder = embedBuilder;
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          // 没有对应附件的占位字（从别处粘贴进来的）不显示任何东西
          child: ref == null || builder == null ? const SizedBox.shrink() : builder(context, ref),
        ));
        continue;
      }

      final bold = NoteText.covers(_marks, NoteMarkType.bold, a, b);
      final underline = NoteText.covers(_marks, NoteMarkType.underline, a, b);
      final ink = _inkAt(a);
      final inComposing = composingValid && a >= compStart && b <= compEnd;

      final inkColor = ink != null ? tok.noteInkColor(ink) : null;
      final showUnderline = underline || inComposing;
      TextStyle? segmentStyle;
      if (bold || showUnderline || inkColor != null) {
        segmentStyle = (style ?? const TextStyle()).copyWith(
          fontWeight: bold ? FontWeight.w700 : style?.fontWeight,
          color: inkColor ?? style?.color,
          decoration: showUnderline ? TextDecoration.underline : style?.decoration,
          decorationColor: showUnderline ? (inkColor ?? style?.color ?? tok.label) : style?.decorationColor,
          decorationThickness: underline ? 1.5 : null,
        );
      }

      spans.add(
        TextSpan(
          text: currentText.substring(a, b),
          style: segmentStyle,
        ),
      );
    }

    return TextSpan(style: style, children: spans);
  }
}

/// 撤回历史里的一步：正文、样式、光标。
class _Snap {
  final String text;
  final List<NoteMark> marks;
  final TextSelection selection;
  const _Snap(this.text, this.marks, this.selection);
}
