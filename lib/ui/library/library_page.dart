import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../contracts/repositories.dart';
import '../../contracts/services.dart';
import '../../design/cover_tones.dart';
import '../../design/fx.dart';
import '../search/search_page.dart';
import '../theme/tokens.dart';
import '../widgets/book_cover.dart';
import '../widgets/circle_action_button.dart';
import '../widgets/empty_state_view.dart';
import '../widgets/error_dialog.dart';
import '../widgets/fluid_transition.dart';
import '../widgets/formatters.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/glass_menu.dart';
import '../widgets/import_flow.dart';
import '../widgets/pill_chip.dart';
import '../widgets/shujian_toast.dart';
import '../widgets/stagger_in.dart';
import '../widgets/two_step_confirm_button.dart';
import '../widgets/back_dismiss.dart';
import '../../l10n/l10n.dart';

enum LibraryViewMode { grid, accordion }

enum LibrarySortMode { recent, title, author, manual }

const _kLibraryViewModeKey = 'library.view_mode';
const _kLibrarySortModeKey = 'library.sort_mode';

/// 书库页（视觉语言 v2 + Apple Books 交互）：
/// - 书架胶囊采用毛玻璃材质，选中项使用家族墨色实心；
/// - 封面原比例底边对齐、10 号超椭圆圆角带投影，首次出现错落淡入，点击按压回弹；
/// - 手风琴视图使用 [Fx.fluid] 流体展开收起，组头带第一本书封面色的轻微色光；
/// - 全部菜单、浮层、多选底栏改用 [Glass] 与 [Pressable]。
class LibraryPage extends StatefulWidget {
  final ValueChanged<bool>? onSelectionModeChanged;
  final BookFilePicker filePicker;
  final VoidCallback? onOpenSearch;

  const LibraryPage({
    super.key,
    this.onSelectionModeChanged,
    this.filePicker = defaultBookFilePicker,
    this.onOpenSearch,
  });

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  AppServices? _boundServices;
  StreamSubscription<Set<String>>? _sub;
  bool _loading = true;
  Object? _loadError;
  bool _hasLoadedOnce = false;
  bool _animateStagger = true;

  LibraryViewMode _viewMode = LibraryViewMode.grid;
  LibrarySortMode _sortMode = LibrarySortMode.recent;
  String? _selectedShelfId; // null 表示「全部」
  List<Shelf> _shelves = const [];
  List<Book> _allBooks = const [];
  final Set<String> _collapsedShelves = {};

  bool _selectionMode = false;
  final Set<String> _selectedBookIds = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = AppScope.of(context);
    if (!identical(_boundServices, services)) {
      _sub?.cancel();
      _boundServices = services;
      _sub = services.library.changes.listen((tables) {
        if (tables.contains(Tables.books) || tables.contains(Tables.shelves)) {
          _reload();
        }
      });
      _initLoad();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _initLoad() async {
    final services = _boundServices;
    if (services == null) return;
    try {
      final results = await Future.wait([
        services.settings.get(_kLibraryViewModeKey),
        services.settings.get(_kLibrarySortModeKey),
      ]);
      if (mounted && identical(_boundServices, services)) {
        if (results[0] == 'accordion') {
          _viewMode = LibraryViewMode.accordion;
        }
        _sortMode = _parseSortMode(results[1]);
      }
    } catch (_) {
      // 读取偏好失败不阻塞书库加载，沿用默认配置。
    }
    await _reload();
  }

  LibrarySortMode _parseSortMode(String? raw) => switch (raw) {
        'title' => LibrarySortMode.title,
        'author' => LibrarySortMode.author,
        'manual' => LibrarySortMode.manual,
        _ => LibrarySortMode.recent,
      };

  Future<void> _reload() async {
    final services = _boundServices;
    if (services == null) return;
    try {
      final results = await Future.wait([
        services.library.shelves(),
        services.library.books(),
      ]);
      if (!mounted || !identical(_boundServices, services)) return;
      final shelves = results[0] as List<Shelf>;
      final books = results[1] as List<Book>;

      if (_selectedShelfId != null && !shelves.any((s) => s.id == _selectedShelfId)) {
        _selectedShelfId = null;
      }
      final aliveIds = books.map((b) => b.id).toSet();
      _selectedBookIds.removeWhere((id) => !aliveIds.contains(id));

      setState(() {
        _shelves = shelves;
        _allBooks = books;
        if (_hasLoadedOnce) {
          _animateStagger = false;
        }
        _hasLoadedOnce = true;
        _loading = false;
        _loadError = null;
      });
    } catch (err, st) {
      if (!mounted || !identical(_boundServices, services)) return;
      services.diagnostics.record(DiagLevel.error, 'library', context.l.loadLibraryFailed, error: err, stack: st);
      setState(() {
        _loading = false;
        _loadError = err;
      });
    }
  }

  List<Book> _sortBooks(List<Book> input) {
    final list = List<Book>.from(input);
    switch (_sortMode) {
      case LibrarySortMode.recent:
        list.sort((a, b) {
          final ao = a.lastOpenedAt;
          final bo = b.lastOpenedAt;
          if (ao != null && bo != null) return bo.compareTo(ao);
          if (ao != null) return -1;
          if (bo != null) return 1;
          return b.addedAt.compareTo(a.addedAt);
        });
      case LibrarySortMode.title:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case LibrarySortMode.author:
        list.sort(
          (a, b) => UiFormatters.authorOrUnknown(context.l, a.author)
              .toLowerCase()
              .compareTo(UiFormatters.authorOrUnknown(context.l, b.author).toLowerCase()),
        );
      case LibrarySortMode.manual:
        list.sort((a, b) => a.addedAt.compareTo(b.addedAt));
    }
    return list;
  }

  List<Book> get _visibleGridBooks {
    final filtered = _selectedShelfId == null
        ? _allBooks
        : _allBooks.where((b) => b.shelfId == _selectedShelfId).toList();
    return _sortBooks(filtered);
  }

  List<Book> _booksInShelf(String shelfId) {
    return _sortBooks(_allBooks.where((b) => b.shelfId == shelfId).toList());
  }

  String get _currentShelfName {
    if (_selectedShelfId == null) return context.l.all;
    for (final s in _shelves) {
      if (s.id == _selectedShelfId) return context.l.shelfName(s);
    }
    return context.l.all;
  }

  void _setSelectionMode(bool active, {String? initialBookId}) {
    setState(() {
      _selectionMode = active;
      _selectedBookIds.clear();
      if (active && initialBookId != null) {
        _selectedBookIds.add(initialBookId);
      }
    });
    widget.onSelectionModeChanged?.call(active);
  }

  void _toggleBookSelection(String bookId) {
    setState(() {
      if (!_selectedBookIds.add(bookId)) {
        _selectedBookIds.remove(bookId);
      }
    });
  }

  void _toggleSelectAll() {
    final scope = _viewMode == LibraryViewMode.grid ? _visibleGridBooks : _allBooks;
    final scopeIds = scope.map((b) => b.id).toSet();
    final allSelected = scopeIds.isNotEmpty && scopeIds.every(_selectedBookIds.contains);
    setState(() {
      if (allSelected) {
        _selectedBookIds.removeAll(scopeIds);
      } else {
        _selectedBookIds.addAll(scopeIds);
      }
    });
  }

  Future<void> _setViewMode(LibraryViewMode next) async {
    if (_viewMode == next) return;
    setState(() => _viewMode = next);
    try {
      await AppScope.of(context).settings.set(
            _kLibraryViewModeKey,
            next == LibraryViewMode.accordion ? 'accordion' : 'grid',
          );
    } catch (_) {}
  }

  Future<void> _toggleViewMode() => _setViewMode(
        _viewMode == LibraryViewMode.grid ? LibraryViewMode.accordion : LibraryViewMode.grid,
      );

  Future<void> _setSortMode(LibrarySortMode next) async {
    if (_sortMode == next) return;
    setState(() => _sortMode = next);
    try {
      await AppScope.of(context).settings.set(_kLibrarySortModeKey, next.name);
    } catch (_) {}
  }

  void _openSearch() {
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

  Future<void> _openBook(Book book) async {
    try {
      await AppScope.of(context).reader.openBook(context, book.id);
    } catch (err) {
      if (mounted) {
        await showErrorSheet(context, source: context.l.errOpenBook, error: err);
      }
    }
  }

  Future<void> _moveBookIdsToShelf(List<String> ids, Shelf targetShelf, {bool exitSelection = false}) async {
    if (ids.isEmpty) return;
    final services = AppScope.of(context);
    final idSet = ids.toSet();
    final previousShelves = <String, List<String>>{};
    for (final book in _allBooks) {
      if (idSet.contains(book.id)) {
        previousShelves.putIfAbsent(book.shelfId, () => []).add(book.id);
      }
    }

    try {
      await services.library.moveBooks(ids, targetShelf.id);
      if (!mounted) return;
      if (exitSelection) _setSelectionMode(false);
      ShujianToast.show(
        context,
        message: context.l.movedTo(context.l.shelfName(targetShelf)),
        actionLabel: context.l.undo,
        onAction: () async {
          for (final entry in previousShelves.entries) {
            await services.library.moveBooks(entry.value, entry.key);
          }
        },
      );
    } catch (err) {
      if (mounted) {
        await showErrorSheet(context, source: context.l.errMoveBooks, error: err);
      }
    }
  }

  Future<void> _moveSelectedToShelf(Shelf targetShelf) =>
      _moveBookIdsToShelf(_selectedBookIds.toList(), targetShelf, exitSelection: true);

  Future<void> _createShelfAndMoveSelected() async {
    final services = AppScope.of(context);
    final created = await showNameInputSheet<Shelf>(
      context,
      title: context.l.newShelf,
      hintText: context.l.shelfNameHintExample,
      confirmLabel: context.l.createAndMove,
      onSubmit: (name) => services.library.createShelf(name),
    );
    if (created != null && mounted) {
      await _moveSelectedToShelf(created);
    }
  }

  Future<void> _createShelfStandalone() async {
    final services = AppScope.of(context);
    final created = await showNameInputSheet<Shelf>(
      context,
      title: context.l.newShelf,
      hintText: context.l.shelfNameHint,
      confirmLabel: context.l.create,
      onSubmit: (name) => services.library.createShelf(name),
    );
    if (created != null && mounted) {
      ShujianToast.show(context, message: context.l.shelfCreated(created.name));
    }
  }

  Future<void> _deleteBookIds(List<String> ids, {bool exitSelection = false}) async {
    if (ids.isEmpty) return;
    final services = AppScope.of(context);
    try {
      final token = await services.library.deleteBooks(ids);
      if (!mounted) return;
      if (exitSelection) _setSelectionMode(false);
      ShujianToast.show(
        context,
        message: context.l.undoMessage(token),
        actionLabel: context.l.undo,
        onAction: token.undo,
      );
    } catch (err) {
      if (mounted) {
        await showErrorSheet(context, source: context.l.errDeleteBooks, error: err);
      }
    }
  }

  Future<void> _deleteSelectedBooks() =>
      _deleteBookIds(_selectedBookIds.toList(), exitSelection: true);

  /// 右上 ⋯ 菜单（毛玻璃面板）：选择 ｜ 网格 / 手风琴 ｜ 排序 ｜ 导入书。
  Future<void> _showLibraryMoreMenu() async {
    await showGlassMenu<void>(
      context: context,
      builder: (sheetContext) {
        final t = Tok.of(sheetContext);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MenuActionRow(
                label: context.l.select,
                trailingIcon: Icons.check_circle_outline_rounded,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _setSelectionMode(true);
                },
              ),
              const SoftInsetDivider(indent: 14, verticalMargin: 4),
              _MenuActionRow(
                label: context.l.viewGrid,
                selected: _viewMode == LibraryViewMode.grid,
                trailingIcon: Icons.grid_view_rounded,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _setViewMode(LibraryViewMode.grid);
                },
              ),
              _MenuActionRow(
                label: context.l.viewAccordion,
                selected: _viewMode == LibraryViewMode.accordion,
                trailingIcon: Icons.view_agenda_outlined,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _setViewMode(LibraryViewMode.accordion);
                },
              ),
              const SoftInsetDivider(indent: 14, verticalMargin: 4),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(context.l.sortBy, style: t.microStyle.copyWith(color: t.label3)),
              ),
              for (final entry in [
                (LibrarySortMode.recent, context.l.sortRecent),
                (LibrarySortMode.title, context.l.sortTitle),
                (LibrarySortMode.author, context.l.sortAuthor),
                (LibrarySortMode.manual, context.l.sortManual),
              ])
                _MenuActionRow(
                  label: entry.$2,
                  selected: _sortMode == entry.$1,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _setSortMode(entry.$1);
                  },
                ),
              const SoftInsetDivider(indent: 14, verticalMargin: 4),
              _MenuActionRow(
                label: context.l.importBookTitle,
                trailingIcon: Icons.add_rounded,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showBookImportSheet(context, filePicker: widget.filePicker);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  /// iPad 书架浮层（毛玻璃面板）：书架列表带本数和 ›，底栏「＋ 新建书架…」，右上「编辑」。
  Future<void> _showTabletShelfPopover() async {
    final counts = <String, int>{};
    for (final b in _allBooks) {
      counts[b.shelfId] = (counts[b.shelfId] ?? 0) + 1;
    }

    await showGlassBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        var editing = false;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final t = Tok.of(ctx);
            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 12, 8),
                    child: Row(
                      children: [
                        Expanded(child: Text(context.l.shelves, style: t.groupTitleStyle)),
                        Pressable(
                          onTap: () => setSheetState(() => editing = !editing),
                          pressedScale: 0.94,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            child: Text(
                              editing ? context.l.done : context.l.edit,
                              style: t.actionStyle.copyWith(color: t.accent),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SoftInsetDivider(indent: 16, verticalMargin: 0),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      children: [
                        _ShelfPopoverRow(
                          icon: Icons.collections_bookmark_outlined,
                          name: context.l.all,
                          count: _allBooks.length,
                          selected: _selectedShelfId == null,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            setState(() => _selectedShelfId = null);
                          },
                        ),
                        for (final shelf in _shelves)
                          _ShelfPopoverRow(
                            icon: Icons.format_list_bulleted_rounded,
                            name: context.l.shelfName(shelf),
                            count: counts[shelf.id] ?? 0,
                            selected: _selectedShelfId == shelf.id,
                            trailingWidget: editing && !shelf.isDefault
                                ? Pressable(
                                    onTap: () {
                                      Navigator.of(ctx).pop();
                                      _manageShelf(shelf);
                                    },
                                    pressedScale: 0.90,
                                    child: Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Icon(Icons.more_horiz_rounded, size: 18, color: t.label2),
                                    ),
                                  )
                                : null,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              setState(() => _selectedShelfId = shelf.id);
                            },
                          ),
                      ],
                    ),
                  ),
                  const SoftInsetDivider(indent: 16, verticalMargin: 0),
                  GlassSheetActionRow(
                    leadingIcon: Icons.add_rounded,
                    leadingColor: t.accent,
                    title: context.l.newShelfEllipsis,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _createShelfStandalone();
                    },
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// 单本书 ⋯ 菜单（毛玻璃面板）：移到书架… / 标记为已读完 ｜ 编辑书名和作者… ｜ 删除（红字，可撤销）。
  Future<void> _showBookMenu(Book book) async {
    await showGlassMenu<void>(
      context: context,
      builder: (sheetContext) {
        final t = Tok.of(sheetContext);
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.cardTitleStyle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      UiFormatters.authorOrUnknown(context.l, book.author),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.metaStyle,
                    ),
                  ],
                ),
              ),
              const SoftInsetDivider(indent: 10, verticalMargin: 2),
              _MenuActionRow(
                label: context.l.moveToShelfEllipsis,
                trailingIcon: Icons.playlist_add_rounded,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _showMoveSingleBookSheet(book);
                },
              ),
              _MenuActionRow(
                label: context.l.markFinished,
                trailingIcon: Icons.check_circle_outline_rounded,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  try {
                    await AppScope.of(context).library.saveProgress(
                          book.id,
                          book.progressCfi ?? '',
                          1.0,
                          chapter: book.progressChapter,
                        );
                    if (mounted) {
                      ShujianToast.show(context, message: context.l.markedFinished);
                    }
                  } catch (err) {
                    if (mounted) {
                      await showErrorSheet(context, source: context.l.errMarkFinished, error: err);
                    }
                  }
                },
              ),
              const SoftInsetDivider(indent: 10, verticalMargin: 4),
              _MenuActionRow(
                label: context.l.editTitleAuthorEllipsis,
                trailingIcon: Icons.edit_outlined,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _showEditBookMetadataSheet(book);
                },
              ),
              const SoftInsetDivider(indent: 10, verticalMargin: 4),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.l.deleteBookHint,
                        style: t.microStyle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    DangerActionButton(
                      key: ValueKey('book_menu_delete_${book.id}'),
                      label: context.l.delete,
                      icon: Icons.delete_outline_rounded,
                      compact: true,
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _deleteBookIds([book.id]);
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

  Future<void> _showMoveSingleBookSheet(Book book) async {
    final services = AppScope.of(context);
    await showGlassBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        final t = Tok.of(sheetContext);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Expanded(child: Text(context.l.moveToShelf, style: t.groupTitleStyle)),
                    Pressable(
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        final created = await showNameInputSheet<Shelf>(
                          context,
                          title: context.l.newShelf,
                          hintText: context.l.shelfNameHint,
                          confirmLabel: context.l.createAndMove,
                          onSubmit: (name) => services.library.createShelf(name),
                        );
                        if (created != null && mounted) {
                          await _moveBookIdsToShelf([book.id], created);
                        }
                      },
                      pressedScale: 0.94,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Text(context.l.newItem, style: t.actionStyle.copyWith(color: t.accent)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              for (final shelf in _shelves)
                GlassSheetActionRow(
                  leadingIcon: Icons.folder_outlined,
                  title: context.l.shelfName(shelf),
                  selected: book.shelfId == shelf.id,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _moveBookIdsToShelf([book.id], shelf);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showEditBookMetadataSheet(Book book) async {
    final services = AppScope.of(context);
    await showGlassBottomSheet<void>(
      context: context,
      builder: (_) => _EditBookMetadataSheet(
        book: book,
        onSave: (title, author) => services.library.updateBookMetadata(
          book.id,
          title: title,
          author: author,
        ),
      ),
    );
  }

  Future<void> _manageShelf(Shelf shelf) async {
    if (shelf.isDefault) return;
    final services = AppScope.of(context);

    await showGlassBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        final t = Tok.of(sheetContext);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l.shelfNamed(context.l.shelfName(shelf)), style: t.groupTitleStyle),
              const SizedBox(height: 6),
              Text(context.l.deleteShelfHint, style: t.metaStyle),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        await showNameInputSheet<void>(
                          context,
                          title: context.l.renameShelf,
                          hintText: context.l.newShelfNameHint,
                          initialValue: context.l.shelfName(shelf),
                          confirmLabel: context.l.save,
                          onSubmit: (name) => services.library.renameShelf(shelf.id, name),
                        );
                      },
                      pressedScale: 0.96,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: t.fill2.withValues(alpha: 0.8),
                          shape: Fx.squircle(20, side: BorderSide(color: t.sep)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(child: Text(context.l.rename, style: t.actionStyle)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  TwoStepConfirmButton(
                    label: context.l.deleteShelf,
                    confirmLabel: context.l.confirmDelete,
                    onConfirmed: () async {
                      Navigator.of(sheetContext).pop();
                      try {
                        await services.library.deleteShelf(shelf.id);
                        if (mounted) {
                          ShujianToast.show(context, message: context.l.shelfDeleted(shelf.name));
                        }
                      } catch (err) {
                        if (mounted) {
                          await showErrorSheet(context, source: context.l.deleteShelf, error: err);
                        }
                      }
                    },
                  ),
                ],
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
    final bottomPadding = MediaQuery.of(context).padding.bottom +
        (_selectionMode ? 156.0 : (isTablet ? 32.0 : 108.0));
    final showShelfFilterRow =
        !isTablet && _viewMode == LibraryViewMode.grid && !_loading && _loadError == null;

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
                    child: _LibraryHeader(
                      key: ValueKey<String>('${isTablet}_$_selectionMode'),
                      isTablet: isTablet,
                      selectionMode: _selectionMode,
                      selectedCount: _selectedBookIds.length,
                      viewMode: _viewMode,
                      currentShelfName: _currentShelfName,
                      onToggleView: _toggleViewMode,
                      onSearch: _openSearch,
                      onImport: () => showBookImportSheet(context, filePicker: widget.filePicker),
                      onOpenMore: _showLibraryMoreMenu,
                      onOpenShelfPopover: _showTabletShelfPopover,
                      onCancelSelection: () => _setSelectionMode(false),
                      onToggleSelectAll: _toggleSelectAll,
                    ),
                  ),
                ),
                FluidExpandable(
                  expanded: showShelfFilterRow,
                  child: _ShelfFilterRow(
                    shelves: _shelves,
                    allBooks: _allBooks,
                    selectedShelfId: _selectedShelfId,
                    onSelect: (id) => setState(() => _selectedShelfId = id),
                    onCreateShelf: _createShelfStandalone,
                    onManageShelf: _manageShelf,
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
                          '${_viewMode.name}_${_selectedShelfId ?? 'all'}_${_loading}_${_loadError != null}',
                        ),
                        child: _buildBody(tok, bottomPadding),
                      ),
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
              child: _BatchActionDock(
                shelves: _shelves,
                selectedCount: _selectedBookIds.length,
                onMoveToShelf: _moveSelectedToShelf,
                onCreateShelfAndMove: _createShelfAndMoveSelected,
                onDeleteConfirmed: _deleteSelectedBooks,
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildBody(Tok tok, double bottomPadding) {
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
              Text(context.l.loadLibraryFailed, style: tok.groupTitleStyle),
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

    if (_viewMode == LibraryViewMode.grid) {
      final books = _visibleGridBooks;
      if (books.isEmpty) {
        return Padding(
          padding: EdgeInsets.only(bottom: bottomPadding * 0.5),
          child: EmptyStateView(
            art: EmptyArtKind.books,
            title: _selectedShelfId == null ? context.l.noBooksYet : context.l.shelfEmpty,
            subtitle: _selectedShelfId == null
                ? context.l.noBooksHint
                : context.l.shelfEmptyHint,
          ),
        );
      }
      return LayoutBuilder(
        builder: (context, constraints) {
          final crossAxisCount = constraints.maxWidth >= 640 ? 5 : 3;
          const crossSpacing = 14.0;
          const mainSpacing = 18.0;
          final gridWidth = constraints.maxWidth - Tok.pageInset * 2;
          final itemWidth = (gridWidth - crossSpacing * (crossAxisCount - 1)) / crossAxisCount;
          final coverBoxHeight = itemWidth * 1.5;
          const footerHeight = 28.0;

          return GridView.builder(
            key: PageStorageKey<String>('library_grid_${_selectedShelfId ?? 'all'}'),
            padding: EdgeInsets.fromLTRB(Tok.pageInset, 12, Tok.pageInset, bottomPadding),
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: crossSpacing,
              mainAxisSpacing: mainSpacing,
              mainAxisExtent: coverBoxHeight + footerHeight,
            ),
            itemCount: books.length,
            itemBuilder: (context, index) {
              final book = books[index];
              return StaggerIn(
                key: ValueKey('lib_grid_${book.id}'),
                index: index,
                animate: _animateStagger,
                child: _BookGridTile(
                  book: book,
                  selectionMode: _selectionMode,
                  selected: _selectedBookIds.contains(book.id),
                  onTap: () {
                    if (_selectionMode) {
                      _toggleBookSelection(book.id);
                    } else {
                      _openBook(book);
                    }
                  },
                  onLongPress: () {
                    if (!_selectionMode) {
                      _setSelectionMode(true, initialBookId: book.id);
                    } else {
                      _toggleBookSelection(book.id);
                    }
                  },
                  onOpenMenu: () => _showBookMenu(book),
                ),
              );
            },
          );
        },
      );
    }

    // 手风琴视图
    return ListView.separated(
      key: const PageStorageKey<String>('library_accordion_list'),
      padding: EdgeInsets.fromLTRB(Tok.pageInset, 12, Tok.pageInset, bottomPadding),
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      itemCount: _shelves.length,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        final shelf = _shelves[index];
        final books = _booksInShelf(shelf.id);
        final expanded = !_collapsedShelves.contains(shelf.id);
        return StaggerIn(
          key: ValueKey('lib_accordion_${shelf.id}'),
          index: index,
          animate: _animateStagger,
          child: _AccordionShelfSection(
            shelf: shelf,
            books: books,
            expanded: expanded,
            selectionMode: _selectionMode,
            selectedBookIds: _selectedBookIds,
            onToggleExpanded: () {
              setState(() {
                if (!_collapsedShelves.add(shelf.id)) {
                  _collapsedShelves.remove(shelf.id);
                }
              });
            },
            onManageShelf: shelf.isDefault ? null : () => _manageShelf(shelf),
            onTapBook: (book) {
              if (_selectionMode) {
                _toggleBookSelection(book.id);
              } else {
                _openBook(book);
              }
            },
            onLongPressBook: (book) {
              if (!_selectionMode) {
                _setSelectionMode(true, initialBookId: book.id);
              } else {
                _toggleBookSelection(book.id);
              }
            },
            onOpenBookMenu: _showBookMenu,
          ),
        );
      },
    );
  }
}

class _LibraryHeader extends StatelessWidget {
  final bool isTablet;
  final bool selectionMode;
  final int selectedCount;
  final LibraryViewMode viewMode;
  final String currentShelfName;
  final VoidCallback onToggleView;
  final VoidCallback onSearch;
  final VoidCallback onImport;
  final VoidCallback onOpenMore;
  final VoidCallback onOpenShelfPopover;
  final VoidCallback onCancelSelection;
  final VoidCallback onToggleSelectAll;

  const _LibraryHeader({
    super.key,
    required this.isTablet,
    required this.selectionMode,
    required this.selectedCount,
    required this.viewMode,
    required this.currentShelfName,
    required this.onToggleView,
    required this.onSearch,
    required this.onImport,
    required this.onOpenMore,
    required this.onOpenShelfPopover,
    required this.onCancelSelection,
    required this.onToggleSelectAll,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    if (selectionMode) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(Tok.pageInset, 14, Tok.pageInset, 10),
        child: Row(
          children: [
            Pressable(
              onTap: onCancelSelection,
              pressedScale: 0.94,
              child: Glass(
                radius: 18,
                blur: 20,
                shadow: false,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                child: Text(context.l.cancel, style: tok.actionStyle.copyWith(fontSize: 14)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                selectedCount > 0 ? context.l.selectedBooks(selectedCount) : context.l.selectBooks,
                style: tok.groupTitleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Pressable(
              onTap: onToggleSelectAll,
              pressedScale: 0.94,
              child: Glass(
                radius: 18,
                blur: 20,
                shadow: false,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                child: Text(context.l.selectAll, style: tok.actionStyle.copyWith(fontSize: 14, color: tok.accent)),
              ),
            ),
          ],
        ),
      );
    }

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
                    key: const ValueKey('library_more_btn'),
                    tooltip: context.l.more,
                    icon: Icons.more_horiz_rounded,
                    onTap: onOpenMore,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: Text(context.l.tabLibrary, style: tok.pageTitleStyle)),
                FluidPresence(
                  visible: viewMode == LibraryViewMode.grid,
                  duration: Fx.quick,
                  reverseDuration: Fx.quick,
                  beginScale: 0.90,
                  curve: Fx.spring,
                  reverseCurve: Fx.fluid,
                  child: Pressable(
                    key: const ValueKey('ipad_shelf_picker_btn'),
                    onTap: onOpenShelfPopover,
                    pressedScale: 0.95,
                    child: Glass(
                      radius: 18,
                      blur: 20,
                      shadow: false,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            currentShelfName,
                            style: tok.actionStyle.copyWith(color: tok.label),
                          ),
                          const SizedBox(width: 2),
                          Icon(Icons.keyboard_arrow_down_rounded, size: 19, color: tok.label2),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const SoftInsetDivider(indent: 0, verticalMargin: 0),
          ],
        ),
      );
    }

    final isAccordion = viewMode == LibraryViewMode.accordion;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tok.pageInset, 12, Tok.pageInset, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              CircleActionButton(
                key: const ValueKey('library_view_toggle_btn'),
                tooltip: isAccordion ? context.l.switchToGrid : context.l.switchToAccordion,
                icon: isAccordion ? Icons.grid_view_rounded : Icons.view_agenda_outlined,
                onTap: onToggleView,
              ),
              const SizedBox(width: 8),
              CircleActionButton(
                key: const ValueKey('library_import_btn'),
                tooltip: context.l.importBooks,
                icon: Icons.add_rounded,
                onTap: onImport,
              ),
              const SizedBox(width: 8),
              CircleActionButton(
                key: const ValueKey('library_search_btn'),
                tooltip: context.l.search,
                icon: Icons.search_rounded,
                onTap: onSearch,
              ),
              const SizedBox(width: 8),
              CircleActionButton(
                key: const ValueKey('library_more_btn'),
                tooltip: context.l.more,
                icon: Icons.more_vert_rounded,
                onTap: onOpenMore,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(context.l.tabLibrary, style: tok.pageTitleStyle),
        ],
      ),
    );
  }
}

class _ShelfFilterRow extends StatelessWidget {
  final List<Shelf> shelves;
  final List<Book> allBooks;
  final String? selectedShelfId;
  final ValueChanged<String?> onSelect;
  final VoidCallback onCreateShelf;
  final ValueChanged<Shelf> onManageShelf;

  const _ShelfFilterRow({
    required this.shelves,
    required this.allBooks,
    required this.selectedShelfId,
    required this.onSelect,
    required this.onCreateShelf,
    required this.onManageShelf,
  });

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final b in allBooks) {
      counts[b.shelfId] = (counts[b.shelfId] ?? 0) + 1;
    }

    return SizedBox(
      height: Tok.chipHeight + 16,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: Tok.pageInset, vertical: 8),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        children: [
          PillChip(
            label: context.l.all,
            count: allBooks.length,
            selected: selectedShelfId == null,
            useGlass: true,
            onTap: () => onSelect(null),
          ),
          for (final shelf in shelves) ...[
            const SizedBox(width: 8),
            PillChip(
              label: context.l.shelfName(shelf),
              count: counts[shelf.id] ?? 0,
              selected: selectedShelfId == shelf.id,
              useGlass: true,
              onTap: () => onSelect(shelf.id),
              onLongPress: shelf.isDefault ? null : () => onManageShelf(shelf),
            ),
          ],
          const SizedBox(width: 8),
          PillChip(
            label: context.l.newShelf,
            icon: Icons.add_rounded,
            useGlass: true,
            onTap: onCreateShelf,
          ),
        ],
      ),
    );
  }
}

/// 书库封面格子：封面原比例底边对齐 + 超椭圆圆角与投影 + 按压回弹，下方仅显示进度%与「⋯」。
class _BookGridTile extends StatelessWidget {
  final Book book;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onOpenMenu;

  const _BookGridTile({
    required this.book,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onOpenMenu,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: 0.95,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedScale(
                  scale: selected ? 0.93 : 1.0,
                  alignment: Alignment.bottomCenter,
                  duration: still ? Duration.zero : Fx.quick,
                  curve: Fx.spring,
                  child: BookCover(
                    book: book,
                    borderRadius: Tok.coverRadius,
                    preserveAspectRatio: true,
                  ),
                ),
                Positioned(
                  bottom: 6,
                  right: 6,
                  child: FluidPresence(
                    visible: selectionMode,
                    duration: Fx.quick,
                    reverseDuration: Fx.quick,
                    beginScale: 0.5,
                    curve: Fx.spring,
                    reverseCurve: Fx.fluid,
                    child: AnimatedContainer(
                      duration: still ? kReduceMotionFadeDuration : Fx.quick,
                      curve: Fx.fluid,
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: selected ? tok.accent : tok.card.withValues(alpha: 0.92),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? tok.accent : tok.label3,
                          width: 1.5,
                        ),
                      ),
                      child: selected
                          ? Icon(Icons.check_rounded, size: 14, color: tok.onAccent)
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 22,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    UiFormatters.progressLabel(context.l, book.progressFraction),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tok.microStyle,
                  ),
                ),
                if (!selectionMode)
                  Pressable(
                    key: ValueKey('book_more_${book.id}'),
                    onTap: onOpenMenu,
                    pressedScale: 0.88,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(Icons.more_horiz_rounded, size: 18, color: tok.label2),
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

/// 书库手风琴分组：流体曲线展开收起，组头带第一本书封面色的一条柔和色光。
class _AccordionShelfSection extends StatefulWidget {
  final Shelf shelf;
  final List<Book> books;
  final bool expanded;
  final bool selectionMode;
  final Set<String> selectedBookIds;
  final VoidCallback onToggleExpanded;
  final VoidCallback? onManageShelf;
  final ValueChanged<Book> onTapBook;
  final ValueChanged<Book> onLongPressBook;
  final ValueChanged<Book> onOpenBookMenu;

  const _AccordionShelfSection({
    required this.shelf,
    required this.books,
    required this.expanded,
    required this.selectionMode,
    required this.selectedBookIds,
    required this.onToggleExpanded,
    this.onManageShelf,
    required this.onTapBook,
    required this.onLongPressBook,
    required this.onOpenBookMenu,
  });

  @override
  State<_AccordionShelfSection> createState() => _AccordionShelfSectionState();
}

class _AccordionShelfSectionState extends State<_AccordionShelfSection> {
  String? _toneCoverPath;
  CoverTones? _firstBookTones;

  @override
  void initState() {
    super.initState();
    _resolveGlow();
  }

  @override
  void didUpdateWidget(covariant _AccordionShelfSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextPath = widget.books.isNotEmpty ? widget.books.first.coverPath : null;
    if (nextPath != _toneCoverPath) {
      _resolveGlow();
    }
  }

  Future<void> _resolveGlow() async {
    final path = widget.books.isNotEmpty ? widget.books.first.coverPath : null;
    _toneCoverPath = path;
    if (path == null || path.isEmpty) {
      if (_firstBookTones != null && mounted) {
        setState(() => _firstBookTones = null);
      }
      return;
    }
    final tones = await CoverTones.of(path);
    if (!mounted || _toneCoverPath != path) return;
    setState(() => _firstBookTones = tones);
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final firstBook = widget.books.isNotEmpty ? widget.books.first : null;
    final Color? glowColor = firstBook == null
        ? null
        : (_firstBookTones?.main ?? tok.coverColorForTitle(firstBook.title));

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
              onTap: widget.onToggleExpanded,
              pressedScale: 0.99,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: glowColor == null
                      ? null
                      : LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            glowColor.withValues(alpha: tok.dark ? 0.24 : 0.16),
                            glowColor.withValues(alpha: tok.dark ? 0.06 : 0.04),
                            Tok.transparent,
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  child: Row(
                    children: [
                      if (glowColor != null) ...[
                        Container(
                          width: 4,
                          height: 18,
                          decoration: ShapeDecoration(
                            color: glowColor,
                            shape: Fx.squircle(2),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                context.l.shelfName(widget.shelf),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tok.cardTitleStyle.copyWith(fontSize: 16),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(context.l.bookCount(widget.books.length), style: tok.metaStyle),
                          ],
                        ),
                      ),
                      if (widget.onManageShelf != null)
                        Pressable(
                          onTap: widget.onManageShelf,
                          pressedScale: 0.88,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                            child: Icon(Icons.more_horiz_rounded, size: 19, color: tok.label2),
                          ),
                        ),
                      AnimatedRotation(
                        turns: widget.expanded ? 0.5 : 0.0,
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
              expanded: widget.expanded,
              child: Column(
                children: [
                  const SoftInsetDivider(indent: 16, verticalMargin: 0),
                  if (widget.books.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                      child: Text(context.l.shelfEmpty, style: tok.metaStyle),
                    )
                  else
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final crossAxisCount = constraints.maxWidth >= 600 ? 5 : 3;
                        const spacing = 12.0;
                        final innerWidth = constraints.maxWidth - 32;
                        final itemWidth =
                            (innerWidth - spacing * (crossAxisCount - 1)) / crossAxisCount;
                        final mainExtent = itemWidth * 1.5 + 28.0;

                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            crossAxisSpacing: spacing,
                            mainAxisSpacing: 16,
                            mainAxisExtent: mainExtent,
                          ),
                          itemCount: widget.books.length,
                          itemBuilder: (context, idx) {
                            final book = widget.books[idx];
                            return _BookGridTile(
                              book: book,
                              selectionMode: widget.selectionMode,
                              selected: widget.selectedBookIds.contains(book.id),
                              onTap: () => widget.onTapBook(book),
                              onLongPress: () => widget.onLongPressBook(book),
                              onOpenMenu: () => widget.onOpenBookMenu(book),
                            );
                          },
                        );
                      },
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

class _MenuActionRow extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? trailingIcon;
  final VoidCallback onTap;

  const _MenuActionRow({
    required this.label,
    this.selected = false,
    this.trailingIcon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Pressable(
      onTap: onTap,
      pressedScale: 0.98,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: selected
                  ? Icon(Icons.check_rounded, size: 17, color: tok.accent)
                  : null,
            ),
            Expanded(
              child: Text(
                label,
                style: tok.bodyStyle.copyWith(
                  fontSize: 15.5,
                  fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
            ),
            if (trailingIcon != null)
              Icon(trailingIcon, size: 19, color: tok.label2),
          ],
        ),
      ),
    );
  }
}

class _ShelfPopoverRow extends StatelessWidget {
  final IconData icon;
  final String name;
  final int count;
  final bool selected;
  final Widget? trailingWidget;
  final VoidCallback onTap;

  const _ShelfPopoverRow({
    required this.icon,
    required this.name,
    required this.count,
    required this.selected,
    this.trailingWidget,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Pressable(
      onTap: onTap,
      pressedScale: 0.98,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: selected ? tok.accent : tok.label2),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tok.bodyStyle.copyWith(
                  fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
            ),
            trailingWidget ??
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$count', style: tok.metaStyle),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 18, color: tok.label3),
                  ],
                ),
          ],
        ),
      ),
    );
  }
}

/// 多选模式底部毛玻璃浮动操作条：横向滑动书架胶囊一键归类 + 「＋ 新建书架」 + 一键删除（可撤销）。
class _BatchActionDock extends StatelessWidget {
  final List<Shelf> shelves;
  final int selectedCount;
  final ValueChanged<Shelf> onMoveToShelf;
  final VoidCallback onCreateShelfAndMove;
  final VoidCallback onDeleteConfirmed;

  const _BatchActionDock({
    required this.shelves,
    required this.selectedCount,
    required this.onMoveToShelf,
    required this.onCreateShelfAndMove,
    required this.onDeleteConfirmed,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final hasSelection = selectedCount > 0;

    return Padding(
      key: const ValueKey('library_batch_dock'),
      padding: EdgeInsets.fromLTRB(12, 0, 12, bottomInset + 12),
      child: Glass(
        radius: 26,
        blur: 30,
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      hasSelection ? context.l.tapShelfToMove(selectedCount) : context.l.selectBooksFirst,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tok.metaStyle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  DangerActionButton(
                    key: const ValueKey('library_batch_delete_btn'),
                    label: context.l.delete,
                    icon: Icons.delete_outline_rounded,
                    enabled: hasSelection,
                    compact: true,
                    onPressed: onDeleteConfirmed,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 34.0,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                children: [
                  for (final shelf in shelves) ...[
                    PillChip(
                      key: ValueKey('batch_shelf_${shelf.id}'),
                      label: context.l.shelfName(shelf),
                      compact: true,
                      useGlass: false,
                      onTap: hasSelection ? () => onMoveToShelf(shelf) : null,
                    ),
                    const SizedBox(width: 6),
                  ],
                  PillChip(
                    key: const ValueKey('batch_new_shelf_chip'),
                    label: context.l.plusNewShelf,
                    selected: true,
                    compact: true,
                    useGlass: false,
                    onTap: hasSelection ? onCreateShelfAndMove : null,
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

class _EditBookMetadataSheet extends StatefulWidget {
  final Book book;
  final Future<void> Function(String title, String author) onSave;

  const _EditBookMetadataSheet({
    required this.book,
    required this.onSave,
  });

  @override
  State<_EditBookMetadataSheet> createState() => _EditBookMetadataSheetState();
}

class _EditBookMetadataSheetState extends State<_EditBookMetadataSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _authorCtrl;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.book.title);
    _authorCtrl = TextEditingController(text: widget.book.author);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _authorCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final nextTitle = _titleCtrl.text.trim();
    if (nextTitle.isEmpty) {
      setState(() => _errorText = context.l.titleEmpty);
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      await widget.onSave(nextTitle, _authorCtrl.text.trim());
      if (mounted) Navigator.of(context).pop();
    } catch (err, st) {
      if (mounted) {
        final diagnostics = context.getInheritedWidgetOfExactType<AppScope>()?.services.diagnostics;
        diagnostics?.record(DiagLevel.error, 'edit_book', '编辑书名和作者失败', error: err, stack: st);
        setState(() {
          _saving = false;
          _errorText = err is DataException ? '${err.op}: ${err.message}' : err.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    // 输入法由 showGlassBottomSheet 统一让开，这里不再垫
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.l.editTitleAuthor, style: t.groupTitleStyle),
          const SizedBox(height: 14),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: t.fill2.withValues(alpha: 0.78),
              shape: Tok.controlShape(),
            ),
            child: TextField(
              controller: _titleCtrl,
              style: t.bodyStyle,
              decoration: InputDecoration(
                labelText: context.l.sortTitle,
                labelStyle: t.metaStyle,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: t.fill2.withValues(alpha: 0.78),
              shape: Tok.controlShape(),
            ),
            child: TextField(
              controller: _authorCtrl,
              style: t.bodyStyle,
              decoration: InputDecoration(
                labelText: context.l.sortAuthor,
                hintText: context.l.authorBlankHint,
                labelStyle: t.metaStyle,
                hintStyle: t.metaStyle.copyWith(color: t.label3),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 8),
            Text(_errorText!, style: t.metaStyle.copyWith(color: t.danger)),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Pressable(
                onTap: _saving ? null : () => Navigator.of(context).pop(),
                pressedScale: 0.94,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Text(context.l.cancel, style: t.actionStyle.copyWith(color: t.label2)),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: t.ink,
                  foregroundColor: t.onInk,
                  shape: Fx.squircle(20),
                ),
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? context.l.saving : context.l.save),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
