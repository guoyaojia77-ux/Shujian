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
import '../widgets/formatters.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/shujian_toast.dart';
import '../widgets/stagger_in.dart';
import '../widgets/two_step_confirm_button.dart';
import 'notebook_detail_page.dart';
import 'notebook_widgets.dart';
import '../../l10n/l10n.dart';

enum _NotebookSort { defaultOrder, recent, name, count }

/// 笔记库网格页（视觉语言 v2）：
/// - 自建笔记库采用带柔和渐变色块的文件夹超椭圆卡片；
/// - 书的笔记库卡片通过 [CoverTones.of] 取封面色做柔和渐变底，已删书置灰标「书已删除」；
/// - 列表首次出现错落淡入，全项改用 [Pressable]，全部菜单与弹窗走 [Glass]。
class NotebooksGridPage extends StatefulWidget {
  const NotebooksGridPage({super.key});

  @override
  State<NotebooksGridPage> createState() => _NotebooksGridPageState();
}

class _NotebooksGridPageState extends State<NotebooksGridPage> {
  AppServices? _boundServices;
  StreamSubscription<Set<String>>? _notesSub;
  StreamSubscription<Set<String>>? _librarySub;

  bool _loading = true;
  Object? _loadError;
  bool _hasLoadedOnce = false;
  bool _animateStagger = true;
  List<NotebookSummary> _notebooks = const [];
  List<Folder> _folders = const [];
  _NotebookSort _sort = _NotebookSort.defaultOrder;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = AppScope.of(context);
    if (!identical(_boundServices, services)) {
      _notesSub?.cancel();
      _librarySub?.cancel();
      _boundServices = services;
      _notesSub = services.notes.changes.listen((tables) {
        if (tables.contains(Tables.folders) ||
            tables.contains(Tables.notes) ||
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
      final results = await Future.wait([
        services.notes.notebooks(),
        services.notes.folders(),
      ]);
      if (!mounted || !identical(_boundServices, services)) return;
      setState(() {
        _notebooks = results[0] as List<NotebookSummary>;
        _folders = results[1] as List<Folder>;
        if (_hasLoadedOnce) {
          _animateStagger = false;
        }
        _hasLoadedOnce = true;
        _loading = false;
        _loadError = null;
      });
    } catch (err, st) {
      if (!mounted || !identical(_boundServices, services)) return;
      services.diagnostics.record(DiagLevel.error, 'notebooks', context.l.loadNotebooksFailed, error: err, stack: st);
      setState(() {
        _loading = false;
        _loadError = err;
      });
    }
  }

  List<NotebookSummary> get _sortedNotebooks {
    final list = List<NotebookSummary>.from(_notebooks);
    switch (_sort) {
      case _NotebookSort.defaultOrder:
        return list;
      case _NotebookSort.recent:
        list.sort((a, b) => (b.latestUpdatedAt ?? 0).compareTo(a.latestUpdatedAt ?? 0));
      case _NotebookSort.name:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case _NotebookSort.count:
        list.sort((a, b) => b.count.compareTo(a.count));
    }
    return list;
  }

  Folder? _findFolder(String id) {
    for (final f in _folders) {
      if (f.id == id) return f;
    }
    return null;
  }

  Future<void> _createNotebook() async {
    final services = AppScope.of(context);
    final created = await showNotebookEditorDialog<Folder>(
      context,
      title: context.l.newNotebook,
      onSave: (name, color, description) =>
          services.notes.createFolder(name, color: color, description: description),
    );
    if (created != null && mounted) {
      ShujianToast.show(context, message: context.l.notebookCreated(created.name));
    }
  }

  Future<void> _manageFolderNotebook(NotebookSummary nb) async {
    if (nb.kind != NotebookKind.folder) return;
    final folder = _findFolder(nb.id);
    if (folder == null) return;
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
              Text(context.l.notebookNamed(context.l.folderName(folder)), style: t.groupTitleStyle),
              if (folder.description.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(folder.description, style: t.metaStyle),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        await showNotebookEditorDialog<void>(
                          context,
                          title: context.l.editNotebook,
                          initialName: context.l.folderName(folder),
                          initialColor: folder.color,
                          initialDescription: folder.description,
                          onSave: (name, color, desc) => services.notes.updateFolder(
                            folder.id,
                            name: name,
                            color: color,
                            description: desc,
                          ),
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
                          child: Center(child: Text(context.l.edit, style: t.actionStyle)),
                        ),
                      ),
                    ),
                  ),
                  if (!folder.isDefault) ...[
                    const SizedBox(width: 12),
                    TwoStepConfirmButton(
                      label: context.l.deleteNotebook,
                      confirmLabel: context.l.confirmDelete,
                      onConfirmed: () async {
                        Navigator.of(sheetContext).pop();
                        try {
                          await services.notes.deleteFolder(folder.id);
                          if (mounted) {
                            ShujianToast.show(context, message: context.l.notebookDeleted(context.l.folderName(folder)));
                          }
                        } catch (err) {
                          if (mounted) {
                            await showErrorSheet(context, source: context.l.deleteNotebook, error: err);
                          }
                        }
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showSortSheet() async {
    await showGlassBottomSheet<void>(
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
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                child: Text(context.l.sortBy, style: t.groupTitleStyle),
              ),
              for (final entry in [
                (_NotebookSort.defaultOrder, context.l.sortDefault),
                (_NotebookSort.recent, context.l.sortUpdated),
                (_NotebookSort.name, context.l.sortName),
                (_NotebookSort.count, context.l.sortCount),
              ])
                GlassSheetActionRow(
                  title: entry.$2,
                  selected: _sort == entry.$1,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    setState(() => _sort = entry.$1);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  void _openNotebook(NotebookSummary nb) {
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
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SearchPage(showBackButton: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final items = _sortedNotebooks;

    return Scaffold(
      backgroundColor: tok.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Tok.pageInset, 12, Tok.pageInset, 8),
              child: Row(
                children: [
                  CircleActionButton(
                    key: const ValueKey('notebooks_back_btn'),
                    tooltip: context.l.back,
                    icon: Icons.arrow_back_rounded,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  CircleActionButton(
                    key: const ValueKey('notebooks_create_btn'),
                    tooltip: context.l.newNotebook,
                    icon: Icons.create_new_folder_outlined,
                    onTap: _createNotebook,
                  ),
                  const SizedBox(width: 8),
                  CircleActionButton(
                    key: const ValueKey('notebooks_search_btn'),
                    tooltip: context.l.search,
                    icon: Icons.search_rounded,
                    onTap: _openSearch,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Tok.pageInset, 4, Tok.pageInset, 10),
              child: Text(context.l.notebooks, style: tok.pageTitleStyle),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Tok.pageInset, 0, Tok.pageInset, 12),
              child: Row(
                children: [
                  Text(context.l.allCount(items.length), style: tok.actionStyle),
                  const Spacer(),
                  Pressable(
                    key: const ValueKey('notebooks_sort_btn'),
                    onTap: _showSortSheet,
                    pressedScale: 0.94,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(context.l.sort, style: tok.actionStyle.copyWith(fontSize: 14, color: tok.label2)),
                          const SizedBox(width: 4),
                          Icon(Icons.unfold_more_rounded, size: 18, color: tok.label2),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildBody(tok, items)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(Tok tok, List<NotebookSummary> items) {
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
              Text(context.l.loadNotebooksFailed, style: tok.groupTitleStyle),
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

    if (items.isEmpty) {
      return EmptyStateView(
        art: EmptyArtKind.notebooks,
        title: context.l.noNotebooks,
        subtitle: context.l.notebooksEmptyHint,
        actionLabel: context.l.newNotebook,
        actionIcon: Icons.add_rounded,
        onAction: _createNotebook,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= Tok.tabletBreakpoint ? 4 : 2;
        final bottomInset = MediaQuery.of(context).padding.bottom;

        return NotificationListener<ScrollStartNotification>(
          onNotification: (_) {
            if (_animateStagger) {
              _animateStagger = false;
            }
            return false;
          },
          child: GridView.builder(
            key: const PageStorageKey<String>('notebooks_grid_list'),
            padding: EdgeInsets.fromLTRB(Tok.pageInset, 4, Tok.pageInset, bottomInset + 28),
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: 14,
              mainAxisSpacing: 16,
              childAspectRatio: 1.05,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final nb = items[index];
              final card = nb.kind == NotebookKind.book
                  ? _BookNotebookCard(
                      notebook: nb,
                      onTap: () => _openNotebook(nb),
                    )
                  : _FolderNotebookCard(
                      notebook: nb,
                      onTap: () => _openNotebook(nb),
                      onLongPress: () => _manageFolderNotebook(nb),
                    );
              return StaggerIn(
                key: ValueKey('nb_grid_${nb.kind.name}_${nb.id}'),
                index: index,
                animate: _animateStagger,
                child: card,
              );
            },
          ),
        );
      },
    );
  }
}

class _FolderNotebookCard extends StatelessWidget {
  final NotebookSummary notebook;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _FolderNotebookCard({
    required this.notebook,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final dateStr = notebook.latestUpdatedAt != null
        ? UiFormatters.formatDate(notebook.latestUpdatedAt!)
        : context.l.noContent;

    return Pressable(
      key: ValueKey('notebook_card_folder_${notebook.id}'),
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: 0.96,
      child: FolderCardVisual(
        color: notebook.color ?? FolderColor.gray,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 34, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  notebook.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tok.cardTitleStyle.copyWith(fontSize: 16),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.description_outlined, size: 13, color: tok.label3),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${notebook.count} | $dateStr',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tok.microStyle.copyWith(color: tok.label2),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 书的笔记库卡片（视觉语言 v2）：用 [CoverTones.of] 取封面色做柔和渐变底。
class _BookNotebookCard extends StatefulWidget {
  final NotebookSummary notebook;
  final VoidCallback onTap;

  const _BookNotebookCard({
    required this.notebook,
    required this.onTap,
  });

  @override
  State<_BookNotebookCard> createState() => _BookNotebookCardState();
}

class _BookNotebookCardState extends State<_BookNotebookCard> {
  CoverTones? _tones;
  String? _resolvedPath;

  @override
  void initState() {
    super.initState();
    _loadTones();
  }

  @override
  void didUpdateWidget(covariant _BookNotebookCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notebook.coverPath != widget.notebook.coverPath) {
      _loadTones();
    }
  }

  Future<void> _loadTones() async {
    final path = widget.notebook.coverPath;
    _resolvedPath = path;
    if (path == null || path.isEmpty) {
      if (_tones != null && mounted) setState(() => _tones = null);
      return;
    }
    final t = await CoverTones.of(path);
    if (!mounted || _resolvedPath != path) return;
    setState(() => _tones = t);
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final nb = widget.notebook;
    final dateStr = nb.latestUpdatedAt != null
        ? UiFormatters.formatDate(nb.latestUpdatedAt!)
        : context.l.noContent;

    final primaryTone = _tones?.main ?? tok.coverColorForTitle(nb.title);
    final secondaryTone = _tones?.second ?? Color.lerp(primaryTone, tok.fill, 0.45)!;
    final tintAlpha1 = nb.bookDeleted ? 0.06 : (tok.dark ? 0.30 : 0.20);
    final tintAlpha2 = nb.bookDeleted ? 0.02 : (tok.dark ? 0.14 : 0.08);

    return Pressable(
      key: ValueKey('notebook_card_book_${nb.id}'),
      onTap: widget.onTap,
      pressedScale: 0.96,
      child: Opacity(
        opacity: nb.bookDeleted ? 0.65 : 1.0,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: tok.cardTranslucent,
            shape: Fx.squircle(
              22,
              side: BorderSide(
                color: nb.bookDeleted
                    ? tok.sep
                    : primaryTone.withValues(alpha: tok.dark ? 0.28 : 0.18),
                width: 0.75,
              ),
            ),
            shadows: tok.cardShadow,
          ),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(22),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    primaryTone.withValues(alpha: tintAlpha1),
                    secondaryTone.withValues(alpha: tintAlpha2),
                    Tok.transparent,
                  ],
                  stops: const [0.0, 0.55, 1.0],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AspectRatio(
                            aspectRatio: 2 / 3,
                            child: CoverThumb(
                              title: context.l.notebookTitle(nb),
                              coverPath: nb.coverPath,
                              borderRadius: 7,
                              dimmed: nb.bookDeleted,
                            ),
                          ),
                          const Spacer(),
                          if (nb.bookDeleted)
                            DecoratedBox(
                              decoration: ShapeDecoration(
                                color: tok.fill2.withValues(alpha: 0.85),
                                shape: Fx.squircle(10),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                child: Text(
                                  context.l.bookDeleted,
                                  style: tok.microStyle.copyWith(fontSize: 10.5, color: tok.label3),
                                ),
                              ),
                            )
                          else
                            Icon(Icons.menu_book_rounded, size: 16, color: tok.label2),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      context.l.notebookTitle(nb),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tok.cardTitleStyle.copyWith(
                        fontSize: 15,
                        color: nb.bookDeleted ? tok.label2 : tok.label,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.description_outlined, size: 13, color: tok.label3),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '${nb.count} | $dateStr',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tok.microStyle.copyWith(color: tok.label2),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
