import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../contracts/repositories.dart';
import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../search/search_page.dart';
import '../theme/tokens.dart';
import '../widgets/book_cover.dart';
import '../widgets/circle_action_button.dart';
import '../widgets/empty_state_view.dart';
import '../widgets/error_dialog.dart';
import '../widgets/fluid_transition.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/glass_menu.dart';
import '../widgets/shujian_toast.dart';
import '../widgets/stagger_in.dart';
import '../widgets/two_step_confirm_button.dart';
import 'notebook_widgets.dart';
import '../widgets/back_dismiss.dart';
import '../../l10n/l10n.dart';

/// 笔记库详情页（视觉语言 v2）：
/// - 左上角与右上角毛玻璃圆钮，底部悬浮毛玻璃胶囊（「添加便签」/「继续阅读」）；
/// - 列表首次出现错落淡入，全项改用 [Pressable]，全部菜单面板走 [Glass]；
/// - 空状态配质感叠放便签插画与温暖文案。
class NotebookDetailPage extends StatefulWidget {
  final String notebookId;
  final NotebookKind kind;
  final NotebookSummary? initialSummary;

  const NotebookDetailPage({
    super.key,
    required this.notebookId,
    required this.kind,
    this.initialSummary,
  });

  @override
  State<NotebookDetailPage> createState() => _NotebookDetailPageState();
}

class _NotebookDetailPageState extends State<NotebookDetailPage> {
  AppServices? _boundServices;
  StreamSubscription<Set<String>>? _notesSub;
  StreamSubscription<Set<String>>? _librarySub;

  bool _loading = true;
  Object? _loadError;
  bool _hasLoadedOnce = false;
  bool _animateStagger = true;
  NotebookSummary? _summary;
  Folder? _folder;
  List<NoteSummary> _notes = const [];
  List<NotebookSummary> _allFolderNotebooks = const [];
  bool _onlyWithNotes = false;

  bool _selectionMode = false;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _summary = widget.initialSummary;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = AppScope.of(context);
    if (!identical(_boundServices, services)) {
      _notesSub?.cancel();
      _librarySub?.cancel();
      _boundServices = services;
      _notesSub = services.notes.changes.listen((tables) {
        if (tables.contains(Tables.notes) ||
            tables.contains(Tables.folders) ||
            tables.contains(Tables.highlights)) {
          _reload();
        }
      });
      _librarySub = services.library.changes.listen((tables) {
        if (tables.contains(Tables.books)) {
          _reload();
        }
      });
      _reload();
    }
  }

  @override
  void dispose() {
    _notesSub?.cancel();
    _librarySub?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final services = _boundServices;
    if (services == null) return;
    try {
      final query = widget.kind == NotebookKind.folder
          ? NoteQuery(folderId: widget.notebookId, kind: NoteKind.sticky, limit: 500)
          : NoteQuery(bookId: widget.notebookId, kind: NoteKind.excerpt, limit: 500);
      final results = await Future.wait([
        services.notes.notebooks(),
        services.notes.notes(query),
        services.notes.folders(),
      ]);
      if (!mounted || !identical(_boundServices, services)) return;
      final notebooks = results[0] as List<NotebookSummary>;
      final notes = results[1] as List<NoteSummary>;
      final folders = results[2] as List<Folder>;

      NotebookSummary? matched;
      for (final nb in notebooks) {
        if (nb.kind == widget.kind && nb.id == widget.notebookId) {
          matched = nb;
          break;
        }
      }
      Folder? folderObj;
      if (widget.kind == NotebookKind.folder) {
        for (final f in folders) {
          if (f.id == widget.notebookId) {
            folderObj = f;
            break;
          }
        }
      }

      final alive = notes.map((n) => n.note.id).toSet();
      _selectedIds.removeWhere((id) => !alive.contains(id));

      setState(() {
        _summary = matched ?? _summary;
        _folder = folderObj;
        _notes = notes;
        _allFolderNotebooks =
            notebooks.where((n) => n.kind == NotebookKind.folder).toList();
        if (_hasLoadedOnce) {
          _animateStagger = false;
        }
        _hasLoadedOnce = true;
        _loading = false;
        _loadError = null;
      });
    } catch (err, st) {
      if (!mounted || !identical(_boundServices, services)) return;
      services.diagnostics.record(DiagLevel.error, 'notebook_detail', '加载笔记库详情失败', error: err, stack: st);
      setState(() {
        _loading = false;
        _loadError = err;
      });
    }
  }

  List<NoteSummary> get _visibleNotes {
    if (widget.kind == NotebookKind.book && _onlyWithNotes) {
      return _notes.where((n) => n.note.body.trim().isNotEmpty).toList();
    }
    return _notes;
  }

  bool get _selectionHasExcerpt {
    for (final item in _notes) {
      if (_selectedIds.contains(item.note.id) && item.note.kind == NoteKind.excerpt) {
        return true;
      }
    }
    return false;
  }

  void _setSelectionMode(bool active, {String? initialId}) {
    setState(() {
      _selectionMode = active;
      _selectedIds.clear();
      if (active && initialId != null) _selectedIds.add(initialId);
    });
  }

  void _toggleSelect(String id) {
    setState(() {
      if (!_selectedIds.add(id)) _selectedIds.remove(id);
    });
  }

  void _toggleSelectAll() {
    final visible = _visibleNotes.map((n) => n.note.id).toSet();
    final allSelected = visible.isNotEmpty && visible.every(_selectedIds.contains);
    setState(() {
      if (allSelected) {
        _selectedIds.removeAll(visible);
      } else {
        _selectedIds.addAll(visible);
      }
    });
  }

  Future<void> _openNote(String noteId, {bool focusInput = false}) async {
    try {
      await AppScope.of(context).noteLauncher.openNote(
            context,
            noteId,
            focusInput: focusInput,
          );
    } catch (err) {
      if (mounted) await showErrorSheet(context, source: context.l.errOpenNote, error: err);
    }
  }

  Future<void> _addStickyInNotebook() async {
    final services = AppScope.of(context);
    try {
      final note = await services.notes.createSticky(folderId: widget.notebookId);
      if (!mounted) return;
      await _openNote(note.id, focusInput: true);
    } catch (err) {
      if (mounted) await showErrorSheet(context, source: context.l.addNote, error: err);
    }
  }

  Future<void> _continueReadingBook() async {
    if (_summary?.bookDeleted == true) {
      ShujianToast.show(context, message: context.l.bookGoneCantRead);
      return;
    }
    try {
      await AppScope.of(context).reader.openBook(context, widget.notebookId);
    } catch (err) {
      if (mounted) await showErrorSheet(context, source: context.l.continueReading, error: err);
    }
  }

  Future<void> _copySelected() async {
    final items = _notes.where((n) => _selectedIds.contains(n.note.id)).toList();
    if (items.isEmpty) return;
    await copyNotesFullText(context.l, items);
    if (!mounted) return;
    _setSelectionMode(false);
    ShujianToast.show(context, message: context.l.copiedItems(items.length));
  }

  Future<void> _moveSelected() async {
    if (_selectedIds.isEmpty || _selectionHasExcerpt) return;
    final services = AppScope.of(context);
    final ids = _selectedIds.toList();
    final previousFolders = <String, List<String>>{};
    for (final item in _notes) {
      if (_selectedIds.contains(item.note.id)) {
        final prev = item.note.folderId ?? kDefaultFolderId;
        previousFolders.putIfAbsent(prev, () => []).add(item.note.id);
      }
    }
    final picked = await showSelectNotebookSheet(
      context,
      folderNotebooks: _allFolderNotebooks,
      onCreateFolder: (name, color, desc) =>
          services.notes.createFolder(name, color: color, description: desc),
    );
    if (picked == null || !mounted) return;
    try {
      await services.notes.moveNotes(ids, picked.id);
      if (!mounted) return;
      _setSelectionMode(false);
      ShujianToast.show(
        context,
        message: context.l.movedTo(context.l.notebookTitle(picked)),
        actionLabel: context.l.undo,
        onAction: () async {
          for (final entry in previousFolders.entries) {
            await services.notes.moveNotes(entry.value, entry.key);
          }
        },
      );
    } catch (err, st) {
      if (mounted) await showErrorSheet(context, source: context.l.errMoveNotes, error: err, stackTrace: st);
    }
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final services = AppScope.of(context);
    final ids = _selectedIds.toList();
    try {
      final token = await services.notes.deleteNotes(ids);
      if (!mounted) return;
      _setSelectionMode(false);
      ShujianToast.show(
        context,
        message: context.l.undoMessage(token),
        actionLabel: context.l.undo,
        onAction: token.undo,
      );
    } catch (err) {
      if (mounted) await showErrorSheet(context, source: context.l.errDeleteNotes, error: err);
    }
  }

  Future<void> _showCardMenu(NoteSummary item) async {
    final services = AppScope.of(context);
    await showGlassMenu<void>(
      context: context,
      builder: (sheetContext) {
        final t = Tok.of(sheetContext);
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassSheetActionRow(
                leadingIcon: item.note.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                title: item.note.pinned ? context.l.unpin : context.l.pin,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  try {
                    await services.notes.setPinned([item.note.id], !item.note.pinned);
                  } catch (err) {
                    if (mounted) await showErrorSheet(context, source: context.l.errPinNote, error: err);
                  }
                },
              ),
              GlassSheetActionRow(
                leadingIcon: Icons.copy_all_rounded,
                title: context.l.copyFullText,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await copyNotesFullText(context.l, [item]);
                  if (mounted) ShujianToast.show(context, message: context.l.copiedFullText);
                },
              ),
              if (item.note.kind == NoteKind.sticky)
                GlassSheetActionRow(
                  leadingIcon: Icons.drive_file_move_outlined,
                  title: context.l.moveToNotebook,
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final picked = await showSelectNotebookSheet(
                      context,
                      folderNotebooks: _allFolderNotebooks,
                      onCreateFolder: (name, color, desc) =>
                          services.notes.createFolder(name, color: color, description: desc),
                    );
                    if (picked != null && mounted) {
                      final prevFolderId = item.note.folderId ?? kDefaultFolderId;
                      try {
                        await services.notes.moveNotes([item.note.id], picked.id);
                        if (mounted) {
                          ShujianToast.show(
                            context,
                            message: context.l.movedTo(context.l.notebookTitle(picked)),
                            actionLabel: context.l.undo,
                            onAction: () => services.notes.moveNotes([item.note.id], prevFolderId),
                          );
                        }
                      } catch (err, st) {
                        if (mounted) await showErrorSheet(context, source: context.l.errMoveNotes, error: err, stackTrace: st);
                      }
                    }
                  },
                ),
              const SoftInsetDivider(indent: 14, verticalMargin: 4),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
                child: Row(
                  children: [
                    Expanded(child: Text(context.l.deleteUndoable, style: t.microStyle)),
                    DangerActionButton(
                      label: context.l.delete,
                      compact: true,
                      onPressed: () async {
                        Navigator.of(sheetContext).pop();
                        try {
                          final token = await services.notes.deleteNotes([item.note.id]);
                          if (mounted) {
                            ShujianToast.show(
                              context,
                              message: context.l.undoMessage(token),
                              actionLabel: context.l.undo,
                              onAction: token.undo,
                            );
                          }
                        } catch (err, st) {
                          if (mounted) await showErrorSheet(context, source: context.l.errDeleteNotes, error: err, stackTrace: st);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showMoreMenu() async {
    final services = AppScope.of(context);
    await showGlassMenu<void>(
      context: context,
      builder: (sheetContext) {
        final t = Tok.of(sheetContext);
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassSheetActionRow(
                leadingIcon: Icons.check_circle_outline_rounded,
                title: context.l.select,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _setSelectionMode(true);
                },
              ),
              if (widget.kind == NotebookKind.book)
                GlassSheetActionRow(
                  leadingIcon: Icons.filter_alt_outlined,
                  title: _onlyWithNotes ? context.l.showAllExcerpts : context.l.onlyExcerptsWithNotes,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    setState(() => _onlyWithNotes = !_onlyWithNotes);
                  },
                ),
              if (widget.kind == NotebookKind.folder && _folder != null) ...[
                GlassSheetActionRow(
                  leadingIcon: Icons.edit_outlined,
                  title: context.l.editNotebook,
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final f = _folder!;
                    await showNotebookEditorDialog<void>(
                      context,
                      title: context.l.editNotebook,
                      initialName: context.l.folderName(f),
                      initialColor: f.color,
                      initialDescription: f.description,
                      onSave: (name, color, desc) => services.notes.updateFolder(
                        f.id,
                        name: name,
                        color: color,
                        description: desc,
                      ),
                    );
                  },
                ),
                if (!_folder!.isDefault) ...[
                  const SoftInsetDivider(indent: 14, verticalMargin: 4),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
                    child: Row(
                      children: [
                        Expanded(child: Text(context.l.deleteNotebookHint, style: t.microStyle)),
                        TwoStepConfirmButton(
                          label: context.l.deleteNotebook,
                          confirmLabel: context.l.confirmDelete,
                          compact: true,
                          onConfirmed: () async {
                            final f = _folder!;
                            Navigator.of(sheetContext).pop();
                            try {
                              await services.notes.deleteFolder(f.id);
                              if (mounted) {
                                Navigator.of(context).pop();
                                ShujianToast.show(context, message: context.l.notebookDeleted(context.l.folderName(f)));
                              }
                            } catch (err) {
                              if (mounted) {
                                await showErrorSheet(context, source: context.l.deleteNotebook, error: err);
                              }
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final visible = _visibleNotes;
    final visibleIds = visible.map((n) => n.note.id).toSet();
    final allSelected = visibleIds.isNotEmpty && visibleIds.every(_selectedIds.contains);
    final title = _summary != null
        ? context.l.notebookTitle(_summary!)
        : (_folder != null ? context.l.folderName(_folder!) : context.l.notebooks);
    final bottomPadding = MediaQuery.of(context).padding.bottom + 104.0;

    return BackDismissScope(
      active: _selectionMode,
      onDismiss: () => _setSelectionMode(false),
      child: Scaffold(
      backgroundColor: tok.bg,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSize(
                  duration: still ? kReduceMotionFadeDuration : Fx.quick,
                  curve: Fx.fluid,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: still ? kReduceMotionFadeDuration : Fx.quick,
                    switchInCurve: Fx.fluid,
                    switchOutCurve: Fx.fluid,
                    layoutBuilder: (currentChild, previousChildren) => Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        ...previousChildren,
                        if (currentChild != null) currentChild,
                      ],
                    ),
                    child: _selectionMode
                        ? NotesMultiSelectTopBar(
                            key: const ValueKey<bool>(true),
                            selectedCount: _selectedIds.length,
                            allSelected: allSelected,
                            onCancel: () => _setSelectionMode(false),
                            onToggleSelectAll: _toggleSelectAll,
                          )
                        : Padding(
                            key: const ValueKey<bool>(false),
                            padding: const EdgeInsets.fromLTRB(Tok.pageInset, 12, Tok.pageInset, 8),
                            child: Row(
                              children: [
                                CircleActionButton(
                                  key: const ValueKey('notebook_detail_back_btn'),
                                  tooltip: context.l.back,
                                  icon: Icons.arrow_back_rounded,
                                  onTap: () => Navigator.of(context).pop(),
                                ),
                                const Spacer(),
                                CircleActionButton(
                                  tooltip: context.l.search,
                                  icon: Icons.search_rounded,
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => const SearchPage(showBackButton: true),
                                      ),
                                    );
                                  },
                                ),
                                const SizedBox(width: 8),
                                CircleActionButton(
                                  key: const ValueKey('notebook_detail_more_btn'),
                                  tooltip: context.l.more,
                                  icon: Icons.more_vert_rounded,
                                  onTap: _showMoreMenu,
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator.adaptive())
                      : _loadError != null
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  _loadError.toString(),
                                  style: tok.metaStyle.copyWith(color: tok.danger),
                                ),
                              ),
                            )
                          : NotificationListener<ScrollStartNotification>(
                              onNotification: (_) {
                                if (_animateStagger) {
                                  _animateStagger = false;
                                }
                                return false;
                              },
                              child: ListView(
                                key: PageStorageKey<String>('notebook_detail_${widget.kind.name}_${widget.notebookId}'),
                                padding: EdgeInsets.fromLTRB(
                                  Tok.pageInset,
                                  8,
                                  Tok.pageInset,
                                  bottomPadding,
                                ),
                                physics: const BouncingScrollPhysics(
                                  parent: AlwaysScrollableScrollPhysics(),
                                ),
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: tok.pageTitleStyle,
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            context.l.itemCount(visible.length),
                                            style: tok.metaStyle,
                                          ),
                                          if (_folder != null &&
                                              _folder!.description.isNotEmpty) ...[
                                            const SizedBox(height: 6),
                                            Text(
                                              _folder!.description,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: tok.microStyle.copyWith(color: tok.label2),
                                            ),
                                          ],
                                          if (_summary?.bookDeleted == true) ...[
                                            const SizedBox(height: 6),
                                            Text(
                                              context.l.bookDeletedExcerptsKept,
                                              style: tok.microStyle.copyWith(color: tok.label3),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    if (widget.kind == NotebookKind.folder)
                                      SizedBox(
                                        width: 112,
                                        height: 82,
                                        child: FolderCardVisual(
                                          color: _folder?.color ??
                                              _summary?.color ??
                                              FolderColor.gray,
                                          borderRadius: 16,
                                        ),
                                      )
                                    else
                                      SizedBox(
                                        width: 64,
                                        height: 96,
                                        child: CoverThumb(
                                          title: title,
                                          coverPath: _summary?.coverPath,
                                          borderRadius: 9,
                                          dimmed: _summary?.bookDeleted == true,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 20),
                                if (visible.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 32),
                                    child: EmptyStateView(
                                      art: EmptyArtKind.notes,
                                      title: widget.kind == NotebookKind.folder
                                          ? context.l.notebookStillEmpty
                                          : (_onlyWithNotes ? context.l.noExcerptsWithNotes : context.l.bookNoExcerpts),
                                      subtitle: widget.kind == NotebookKind.folder
                                          ? context.l.addFirstNoteHint
                                          : (_onlyWithNotes
                                              ? context.l.excerptNotesHint
                                              : context.l.highlightHint),
                                    ),
                                  )
                                else
                                  for (var i = 0; i < visible.length; i++) ...[
                                    if (i > 0) const SizedBox(height: 12),
                                    StaggerIn(
                                      key: ValueKey('nb_detail_note_${visible[i].note.id}'),
                                      index: i,
                                      animate: _animateStagger,
                                      child: NoteListCard(
                                        summary: visible[i],
                                        selectionMode: _selectionMode,
                                        selected: _selectedIds.contains(visible[i].note.id),
                                        onTap: () {
                                          if (_selectionMode) {
                                            _toggleSelect(visible[i].note.id);
                                          } else {
                                            _openNote(visible[i].note.id);
                                          }
                                        },
                                        onLongPress: () {
                                          if (!_selectionMode) {
                                            _setSelectionMode(true, initialId: visible[i].note.id);
                                          } else {
                                            _toggleSelect(visible[i].note.id);
                                          }
                                        },
                                        onMoreTap: () => _showCardMenu(visible[i]),
                                      ),
                                    ),
                                  ],
                              ],
                            ),
                          ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FluidPresence(
              visible: _selectionMode,
              slideOffset: const Offset(0, 28),
              beginScale: 0.96,
              curve: Fx.spring,
              reverseCurve: Fx.fluid,
              child: NotesMultiSelectDock(
                selectedCount: _selectedIds.length,
                hasExcerpt: _selectionHasExcerpt,
                onCopy: _copySelected,
                onMove: _moveSelected,
                onMoveDisabledTap: () {
                  ShujianToast.show(context, message: context.l.excerptCantMoveLong);
                },
                onDeleteConfirmed: _deleteSelected,
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.of(context).padding.bottom + Tok.navBottomMargin,
            child: FluidPresence(
              visible: !_selectionMode,
              slideOffset: const Offset(0, 24),
              beginScale: 0.94,
              curve: Fx.spring,
              reverseCurve: Fx.fluid,
              child: Center(
                child: Pressable(
                  key: const ValueKey('notebook_detail_bottom_capsule'),
                  onTap: widget.kind == NotebookKind.folder
                      ? _addStickyInNotebook
                      : _continueReadingBook,
                  pressedScale: 0.94,
                  child: Glass(
                    radius: Tok.navRadius,
                    padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.kind == NotebookKind.folder
                              ? Icons.add_box_outlined
                              : Icons.auto_stories_outlined,
                          size: 20,
                          color: _summary?.bookDeleted == true ? tok.label3 : tok.accent,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          widget.kind == NotebookKind.folder ? context.l.addNote : context.l.continueReading,
                          style: tok.actionStyle.copyWith(
                            color: _summary?.bookDeleted == true ? tok.label3 : tok.label,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}
