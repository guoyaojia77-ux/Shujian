import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../contracts/repositories.dart';
import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import '../widgets/book_cover.dart';
import '../widgets/circle_action_button.dart';
import '../widgets/empty_state_view.dart';
import '../widgets/error_dialog.dart';
import '../widgets/fluid_transition.dart';
import '../widgets/formatters.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/highlight_card.dart';
import '../widgets/stagger_in.dart';
import '../../l10n/l10n.dart';

/// 搜索页（视觉语言 v2）：
/// 毛玻璃搜索胶囊、结果分「书」与「便签」两组并错落淡入、全项使用 [Pressable] 与超椭圆圆角、质感空状态。
class SearchPage extends StatefulWidget {
  final bool showBackButton;

  const SearchPage({super.key, this.showBackButton = false});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  AppServices? _boundServices;
  StreamSubscription<Set<String>>? _libSub;
  StreamSubscription<Set<String>>? _notesSub;

  String _query = '';
  bool _searching = false;
  bool _hasCompletedSearch = false;
  Object? _error;
  List<Book> _matchedBooks = const [];
  List<NoteSummary> _matchedNotes = const [];
  int _requestSeq = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = AppScope.of(context);
    if (!identical(_boundServices, services)) {
      _libSub?.cancel();
      _notesSub?.cancel();
      _boundServices = services;
      _libSub = services.library.changes.listen((tables) {
        if (_query.isNotEmpty && tables.contains(Tables.books)) {
          _runSearch(_query);
        }
      });
      _notesSub = services.notes.changes.listen((tables) {
        if (_query.isNotEmpty &&
            (tables.contains(Tables.notes) || tables.contains(Tables.highlights))) {
          _runSearch(_query);
        }
      });
      if (_query.isNotEmpty) {
        _runSearch(_query);
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _libSub?.cancel();
    _notesSub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String raw) {
    final trimmed = raw.trim();
    _debounce?.cancel();
    if (trimmed.isEmpty) {
      setState(() {
        _query = '';
        _searching = false;
        _hasCompletedSearch = false;
        _error = null;
        _matchedBooks = const [];
        _matchedNotes = const [];
      });
      return;
    }
    setState(() {
      _query = trimmed;
      // 保留旧搜索结果直到新结果到达，避免每输入一个字就切回「加载中」导致整页闪跳。
      _searching = !_hasCompletedSearch;
    });
    _debounce = Timer(const Duration(milliseconds: 200), () => _runSearch(trimmed));
  }

  Future<void> _runSearch(String query) async {
    final seq = ++_requestSeq;
    final services = AppScope.of(context);
    try {
      final results = await Future.wait([
        services.library.books(),
        services.notes.notes(NoteQuery(search: query)),
      ]);
      if (!mounted || seq != _requestSeq) return;
      final allBooks = results[0] as List<Book>;
      final notes = results[1] as List<NoteSummary>;
      final qLower = query.toLowerCase();
      final books = allBooks.where((b) {
        return b.title.toLowerCase().contains(qLower) ||
            b.author.toLowerCase().contains(qLower);
      }).toList();

      setState(() {
        _matchedBooks = books;
        _matchedNotes = notes;
        _searching = false;
        _hasCompletedSearch = true;
        _error = null;
      });
    } catch (err, st) {
      if (!mounted || seq != _requestSeq) return;
      services.diagnostics.record(DiagLevel.error, 'search', context.l.searchFailed, error: err, stack: st);
      setState(() {
        _searching = false;
        _hasCompletedSearch = true;
        _error = err;
      });
    }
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

  Future<void> _openNote(NoteSummary summary) async {
    try {
      await AppScope.of(context).noteLauncher.openNote(context, summary.note.id);
    } catch (err) {
      if (mounted) {
        await showErrorSheet(context, source: context.l.errOpenNote, error: err);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final isTablet = MediaQuery.sizeOf(context).width >= Tok.tabletBreakpoint;
    final bottomPadding = isTablet || widget.showBackButton
        ? MediaQuery.of(context).padding.bottom + 24.0
        : MediaQuery.of(context).padding.bottom + Tok.navCapsuleHeight + Tok.navBottomMargin + 24;

    final body = ColoredBox(
      color: tok.bg,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isTablet && !widget.showBackButton)
              const SizedBox(height: 60),
            Padding(
              padding: const EdgeInsets.fromLTRB(Tok.pageInset, 14, Tok.pageInset, 12),
              child: Row(
                children: [
                  if (widget.showBackButton) ...[
                    CircleActionButton(
                      key: const ValueKey('search_back_btn'),
                      tooltip: context.l.back,
                      icon: Icons.arrow_back_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Text(context.l.search, style: tok.pageTitleStyle),
                ],
              ),
            ),
            if (isTablet && !widget.showBackButton)
              const Padding(
                padding: EdgeInsets.fromLTRB(Tok.pageInset, 0, Tok.pageInset, 12),
                child: SoftInsetDivider(indent: 0, verticalMargin: 0),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tok.pageInset),
              child: _SearchInputBar(
                controller: _controller,
                autofocus: widget.showBackButton,
                onChanged: _onQueryChanged,
                onSubmitted: (v) {
                  _debounce?.cancel();
                  final t = v.trim();
                  if (t.isNotEmpty) {
                    setState(() {
                      _query = t;
                      _searching = !_hasCompletedSearch;
                    });
                    _runSearch(t);
                  }
                },
                onClear: () {
                  _controller.clear();
                  _onQueryChanged('');
                },
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: AnimatedSwitcher(
                duration: Fx.reduceMotion(context) ? kReduceMotionFadeDuration : Fx.quick,
                switchInCurve: Fx.fluid,
                switchOutCurve: Fx.fluid,
                child: KeyedSubtree(
                  key: ValueKey<String>(
                    '${_query.isEmpty}_${_searching && !_hasCompletedSearch}_${_error != null}_${_hasCompletedSearch && _matchedBooks.isEmpty && _matchedNotes.isEmpty}',
                  ),
                  child: _buildResults(tok, bottomPadding),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (widget.showBackButton) {
      return Scaffold(backgroundColor: tok.bg, body: body);
    }
    return body;
  }

  Widget _buildResults(Tok tok, double bottomPadding) {
    if (_query.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomPadding * 0.5),
        child: EmptyStateView(
          art: EmptyArtKind.search,
          title: context.l.searchEmptyTitle,
          subtitle: context.l.searchEmptySubtitle,
        ),
      );
    }

    if (_searching && !_hasCompletedSearch) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(context.l.searchFailed, style: tok.groupTitleStyle),
              const SizedBox(height: 8),
              Text(_error.toString(), style: tok.metaStyle.copyWith(color: tok.danger)),
            ],
          ),
        ),
      );
    }

    if (_matchedBooks.isEmpty && _matchedNotes.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomPadding * 0.5),
        child: EmptyStateView(
          art: EmptyArtKind.search,
          title: context.l.noResults,
          subtitle: context.l.noResultsFor(_query),
        ),
      );
    }

    var staggerOrder = 0;

    return ListView(
      key: const PageStorageKey<String>('search_results_list'),
      padding: EdgeInsets.fromLTRB(Tok.pageInset, 4, Tok.pageInset, bottomPadding),
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      children: [
        if (_matchedBooks.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              context.l.booksSection(_matchedBooks.length),
              style: tok.metaStyle.copyWith(color: tok.label, fontWeight: FontWeight.w600),
            ),
          ),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: tok.cardTranslucent,
              shape: Tok.cardShape(),
              shadows: tok.cardShadow,
            ),
            child: ClipRSuperellipse(
              borderRadius: BorderRadius.circular(Tok.cardRadius),
              child: Column(
                children: [
                  for (var i = 0; i < _matchedBooks.length; i++) ...[
                    if (i > 0) const SoftInsetDivider(indent: 72, verticalMargin: 0),
                    StaggerIn(
                      index: staggerOrder++,
                      child: _BookSearchRow(
                        book: _matchedBooks[i],
                        query: _query,
                        onTap: () => _openBook(_matchedBooks[i]),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
        ],
        if (_matchedNotes.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              context.l.notesSection(_matchedNotes.length),
              style: tok.metaStyle.copyWith(color: tok.label, fontWeight: FontWeight.w600),
            ),
          ),
          for (var i = 0; i < _matchedNotes.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            StaggerIn(
              index: staggerOrder++,
              child: _buildNoteSearchItem(_matchedNotes[i], tok),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildNoteSearchItem(NoteSummary item, Tok tok) {
    if (item.note.kind == NoteKind.excerpt) {
      return ExcerptNoteCard(
        summary: item,
        highlightQuery: _query,
        showBookTitle: true,
        onTap: () => _openNote(item),
      );
    }

    return Pressable(
      onTap: () => _openNote(item),
      pressedScale: 0.975,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: tok.cardTranslucent,
          shape: Tok.cardShape(),
          shadows: tok.cardShadow,
        ),
        child: Padding(
          padding: const EdgeInsets.all(Tok.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                UiFormatters.highlightedSpan(
                  text: item.note.stickyTitle(context.l.untitledNote),
                  query: _query,
                  baseStyle: tok.cardTitleStyle,
                  tok: tok,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (item.preview.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text.rich(
                  UiFormatters.highlightedSpan(
                    text: item.preview,
                    query: _query,
                    baseStyle: tok.metaStyle,
                    tok: tok,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 8),
              Text(
                UiFormatters.formatDate(item.note.updatedAt),
                style: tok.microStyle.copyWith(color: tok.label3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchInputBar extends StatelessWidget {
  final TextEditingController controller;
  final bool autofocus;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  const _SearchInputBar({
    required this.controller,
    this.autofocus = false,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return SizedBox(
      height: 46,
      child: Glass(
        radius: 23,
        blur: 22,
        shadow: false,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Icon(Icons.search_rounded, size: 20, color: tok.label2),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('search_input_field'),
                controller: controller,
                autofocus: autofocus,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                textInputAction: TextInputAction.search,
                style: tok.bodyStyle.copyWith(fontSize: 15),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  hintText: context.l.searchHint,
                  hintStyle: tok.metaStyle.copyWith(fontSize: 15, color: tok.label3),
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                return FluidPresence(
                  visible: value.text.isNotEmpty,
                  duration: Fx.quick,
                  reverseDuration: Fx.quick,
                  beginScale: 0.5,
                  curve: Fx.spring,
                  reverseCurve: Fx.fluid,
                  child: Pressable(
                    onTap: onClear,
                    pressedScale: 0.90,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Icon(Icons.close_rounded, size: 18, color: tok.label2),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _BookSearchRow extends StatelessWidget {
  final Book book;
  final String query;
  final VoidCallback onTap;

  const _BookSearchRow({
    required this.book,
    required this.query,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Pressable(
      onTap: onTap,
      pressedScale: 0.98,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: BookCover(book: book, borderRadius: 7, showFormatBadge: false),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    UiFormatters.highlightedSpan(
                      text: book.title,
                      query: query,
                      baseStyle: tok.cardTitleStyle.copyWith(fontSize: 15),
                      tok: tok,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text.rich(
                    UiFormatters.highlightedSpan(
                      text: UiFormatters.authorOrUnknown(context.l, book.author),
                      query: query,
                      baseStyle: tok.metaStyle,
                      tok: tok,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              UiFormatters.progressLabel(context.l, book.progressFraction),
              style: tok.microStyle.copyWith(color: tok.label3),
            ),
          ],
        ),
      ),
    );
  }
}
