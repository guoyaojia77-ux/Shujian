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
import '../widgets/glass_menu.dart';
import '../widgets/import_flow.dart';
import '../widgets/shujian_logo.dart';
import '../widgets/stagger_in.dart';
import 'settings_sheet.dart';
import '../../l10n/l10n.dart';

/// 阅读主页（视觉语言 v2）：
/// - 全屏铺一层 [AmbientBackdrop]，颜色由「继续阅读」那本书的封面经 [CoverTones.of] 决定；
/// - 「继续阅读」大卡使用 [Glass] 玻璃卡，封面带层次投影与轻微倾角，进度条取封面主色；
/// - 「最近读过」封面统一 10 号超椭圆圆角与柔和投影，首次出现错落淡入，点击按压回弹；
/// - 空状态展示质感叠放封面插画与有温度的引导语。
class HomePage extends StatefulWidget {
  final BookFilePicker filePicker;
  final VoidCallback? onOpenSearch;

  const HomePage({
    super.key,
    this.filePicker = defaultBookFilePicker,
    this.onOpenSearch,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AppServices? _boundServices;
  StreamSubscription<Set<String>>? _sub;
  bool _loading = true;
  Object? _loadError;
  bool _hasLoadedOnce = false;
  bool _animateStagger = true;
  List<Book> _books = const [];

  CoverTones _coverTones = CoverTones.fallback;
  String? _resolvedCoverPath;
  bool _hasResolvedTones = false;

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
      _reload();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final services = _boundServices;
    if (services == null) return;
    try {
      final list = await services.library.books();
      if (!mounted || !identical(_boundServices, services)) return;
      setState(() {
        _books = list;
        if (_hasLoadedOnce) {
          _animateStagger = false;
        }
        _hasLoadedOnce = true;
        _loading = false;
        _loadError = null;
      });
      final nextCover = list.isNotEmpty ? list.first.coverPath : null;
      _syncCoverTones(nextCover);
    } catch (err, st) {
      if (!mounted || !identical(_boundServices, services)) return;
      services.diagnostics.record(DiagLevel.error, 'home', context.l.loadLibraryFailed, error: err, stack: st);
      setState(() {
        _loading = false;
        _loadError = err;
      });
    }
  }

  Future<void> _syncCoverTones(String? coverPath) async {
    if (_hasResolvedTones && _resolvedCoverPath == coverPath) return;
    _resolvedCoverPath = coverPath;
    _hasResolvedTones = true;
    final tones = await CoverTones.of(coverPath);
    if (!mounted || _resolvedCoverPath != coverPath) return;
    if (_coverTones.main != tones.main || _coverTones.second != tones.second) {
      setState(() => _coverTones = tones);
    }
  }

  Future<void> _openBook(Book book) async {
    final services = AppScope.of(context);
    try {
      await services.reader.openBook(context, book.id);
    } catch (err) {
      if (mounted) {
        await showErrorSheet(context, source: context.l.errOpenBook, error: err);
      }
    }
  }

  Future<void> _importBooks() async {
    await showBookImportSheet(context, filePicker: widget.filePicker);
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

  Future<void> _openSettings() async {
    await showSettingsSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final isTablet = MediaQuery.sizeOf(context).width >= Tok.tabletBreakpoint;
    final bottomPadding = isTablet
        ? MediaQuery.of(context).padding.bottom + 32.0
        : MediaQuery.of(context).padding.bottom + Tok.navCapsuleHeight + Tok.navBottomMargin + 24;

    return AmbientBackdrop(
      base: tok.bg,
      colors: tok.ambientColors(_coverTones),
      child: SafeArea(
        bottom: false,
        child: NotificationListener<ScrollStartNotification>(
          onNotification: (_) {
            if (_animateStagger) {
              _animateStagger = false;
            }
            return false;
          },
          child: CustomScrollView(
            key: const PageStorageKey<String>('home_scroll_view'),
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            slivers: [
            SliverToBoxAdapter(
              child: _HomeHeader(
                isTablet: isTablet,
                onOpenSettings: _openSettings,
                onSearch: _openSearch,
                onImport: _importBooks,
              ),
            ),
            if (_loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator.adaptive()),
              )
            else if (_loadError != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _HomeErrorState(
                  error: _loadError!,
                  onRetry: _reload,
                ),
              )
            else if (_books.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.only(bottom: bottomPadding),
                  child: EmptyStateView(
                    art: EmptyArtKind.books,
                    title: context.l.emptyShelfTitle,
                    subtitle: context.l.emptyShelfSubtitle,
                    actionLabel: context.l.importBooks,
                    actionIcon: Icons.add_rounded,
                    onAction: _importBooks,
                  ),
                ),
              )
            else ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Tok.pageInset, 14, Tok.pageInset, 26),
                  child: StaggerIn(
                    key: ValueKey('home_continue_${_books.first.id}'),
                    index: 0,
                    animate: _animateStagger,
                    child: _ContinueReadingCard(
                      book: _books.first,
                      tones: _coverTones,
                      onTap: () => _openBook(_books.first),
                    ),
                  ),
                ),
              ),
              if (_books.length > 1) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Tok.pageInset, 0, Tok.pageInset, 14),
                    child: Row(
                      children: [
                        Text(context.l.recentlyRead, style: tok.groupTitleStyle),
                        const SizedBox(width: 8),
                        Text(
                          context.l.bookCount(_books.length - 1),
                          style: tok.metaStyle.copyWith(color: tok.label3),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 232,
                    child: ListView.separated(
                      key: const PageStorageKey<String>('home_recent_books_list'),
                      padding: const EdgeInsets.symmetric(horizontal: Tok.pageInset),
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: _books.length - 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        final book = _books[index + 1];
                        return StaggerIn(
                          key: ValueKey('home_recent_${book.id}'),
                          index: index + 1,
                          animate: _animateStagger,
                          child: _RecentBookTile(
                            book: book,
                            onTap: () => _openBook(book),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
              SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
            ],
          ],
          ),
        ),
      ),
    );
  }
}

class _HomeHeader extends StatelessWidget {
  final bool isTablet;
  final VoidCallback onOpenSettings;
  final VoidCallback onSearch;
  final VoidCallback onImport;

  const _HomeHeader({
    required this.isTablet,
    required this.onOpenSettings,
    required this.onSearch,
    required this.onImport,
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
                children: [
                  CircleActionButton(
                    key: const ValueKey('home_settings_btn'),
                    tooltip: context.l.settings,
                    icon: Icons.settings_outlined,
                    onTap: onOpenSettings,
                  ),
                  const Spacer(),
                  CircleActionButton(
                    key: const ValueKey('home_more_btn'),
                    tooltip: context.l.more,
                    icon: Icons.more_horiz_rounded,
                    onTap: () => _showHomeMoreMenu(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(context.l.tabHome, style: tok.pageTitleStyle),
                const SizedBox(width: 8),
                const ShujianLogo(key: ValueKey('home_brand_logo'), size: 26),
              ],
            ),
            const SizedBox(height: 10),
            const SoftInsetDivider(indent: 0, verticalMargin: 0),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Tok.pageInset, 12, Tok.pageInset, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleActionButton(
                key: const ValueKey('home_settings_btn'),
                tooltip: context.l.settings,
                icon: Icons.settings_outlined,
                onTap: onOpenSettings,
              ),
              const Spacer(),
              CircleActionButton(
                key: const ValueKey('home_import_btn'),
                tooltip: context.l.importBooks,
                icon: Icons.add_rounded,
                onTap: onImport,
              ),
              const SizedBox(width: 10),
              CircleActionButton(
                key: const ValueKey('home_search_btn'),
                tooltip: context.l.search,
                icon: Icons.search_rounded,
                onTap: onSearch,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(context.l.tabHome, style: tok.pageTitleStyle),
              const SizedBox(width: 8),
              const ShujianLogo(key: ValueKey('home_brand_logo'), size: 26),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showHomeMoreMenu(BuildContext context) async {
    await showGlassMenu<void>(
      context: context,
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassSheetActionRow(
                leadingIcon: Icons.add_rounded,
                title: context.l.importBookTitle,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onImport();
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ContinueReadingCard extends StatelessWidget {
  final Book book;
  final CoverTones tones;
  final VoidCallback onTap;

  const _ContinueReadingCard({
    required this.book,
    required this.tones,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final percent = UiFormatters.progressPercent(book.progressFraction);
    final started = book.progressFraction > 0 || book.lastOpenedAt != null;
    final chapter = book.progressChapter?.trim();
    final hasChapter = chapter != null && chapter.isNotEmpty;
    final coverAccent = tok.dynamicAccent(
      book.coverPath != null && book.coverPath!.isNotEmpty ? tones : null,
    );

    return Pressable(
      onTap: onTap,
      pressedScale: 0.975,
      child: Glass(
        radius: Tok.cardRadius + 2,
        blur: 30,
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Transform.rotate(
              angle: still ? 0.0 : -0.028,
              child: SizedBox(
                width: 92,
                child: BookCover(
                  book: book,
                  borderRadius: Tok.coverRadius,
                  elevated: true,
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 138),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          started ? context.l.continueReading : context.l.startReading,
                          style: tok.microStyle.copyWith(
                            color: coverAccent,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          book.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: tok.groupTitleStyle.copyWith(fontSize: 17.5),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${UiFormatters.authorOrUnknown(context.l, book.author)} · ${UiFormatters.formatBadge(book.format)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tok.metaStyle,
                        ),
                        if (hasChapter) ...[
                          const SizedBox(height: 4),
                          Text(
                            chapter,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tok.microStyle.copyWith(color: tok.label2),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRSuperellipse(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: book.progressFraction.clamp(0.0, 1.0),
                              minHeight: 5,
                              backgroundColor: tok.fill.withValues(alpha: tok.dark ? 0.45 : 0.7),
                              valueColor: AlwaysStoppedAnimation<Color>(coverAccent),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          percent > 0 ? context.l.readPercent(percent) : context.l.notStarted,
                          style: tok.microStyle.copyWith(
                            color: tok.label2,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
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

class _RecentBookTile extends StatelessWidget {
  final Book book;
  final VoidCallback onTap;

  const _RecentBookTile({
    required this.book,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Pressable(
      onTap: onTap,
      pressedScale: 0.95,
      child: SizedBox(
        width: 102,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookCover(book: book, borderRadius: Tok.coverRadius),
            const SizedBox(height: 9),
            Text(
              book.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: tok.cardTitleStyle.copyWith(fontSize: 13.5, height: 1.3),
            ),
            const SizedBox(height: 2),
            Text(
              UiFormatters.progressLabel(context.l, book.progressFraction),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tok.microStyle.copyWith(color: tok.label3),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeErrorState extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const _HomeErrorState({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.l.loadLibraryFailed, style: tok.groupTitleStyle),
            const SizedBox(height: 8),
            Text(
              error.toString(),
              textAlign: TextAlign.center,
              style: tok.metaStyle.copyWith(color: tok.danger),
            ),
            const SizedBox(height: 16),
            Pressable(
              onTap: onRetry,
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
}
