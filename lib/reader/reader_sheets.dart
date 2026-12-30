import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../contracts/models.dart';
import '../contracts/reader_bridge.dart';
import '../contracts/services.dart';
import '../design/fx.dart';
import '../ui/fast_scroller.dart';
import 'reader_chrome.dart';
import 'reader_engine.dart';
import 'reader_fonts.dart';
import '../l10n/l10n.dart';
import 'reader_l10n.dart';
import 'reader_page.dart' show TocItem, parseHex;

/// 面板容器：手机从底部弹出；iPad（宽 ≥ 700）居中卡片（Apple Books 11/13/14/15）。
/// 所有阅读页浮层统一包一层按阅读纸色生成的 Theme，明暗不跟应用主题走。
Future<T?> _panel<T>(
  BuildContext context,
  Widget child, {
  required bool dark,
  ValueListenable<bool>? darkListenable,
  double height = .82,
}) {
  final wide = MediaQuery.sizeOf(context).width >= 700;
  // 面板是一块厚玻璃：书页的颜色从背后透出来一点（视觉 v2）
  Widget themedFrame(double h) {
    Widget buildFor(bool isDark) => Theme(
          data: readerThemeData(dark: isDark),
          child: SizedBox(
            height: h,
            child: Glass(
              key: const ValueKey('reader_panel_glass'),
              radius: 28,
              blur: 36,
              tint: isDark ? const Color(0xD91A1B1E) : const Color(0xD9F4F4F6),
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ),
        );
    if (darkListenable != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: darkListenable,
        builder: (_, isDark, _) => buildFor(isDark),
      );
    }
    return buildFor(dark);
  }

  if (wide) {
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .25),
      builder: (ctx) {
        final size = MediaQuery.sizeOf(ctx);
        final keyboard = MediaQuery.viewInsetsOf(ctx).bottom;
        final room = size.height - keyboard;
        return Padding(
          padding: EdgeInsets.only(bottom: keyboard),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 720, maxHeight: room * .9),
              child: Material(
                color: Colors.transparent,
                child: themedFrame(math.min(size.height * height.clamp(.4, .9), room * .9)),
              ),
            ),
          ),
        );
      },
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    // 弹出输入法时面板整块浮到输入法上面，高度不够就压矮（里面的内容自己滚）。
    // 根因（作者 12-19 截图）：面板高度写死、贴着屏幕底，输入法弹起就把下半截（正在写的笔记）盖住。
    builder: (ctx) {
      final mq = MediaQuery.of(ctx);
      final keyboard = mq.viewInsets.bottom;
      final room = mq.size.height - keyboard - mq.padding.top - 12;
      return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: themedFrame(math.min(mq.size.height * height, room)),
      );
    },
  );
}

/// 面板顶栏：标题（可带灰色副标题）· 右「完成」。
class _Bar extends StatelessWidget {
  final String title;
  final String? subtitle;
  const _Bar({required this.title, this.subtitle});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? RC.labelDark : RC.label;
    return SizedBox(
      height: 56,
      child: Row(children: [
        const SizedBox(width: 80),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: label)),
              if (subtitle != null)
                TextSpan(text: '  $subtitle', style: TextStyle(fontSize: 15, color: dark ? RC.label2Dark : RC.label2)),
            ]),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        SizedBox(
          width: 80,
          child: TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(context.l.done, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: label)),
          ),
        ),
      ]),
    );
  }
}

String _time(L10n l, int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  if (d.year == now.year && d.month == now.month && d.day == now.day) return l.todayAt('${two(d.hour)}:${two(d.minute)}');
  return l.dateYmd(d.year, d.month, d.day);
}

// ---------------- 笔记（Apple Books 11；作者定：上原文、下一整块笔记） ----------------
Future<void> showExcerptNoteSheet(
  BuildContext context,
  AppServices s,
  Highlight h,
  Note note,
  String bookTitle, {
  required bool dark,
}) {
  return _panel(context, _ExcerptNoteEditor(s: s, h: h, note: note, bookTitle: bookTitle), dark: dark, height: .66);
}

class _ExcerptNoteEditor extends StatefulWidget {
  final AppServices s;
  final Highlight h;
  final Note note;
  final String bookTitle;
  const _ExcerptNoteEditor({required this.s, required this.h, required this.note, required this.bookTitle});
  @override
  State<_ExcerptNoteEditor> createState() => _ExcerptNoteEditorState();
}

class _ExcerptNoteEditorState extends State<_ExcerptNoteEditor> {
  late final TextEditingController c = TextEditingController(text: widget.note.body);
  Timer? _t;
  String? error;

  void _changed(String v) {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 600), () => _save(v));
  }

  Future<void> _save(String v) async {
    try {
      await widget.s.notes.updateBody(widget.note.id, v);
      if (error != null && mounted) setState(() => error = null);
    } catch (e) {
      if (mounted) setState(() => error = context.l.saveFailed(e));
    }
  }

  @override
  void dispose() {
    if (_t?.isActive ?? false) {
      _t!.cancel();
      _save(c.text);
    }
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label2 = dark ? RC.label2Dark : RC.label2;
    return Column(children: [
      _Bar(title: context.l.note, subtitle: _time(context.l, widget.note.updatedAt)),
      Divider(height: 1, color: dark ? RC.sepDark : RC.sep),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: RC.highlight[widget.h.color]!, width: 3))),
            child: Text(widget.h.text, style: TextStyle(fontFamily: 'serif', fontSize: 15, height: 1.7, color: label2)),
          ),
          TextField(
            controller: c,
            autofocus: widget.note.body.isEmpty,
            maxLines: null,
            minLines: 6,
            onChanged: _changed,
            style: TextStyle(fontSize: 16, height: 1.6, color: dark ? RC.labelDark : RC.label),
            decoration: InputDecoration(
              hintText: context.l.addNoteHint,
              hintStyle: TextStyle(color: label2),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.only(top: 14, left: 15),
            ),
          ),
          if (error != null) Text(error!, style: const TextStyle(color: RC.danger, fontSize: 12)),
        ]),
      ),
    ]);
  }
}

// ---------------- 目录 ----------------
/// 返回要跳转的 href；不跳返回 null。
Future<String?> showTocSheet(
  BuildContext context, {
  required Book book,
  required List<TocItem> toc,
  required String current,
  required bool dark,
}) {
  return _panel<String>(context, _Toc(book: book, toc: toc, current: current), dark: dark);
}

class _Toc extends StatefulWidget {
  final Book book;
  final List<TocItem> toc;
  final String current;
  const _Toc({required this.book, required this.toc, required this.current});
  @override
  State<_Toc> createState() => _TocState();
}

class _TocState extends State<_Toc> {
  static const _row = 52.0;
  late final int idx = widget.toc.indexWhere((t) => t.label == widget.current);
  late final ScrollController sc = ScrollController(initialScrollOffset: idx > 4 ? (idx - 3) * _row : 0);

  @override
  void dispose() {
    sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? RC.labelDark : RC.label;
    final toc = widget.toc;
    return Column(children: [
      _Bar(title: widget.book.title),
      Divider(height: 1, color: dark ? RC.sepDark : RC.sep),
      Expanded(
        child: toc.isEmpty
            ? _Empty(title: context.l.noToc, body: context.l.noTocHint)
            : FastScroller(
                controller: sc,
                accent: RC.accent,
                dark: dark,
                labelAt: (f) => toc[(f * (toc.length - 1)).round()].label,
                child: ListView.builder(
                  controller: sc,
                  itemCount: toc.length,
                  itemExtent: _row,
                  itemBuilder: (_, i) {
                    final t = toc[i];
                    final cur = i == idx;
                    return InkWell(
                      onTap: t.href.isEmpty ? null : () => Navigator.pop(context, t.href),
                      child: Container(
                        // 右边多留出快速滚动条的位置
                        padding: EdgeInsets.only(left: 22.0 + t.depth * 18, right: 30),
                        alignment: Alignment.centerLeft,
                        color: cur ? (dark ? Colors.white : Colors.black).withValues(alpha: .05) : null,
                        child: Text(t.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 16,
                                color: cur ? RC.accent : label,
                                fontWeight: cur ? FontWeight.w600 : FontWeight.w400)),
                      ),
                    );
                  },
                ),
              ),
      ),
    ]);
  }
}

// ---------------- 书签与高亮（Apple Books 13/14） ----------------
/// 返回要跳转的 cfi；不跳返回 null。
Future<String?> showAnnotationsSheet(
  BuildContext context,
  AppServices s, {
  required Book book,
  required List<Bookmark> bookmarks,
  required List<Highlight> highlights,
  required bool dark,
}) {
  return _panel<String>(
    context,
    _Annotations(s: s, book: book, bookmarks: bookmarks, highlights: highlights),
    dark: dark,
  );
}

class _Annotations extends StatefulWidget {
  final AppServices s;
  final Book book;
  final List<Bookmark> bookmarks;
  final List<Highlight> highlights;
  const _Annotations({required this.s, required this.book, required this.bookmarks, required this.highlights});
  @override
  State<_Annotations> createState() => _AnnotationsState();
}

class _AnnotationsState extends State<_Annotations> {
  late int tab = widget.highlights.isNotEmpty ? 1 : 0;
  late List<Bookmark> bookmarks = widget.bookmarks;
  String? error;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? RC.labelDark : RC.label;
    final label2 = dark ? RC.label2Dark : RC.label2;
    final sep = dark ? RC.sepDark : RC.sep;
    final hs = [...widget.highlights]..sort((a, b) => a.fraction.compareTo(b.fraction));

    Widget body;
    if (tab == 0) {
      body = bookmarks.isEmpty
          ? _Empty(title: context.l.noBookmarks, body: context.l.noBookmarksHint)
          : ListView.separated(
              itemCount: bookmarks.length,
              separatorBuilder: (_, _) => Divider(height: 1, indent: 20, color: sep),
              itemBuilder: (_, i) {
                final b = bookmarks[i];
                return Dismissible(
                  key: ValueKey(b.id),
                  direction: DismissDirection.endToStart,
                  onDismissed: (_) async {
                    setState(() => bookmarks = [...bookmarks]..removeAt(i));
                    try {
                      await widget.s.annotations.deleteBookmark(b.id);
                    } catch (e) {
                      if (mounted) setState(() => error = context.l.deleteBookmarkFailed(e));
                    }
                  },
                  background: Container(
                    color: RC.danger,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 24),
                    child: Text(context.l.delete, style: TextStyle(color: Colors.white)),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    title: Text(b.label.isEmpty ? context.l.bookmark : b.label, style: TextStyle(color: label, fontSize: 16)),
                    subtitle: Text(_time(context.l, b.createdAt), style: TextStyle(color: label2, fontSize: 13)),
                    trailing: Text('${(b.fraction * 100).floor()}%', style: TextStyle(color: label2)),
                    onTap: () => Navigator.pop(context, b.cfi),
                  ),
                );
              });
    } else {
      body = hs.isEmpty
          ? _Empty(title: context.l.noHighlights, body: context.l.noHighlightsHint)
          : ListView.separated(
              itemCount: hs.length,
              separatorBuilder: (_, _) => Divider(height: 1, indent: 20, color: sep),
              itemBuilder: (_, i) {
                final h = hs[i];
                final c = RC.highlight[h.color]!;
                return InkWell(
                  onTap: () => Navigator.pop(context, h.cfiRange),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text.rich(
                            TextSpan(
                              text: h.text,
                              style: TextStyle(
                                fontSize: 16,
                                height: 1.6,
                                color: label,
                                backgroundColor: h.style == HighlightStyle.highlight ? c.withValues(alpha: .75) : null,
                                decoration: h.style == HighlightStyle.underline ? TextDecoration.underline : null,
                                decorationColor: c,
                                decorationThickness: 2.5,
                              ),
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Text(
                              '${_time(context.l, h.createdAt)}${h.chapter.isEmpty ? '' : ' · ${h.chapter}'}${h.hidden ? ' · ${context.l.removedFromBook}' : ''}',
                              style: TextStyle(fontSize: 13, color: label2)),
                          FutureBuilder(
                            future: widget.s.annotations.noteForHighlight(h.id),
                            builder: (_, snap) {
                              final note = snap.data?.body.trim() ?? '';
                              if (note.isEmpty) return const SizedBox();
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(note,
                                    maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: label2)),
                              );
                            },
                          ),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Text('${(h.fraction * 100).floor()}%', style: TextStyle(color: label2, fontSize: 14)),
                    ]),
                  ),
                );
              });
    }
    return Column(children: [
      _Bar(title: widget.book.title),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Segment(labels: [context.l.bookmark, context.l.highlight], index: tab, onChanged: (i) => setState(() => tab = i)),
      ),
      if (error != null) Padding(padding: const EdgeInsets.all(8), child: Text(error!, style: const TextStyle(color: RC.danger))),
      Expanded(child: body),
    ]);
  }
}

class _Empty extends StatelessWidget {
  final String title;
  final String body;
  const _Empty({required this.title, required this.body});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = dark ? RC.label2Dark : RC.label2;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: TextStyle(fontSize: 22, color: c)),
          const SizedBox(height: 10),
          Text(body, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c, height: 1.5)),
        ]),
      ),
    );
  }
}

/// 浅灰分段（选中段是白色块；家族风格不用彩色块）。
class Segment extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const Segment({super.key, required this.labels, required this.index, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final n = labels.length;
    // 选中块是一块独立的滑块，换选项时带弹性滑过去（视觉 v2：状态要流过去，不是一跳）
    return Container(
      height: 38,
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(
        color: dark ? const Color(0xFF2A2C30) : const Color(0xFFE4E5E8),
        shape: Fx.squircle(12),
      ),
      child: Stack(children: [
        AnimatedAlign(
          alignment: Alignment(n == 1 ? 0 : -1 + 2 * index / (n - 1), 0),
          duration: Fx.medium,
          curve: Fx.spring,
          child: FractionallySizedBox(
            widthFactor: 1 / n,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: dark ? const Color(0xFF4A4C52) : Colors.white,
                shape: Fx.squircle(10),
                shadows: [BoxShadow(color: Colors.black.withValues(alpha: dark ? .3 : .08), blurRadius: 6, offset: const Offset(0, 2))],
              ),
            ),
          ),
        ),
        Row(children: [
          for (var i = 0; i < n; i++)
            Expanded(
              child: Pressable(
                onTap: () => onChanged(i),
                pressedScale: .94,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AnimatedDefaultTextStyle(
                        duration: Fx.quick,
                        style: TextStyle(
                            fontSize: 13.5,
                            color: dark ? RC.labelDark : RC.label,
                            fontWeight: i == index ? FontWeight.w600 : FontWeight.w400),
                        child: Text(labels[i], maxLines: 1),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

// ---------------- 主题与设置（Apple Books 15 + 自定义主题） ----------------
class ReaderTheme {
  final String id; // 显示名由 reader_l10n.dart 按语言给
  final String bg;
  final String fg;
  final bool bold;
  const ReaderTheme(this.id, this.bg, this.fg, {this.bold = false});
}

const kReaderThemes = [
  ReaderTheme('original', '#FFFFFF', '#1C1D20'),
  ReaderTheme('quiet', '#4A4B4E', '#D9D9DB'),
  ReaderTheme('paper', '#ECECE8', '#2B2B2A'),
  ReaderTheme('bold', '#FFFFFF', '#111111', bold: true),
  ReaderTheme('calm', '#F2E5CE', '#3A2E22'),
  ReaderTheme('night', '#121314', '#CFD0D3'),
];

/// 苹果式字号连续滑杆（12–40px，步进 1）：
/// - 左小 A / 右大 A 可点按 ±1 且有边界；
/// - 拖动时用帧回调把 [onPreview] 节流到每帧最多一次，每过一档轻触感；
/// - 松手时调用 [onCommit] 落盘并让引擎重排记进度一次。
class FontSizeSlider extends StatefulWidget {
  static const double minSize = 12;
  static const double maxSize = 40;

  final double value;
  final ValueChanged<double> onPreview;
  final ValueChanged<double> onCommit;
  const FontSizeSlider({
    super.key,
    required this.value,
    required this.onPreview,
    required this.onCommit,
  });

  @override
  State<FontSizeSlider> createState() => _FontSizeSliderState();
}

class _FontSizeSliderState extends State<FontSizeSlider> {
  late double _val = widget.value.roundToDouble().clamp(FontSizeSlider.minSize, FontSizeSlider.maxSize);
  double? _pendingPreview;
  bool _frameScheduled = false;
  int _lastHapticStep = -1;

  @override
  void initState() {
    super.initState();
    _lastHapticStep = _val.round();
  }

  @override
  void didUpdateWidget(FontSizeSlider old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _val = widget.value.roundToDouble().clamp(FontSizeSlider.minSize, FontSizeSlider.maxSize);
      _lastHapticStep = _val.round();
    }
  }

  void _schedulePreview(double next) {
    _pendingPreview = next;
    if (_frameScheduled) return;
    _frameScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frameScheduled = false;
      if (!mounted) return;
      final v = _pendingPreview;
      _pendingPreview = null;
      if (v != null) widget.onPreview(v);
    });
  }

  void _onDragChanged(double raw) {
    final stepped = raw.roundToDouble().clamp(FontSizeSlider.minSize, FontSizeSlider.maxSize);
    if (stepped != _val) setState(() => _val = stepped);
    final step = stepped.round();
    if (step != _lastHapticStep) {
      _lastHapticStep = step;
      HapticFeedback.selectionClick();
      _schedulePreview(stepped);
    }
  }

  void _onDragEnd(double raw) {
    final stepped = raw.roundToDouble().clamp(FontSizeSlider.minSize, FontSizeSlider.maxSize);
    _pendingPreview = null;
    if (stepped != _val) setState(() => _val = stepped);
    _lastHapticStep = stepped.round();
    widget.onCommit(stepped);
  }

  void _stepBy(int delta) {
    final next = (_val + delta).roundToDouble().clamp(FontSizeSlider.minSize, FontSizeSlider.maxSize);
    if (next == _val) return;
    HapticFeedback.selectionClick();
    setState(() => _val = next);
    _lastHapticStep = next.round();
    widget.onCommit(next);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? RC.labelDark : RC.label;
    final label2 = dark ? RC.label2Dark : RC.label2;
    final card = dark ? RC.cardDark : RC.card;
    final sep = dark ? RC.sepDark : RC.sep;
    final atMin = _val <= FontSizeSlider.minSize;
    final atMax = _val >= FontSizeSlider.maxSize;
    return Container(
      height: 48,
      decoration: ShapeDecoration(color: card, shape: Fx.squircle(14)),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(children: [
        Pressable(
          key: const ValueKey('font_size_dec'),
          onTap: atMin ? null : () => _stepBy(-1),
          pressedScale: .88,
          haptic: false,
          child: SizedBox(
            width: 44,
            height: 48,
            child: Center(
              child: Text(
                'A',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: atMin ? label2.withValues(alpha: .4) : label),
              ),
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: label,
              inactiveTrackColor: sep,
              thumbColor: dark ? Colors.white : RC.label,
              overlayColor: label.withValues(alpha: .10),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9, elevation: 2),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
              tickMarkShape: SliderTickMarkShape.noTickMark,
            ),
            child: Slider(
              key: const ValueKey('font_size_slider'),
              value: _val,
              min: FontSizeSlider.minSize,
              max: FontSizeSlider.maxSize,
              divisions: (FontSizeSlider.maxSize - FontSizeSlider.minSize).round(),
              onChanged: _onDragChanged,
              onChangeEnd: _onDragEnd,
            ),
          ),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '${_val.round()}',
            key: const ValueKey('font_size_value'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: label2, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
        Pressable(
          key: const ValueKey('font_size_inc'),
          onTap: atMax ? null : () => _stepBy(1),
          pressedScale: .88,
          haptic: false,
          child: SizedBox(
            width: 44,
            height: 48,
            child: Center(
              child: Text(
                'A',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: atMax ? label2.withValues(alpha: .4) : label),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// 字体选择与按需下载区：支持手风琴收束（[collapsible]），已装直接选并呈现真实字形，
/// 未装标「未下载」与大小、可下载/取消，顶部胶囊入口导入本地字体，失败照原话报错。
class FontPickerSection extends StatefulWidget {
  final String selectedId;
  final ValueChanged<String> onSelected;
  final FontManager? manager;
  final Future<File?> Function()? onPickFontFile;
  final ValueChanged<String>? onDeleted;
  final bool collapsible;
  final bool initiallyExpanded;
  const FontPickerSection({
    super.key,
    required this.selectedId,
    required this.onSelected,
    this.manager,
    this.onPickFontFile,
    this.onDeleted,
    this.collapsible = false,
    this.initiallyExpanded = true,
  });

  @override
  State<FontPickerSection> createState() => _FontPickerSectionState();
}

class _FontPickerSectionState extends State<FontPickerSection> {
  FontManager get _mgr => widget.manager ?? FontManager.instance;
  Set<String> _installed = {'serif', 'sans'};
  final Map<String, double?> _progress = {};
  final Map<String, FontCancelToken> _tokens = {};
  String? _error;
  bool _downloadError = false;
  List<ReaderFontSpec> _fonts = kReaderFonts;
  bool _busy = false;
  String? _confirmId;
  Timer? _timer;
  Completer<bool>? _undo;
  int _revision = 0;
  late bool _expanded = !widget.collapsible || widget.initiallyExpanded;

  @override
  void initState() {
    super.initState();
    _refreshInstalled();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _dismissUndo();
    for (final t in _tokens.values) {
      t.cancel();
    }
    super.dispose();
  }

  Future<void> _refreshInstalled() async {
    final revision = ++_revision;
    final manager = _mgr;
    try {
      final fonts = await manager.allFonts();
      final ids = await manager.installedIds();
      if (!mounted || revision != _revision) return;
      setState(() {
        _fonts = fonts;
        _installed = ids;
      });
      for (final spec in fonts) {
        if (!mounted || revision != _revision) return;
        if (spec.builtin || !ids.contains(spec.id)) continue;
        try {
          await manager.ensureFlutterLoaded(spec);
        } catch (e) {
          if (mounted && revision == _revision) _showError('${spec.name} · $e');
        }
      }
      if (mounted && revision == _revision) setState(() {});
    } catch (e) {
      if (mounted && revision == _revision) _showError('${context.l.font} · $e');
    }
  }

  void _showError(String message) => setState(() {
    _downloadError = false;
    _error = message;
  });

  void _dismissUndo() {
    _undo?.complete(false);
    _undo = null;
  }

  Future<void> _cleanStaging(Directory? staging) async {
    if (staging == null) return;
    try {
      await staging.delete(recursive: true);
    } catch (e) {
      if (!mounted) rethrow;
      _showError([?_error, e.toString()].join('\n'));
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    _dismissUndo();
    setState(() => _busy = true);
    Directory? staging;
    try {
      final pick = widget.onPickFontFile;
      final File file;
      if (pick != null) {
        final picked = await pick();
        if (picked == null) return;
        file = picked;
      } else {
        final files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['ttf', 'otf', 'woff2'],
        );
        if (files.isEmpty || !mounted) return;
        final picked = files.single;
        final path = picked.path;
        if (path != null) {
          file = File(path);
        } else {
          // Android 文档提供方可能只给 content URI。流式复制，避免整份字体驻留内存。
          staging = await Directory.systemTemp.createTemp('shujian_font_');
          file = File(p.join(staging.path, p.basename(picked.name)));
          final sink = file.openWrite();
          try {
            await sink.addStream(picked.readAsByteStream());
            await sink.flush();
          } finally {
            await sink.close();
          }
        }
      }
      if (!mounted) return;
      setState(() => _error = null);
      final spec = await _mgr.importCustomFont(file);
      if (!mounted) return;
      widget.onSelected(spec.id);
      if (mounted) await _refreshInstalled();
    } catch (e) {
      if (mounted) _showError(context.l.fontImportFailed(e));
    } finally {
      if (mounted) setState(() => _busy = false);
      await _cleanStaging(staging);
    }
  }

  Future<void> _offerUndo(ReaderFontSpec spec, File copy, bool wasSelected) async {
    final choice = Completer<bool>();
    _undo = choice;
    final l = context.l;
    void finish(bool restore) {
      if (choice.isCompleted) return;
      _undo = null;
      choice.complete(restore);
    }

    final entry = OverlayEntry(builder: (_) => Positioned(
      left: 18,
      right: 18,
      bottom: 18,
      child: SafeArea(
        child: Material(
          color: const Color(0xFF252525),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [
              Expanded(child: Text('${l.deleted} · ${spec.name}', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white))),
              TextButton(onPressed: () => finish(true), child: Text(l.undo, style: const TextStyle(color: Colors.white))),
            ]),
          ),
        ),
      ),
    ));
    Overlay.of(context).insert(entry);
    final timeout = Timer(const Duration(seconds: 5), () => finish(false));
    final restore = await choice.future;
    timeout.cancel();
    entry.remove();
    entry.dispose();
    if (!mounted || !restore) return;
    setState(() => _busy = true);
    try {
      final restored = await _mgr.importCustomFont(copy, displayName: spec.name);
      if (!mounted) return;
      if (wasSelected && widget.selectedId == 'serif') widget.onSelected(restored.id);
      if (mounted) await _refreshInstalled();
    } catch (e) {
      if (mounted) _showError(l.undoFailedWith(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(ReaderFontSpec spec) async {
    final id = spec.id;
    if (_busy) return;
    _timer?.cancel();
    if (_confirmId != id) {
      setState(() => _confirmId = id);
      _timer = Timer(const Duration(seconds: 4), () => setState(() => _confirmId = null));
      return;
    }
    setState(() {
      _confirmId = null;
      _busy = true;
      _error = null;
    });
    _dismissUndo();
    Directory? staging;
    var released = false;
    try {
      final manager = _mgr;
      final original = await manager.installedFile(id);
      File? copy;
      if (original != null) {
        staging = await Directory.systemTemp.createTemp('shujian_undo_');
        copy = await original.copy(p.join(staging.path, p.basename(original.path)));
      }
      if (!mounted) return;
      await manager.deleteCustomFont(id);
      if (!mounted) return;
      final wasSelected = widget.selectedId == id;
      widget.onDeleted?.call(id);
      if (wasSelected) widget.onSelected('serif');
      if (mounted) await _refreshInstalled();
      if (mounted && copy != null) {
        released = true;
        setState(() => _busy = false);
        await _offerUndo(spec, copy, wasSelected);
      }
    } catch (e) {
      if (mounted) _showError(context.l.deleteFailed(e));
    } finally {
      if (mounted && !released) setState(() => _busy = false);
      await _cleanStaging(staging);
    }
  }

  Future<void> _startDownload(ReaderFontSpec spec) async {
    if (_tokens.containsKey(spec.id)) return;
    final token = FontCancelToken();
    setState(() {
      _error = null;
      _tokens[spec.id] = token;
      _progress[spec.id] = 0;
    });
    try {
      await _mgr.downloadFont(
        spec,
        cancel: token,
        onProgress: (frac, _, _) {
          if (mounted) setState(() => _progress[spec.id] = frac);
        },
      );
      if (!mounted) return;
      setState(() {
        _installed = {..._installed, spec.id};
        _tokens.remove(spec.id);
        _progress.remove(spec.id);
      });
      widget.onSelected(spec.id);
    } on FontCancelledException {
      if (!mounted) return;
      setState(() {
        _tokens.remove(spec.id);
        _progress.remove(spec.id);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _tokens.remove(spec.id);
        _progress.remove(spec.id);
        // 照原话报错（D-026），不改写、不吞
        _error = context.l.fontDownloadFailed(context.l.fontName(spec), e);
        _downloadError = true;
      });
    }
  }

  void _cancelDownload(String id) {
    _tokens[id]?.cancel();
  }

  ReaderFontSpec? get _selectedSpec {
    for (final f in _fonts) {
      if (f.id == widget.selectedId) return f;
    }
    return kReaderFonts.first;
  }

  String? _previewFamilyFor(ReaderFontSpec spec) {
    final installed = spec.builtin || spec.custom || _installed.contains(spec.id);
    if (!installed) return null;
    if (spec.id == 'sans') return null;
    if (spec.id == 'serif') return 'serif';
    return spec.cssFamily;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? RC.labelDark : RC.label;
    final label2 = dark ? RC.label2Dark : RC.label2;
    final card = dark ? RC.cardDark : RC.card;
    final sep = dark ? RC.sepDark : RC.sep;
    final innerCard = widget.collapsible ? Color.lerp(card, label, dark ? .05 : .025)! : card;
    final still = Fx.reduceMotion(context);

    Widget pickerContent() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // 顶部紧凑操作条：与网格完全对齐，不再用单独突出的奇数大卡片破坏平衡
          Row(children: [
            Expanded(
              child: Text(
                context.l.importLocalFontHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: label2),
              ),
            ),
            const SizedBox(width: 8),
            Pressable(
              key: const ValueKey('font_import_custom'),
              onTap: _busy ? null : _import,
              pressedScale: .94,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: (dark ? Colors.white : RC.label).withValues(alpha: dark ? .11 : .07),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.add_rounded, size: 15, color: label),
                  const SizedBox(width: 4),
                  Text(context.l.importLocalFont, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: label)),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (_, box) {
            final cols = box.maxWidth >= 520 ? 3 : 2;
            final w = (box.maxWidth - (cols - 1) * 10) / cols;
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (final spec in _fonts)
                _buildCard(spec, w, dark: dark, label: label, label2: label2, card: innerCard, sep: sep),
            ]);
          }),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('font_download_error'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              decoration: ShapeDecoration(
                color: RC.danger.withValues(alpha: dark ? .20 : .10),
                shape: Fx.squircle(12),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.error_outline_rounded, size: 17, color: RC.danger),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SelectableText(
                      _error!,
                      style: TextStyle(fontSize: 12.5, height: 1.4, color: dark ? const Color(0xFFFFB4B4) : RC.danger),
                    ),
                    if (_downloadError)
                      TextButton(
                        key: const ValueKey('font_error_import_local'),
                        onPressed: _busy ? null : _import,
                        child: Text(context.l.useLocalFontInstead),
                      ),
                  ]),
                ),
                GestureDetector(
                  onTap: () => setState(() => _error = null),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded, size: 16, color: RC.danger),
                  ),
                ),
              ]),
            ),
          ],
        ]);

    if (!widget.collapsible) return pickerContent();

    final cur = _selectedSpec;
    final curName = cur == null ? '' : context.l.fontName(cur);
    return Container(
      decoration: ShapeDecoration(
        color: card,
        shape: Fx.squircle(14, side: BorderSide(color: sep)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Pressable(
          key: const ValueKey('font_accordion_header'),
          onTap: () => setState(() => _expanded = !_expanded),
          pressedScale: .99,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(children: [
              Text(context.l.font, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: label)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  curName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 14,
                    fontFamily: cur == null ? null : _previewFamilyFor(cur),
                    color: label2,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: _expanded ? .5 : 0,
                duration: still ? Duration.zero : const Duration(milliseconds: 220),
                curve: Fx.spring,
                child: Icon(Icons.expand_more_rounded, size: 20, color: label2),
              ),
            ]),
          ),
        ),
        AnimatedSize(
          duration: still ? Duration.zero : const Duration(milliseconds: 260),
          curve: Fx.spring,
          alignment: Alignment.topCenter,
          child: _expanded
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  Divider(height: 1, color: sep),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: pickerContent(),
                  ),
                ])
              : const SizedBox(width: double.infinity),
        ),
      ]),
    );
  }

  Widget _buildCard(
    ReaderFontSpec spec,
    double width, {
    required bool dark,
    required Color label,
    required Color label2,
    required Color card,
    required Color sep,
  }) {
    final installed = spec.builtin || spec.custom || _installed.contains(spec.id);
    final downloading = _tokens.containsKey(spec.id);
    final selected = installed && widget.selectedId == spec.id;
    final previewFamily = !installed
        ? null
        : spec.id == 'sans'
            ? null
            : spec.id == 'serif'
                ? 'serif'
                : spec.cssFamily;
    final prog = _progress[spec.id];

    final body = Container(
      key: ValueKey('font_card_${spec.id}'),
      width: width,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: ShapeDecoration(
        color: card,
        shape: Fx.squircle(
          14,
          side: BorderSide(
            color: selected ? (dark ? Colors.white : RC.label) : sep,
            width: selected ? 2 : 1,
          ),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(
                text: context.l.sampleBig,
                style: TextStyle(
                  fontSize: 26,
                  height: 1.15,
                  fontFamily: previewFamily,
                  color: installed ? label : label2.withValues(alpha: .55),
                ),
              ),
              TextSpan(
                text: context.l.sampleSmall,
                style: TextStyle(
                  fontSize: 13,
                  fontFamily: previewFamily,
                  color: installed ? label : label2.withValues(alpha: .55),
                ),
              ),
            ]),
          ),
          const Spacer(),
          if (selected)
            Icon(Icons.check_circle_rounded, size: 17, color: dark ? Colors.white : RC.label)
          else if (!installed && !downloading)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: (dark ? Colors.white : Colors.black).withValues(alpha: .07),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(context.l.notDownloaded, style: TextStyle(fontSize: 10.5, color: label2)),
            ),
        ]),
        const SizedBox(height: 6),
        Text(
          context.l.fontName(spec),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: label),
        ),
        const SizedBox(height: 2),
        Text(
          spec.custom ? context.l.localFontTag : context.l.fontSubtitle(spec),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: label2),
        ),
        const SizedBox(height: 8),
        if (downloading) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(value: prog, minHeight: 3),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Text(
              prog != null ? '${(prog * 100).round()}%' : context.l.downloading,
              style: TextStyle(fontSize: 11.5, color: label2),
            ),
            const Spacer(),
            GestureDetector(
              key: ValueKey('font_cancel_${spec.id}'),
              onTap: () => _cancelDownload(spec.id),
              child: Text(context.l.cancel, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: RC.danger)),
            ),
          ]),
        ] else if (spec.custom)
          Row(children: [
            Flexible(child: Text(context.l.fontSize(spec), style: TextStyle(fontSize: 11.5, color: label2))),
            const Spacer(),
            Flexible(
              flex: 2,
              child: Pressable(
                key: ValueKey('font_delete_${spec.id}'),
                onTap: () => _delete(spec),
                child: _confirmId == spec.id
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(color: RC.danger, borderRadius: BorderRadius.circular(20)),
                        child: Text(context.l.confirmDeleteFont, textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12, color: Colors.white)),
                      )
                    : Padding(
                        padding: const EdgeInsets.all(9),
                        child: Icon(Icons.delete_outline_rounded, size: 18, color: label2, semanticLabel: context.l.delete),
                      ),
              ),
            ),
          ])
        else if (!installed)
          Row(children: [
            Text(context.l.fontSize(spec), style: TextStyle(fontSize: 11.5, color: label2)),
            const Spacer(),
            Pressable(
              key: ValueKey('font_download_${spec.id}'),
              onTap: () => _startDownload(spec),
              pressedScale: .92,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: (dark ? Colors.white : RC.label).withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(context.l.download, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: label)),
              ),
            ),
          ])
        else
          Text(
            selected ? context.l.inUse : (spec.builtin ? context.l.builtIn : context.l.downloaded),
            style: TextStyle(fontSize: 11.5, color: selected ? RC.cinnabar : label2),
          ),
      ]),
    );

    if (!installed) return body;
    return Pressable(
      onTap: () => widget.onSelected(spec.id),
      pressedScale: .97,
      child: body,
    );
  }
}

Future<void> showStyleSheet(
  BuildContext context,
  ReaderStyle style,
  ValueChanged<ReaderStyle> onChanged, {
  ValueChanged<double>? onPreviewFontSize,
  FontManager? fontManager,
}) async {
  final darkNotifier = ValueNotifier<bool>(isReaderPaperDark(style.background));
  try {
    await _panel(
      context,
      _StyleEditor(
        style: style,
        onChanged: (next) {
          darkNotifier.value = isReaderPaperDark(next.background);
          onChanged(next);
        },
        onPreviewFontSize: onPreviewFontSize,
        fontManager: fontManager,
      ),
      dark: darkNotifier.value,
      darkListenable: darkNotifier,
      height: .74,
    );
  } finally {
    darkNotifier.dispose();
  }
}

class _StyleEditor extends StatefulWidget {
  final ReaderStyle style;
  final ValueChanged<ReaderStyle> onChanged;
  final ValueChanged<double>? onPreviewFontSize;
  final FontManager? fontManager;
  const _StyleEditor({
    required this.style,
    required this.onChanged,
    this.onPreviewFontSize,
    this.fontManager,
  });
  @override
  State<_StyleEditor> createState() => _StyleEditorState();
}

class _StyleEditorState extends State<_StyleEditor> {
  late ReaderStyle s = widget.style;
  ReaderStyle? _beforeCustom; // 进自定义前的样子，「取消」时还原
  bool get custom => _beforeCustom != null;

  void _set(ReaderStyle n) {
    setState(() => s = n);
    widget.onChanged(n);
  }

  void _previewSize(double size) {
    setState(() => s = s.copyWith(fontSize: size));
    widget.onPreviewFontSize?.call(size);
  }

  String? _flutterFontFamily(String id) {
    if (id == 'sans') return null;
    if (id == 'serif') return 'serif';
    return (widget.fontManager ?? FontManager.instance).cachedCssFamily(id) ?? readerFontById(id)?.cssFamily ?? 'serif';
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? RC.labelDark : RC.label;
    final label2 = dark ? RC.label2Dark : RC.label2;
    final card = dark ? RC.cardDark : RC.card;
    if (custom) return _custom(dark, label, label2, card);

    bool selected(ReaderTheme t) => s.background == t.bg && s.bold == t.bold;
    return ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 24), children: [
      Row(children: [
        Text(context.l.themesAndSettings, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: label)),
        const Spacer(),
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: Icon(Icons.close_rounded, color: label2),
          tooltip: context.l.close,
        ),
      ]),
      const SizedBox(height: 6),
      FontSizeSlider(
        value: s.fontSize,
        onPreview: _previewSize,
        onCommit: (size) => _set(s.copyWith(fontSize: size)),
      ),
      const SizedBox(height: 14),
      Segment(
        labels: [for (final p in PageTurn.values) context.l.pageTurnLabel(p)],
        index: s.pageTurn.index,
        onChanged: (i) => _set(s.copyWith(pageTurn: PageTurn.values[i])),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: AnimatedSwitcher(
          duration: Fx.quick,
          child: Text(context.l.pageTurnHint(s.pageTurn), key: ValueKey(s.pageTurn), style: TextStyle(fontSize: 12.5, color: label2)),
        ),
      ),
      // 音量键翻页：安卓阅读器的老习惯，单手拿着手机按侧键就翻
      SwitchListTile(
        key: const ValueKey('reader_volume_keys'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        dense: true,
        title: Text(context.l.volumeKeys, style: TextStyle(color: label, fontSize: 15)),
        subtitle: Text(context.l.volumeKeysHint, style: TextStyle(color: label2, fontSize: 12.5)),
        value: s.volumeKeys,
        onChanged: (v) => _set(s.copyWith(volumeKeys: v)),
      ),
      // 选中即高亮（作者 12-14）：省掉「长按选中 → 再点高亮」的第二下；误触在随后弹出的菜单里一下删掉
      SwitchListTile(
        key: const ValueKey('reader_quick_highlight'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        dense: true,
        title: Text(context.l.quickHighlight, style: TextStyle(color: label, fontSize: 15)),
        subtitle: Text(context.l.quickHighlightHint, style: TextStyle(color: label2, fontSize: 12.5)),
        value: s.quickHighlight,
        onChanged: (v) => _set(s.copyWith(quickHighlight: v)),
      ),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (_, box) {
        final cols = box.maxWidth >= 560 ? 6 : 3;
        final w = (box.maxWidth - (cols - 1) * 10) / cols;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final t in kReaderThemes)
            GestureDetector(
              onTap: () => _set(s.copyWith(background: t.bg, foreground: t.fg, bold: t.bold)),
              child: Container(
                width: w,
                height: w * .9,
                decoration: BoxDecoration(
                  color: parseHex(t.bg),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected(t) ? (dark ? Colors.white : RC.label) : Colors.grey.withValues(alpha: .3),
                    width: selected(t) ? 2.5 : 1,
                  ),
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(
                        text: context.l.sampleBig,
                        style: TextStyle(
                            fontSize: 30,
                            fontFamily: 'serif',
                            color: parseHex(t.fg),
                            fontWeight: t.bold ? FontWeight.w700 : FontWeight.w400)),
                    TextSpan(text: context.l.sampleSmall, style: TextStyle(fontSize: 14, fontFamily: 'serif', color: parseHex(t.fg))),
                  ])),
                  const SizedBox(height: 4),
                  Text(context.l.readerThemeName(t),
                      style: TextStyle(
                          fontSize: 13, color: parseHex(t.fg), fontWeight: t.bold ? FontWeight.w700 : FontWeight.w400)),
                ]),
              ),
            ),
        ]);
      }),
      const SizedBox(height: 16),
      FontPickerSection(
        selectedId: s.fontFamily,
        manager: widget.fontManager,
        collapsible: true,
        initiallyExpanded: false,
        onSelected: (id) => _set(s.copyWith(fontFamily: id)),
      ),
      const SizedBox(height: 16),
      Center(
        child: TextButton.icon(
          onPressed: () => setState(() => _beforeCustom = s),
          style: TextButton.styleFrom(
            backgroundColor: card,
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: Icon(Icons.tune_rounded, color: label, size: 20),
          label: Text(context.l.customize, style: TextStyle(color: label, fontSize: 15)),
        ),
      ),
    ]);
  }

  Widget _custom(bool dark, Color label, Color label2, Color card) {
    Widget group(String title, List<Widget> rows) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: label)),
          ),
          Container(
            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Divider(height: 1, indent: 16, color: dark ? RC.sepDark : RC.sep),
                rows[i],
              ],
            ]),
          ),
        ]);
    // 拖动时只改预览，松手才发给引擎（避免每一帧都整章重排）
    Widget slider(String name, double v, double min, double max, String Function(double) fmt,
            ReaderStyle Function(double) make) =>
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: TextStyle(fontSize: 13, color: label2)),
            Row(children: [
              Expanded(
                child: Slider(
                  value: v.clamp(min, max),
                  min: min,
                  max: max,
                  onChanged: (x) => setState(() => s = make(x)),
                  onChangeEnd: (_) => widget.onChanged(s),
                ),
              ),
              SizedBox(width: 52, child: Text(fmt(v), textAlign: TextAlign.end, style: TextStyle(color: label2))),
            ]),
          ]),
        );
    final bg = parseHex(s.background);
    final fg = parseHex(s.foreground);
    return Column(children: [
      SizedBox(
        height: 56,
        child: Row(children: [
          TextButton(
            onPressed: () {
              final before = _beforeCustom!;
              setState(() => _beforeCustom = null);
              _set(before);
            },
            child: Text(context.l.cancel, style: TextStyle(color: label, fontSize: 16)),
          ),
          Expanded(
            child: Text(context.l.customTheme,
                textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: label)),
          ),
          TextButton(
            onPressed: () => setState(() => _beforeCustom = null),
            child: Text(context.l.done, style: TextStyle(color: label, fontSize: 16, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
      // 预览：用当前设置实时排一段字（Apple Books 自定义主题顶部）
      Container(
        width: double.infinity,
        color: bg,
        padding: EdgeInsets.symmetric(horizontal: 12.0 + s.margin * 1.6, vertical: 18),
        child: Text(
          context.l.themePreviewText,
          textAlign: s.justify ? TextAlign.justify : TextAlign.start,
          style: TextStyle(
            color: fg,
            fontSize: s.fontSize * .9,
            height: s.lineHeight,
            letterSpacing: s.letterSpacing * s.fontSize,
            fontFamily: _flutterFontFamily(s.fontFamily),
            fontWeight: s.bold ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          group(context.l.textGroup, [
            Padding(
              padding: const EdgeInsets.all(12),
              child: FontPickerSection(
                selectedId: s.fontFamily,
                manager: widget.fontManager,
                onDeleted: (id) {
                  if (_beforeCustom?.fontFamily == id) _beforeCustom = _beforeCustom!.copyWith(fontFamily: 'serif');
                },
                onSelected: (id) => _set(s.copyWith(fontFamily: id)),
              ),
            ),
            SwitchListTile(
              title: Text(context.l.boldText, style: TextStyle(color: label)),
              value: s.bold,
              onChanged: (v) => _set(s.copyWith(bold: v)),
            ),
          ]),
          group(context.l.layoutGroup, [
            slider(context.l.lineSpacing, s.lineHeight, 1.3, 2.4, (v) => v.toStringAsFixed(2), (v) => s.copyWith(lineHeight: v)),
            slider(context.l.letterSpacing, s.letterSpacing, 0, .2, (v) => '${(v * 100).round()}%', (v) => s.copyWith(letterSpacing: v)),
            slider(context.l.margins, s.margin, 2, 20, (v) => '${v.round()}%', (v) => s.copyWith(margin: v)),
            SwitchListTile(
              title: Text(context.l.justify, style: TextStyle(color: label)),
              value: s.justify,
              onChanged: (v) => _set(s.copyWith(justify: v)),
            ),
          ]),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(14)),
            child: TextButton(
              onPressed: () {
                const d = ReaderStyle();
                _set(s.copyWith(
                  fontFamily: d.fontFamily,
                  bold: d.bold,
                  lineHeight: d.lineHeight,
                  letterSpacing: d.letterSpacing,
                  margin: d.margin,
                  justify: d.justify,
                ));
              },
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(context.l.resetTheme, style: TextStyle(color: RC.danger, fontSize: 16)),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

// ---------------- 书内搜索 ----------------
/// 返回要跳转的 cfi；关掉返回 null。[initial] 不为空时打开即搜。
Future<String?> showSearchSheet(
  BuildContext context,
  ReaderEngine engine, {
  String? initial,
  required bool dark,
}) {
  return _panel<String>(context, _Search(engine: engine, initial: initial), dark: dark, height: .78);
}

class _Search extends StatefulWidget {
  final ReaderEngine engine;
  final String? initial;
  const _Search({required this.engine, this.initial});
  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  final results = <Map>[];
  late final TextEditingController c = TextEditingController(text: widget.initial ?? '');
  bool searching = false;
  bool searched = false;
  String? error;
  StreamSubscription<EngineMessage>? sub;

  @override
  void initState() {
    super.initState();
    sub = widget.engine.events.listen((m) {
      if (m.type == ReaderEvent.search) {
        setState(() {
          results.addAll((m.data['items'] as List).cast<Map>());
          if (m.data['done'] == true) searching = false;
        });
      } else if (m.type == ReaderEvent.error && m.data['stage'] == 'search') {
        setState(() {
          searching = false;
          error = context.l.searchError(m.data['message']);
        });
      }
    });
    if ((widget.initial ?? '').trim().isNotEmpty) _go(widget.initial!);
  }

  @override
  void dispose() {
    sub?.cancel();
    c.dispose();
    super.dispose();
  }

  void _go(String q) {
    if (q.trim().isEmpty) return;
    setState(() {
      results.clear();
      searching = true;
      searched = true;
      error = null;
    });
    widget.engine.send(ReaderCommand.search, {'query': q.trim()});
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? RC.labelDark : RC.label;
    final label2 = dark ? RC.label2Dark : RC.label2;
    return Column(children: [
      _Bar(title: context.l.searchInBook),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: TextField(
          controller: c,
          autofocus: (widget.initial ?? '').isEmpty,
          textInputAction: TextInputAction.search,
          onSubmitted: _go,
          decoration: InputDecoration(
            hintText: context.l.search,
            prefixIcon: const Icon(Icons.search_rounded),
            filled: true,
            fillColor: dark ? RC.cardDark : RC.card,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
      if (searching) const LinearProgressIndicator(minHeight: 2),
      if (error != null) Padding(padding: const EdgeInsets.all(16), child: Text(error!, style: const TextStyle(color: RC.danger))),
      if (!searching && results.isEmpty && error == null)
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(searched ? context.l.notFoundQuery(c.text.trim()) : context.l.enterKeyword, style: TextStyle(color: label2)),
        ),
      Expanded(
        child: ListView.builder(
          itemCount: results.length,
          itemBuilder: (_, i) {
            final r = results[i];
            final ex = (r['excerpt'] as Map?) ?? {};
            return ListTile(
              title: Text.rich(
                TextSpan(style: TextStyle(fontSize: 15, color: label, height: 1.5), children: [
                  TextSpan(text: '${ex['pre'] ?? ''}'),
                  TextSpan(
                      text: '${ex['match'] ?? ''}',
                      style: const TextStyle(backgroundColor: Color(0x99F7D154), fontWeight: FontWeight.w600)),
                  TextSpan(text: '${ex['post'] ?? ''}'),
                ]),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text('${r['label'] ?? ''}', style: TextStyle(fontSize: 12, color: label2)),
              onTap: () => Navigator.pop(context, r['cfi'] as String),
            );
          },
        ),
      ),
    ]);
  }
}
