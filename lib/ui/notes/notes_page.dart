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
import '../../l10n/l10n.dart';
import 'notebook_detail_page.dart';
import 'notebook_widgets.dart';
import '../widgets/back_dismiss.dart';
import 'notebooks_grid_page.dart';

/// 便签视图：平铺（卡片网格）/ 列表（一行一条）/ 按笔记库分组（手风琴）。
enum NotesViewMode { grid, list, accordion }

const _kNotesViewModeKey = 'notes.viewMode';
const _kLegacyNotesViewModeKey = 'notes.view_mode';

enum _CategoryKind { all, sticky, excerpt, folder, book }

class _NotesCategory {
  final _CategoryKind kind;
  final String? targetId;

  /// 笔记库的名字（用户起的或书名）；固定类别（全部/普通便签/书摘）为 null，按界面语言取。
  final String? _name;

  const _NotesCategory._(this.kind, this._name, [this.targetId]);

  static const all = _NotesCategory._(_CategoryKind.all, null);
  static const sticky = _NotesCategory._(_CategoryKind.sticky, null);
  static const excerpt = _NotesCategory._(_CategoryKind.excerpt, null);

  String labelIn(L10n l) => switch (kind) {
        _CategoryKind.all => l.all,
        _CategoryKind.sticky => l.stickyNotes,
        _CategoryKind.excerpt => l.excerpts,
        _ when kind == _CategoryKind.folder && targetId == kDefaultFolderId && _name == kSeededDefaultName => l.defaultName,
        _ => _name ?? '',
      };

  factory _NotesCategory.notebook(NotebookSummary nb) => _NotesCategory._(
        nb.kind == NotebookKind.folder ? _CategoryKind.folder : _CategoryKind.book,
        nb.title,
        nb.id,
      );

  String get key => '${kind.name}_${targetId ?? ''}';

  @override
  bool operator ==(Object other) =>
      other is _NotesCategory && other.kind == kind && other.targetId == targetId;

  @override
  int get hashCode => Object.hash(kind, targetId);
}

/// 便签页（视觉语言 v2 + 任务书 08）：
/// - 大标题「便签」下方提供「全部 ▾」玻璃下拉面板（带弹性展开），可按类别（全部 / 普通便签 / 书摘 / 各个笔记库）
///   筛选，并在「平铺（卡片网格）」与「列表（一行一条）」视图间切换（持久化至 `notes.viewMode`）；
/// - 切换视图与类别时列表走平滑淡入淡出与项目错落淡入，不整页闪烁；
/// - 右上角保留笔记库网格、搜索、更多菜单（支持按笔记库手风琴分组、多选与新建笔记库）。
class NotesPage extends StatefulWidget {
  final ValueChanged<bool>? onSelectionModeChanged;
  final VoidCallback? onOpenSearch;
  final bool showFloatingAddButton;

  const NotesPage({
    super.key,
    this.onSelectionModeChanged,
    this.onOpenSearch,
    this.showFloatingAddButton = true,
  });

  @override
  State<NotesPage> createState() => NotesPageState();
}

class NotesPageState extends State<NotesPage> {
  AppServices? _boundServices;
  StreamSubscription<Set<String>>? _notesSub;
  StreamSubscription<Set<String>>? _librarySub;

  bool _loading = true;
  Object? _loadError;
  bool _hasLoadedOnce = false;
  bool _animateStagger = true;

  NotesViewMode _viewMode = NotesViewMode.grid;
  _NotesCategory _category = _NotesCategory.all;
  bool _dropdownOpen = false;
  final LayerLink _dropdownLink = LayerLink();

  List<NotebookSummary> _notebooks = const [];
  List<NoteSummary> _allNotes = const [];
  final Set<String> _collapsedNotebooks = {};

  bool _selectionMode = false;
  final Set<String> _selectedNoteIds = {};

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
      _initLoad();
    }
  }

  @override
  void dispose() {
    _notesSub?.cancel();
    _librarySub?.cancel();
    super.dispose();
  }

  Future<void> _initLoad() async {
    final services = _boundServices;
    if (services == null) return;
    try {
      final saved = await services.settings.get(_kNotesViewModeKey);
      final legacy = saved == null ? await services.settings.get(_kLegacyNotesViewModeKey) : null;
      if (mounted && identical(_boundServices, services)) {
        final raw = saved ?? legacy;
        _viewMode = switch (raw) {
          'list' => NotesViewMode.list,
          'accordion' => NotesViewMode.accordion,
          'grid' || 'flat' => NotesViewMode.grid,
          _ => NotesViewMode.grid,
        };
      }
    } catch (_) {}
    await _reload();
  }

  Future<void> _reload() async {
    final services = _boundServices;
    if (services == null) return;
    try {
      final results = await Future.wait([
        services.notes.notebooks(),
        services.notes.notes(const NoteQuery(limit: 1000)),
      ]);
      if (!mounted || !identical(_boundServices, services)) return;
      final notebooks = results[0] as List<NotebookSummary>;
      final notes = results[1] as List<NoteSummary>;

      final alive = notes.map((n) => n.note.id).toSet();
      _selectedNoteIds.removeWhere((id) => !alive.contains(id));

      // 如果当前选中的具体笔记库已被删除，自动回落到「全部」；若重命名则同步标题
      var nextCategory = _category;
      if (_category.kind == _CategoryKind.folder || _category.kind == _CategoryKind.book) {
        final targetKind = _category.kind == _CategoryKind.folder ? NotebookKind.folder : NotebookKind.book;
        NotebookSummary? matched;
        for (final nb in notebooks) {
          if (nb.kind == targetKind && nb.id == _category.targetId) {
            matched = nb;
            break;
          }
        }
        nextCategory = matched != null ? _NotesCategory.notebook(matched) : _NotesCategory.all;
      }

      setState(() {
        _notebooks = notebooks;
        _allNotes = notes;
        _category = nextCategory;
        if (_hasLoadedOnce) {
          _animateStagger = false;
        }
        _hasLoadedOnce = true;
        _loading = false;
        _loadError = null;
      });
    } catch (err, st) {
      if (!mounted || !identical(_boundServices, services)) return;
      services.diagnostics.record(DiagLevel.error, 'notes', context.l.loadNotesFailed, error: err, stack: st);
      setState(() {
        _loading = false;
        _loadError = err;
      });
    }
  }

  List<NoteSummary> get _filteredNotes {
    switch (_category.kind) {
      case _CategoryKind.all:
        return _allNotes;
      case _CategoryKind.sticky:
        return _allNotes.where((n) => n.note.kind == NoteKind.sticky).toList();
      case _CategoryKind.excerpt:
        return _allNotes.where((n) => n.note.kind == NoteKind.excerpt).toList();
      case _CategoryKind.folder:
        return _allNotes
            .where((n) =>
                n.note.kind == NoteKind.sticky &&
                (n.note.folderId ?? kDefaultFolderId) == _category.targetId)
            .toList();
      case _CategoryKind.book:
        return _allNotes
            .where((n) => n.note.kind == NoteKind.excerpt && n.note.bookId == _category.targetId)
            .toList();
    }
  }

  int get _stickyCount => _allNotes.where((n) => n.note.kind == NoteKind.sticky).length;
  int get _excerptCount => _allNotes.where((n) => n.note.kind == NoteKind.excerpt).length;

  List<NotebookSummary> get _folderNotebooks =>
      _notebooks.where((n) => n.kind == NotebookKind.folder).toList();

  bool get _selectionHasExcerpt {
    for (final item in _allNotes) {
      if (_selectedNoteIds.contains(item.note.id) && item.note.kind == NoteKind.excerpt) {
        return true;
      }
    }
    return false;
  }

  void _setSelectionMode(bool active, {String? initialNoteId}) {
    setState(() {
      _selectionMode = active;
      _dropdownOpen = false;
      _selectedNoteIds.clear();
      if (active && initialNoteId != null) {
        _selectedNoteIds.add(initialNoteId);
      }
    });
    widget.onSelectionModeChanged?.call(active);
  }

  void _toggleNoteSelection(String noteId) {
    setState(() {
      if (!_selectedNoteIds.add(noteId)) {
        _selectedNoteIds.remove(noteId);
      }
    });
  }

  void _toggleSelectAll() {
    final scopeIds = _filteredNotes.map((n) => n.note.id).toSet();
    final allSelected = scopeIds.isNotEmpty && scopeIds.every(_selectedNoteIds.contains);
    setState(() {
      if (allSelected) {
        _selectedNoteIds.removeAll(scopeIds);
      } else {
        _selectedNoteIds.addAll(scopeIds);
      }
    });
  }

  Future<void> _setViewMode(NotesViewMode next, {bool closeDropdown = false}) async {
    final changed = _viewMode != next;
    setState(() {
      _viewMode = next;
      // 分组视图 = 全部笔记按库分组。和 _selectCategory「选具体类别就退出分组」是同一条规则的两头：
      // 少了这一头，会出现「分组视图 + 只看默认」，别的库全显示 0，看着像好久才刷新（作者 12-14）
      if (next == NotesViewMode.accordion) _category = _NotesCategory.all;
      if (closeDropdown) _dropdownOpen = false;
    });
    if (!changed && !closeDropdown) return;
    final services = AppScope.of(context);
    final value = switch (next) {
      NotesViewMode.grid => 'grid',
      NotesViewMode.list => 'list',
      NotesViewMode.accordion => 'accordion',
    };
    try {
      await services.settings.set(_kNotesViewModeKey, value);
      if (next == NotesViewMode.accordion) {
        await services.settings.set(_kLegacyNotesViewModeKey, 'accordion');
      } else {
        await services.settings.set(_kLegacyNotesViewModeKey, 'flat');
      }
    } catch (_) {}
  }

  void _selectCategory(_NotesCategory next) {
    setState(() {
      _category = next;
      _dropdownOpen = false;
      // 选定具体类别时若正在手风琴模式，自动切回平铺网格以便直接浏览该类别内容
      if (_viewMode == NotesViewMode.accordion && next != _NotesCategory.all) {
        _viewMode = NotesViewMode.grid;
      }
    });
  }

  /// 新建笔记库（⋮ 菜单与「全部 ▾」下拉共用）。[openAfter] 为真时建好直接切到这个库。
  Future<void> _createNotebook({bool openAfter = false}) async {
    final services = AppScope.of(context);
    if (_dropdownOpen) setState(() => _dropdownOpen = false);
    final created = await showNotebookEditorDialog<Folder>(
      context,
      title: context.l.newNotebook,
      onSave: (name, color, desc) => services.notes.createFolder(name, color: color, description: desc),
    );
    if (created == null || !mounted) return;
    if (openAfter) {
      await _reload();
      if (!mounted) return;
      for (final nb in _notebooks) {
        if (nb.kind == NotebookKind.folder && nb.id == created.id) {
          _selectCategory(_NotesCategory.notebook(nb));
          break;
        }
      }
    }
    if (mounted) ShujianToast.show(context, message: context.l.notebookCreated(created.name));
  }

  /// 供自身右下角「＋」和手机端 AppShell 底部胶囊旁「＋」调用：新建普通便签并打开。
  Future<void> createStickyNote() async {
    final services = AppScope.of(context);
    final folderId = _category.kind == _CategoryKind.folder && _category.targetId != null
        ? _category.targetId!
        : kDefaultFolderId;
    try {
      final note = await services.notes.createSticky(folderId: folderId);
      if (!mounted) return;
      await _openNote(note.id, focusInput: true);
    } catch (err) {
      if (mounted) {
        await showErrorSheet(context, source: context.l.newNote, error: err);
      }
    }
  }

  Future<void> _openNote(String noteId, {bool focusInput = false}) async {
    if (_dropdownOpen) {
      setState(() => _dropdownOpen = false);
    }
    try {
      await AppScope.of(context).noteLauncher.openNote(
            context,
            noteId,
            focusInput: focusInput,
          );
    } catch (err) {
      if (mounted) {
        await showErrorSheet(context, source: context.l.errOpenNote, error: err);
      }
    }
  }

  void _openNotebooksGrid() {
    if (_dropdownOpen) setState(() => _dropdownOpen = false);
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const NotebooksGridPage()),
    );
  }

  void _openNotebookDetail(NotebookSummary nb) {
    if (_dropdownOpen) setState(() => _dropdownOpen = false);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotebookDetailPage(
          notebookId: nb.id,
          kind: nb.kind,
          initialSummary: nb,
        ),
      ),
    );
  }

  void _openSearch() {
    if (_dropdownOpen) setState(() => _dropdownOpen = false);
    if (widget.onOpenSearch != null) {
      widget.onOpenSearch!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SearchPage(showBackButton: true),
      ),
    );
  }

  Future<void> _copySelected() async {
    final items = _allNotes.where((n) => _selectedNoteIds.contains(n.note.id)).toList();
    if (items.isEmpty) return;
    await copyNotesFullText(context.l, items);
    if (!mounted) return;
    _setSelectionMode(false);
    ShujianToast.show(context, message: context.l.copiedItems(items.length));
  }

  Future<void> _moveSelected() async {
    if (_selectedNoteIds.isEmpty || _selectionHasExcerpt) return;
    final services = AppScope.of(context);
    final ids = _selectedNoteIds.toList();
    final previousFolders = <String, List<String>>{};
    for (final item in _allNotes) {
      if (_selectedNoteIds.contains(item.note.id)) {
        final prev = item.note.folderId ?? kDefaultFolderId;
        previousFolders.putIfAbsent(prev, () => []).add(item.note.id);
      }
    }
    final picked = await showSelectNotebookSheet(
      context,
      folderNotebooks: _folderNotebooks,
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
      if (mounted) {
        await showErrorSheet(context, source: context.l.errMoveNotes, error: err, stackTrace: st);
      }
    }
  }

  void _showExcerptCannotMoveReason() {
    ShujianToast.show(context, message: context.l.excerptCantMoveLong);
  }

  Future<void> _deleteSelected() async {
    if (_selectedNoteIds.isEmpty) return;
    final services = AppScope.of(context);
    final ids = _selectedNoteIds.toList();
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
      if (mounted) {
        await showErrorSheet(context, source: context.l.errDeleteNotes, error: err);
      }
    }
  }

  /// 右上角 ⋮ 毛玻璃菜单：平铺 / 列表 / 按笔记库分组（手风琴）切换、选择、新建笔记库。
  Future<void> _showMoreMenu() async {
    if (_dropdownOpen) setState(() => _dropdownOpen = false);
    await showGlassMenu<void>(
      context: context,
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassSheetActionRow(
                key: const ValueKey('notes_menu_flat_view'),
                leadingIcon: Icons.grid_view_rounded,
                title: context.l.viewCards,
                selected: _viewMode == NotesViewMode.grid,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _setViewMode(NotesViewMode.grid);
                },
              ),
              GlassSheetActionRow(
                key: const ValueKey('notes_menu_list_view'),
                leadingIcon: Icons.view_stream_outlined,
                title: context.l.viewList,
                selected: _viewMode == NotesViewMode.list,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _setViewMode(NotesViewMode.list);
                },
              ),
              GlassSheetActionRow(
                key: const ValueKey('notes_menu_accordion_view'),
                leadingIcon: Icons.view_agenda_outlined,
                title: context.l.groupByNotebook,
                selected: _viewMode == NotesViewMode.accordion,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _setViewMode(NotesViewMode.accordion);
                },
              ),
              const SoftInsetDivider(indent: 14, verticalMargin: 4),
              GlassSheetActionRow(
                leadingIcon: Icons.check_circle_outline_rounded,
                title: context.l.select,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _setSelectionMode(true);
                },
              ),
              GlassSheetActionRow(
                leadingIcon: Icons.create_new_folder_outlined,
                title: context.l.newNotebook,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _createNotebook();
                },
              ),
            ],
          ),
        );
      },
    );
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
                      folderNotebooks: _folderNotebooks,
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
                )
              else
                GlassSheetActionRow(
                  leadingIcon: Icons.drive_file_move_outlined,
                  title: context.l.moveToNotebook,
                  subtitle: context.l.excerptCantMove,
                  disabled: true,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _showExcerptCannotMoveReason();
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

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final isTablet = MediaQuery.sizeOf(context).width >= Tok.tabletBreakpoint;
    final visible = _filteredNotes;
    final visibleIds = visible.map((n) => n.note.id).toSet();
    final allSelected = visibleIds.isNotEmpty && visibleIds.every(_selectedNoteIds.contains);
    final bottomPadding = MediaQuery.of(context).padding.bottom +
        (_selectionMode ? 112.0 : (isTablet ? 92.0 : 112.0));

    return BackDismissScope(
      active: _selectionMode,
      onDismiss: () => _setSelectionMode(false),
      child: ColoredBox(
      color: tok.bg,
      child: Stack(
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
                            selectedCount: _selectedNoteIds.length,
                            allSelected: allSelected,
                            onCancel: () => _setSelectionMode(false),
                            onToggleSelectAll: _toggleSelectAll,
                          )
                        : _NotesTopHeader(
                            key: const ValueKey<bool>(false),
                            isTablet: isTablet,
                            onOpenNotebooks: _openNotebooksGrid,
                            onSearch: _openSearch,
                            onMore: _showMoreMenu,
                          ),
                  ),
                ),
                FluidExpandable(
                  expanded: !_loading && _loadError == null && !_selectionMode,
                  duration: Fx.quick,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Tok.pageInset, 6, Tok.pageInset, 10),
                    child: Row(
                      children: [
                        Flexible(
                          child: CompositedTransformTarget(
                            link: _dropdownLink,
                            child: Pressable(
                              key: const ValueKey('notes_category_dropdown_btn'),
                              onTap: () => setState(() => _dropdownOpen = !_dropdownOpen),
                              pressedScale: 0.95,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        _category.labelIn(context.l),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: tok.actionStyle.copyWith(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    AnimatedRotation(
                                      turns: _dropdownOpen ? 0.5 : 0.0,
                                      duration: still ? kReduceMotionFadeDuration : Fx.quick,
                                      curve: Fx.fluid,
                                      child: Icon(
                                        Icons.arrow_drop_down_rounded,
                                        size: 22,
                                        color: tok.label,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${visible.length}',
                                      style: tok.metaStyle.copyWith(color: tok.label3),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: NotificationListener<ScrollStartNotification>(
                    onNotification: (_) {
                      if (_animateStagger) {
                        _animateStagger = false;
                      }
                      return false;
                    },
                    child: AnimatedSwitcher(
                      duration: still ? kReduceMotionFadeDuration : Fx.medium,
                      switchInCurve: Fx.fluid,
                      switchOutCurve: Fx.fluid,
                      layoutBuilder: (currentChild, previousChildren) => Stack(
                        fit: StackFit.expand,
                        children: [
                          ...previousChildren,
                          if (currentChild != null) currentChild,
                        ],
                      ),
                      child: KeyedSubtree(
                        key: ValueKey<String>(
                          '${_viewMode.name}_${_category.key}_${_loading}_${_loadError != null}',
                        ),
                        child: _buildBody(tok, visible, bottomPadding, isTablet),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            right: Tok.pageInset,
            bottom: MediaQuery.of(context).padding.bottom + (isTablet ? 24.0 : 20.0),
            child: FluidPresence(
              visible: !_selectionMode && widget.showFloatingAddButton,
              beginScale: 0.4,
              curve: Fx.spring,
              reverseCurve: Fx.fluid,
              child: Pressable(
                key: const ValueKey('notes_new_sticky_fab'),
                onTap: createStickyNote,
                pressedScale: 0.90,
                child: Glass(
                  radius: 28,
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: Icon(Icons.add_rounded, size: 28, color: tok.accent),
                  ),
                ),
              ),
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
                selectedCount: _selectedNoteIds.length,
                hasExcerpt: _selectionHasExcerpt,
                onCopy: _copySelected,
                onMove: _moveSelected,
                onMoveDisabledTap: _showExcerptCannotMoveReason,
                onDeleteConfirmed: _deleteSelected,
              ),
            ),
          ),
          // 整页统一压暗遮罩（含标题区、状态栏下方与悬浮按钮），消除上下割裂感；点页面任意空白处均可收起下拉面板
          Positioned.fill(
            child: FluidPresence(
              visible: _dropdownOpen,
              duration: Fx.quick,
              reverseDuration: Fx.quick,
              curve: Fx.fluid,
              reverseCurve: Fx.fluid,
              child: GestureDetector(
                key: const ValueKey('notes_dropdown_scrim'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _dropdownOpen = false),
                child: ColoredBox(
                  color: tok.scrim.withValues(alpha: tok.dark ? 0.52 : 0.26),
                ),
              ),
            ),
          ),
          // 下拉面板直接从「全部 ▾」的位置长出来，与整页压暗遮罩保持连续层次
          Positioned(
            top: 0,
            left: 0,
            child: CompositedTransformFollower(
              link: _dropdownLink,
              showWhenUnlinked: false,
              targetAnchor: Alignment.bottomLeft,
              followerAnchor: Alignment.topLeft,
              offset: const Offset(0, 6),
              child: SizedBox(
                width: isTablet
                    ? 340.0
                    : (MediaQuery.sizeOf(context).width - Tok.pageInset * 2).clamp(220.0, 460.0),
                child: FluidPresence(
                  visible: _dropdownOpen,
                  duration: Fx.medium,
                  reverseDuration: Fx.quick,
                  beginScale: 0.92,
                  slideOffset: const Offset(0, -8),
                  scaleAlignment: Alignment.topLeft,
                  curve: Fx.spring,
                  reverseCurve: Fx.fluid,
                  child: _NotesCategoryDropdownPanel(
                    maxWidth: isTablet ? 340 : null,
                    category: _category,
                    viewMode: _viewMode,
                    totalCount: _allNotes.length,
                    stickyCount: _stickyCount,
                    excerptCount: _excerptCount,
                    notebooks: _notebooks,
                    onSelectCategory: _selectCategory,
                    onSelectViewMode: (mode) => _setViewMode(mode, closeDropdown: true),
                    onCreateNotebook: () => _createNotebook(openAfter: true),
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

  Widget _buildBody(Tok tok, List<NoteSummary> visible, double bottomPadding, bool isTablet) {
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
              Text(context.l.loadNotesFailed, style: tok.groupTitleStyle),
              const SizedBox(height: 8),
              Text(_loadError.toString(), style: tok.metaStyle.copyWith(color: tok.danger)),
              const SizedBox(height: 12),
              Pressable(
                onTap: _reload,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(context.l.retry, style: tok.actionStyle.copyWith(color: tok.accent)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_viewMode == NotesViewMode.accordion) {
      return _buildAccordionList(tok, _allNotes, bottomPadding);
    }

    if (visible.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomPadding * 0.5),
        child: EmptyStateView(
          art: EmptyArtKind.notes,
          title: context.l.notesEmptyTitle,
          subtitle: context.l.notesEmptySubtitle,
          actionLabel: context.l.newNote,
          actionIcon: Icons.add_rounded,
          onAction: createStickyNote,
        ),
      );
    }

    if (_viewMode == NotesViewMode.grid) {
      final columns = isTablet ? 3 : 2;
      return GridView.builder(
        key: const ValueKey('notes_grid_view'),
        padding: EdgeInsets.fromLTRB(Tok.pageInset, 4, Tok.pageInset, bottomPadding),
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: isTablet ? 0.94 : 0.86,
        ),
        itemCount: visible.length,
        itemBuilder: (context, index) {
          final item = visible[index];
          return StaggerIn(
            key: ValueKey('grid_${_category.key}_${item.note.id}'),
            index: index,
            animate: _animateStagger,
            child: NoteGridCard(
              summary: item,
              selectionMode: _selectionMode,
              selected: _selectedNoteIds.contains(item.note.id),
              onTap: () {
                if (_selectionMode) {
                  _toggleNoteSelection(item.note.id);
                } else {
                  _openNote(item.note.id);
                }
              },
              onLongPress: () {
                if (!_selectionMode) {
                  _setSelectionMode(true, initialNoteId: item.note.id);
                } else {
                  _toggleNoteSelection(item.note.id);
                }
              },
              onMoreTap: () => _showCardMenu(item),
            ),
          );
        },
      );
    }

    return ListView.separated(
      key: const ValueKey('notes_list_view'),
      padding: EdgeInsets.fromLTRB(Tok.pageInset, 4, Tok.pageInset, bottomPadding),
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      itemCount: visible.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = visible[index];
        return StaggerIn(
          key: ValueKey('list_${_category.key}_${item.note.id}'),
          index: index,
          animate: _animateStagger,
          child: NoteListCard(
            summary: item,
            selectionMode: _selectionMode,
            selected: _selectedNoteIds.contains(item.note.id),
            onTap: () {
              if (_selectionMode) {
                _toggleNoteSelection(item.note.id);
              } else {
                _openNote(item.note.id);
              }
            },
            onLongPress: () {
              if (!_selectionMode) {
                _setSelectionMode(true, initialNoteId: item.note.id);
              } else {
                _toggleNoteSelection(item.note.id);
              }
            },
            onMoreTap: () => _showCardMenu(item),
          ),
        );
      },
    );
  }

  Widget _buildAccordionList(Tok tok, List<NoteSummary> visible, double bottomPadding) {
    if (_notebooks.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomPadding * 0.5),
        child: EmptyStateView(
          art: EmptyArtKind.notebooks,
          title: context.l.noNotebooks,
          subtitle: context.l.noNotebooksHint,
        ),
      );
    }

    final byFolder = <String, List<NoteSummary>>{};
    final byBook = <String, List<NoteSummary>>{};
    for (final item in visible) {
      if (item.note.kind == NoteKind.sticky) {
        final fid = item.note.folderId ?? kDefaultFolderId;
        byFolder.putIfAbsent(fid, () => []).add(item);
      } else if (item.note.bookId != null) {
        byBook.putIfAbsent(item.note.bookId!, () => []).add(item);
      }
    }

    return ListView.separated(
      key: const PageStorageKey<String>('notes_accordion_list'),
      padding: EdgeInsets.fromLTRB(Tok.pageInset, 4, Tok.pageInset, bottomPadding),
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      itemCount: _notebooks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        final nb = _notebooks[index];
        final keyId = '${nb.kind.name}_${nb.id}';
        final groupNotes = nb.kind == NotebookKind.folder
            ? (byFolder[nb.id] ?? const <NoteSummary>[])
            : (byBook[nb.id] ?? const <NoteSummary>[]);
        final expanded = !_collapsedNotebooks.contains(keyId);

        return StaggerIn(
          key: ValueKey('stagger_accordion_$keyId'),
          index: index,
          animate: _animateStagger,
          child: _NotebookAccordionGroup(
            key: ValueKey('notes_accordion_$keyId'),
            notebook: nb,
            notes: groupNotes,
            expanded: expanded,
            selectionMode: _selectionMode,
            selectedIds: _selectedNoteIds,
            onToggle: () {
              setState(() {
                if (!_collapsedNotebooks.add(keyId)) {
                  _collapsedNotebooks.remove(keyId);
                }
              });
            },
            onOpenDetail: () => _openNotebookDetail(nb),
            onTapNote: (item) {
              if (_selectionMode) {
                _toggleNoteSelection(item.note.id);
              } else {
                _openNote(item.note.id);
              }
            },
            onLongPressNote: (item) {
              if (!_selectionMode) {
                _setSelectionMode(true, initialNoteId: item.note.id);
              } else {
                _toggleNoteSelection(item.note.id);
              }
            },
            onMoreNote: _showCardMenu,
          ),
        );
      },
    );
  }
}

/// 便签页「全部 ▾」玻璃下拉面板：
/// - 上方「视图」两段胶囊：平铺（卡片网格）/ 列表（一行一条）；
/// - 下方「类别」可滚动列表：全部 / 普通便签 / 书摘 / 各个笔记库。
class _NotesCategoryDropdownPanel extends StatelessWidget {
  final double? maxWidth;
  final _NotesCategory category;
  final NotesViewMode viewMode;
  final int totalCount;
  final int stickyCount;
  final int excerptCount;
  final List<NotebookSummary> notebooks;
  final ValueChanged<_NotesCategory> onSelectCategory;
  final ValueChanged<NotesViewMode> onSelectViewMode;
  final VoidCallback onCreateNotebook;

  const _NotesCategoryDropdownPanel({
    required this.maxWidth,
    required this.category,
    required this.viewMode,
    required this.totalCount,
    required this.stickyCount,
    required this.excerptCount,
    required this.notebooks,
    required this.onSelectCategory,
    required this.onSelectViewMode,
    required this.onCreateNotebook,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final maxHeight = (MediaQuery.sizeOf(context).height * 0.56).clamp(240.0, 480.0);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxWidth ?? double.infinity,
        maxHeight: maxHeight,
      ),
      child: Glass(
        key: const ValueKey('notes_category_dropdown_panel'),
        radius: 24,
        blur: 32,
        tint: tok.glassSheetTint,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text(context.l.viewLabel, style: tok.microStyle.copyWith(color: tok.label3)),
            ),
            Row(
              children: [
                Expanded(
                  child: _DropdownViewOption(
                    key: const ValueKey('notes_view_grid_btn'),
                    icon: Icons.grid_view_rounded,
                    label: context.l.viewCardsShort,
                    selected: viewMode == NotesViewMode.grid,
                    onTap: () => onSelectViewMode(NotesViewMode.grid),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _DropdownViewOption(
                    key: const ValueKey('notes_view_list_btn'),
                    icon: Icons.view_stream_outlined,
                    label: context.l.viewListShort,
                    selected: viewMode == NotesViewMode.list,
                    onTap: () => onSelectViewMode(NotesViewMode.list),
                  ),
                ),
              ],
            ),
            const SoftInsetDivider(indent: 6, verticalMargin: 10),
            Flexible(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 小标题跟着各自的行一起滚：放在滚动区外会钉在顶上，库列表滑上来时压成「类别 / 笔记库」
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
                      child: Text(context.l.category, style: tok.microStyle.copyWith(color: tok.label3)),
                    ),
                    _DropdownCategoryRow(
                      key: const ValueKey('notes_cat_all'),
                      icon: Icons.layers_outlined,
                      title: context.l.all,
                      count: totalCount,
                      selected: category == _NotesCategory.all,
                      onTap: () => onSelectCategory(_NotesCategory.all),
                    ),
                    _DropdownCategoryRow(
                      key: const ValueKey('notes_cat_sticky'),
                      icon: Icons.sticky_note_2_outlined,
                      title: context.l.stickyNotes,
                      count: stickyCount,
                      selected: category == _NotesCategory.sticky,
                      onTap: () => onSelectCategory(_NotesCategory.sticky),
                    ),
                    _DropdownCategoryRow(
                      key: const ValueKey('notes_cat_excerpt'),
                      icon: Icons.format_quote_rounded,
                      title: context.l.excerpts,
                      count: excerptCount,
                      selected: category == _NotesCategory.excerpt,
                      onTap: () => onSelectCategory(_NotesCategory.excerpt),
                    ),
                    if (notebooks.isNotEmpty) ...[
                      const SoftInsetDivider(indent: 6, verticalMargin: 6),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
                        child: Text(context.l.notebooks, style: tok.microStyle.copyWith(color: tok.label3)),
                      ),
                      for (final nb in notebooks)
                        _DropdownCategoryRow(
                          key: ValueKey('notes_cat_nb_${nb.kind.name}_${nb.id}'),
                          icon: nb.kind == NotebookKind.book
                              ? Icons.menu_book_rounded
                              : Icons.folder_rounded,
                          iconColor: nb.kind == NotebookKind.folder
                              ? tok.folderColor(nb.color ?? FolderColor.gray)
                              : (nb.bookDeleted ? tok.label3 : tok.label2),
                          title: context.l.notebookTitle(nb),
                          count: nb.count,
                          selected: category == _NotesCategory.notebook(nb),
                          onTap: () => onSelectCategory(_NotesCategory.notebook(nb)),
                        ),
                    ],
                    // 就在库列表末尾新建，不用再绕去右上角（作者 12-14）
                    _DropdownCategoryRow(
                      key: const ValueKey('notes_cat_create_notebook'),
                      icon: Icons.add_rounded,
                      iconColor: tok.accent,
                      title: context.l.newNotebook,
                      titleColor: tok.accent,
                      onTap: onCreateNotebook,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DropdownViewOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DropdownViewOption({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final fg = selected ? tok.onInk : tok.label;
    return Pressable(
      onTap: onTap,
      pressedScale: 0.95,
      child: AnimatedContainer(
        duration: still ? Duration.zero : Fx.quick,
        curve: Fx.fluid,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: ShapeDecoration(
          color: selected ? tok.ink : tok.fill2.withValues(alpha: 0.72),
          shape: Fx.squircle(14),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: fg),
            const SizedBox(width: 6),
            Text(
              label,
              style: tok.actionStyle.copyWith(fontSize: 14, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

class _DropdownCategoryRow extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final Color? titleColor;
  final int? count; // null = 不是类别（如「新建笔记库」），不显示数字
  final bool selected;
  final VoidCallback onTap;

  const _DropdownCategoryRow({
    super.key,
    required this.icon,
    this.iconColor,
    required this.title,
    this.titleColor,
    this.count,
    this.selected = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    return Pressable(
      onTap: onTap,
      pressedScale: 0.98,
      child: AnimatedContainer(
        duration: still ? Duration.zero : Fx.quick,
        curve: Fx.fluid,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: ShapeDecoration(
          color: selected ? tok.fill2.withValues(alpha: 0.85) : Tok.transparent,
          shape: Fx.squircle(14),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: iconColor ?? (selected ? tok.accent : tok.label2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tok.bodyStyle.copyWith(
                  fontSize: 15,
                  color: titleColor,
                  fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 8),
              Text('$count', style: tok.metaStyle.copyWith(color: tok.label3)),
            ],
            if (selected) ...[
              const SizedBox(width: 6),
              Icon(Icons.check_rounded, size: 17, color: tok.accent),
            ],
          ],
        ),
      ),
    );
  }
}

class _NotesTopHeader extends StatelessWidget {
  final bool isTablet;
  final VoidCallback onOpenNotebooks;
  final VoidCallback onSearch;
  final VoidCallback onMore;

  const _NotesTopHeader({
    super.key,
    required this.isTablet,
    required this.onOpenNotebooks,
    required this.onSearch,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    if (isTablet) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(Tok.pageInset, 10, Tok.pageInset, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 44,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  CircleActionButton(
                    key: const ValueKey('notes_open_notebooks_btn'),
                    tooltip: context.l.notebooks,
                    icon: Icons.folder_outlined,
                    onTap: onOpenNotebooks,
                  ),
                  const SizedBox(width: 8),
                  CircleActionButton(
                    key: const ValueKey('notes_more_btn'),
                    tooltip: context.l.more,
                    icon: Icons.more_horiz_rounded,
                    onTap: onMore,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(context.l.tabNotes, style: tok.pageTitleStyle),
            const SizedBox(height: 4),
            Text(context.l.notesTagline, style: tok.metaStyle),
            const SizedBox(height: 10),
            const SoftInsetDivider(indent: 0, verticalMargin: 0),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Tok.pageInset, 12, Tok.pageInset, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              CircleActionButton(
                key: const ValueKey('notes_open_notebooks_btn'),
                tooltip: context.l.notebooks,
                icon: Icons.folder_outlined,
                onTap: onOpenNotebooks,
              ),
              const SizedBox(width: 8),
              CircleActionButton(
                key: const ValueKey('notes_search_btn'),
                tooltip: context.l.search,
                icon: Icons.search_rounded,
                onTap: onSearch,
              ),
              const SizedBox(width: 8),
              CircleActionButton(
                key: const ValueKey('notes_more_btn'),
                tooltip: context.l.more,
                icon: Icons.more_vert_rounded,
                onTap: onMore,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(context.l.tabNotes, style: tok.pageTitleStyle),
          const SizedBox(height: 4),
          Text(context.l.notesTagline, style: tok.metaStyle),
        ],
      ),
    );
  }
}

/// 手风琴笔记库分组（视觉语言 v2：流体展开、柔和色光组头、[Pressable] 交互）。
class _NotebookAccordionGroup extends StatelessWidget {
  final NotebookSummary notebook;
  final List<NoteSummary> notes;
  final bool expanded;
  final bool selectionMode;
  final Set<String> selectedIds;
  final VoidCallback onToggle;
  final VoidCallback onOpenDetail;
  final ValueChanged<NoteSummary> onTapNote;
  final ValueChanged<NoteSummary> onLongPressNote;
  final ValueChanged<NoteSummary> onMoreNote;

  const _NotebookAccordionGroup({
    super.key,
    required this.notebook,
    required this.notes,
    required this.expanded,
    required this.selectionMode,
    required this.selectedIds,
    required this.onToggle,
    required this.onOpenDetail,
    required this.onTapNote,
    required this.onLongPressNote,
    required this.onMoreNote,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final isBook = notebook.kind == NotebookKind.book;
    final headerTint = isBook
        ? (notebook.bookDeleted ? tok.label3 : tok.coverColorForTitle(notebook.title))
        : tok.folderColor(notebook.color ?? FolderColor.gray);

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tok.cardTranslucent,
        shape: Tok.cardShape(),
        shadows: tok.cardShadow,
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(Tok.cardRadius),
        child: Column(
          children: [
            Pressable(
              key: ValueKey('accordion_header_${notebook.kind.name}_${notebook.id}'),
              onTap: onToggle,
              pressedScale: 0.99,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      headerTint.withValues(alpha: tok.dark ? 0.20 : 0.12),
                      headerTint.withValues(alpha: tok.dark ? 0.04 : 0.03),
                      Tok.transparent,
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
                  child: Row(
                    children: [
                      if (isBook)
                        SizedBox(
                          width: 24,
                          height: 34,
                          child: CoverThumb(
                            title: notebook.title,
                            coverPath: notebook.coverPath,
                            borderRadius: 5,
                            dimmed: notebook.bookDeleted,
                          ),
                        )
                      else
                        Container(
                          width: 14,
                          height: 14,
                          decoration: ShapeDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                tok.folderColor(notebook.color ?? FolderColor.gray),
                                tok.folderGradientEnd(notebook.color ?? FolderColor.gray),
                              ],
                            ),
                            shape: Fx.squircle(4.5),
                          ),
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                notebook.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tok.cardTitleStyle.copyWith(
                                  color: notebook.bookDeleted ? tok.label2 : tok.label,
                                ),
                              ),
                            ),
                            if (notebook.bookDeleted) ...[
                              const SizedBox(width: 6),
                              Text(context.l.deleted, style: tok.microStyle.copyWith(color: tok.label3)),
                            ],
                            const SizedBox(width: 8),
                            Text('${notes.length}', style: tok.metaStyle),
                          ],
                        ),
                      ),
                      Pressable(
                        onTap: onOpenDetail,
                        pressedScale: 0.88,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          child: Icon(Icons.chevron_right_rounded, size: 19, color: tok.label3),
                        ),
                      ),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0.0,
                        duration: still ? kReduceMotionFadeDuration : Fx.medium,
                        curve: Fx.fluid,
                        child: Icon(Icons.keyboard_arrow_down_rounded, size: 22, color: tok.label2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            FluidExpandable(
              expanded: expanded,
              child: Column(
                children: [
                  const SoftInsetDivider(indent: 16, verticalMargin: 0),
                  if (notes.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                      child: Text(context.l.notebookEmpty, style: tok.metaStyle),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          for (var i = 0; i < notes.length; i++) ...[
                            if (i > 0) const SizedBox(height: 10),
                            NoteListCard(
                              summary: notes[i],
                              selectionMode: selectionMode,
                              selected: selectedIds.contains(notes[i].note.id),
                              onTap: () => onTapNote(notes[i]),
                              onLongPress: () => onLongPressNote(notes[i]),
                              onMoreTap: () => onMoreNote(notes[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
