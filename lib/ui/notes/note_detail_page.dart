import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../contracts/repositories.dart';
import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import '../widgets/circle_action_button.dart';
import '../widgets/empty_state_view.dart';
import '../widgets/error_dialog.dart';
import '../widgets/fluid_transition.dart';
import '../widgets/formatters.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/highlight_card.dart';
import '../widgets/shujian_toast.dart';
import '../widgets/two_step_confirm_button.dart';
import 'rich_note_controller.dart';

/// 便签详情 / 编辑页（视觉语言 v2 + 任务书 08）：
/// - 普通便签：顶部无边框大标题框 + 富文本正文（加粗 / 下划线 / 字色 / 自动排版）+ 贴键盘玻璃小胶囊工具栏；
/// - 书摘便签：整块原文卡片本身可点击回原文（右下角「↗ 原文」角标，无单独「回到原文」按钮，push 阅读页返回即回到本条），
///   下方纯文本笔记框，不显示标题框与富文本工具栏；
/// - 保存走 `notes.updateNote`，600ms 防抖，离开页面时立即保存。
class NoteDetailPage extends StatefulWidget {
  final String noteId;
  final bool focusInput;

  const NoteDetailPage({
    super.key,
    required this.noteId,
    this.focusInput = false,
  });

  @override
  State<NoteDetailPage> createState() => _NoteDetailPageState();
}

class _NoteDetailPageState extends State<NoteDetailPage> {
  static const _autosaveDelay = Duration(milliseconds: 600);

  StreamSubscription<Set<String>>? _notesSub;
  StreamSubscription<Set<String>>? _librarySub;

  final TextEditingController _titleController = TextEditingController();
  final RichNoteEditingController _bodyController = RichNoteEditingController();
  final FocusNode _titleFocusNode = FocusNode();
  final FocusNode _bodyFocusNode = FocusNode();

  Timer? _saveTimer;
  AppServices? _services;
  bool _loading = true;
  Object? _loadError;
  NoteSummary? _summary;
  List<Folder> _folders = const [];

  String _lastSavedTitle = '';
  String _lastSavedBody = '';
  List<NoteMark> _lastSavedMarks = const [];

  bool _dirty = false;
  bool _saving = false;
  String? _saveError;
  bool _initializedEditor = false;
  bool _deletedBySelf = false;
  bool _inkPickerOpen = false;

  @override
  void initState() {
    super.initState();
    _bodyController.addListener(_onControllerTick);
  }

  void _onControllerTick() {
    // 选区变化或待用样式变化时刷新工具栏按下态与字数统计
    if (mounted && _initializedEditor) {
      setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = AppScope.of(context);
    if (!identical(_services, services)) {
      _notesSub?.cancel();
      _librarySub?.cancel();
      _services = services;
      _notesSub = services.notes.changes.listen((tables) {
        if (tables.contains(Tables.notes) ||
            tables.contains(Tables.folders) ||
            tables.contains(Tables.highlights)) {
          _reload(preserveDraft: true);
        }
      });
      _librarySub = services.library.changes.listen((tables) {
        if (tables.contains(Tables.books)) {
          _reload(preserveDraft: true);
        }
      });
      _reload(preserveDraft: false);
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _bodyController.removeListener(_onControllerTick);
    final services = _services;
    final isSticky = _summary != null && _summary!.note.kind == NoteKind.sticky;
    // 普通便签离开时标题、正文都空 = 不留这一条（点错了 +、或把内容删光了）。
    // 放在编辑页的出口而不是各个「新建」入口：便签页 +、底栏 +、笔记库「添加便签」都从这里出去（作者 12-14）
    if (isSticky && !_deletedBySelf && services != null &&
        _titleController.text.trim().isEmpty && _bodyController.text.trim().isEmpty) {
      _deletedBySelf = true;
      unawaited(services.notes.deleteNotes([widget.noteId]).then<void>((_) {}).catchError((Object err, StackTrace st) {
        services.diagnostics.record(DiagLevel.error, 'note_discard_empty', '丢弃空白便签失败', error: err, stack: st);
      }));
    }
    if (_dirty && !_deletedBySelf && _services != null) {
      final isExcerpt = _summary?.note.kind == NoteKind.excerpt;
      final title = _titleController.text;
      final body = _bodyController.text;
      final marks = _bodyController.marks;
      if (_hasUnsavedDiff(isExcerpt: isExcerpt, title: title, body: body, marks: marks)) {
        final future = isExcerpt
            ? _services!.notes.updateNote(widget.noteId, body: body)
            : _services!.notes.updateNote(widget.noteId, title: title, body: body, marks: marks);
        unawaited(future.then<void>((_) {}).catchError((Object err, StackTrace st) {
          // 页面已经关了，没处弹窗；照原话记进诊断日志，不吞（原先是 catchError((_) {})）
          _services!.diagnostics.record(DiagLevel.error, 'note_save', '离开时保存失败', error: err, stack: st);
        }));
      }
    }
    _notesSub?.cancel();
    _librarySub?.cancel();
    _titleController.dispose();
    _bodyController.dispose();
    _titleFocusNode.dispose();
    _bodyFocusNode.dispose();
    super.dispose();
  }

  bool _hasUnsavedDiff({
    required bool isExcerpt,
    required String title,
    required String body,
    required List<NoteMark> marks,
  }) {
    if (isExcerpt) {
      return body != _lastSavedBody;
    }
    return title != _lastSavedTitle ||
        body != _lastSavedBody ||
        !listEquals(marks, _lastSavedMarks);
  }

  Future<void> _reload({required bool preserveDraft}) async {
    final services = _services;
    if (services == null) return;
    try {
      final results = await Future.wait([
        services.notes.note(widget.noteId),
        services.notes.folders(),
      ]);
      if (!mounted) return;
      final summary = results[0] as NoteSummary?;
      final folders = results[1] as List<Folder>;

      if (summary != null && (!preserveDraft || !_initializedEditor)) {
        _titleController.text = summary.note.title;
        _bodyController.setContent(summary.note.body, summary.note.marks);
        _lastSavedTitle = summary.note.title;
        _lastSavedBody = summary.note.body;
        _lastSavedMarks = List<NoteMark>.from(summary.note.marks);
        _dirty = false;
        _initializedEditor = true;
        if (widget.focusInput) {
          final isExcerpt = summary.note.kind == NoteKind.excerpt;
          final focusTitle = !isExcerpt && summary.note.title.isEmpty && summary.note.body.isEmpty;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (focusTitle) {
              _titleFocusNode.requestFocus();
            } else {
              _bodyFocusNode.requestFocus();
            }
          });
        }
      }

      setState(() {
        _summary = summary;
        _folders = folders;
        _loading = false;
        _loadError = null;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = err;
      });
    }
  }

  void _markDirtyAndScheduleSave() {
    final isExcerpt = _summary?.note.kind == NoteKind.excerpt;
    _dirty = _hasUnsavedDiff(
      isExcerpt: isExcerpt,
      title: _titleController.text,
      body: _bodyController.text,
      marks: _bodyController.marks,
    );
    if (_saveError != null) {
      setState(() => _saveError = null);
    } else {
      setState(() {});
    }
    _saveTimer?.cancel();
    if (!_dirty) return;
    _saveTimer = Timer(_autosaveDelay, _flushSave);
  }

  Future<void> _flushSave() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (_deletedBySelf || !_dirty || _services == null) return;
    final isExcerpt = _summary?.note.kind == NoteKind.excerpt;
    final title = _titleController.text;
    final body = _bodyController.text;
    final marks = List<NoteMark>.from(_bodyController.marks);
    if (!_hasUnsavedDiff(isExcerpt: isExcerpt, title: title, body: body, marks: marks)) {
      _dirty = false;
      return;
    }
    if (mounted) setState(() => _saving = true);
    try {
      if (isExcerpt) {
        await _services!.notes.updateNote(widget.noteId, body: body);
      } else {
        await _services!.notes.updateNote(
          widget.noteId,
          title: title,
          body: body,
          marks: marks,
        );
      }
      _lastSavedTitle = title;
      _lastSavedBody = body;
      _lastSavedMarks = marks;
      _dirty = _hasUnsavedDiff(
        isExcerpt: isExcerpt,
        title: _titleController.text,
        body: _bodyController.text,
        marks: _bodyController.marks,
      );
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = null;
        });
      }
    } catch (err, st) {
      if (mounted) {
        final diagnostics = context.getInheritedWidgetOfExactType<AppScope>()?.services.diagnostics;
        diagnostics?.record(DiagLevel.error, 'note_save', '自动保存失败', error: err, stack: st);
        setState(() {
          _saving = false;
          _saveError = err is DataException ? '${err.op}: ${err.message}' : err.toString();
        });
      }
    }
  }

  void _handleToggleBold() {
    final changed = _bodyController.toggleBold();
    if (changed) _markDirtyAndScheduleSave();
  }

  void _handleToggleUnderline() {
    final changed = _bodyController.toggleUnderline();
    if (changed) _markDirtyAndScheduleSave();
  }

  void _handleSelectInk(NoteInk? ink) {
    final changed = _bodyController.setInk(ink);
    setState(() => _inkPickerOpen = false);
    if (changed) _markDirtyAndScheduleSave();
  }

  void _handleUndo() {
    if (_bodyController.undo()) _markDirtyAndScheduleSave();
  }

  void _handleRedo() {
    if (_bodyController.redo()) _markDirtyAndScheduleSave();
  }

  void _handleAutoTidy() {
    final prevText = _bodyController.text;
    final prevMarks = List<NoteMark>.from(_bodyController.marks);
    final prevSelection = _bodyController.selection;

    final (tidiedText, tidiedMarks) = NoteText.tidy(prevText, prevMarks);
    _bodyController.setContent(tidiedText, tidiedMarks, recordUndo: true);
    final depthAfterTidy = _bodyController.undoDepth;
    if (_inkPickerOpen) {
      setState(() => _inkPickerOpen = false);
    }
    _markDirtyAndScheduleSave();

    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    ShujianToast.show(
      context,
      message: '已排版',
      actionLabel: '撤销',
      bottomOffset: keyboardInset + 84.0,
      onAction: () {
        if (!mounted) return;
        // 和工具栏「撤回」走同一条历史：栈顶还是排版这一步就直接撤回它；
        // 排版后又改过字，就把「回到排版前」作为新的一步（同样可再撤回），不吞掉后来的输入记录
        if (_bodyController.undoDepth == depthAfterTidy) {
          _bodyController.undo();
        } else {
          _bodyController.setContent(prevText, prevMarks, selection: prevSelection, recordUndo: true);
        }
        _markDirtyAndScheduleSave();
      },
    );
  }

  Future<void> _togglePin() async {
    final summary = _summary;
    final services = _services;
    if (summary == null || services == null) return;
    try {
      await services.notes.setPinned([summary.note.id], !summary.note.pinned);
    } catch (err) {
      if (mounted) {
        await showErrorSheet(context, source: '置顶便签', error: err);
      }
    }
  }

  Future<void> _pickFolder() async {
    final summary = _summary;
    final services = _services;
    if (summary == null || services == null || summary.note.kind != NoteKind.sticky) return;

    await showGlassBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        final t = Tok.of(sheetContext);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                child: Text('移动到笔记库', style: t.groupTitleStyle),
              ),
              for (final folder in _folders)
                GlassSheetActionRow(
                  leadingIcon: Icons.folder_rounded,
                  leadingColor: t.folderColor(folder.color),
                  title: folder.name,
                  selected: summary.note.folderId == folder.id,
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final prevFolderId = summary.note.folderId ?? kDefaultFolderId;
                    if (prevFolderId == folder.id) return;
                    try {
                      await services.notes.moveNotes([summary.note.id], folder.id);
                      if (mounted) {
                        ShujianToast.show(
                          context,
                          message: '已移到 ${folder.name}',
                          actionLabel: '撤销',
                          onAction: () => services.notes.moveNotes([summary.note.id], prevFolderId),
                        );
                      }
                    } catch (err, st) {
                      if (mounted) {
                        await showErrorSheet(context, source: '移动便签', error: err, stackTrace: st);
                      }
                    }
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _deleteNote() async {
    final summary = _summary;
    final services = _services;
    if (summary == null || services == null) return;
    _saveTimer?.cancel();
    _deletedBySelf = true;
    try {
      final token = await services.notes.deleteNotes([summary.note.id]);
      if (!mounted) return;
      // 先挂提示条再返回：提示条在根 Overlay 上，页面关掉也还在。
      // （之前先 pop 再用 Navigator 自己的 context 找 Overlay——那个 context 在 Overlay 上面，找不到，
      //  提示条根本没出来，删了也撤销不了）
      ShujianToast.show(
        context,
        message: token.description,
        actionLabel: '撤销',
        onAction: token.undo,
      );
      Navigator.of(context).pop();
    } catch (err) {
      _deletedBySelf = false;
      if (mounted) {
        await showErrorSheet(context, source: '删除便签', error: err);
      }
    }
  }

  Future<void> _jumpToSource(NoteSummary summary) async {
    if (summary.bookDeleted) return;
    final bookId = summary.note.bookId;
    if (bookId == null || bookId.isEmpty) return;
    await _flushSave();
    if (!mounted) return;
    final hl = summary.highlight;
    try {
      // 直接压一层打开阅读页（push），从书里返回后自然回到当前这条笔记
      await AppScope.of(context).reader.openBook(
            context,
            bookId,
            cfi: hl?.cfiRange,
            highlightId: hl?.id,
          );
    } catch (err) {
      if (mounted) {
        await showErrorSheet(context, source: '打开原文', error: err);
      }
    }
  }

  String _folderName(String? folderId) {
    if (folderId == null) return '默认';
    for (final f in _folders) {
      if (f.id == folderId) return f.name;
    }
    return '默认';
  }

  String _excerptSourceHeader(NoteSummary summary) {
    final bookTitle = summary.bookTitle ?? '未知书籍';
    if (summary.bookDeleted) {
      return '《$bookTitle》 · 书已删除';
    }
    final hl = summary.highlight;
    final parts = <String>['《$bookTitle》'];
    if (hl != null && hl.chapter.trim().isNotEmpty) {
      parts.add(hl.chapter.trim());
    }
    if (hl != null) {
      parts.add('${UiFormatters.progressPercent(hl.fraction)}%');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final isSticky = _summary != null && _summary!.note.kind == NoteKind.sticky;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          unawaited(_flushSave());
        }
      },
      child: Scaffold(
        backgroundColor: tok.bg,
        body: SafeArea(
          child: Column(
            children: [
              _DetailTopBar(
                summary: _summary,
                saving: _saving,
                onBack: () async {
                  await _flushSave();
                  if (context.mounted) Navigator.of(context).pop();
                },
                onTogglePin: _togglePin,
                onDeleteConfirmed: _deleteNote,
              ),
              FluidExpandable(
                expanded: _saveError != null,
                duration: Fx.quick,
                child: _saveError == null
                    ? const SizedBox.shrink()
                    : Container(
                        width: double.infinity,
                        margin: const EdgeInsets.fromLTRB(Tok.pageInset, 0, Tok.pageInset, 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: ShapeDecoration(
                          color: tok.cardTranslucent,
                          shape: Tok.controlShape(
                            side: BorderSide(color: tok.danger.withValues(alpha: 0.4)),
                          ),
                        ),
                        child: Text(
                          '自动保存失败：$_saveError',
                          style: tok.metaStyle.copyWith(color: tok.danger),
                        ),
                      ),
              ),
              Expanded(
                child: _buildBody(tok),
              ),
              if (isSticky && !_loading && _loadError == null)
                _StickyRichToolbar(
                  boldActive: _bodyController.isBoldActive,
                  underlineActive: _bodyController.isUnderlineActive,
                  activeInk: _bodyController.activeInk,
                  inkPickerOpen: _inkPickerOpen,
                  onToggleBold: _handleToggleBold,
                  onToggleUnderline: _handleToggleUnderline,
                  onToggleInkPicker: () => setState(() => _inkPickerOpen = !_inkPickerOpen),
                  onSelectInk: _handleSelectInk,
                  onAutoTidy: _handleAutoTidy,
                  canUndo: _bodyController.canUndo,
                  canRedo: _bodyController.canRedo,
                  onUndo: _handleUndo,
                  onRedo: _handleRedo,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(Tok tok) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('加载便签失败', style: tok.groupTitleStyle),
              const SizedBox(height: 8),
              Text(_loadError.toString(), style: tok.metaStyle.copyWith(color: tok.danger)),
            ],
          ),
        ),
      );
    }
    final summary = _summary;
    if (summary == null) {
      return const EmptyStateView(
        art: EmptyArtKind.notes,
        title: '这条便签已不存在',
        subtitle: '可能已被删除或移除',
      );
    }

    final isExcerpt = summary.note.kind == NoteKind.excerpt;
    final count = UiFormatters.charCount(_bodyController.text);

    return ListView(
      padding: const EdgeInsets.fromLTRB(Tok.pageInset, 6, Tok.pageInset, 36),
      physics: const BouncingScrollPhysics(),
      children: [
        if (isExcerpt) ...[
          if (summary.highlight != null) ...[
            ExcerptQuoteBlock(
              highlight: summary.highlight!,
              sourceHeader: _excerptSourceHeader(summary),
              bookDeleted: summary.bookDeleted,
              onTap: summary.bookDeleted ? null : () => _jumpToSource(summary),
            ),
            const SizedBox(height: 18),
          ] else ...[
            Text(
              _excerptSourceHeader(summary),
              style: tok.metaStyle.copyWith(
                color: summary.bookDeleted ? tok.label3 : tok.label2,
              ),
            ),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              Text(
                '${UiFormatters.formatDateTime(summary.note.updatedAt)}  ·  $count 字',
                style: tok.metaStyle.copyWith(fontSize: 12.5),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ] else ...[
          TextField(
            key: const ValueKey('note_detail_title_field'),
            controller: _titleController,
            focusNode: _titleFocusNode,
            onChanged: (_) => _markDirtyAndScheduleSave(),
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _bodyFocusNode.requestFocus(),
            maxLines: null,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.4,
              color: tok.label,
              height: 1.3,
              locale: Tok.zhLocale,
            ),
            decoration: InputDecoration(
              border: InputBorder.none,
              isCollapsed: true,
              hintText: '标题',
              hintStyle: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.4,
                color: tok.label3,
                height: 1.3,
                locale: Tok.zhLocale,
              ),
            ),
          ),
          const SizedBox(height: 10),
          _StickyMetaRow(
            updatedAt: summary.note.updatedAt,
            charCount: count,
            folderName: _folderName(summary.note.folderId),
            onTapFolder: _pickFolder,
          ),
          const SizedBox(height: 16),
        ],
        TextField(
          key: const ValueKey('note_detail_body_field'),
          controller: _bodyController,
          focusNode: _bodyFocusNode,
          onChanged: (_) => _markDirtyAndScheduleSave(),
          maxLines: null,
          minLines: 12,
          keyboardType: TextInputType.multiline,
          style: tok.bodyStyle.copyWith(fontSize: 16.5, height: 1.72),
          decoration: InputDecoration(
            border: InputBorder.none,
            isCollapsed: true,
            hintText: isExcerpt ? '写下关于这段原文的笔记…' : '记点什么…',
            hintStyle: tok.bodyStyle.copyWith(fontSize: 16.5, color: tok.label3),
          ),
        ),
      ],
    );
  }
}

class _DetailTopBar extends StatelessWidget {
  final NoteSummary? summary;
  final bool saving;
  final VoidCallback onBack;
  final VoidCallback onTogglePin;
  final VoidCallback onDeleteConfirmed;

  const _DetailTopBar({
    required this.summary,
    required this.saving,
    required this.onBack,
    required this.onTogglePin,
    required this.onDeleteConfirmed,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final pinned = summary?.note.pinned ?? false;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Row(
        children: [
          CircleActionButton(
            tooltip: '返回',
            icon: Icons.arrow_back_rounded,
            onTap: onBack,
          ),
          const SizedBox(width: 10),
          FluidPresence(
            visible: saving,
            duration: Fx.quick,
            reverseDuration: Fx.quick,
            curve: Fx.fluid,
            reverseCurve: Fx.fluid,
            child: Text('保存中…', style: tok.microStyle),
          ),
          const Spacer(),
          if (summary != null) ...[
            CircleActionButton(
              tooltip: pinned ? '取消置顶' : '置顶',
              icon: pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              active: pinned,
              onTap: onTogglePin,
            ),
            const SizedBox(width: 8),
            DangerActionButton(
              key: const ValueKey('note_detail_delete_btn'),
              label: '删除',
              compact: true,
              onPressed: onDeleteConfirmed,
            ),
          ],
        ],
      ),
    );
  }
}

class _StickyMetaRow extends StatelessWidget {
  final int updatedAt;
  final int charCount;
  final String folderName;
  final VoidCallback onTapFolder;

  const _StickyMetaRow({
    required this.updatedAt,
    required this.charCount,
    required this.folderName,
    required this.onTapFolder,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Text(
          '${UiFormatters.formatDateTime(updatedAt)}  |  $charCount 字  |',
          style: tok.metaStyle.copyWith(fontSize: 12.5),
        ),
        Pressable(
          onTap: onTapFolder,
          pressedScale: 0.94,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: tok.fill2,
              shape: Fx.squircle(12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    folderName,
                    style: tok.metaStyle.copyWith(fontSize: 12.5, color: tok.label),
                  ),
                  Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: tok.label2),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 普通便签底部富文本工具栏（贴键盘上方）：
/// 一排独立的毛玻璃小胶囊（不嵌套 Glass）：撤回（重做）/ B 加粗 / U 下划线 / 字色 / 自动排版；
/// 点开「字色」在上方弹性展开一排家族色点（末尾是默认色）。
class _StickyRichToolbar extends StatelessWidget {
  final bool boldActive;
  final bool underlineActive;
  final NoteInk? activeInk;
  final bool inkPickerOpen;
  final VoidCallback onToggleBold;
  final VoidCallback onToggleUnderline;
  final VoidCallback onToggleInkPicker;
  final ValueChanged<NoteInk?> onSelectInk;
  final VoidCallback onAutoTidy;
  final bool canUndo;
  final bool canRedo;
  final VoidCallback onUndo;
  final VoidCallback onRedo;

  const _StickyRichToolbar({
    required this.boldActive,
    required this.underlineActive,
    required this.activeInk,
    required this.inkPickerOpen,
    required this.onToggleBold,
    required this.onToggleUnderline,
    required this.onToggleInkPicker,
    required this.onSelectInk,
    required this.onAutoTidy,
    required this.canUndo,
    required this.canRedo,
    required this.onUndo,
    required this.onRedo,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final inkActive = activeInk != null || inkPickerOpen;
    final swatchColor = activeInk != null ? tok.noteInkColor(activeInk!) : tok.label;

    return Padding(
      padding: const EdgeInsets.fromLTRB(Tok.pageInset, 6, Tok.pageInset, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FluidPresence(
            visible: inkPickerOpen,
            duration: Fx.medium,
            reverseDuration: Fx.quick,
            beginScale: 0.90,
            slideOffset: const Offset(0, 10),
            scaleAlignment: Alignment.bottomLeft,
            curve: Fx.spring,
            reverseCurve: Fx.fluid,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                key: const ValueKey('note_ink_palette'),
                radius: 22,
                blur: 28,
                tint: tok.glassSheetTint,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final ink in NoteInk.values) ...[
                      _InkSwatchButton(
                        key: ValueKey('note_ink_${ink.name}'),
                        color: tok.noteInkColor(ink),
                        selected: activeInk == ink,
                        isDefault: false,
                        onTap: () => onSelectInk(ink),
                      ),
                      const SizedBox(width: 10),
                    ],
                    _InkSwatchButton(
                      key: const ValueKey('note_ink_default'),
                      color: tok.label,
                      selected: activeInk == null,
                      isDefault: true,
                      onTap: () => onSelectInk(null),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              key: const ValueKey('note_rich_toolbar'),
              children: [
                // 撤回：没有可撤回的时候淡下去、点了无反应；重做只在撤回过之后才长出来
                AnimatedOpacity(
                  opacity: canUndo ? 1 : .38,
                  duration: Fx.quick,
                  child: _ToolbarCapsule(
                    key: const ValueKey('note_toolbar_undo'),
                    semanticLabel: '撤回',
                    active: false,
                    onTap: canUndo ? onUndo : () {},
                    child: const Icon(Icons.undo_rounded, size: 18),
                  ),
                ),
                AnimatedSize(
                  duration: Fx.medium,
                  curve: Fx.spring,
                  alignment: Alignment.centerLeft,
                  child: canRedo
                      ? Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: _ToolbarCapsule(
                            key: const ValueKey('note_toolbar_redo'),
                            semanticLabel: '重做',
                            active: false,
                            onTap: onRedo,
                            child: const Icon(Icons.redo_rounded, size: 18),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(width: 8),
                _ToolbarCapsule(
                  key: const ValueKey('note_toolbar_bold'),
                  semanticLabel: '加粗',
                  active: boldActive,
                  onTap: onToggleBold,
                  child: const Text(
                    'B',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _ToolbarCapsule(
                  key: const ValueKey('note_toolbar_underline'),
                  semanticLabel: '下划线',
                  active: underlineActive,
                  onTap: onToggleUnderline,
                  child: const Text(
                    'U',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.underline,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _ToolbarCapsule(
                  key: const ValueKey('note_toolbar_ink'),
                  semanticLabel: '字色',
                  active: inkActive,
                  onTap: onToggleInkPicker,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'A',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.0,
                        ),
                      ),
                      const SizedBox(height: 2),
                      AnimatedContainer(
                        duration: Fx.quick,
                        curve: Fx.fluid,
                        width: 14,
                        height: 2.5,
                        decoration: ShapeDecoration(
                          color: inkActive && activeInk == null ? tok.onInk : swatchColor,
                          shape: Fx.squircle(1.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _ToolbarCapsule(
                  key: const ValueKey('note_toolbar_tidy'),
                  semanticLabel: '自动排版',
                  active: false,
                  minWidth: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
                  onTap: onAutoTidy,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.auto_fix_high_rounded, size: 15),
                      SizedBox(width: 5),
                      Text(
                        '自动排版',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          locale: Tok.zhLocale,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 单个玻璃小胶囊按钮：按下弹性回弹，选中态平滑过渡（不嵌套 Glass）。
class _ToolbarCapsule extends StatelessWidget {
  final String semanticLabel;
  final bool active;
  final double minWidth;
  final EdgeInsetsGeometry padding;
  final VoidCallback onTap;
  final Widget child;

  const _ToolbarCapsule({
    super.key,
    required this.semanticLabel,
    required this.active,
    this.minWidth = 44,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final fgColor = active ? tok.onInk : tok.label;

    return Semantics(
      button: true,
      selected: active,
      label: semanticLabel,
      child: Pressable(
        onTap: onTap,
        pressedScale: 0.91,
        child: Glass(
          radius: 19,
          blur: 24,
          shadow: false,
          child: AnimatedContainer(
            duration: still ? Duration.zero : Fx.quick,
            curve: Fx.fluid,
            constraints: BoxConstraints(minWidth: minWidth, minHeight: 38),
            padding: padding,
            decoration: ShapeDecoration(
              color: active ? tok.ink : Tok.transparent,
              shape: Fx.squircle(19),
            ),
            alignment: Alignment.center,
            child: IconTheme(
              data: IconThemeData(color: fgColor, size: 16),
              child: AnimatedDefaultTextStyle(
                duration: still ? Duration.zero : Fx.quick,
                curve: Fx.fluid,
                style: TextStyle(
                  color: fgColor,
                  decorationColor: fgColor,
                  locale: Tok.zhLocale,
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 字色选择面板里的单个色点（末项为默认色）。
class _InkSwatchButton extends StatelessWidget {
  final Color color;
  final bool selected;
  final bool isDefault;
  final VoidCallback onTap;

  const _InkSwatchButton({
    super.key,
    required this.color,
    required this.selected,
    required this.isDefault,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    return Semantics(
      button: true,
      selected: selected,
      label: isDefault ? '默认色' : '字色',
      child: Pressable(
        onTap: onTap,
        pressedScale: 0.86,
        child: AnimatedContainer(
          duration: still ? Duration.zero : Fx.quick,
          curve: Fx.spring,
          width: 30,
          height: 30,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? (isDefault ? tok.accent : color) : Tok.transparent,
              width: 2,
            ),
          ),
          child: isDefault
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tok.fill2,
                    border: Border.all(color: tok.label2, width: 1.5),
                  ),
                  child: Center(
                    child: Text(
                      '默',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        color: tok.label,
                        height: 1.0,
                        locale: Tok.zhLocale,
                      ),
                    ),
                  ),
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
        ),
      ),
    );
  }
}
