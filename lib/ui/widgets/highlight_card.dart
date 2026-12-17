import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import 'formatters.dart';
import '../../l10n/l10n.dart';

/// 朱砂红「有笔记」小圆点记号（家族自有记号，仅用于标识该书摘写过笔记）。
class HasNoteDot extends StatelessWidget {
  final double size;
  const HasNoteDot({super.key, this.size = 6.5});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l.hasNote,
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          color: Tok.cinnabar,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// 书摘详情页的原文卡片：
/// - 左边 3px 高亮色竖线 + 超椭圆微暖底 + 宋体 + 书摘色（与笔记正文区分）；
/// - 整块卡片可点击（带 [Pressable] 按压回弹）直接回到原文；右下角带「↗ 原文」小角标（箭头是图标，不是字符）；
/// - 原书已删除时卡片不可点、无跳转角标并弱化显示「书已删除」。
class ExcerptQuoteBlock extends StatelessWidget {
  final Highlight highlight;
  final String? sourceHeader;
  final bool bookDeleted;
  final VoidCallback? onTap;

  const ExcerptQuoteBlock({
    super.key,
    required this.highlight,
    this.sourceHeader,
    this.bookDeleted = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final barColor = bookDeleted ? tok.label3 : tok.highlightColor(highlight.color);
    final clickable = onTap != null && !bookDeleted;

    final card = DecoratedBox(
      decoration: ShapeDecoration(
        color: tok.excerptBg,
        shape: Fx.squircle(
          Tok.cardRadius - 4,
          side: BorderSide(
            color: tok.sep.withValues(alpha: tok.dark ? 0.16 : 0.08),
            width: 0.75,
          ),
        ),
        shadows: clickable ? tok.cardShadow : null,
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(Tok.cardRadius - 4),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (sourceHeader != null && sourceHeader!.isNotEmpty) ...[
                Row(
                  children: [
                    Icon(
                      bookDeleted ? Icons.menu_book_outlined : Icons.menu_book_rounded,
                      size: 14,
                      color: bookDeleted ? tok.label3 : tok.label2,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        sourceHeader!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tok.microStyle.copyWith(
                          fontSize: 12.5,
                          color: bookDeleted ? tok.label3 : tok.label2,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: Tok.highlightBarWidth,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      decoration: ShapeDecoration(
                        color: barColor,
                        shape: Fx.squircle(1.5),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        highlight.text,
                        style: tok.excerptStyle,
                      ),
                    ),
                  ],
                ),
              ),
              if (clickable) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: tok.accent.withValues(alpha: tok.dark ? 0.16 : 0.10),
                      shape: Fx.squircle(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      // 箭头用图标画，不用「↗」字符：ColorOS 等系统字体会把它渲染成彩色 emoji，和家族风格不搭
                      child: Row(
                        key: const ValueKey('excerpt_jump_badge'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.north_east_rounded, size: 12, color: tok.accent),
                          const SizedBox(width: 3),
                          Text(
                            context.l.originalText,
                            style: tok.microStyle.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: tok.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (!clickable) {
      return KeyedSubtree(
        key: const ValueKey('excerpt_quote_card'),
        child: card,
      );
    }

    return Pressable(
      key: const ValueKey('excerpt_quote_card'),
      onTap: onTap,
      pressedScale: 0.975,
      child: card,
    );
  }
}

/// 书摘列表卡片（用于搜索结果等）。
///
/// 视觉语言 v2：超椭圆实底半透明卡 + [Pressable] 按压回弹 + 左侧高亮色竖线 + 右上朱砂点。
class ExcerptNoteCard extends StatelessWidget {
  final NoteSummary summary;
  final String? highlightQuery;
  final bool showBookTitle;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const ExcerptNoteCard({
    super.key,
    required this.summary,
    this.highlightQuery,
    this.showBookTitle = false,
    this.selectionMode = false,
    this.selected = false,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final hl = summary.highlight;
    final barColor = hl != null ? tok.highlightColor(hl.color) : tok.fill;
    final hasNote = summary.note.body.trim().isNotEmpty;
    final query = highlightQuery ?? '';
    final quoteText = hl?.text ?? '';
    final notePreview = summary.preview.isNotEmpty ? summary.preview : summary.note.textBody.trim();

    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: 0.975,
      child: AnimatedContainer(
        duration: still ? Duration.zero : Fx.quick,
        curve: Fx.fluid,
        decoration: ShapeDecoration(
          color: selected ? tok.fill2 : tok.cardTranslucent,
          shape: Fx.squircle(
            Tok.cardRadius,
            side: BorderSide(
              color: selected ? tok.accent.withValues(alpha: 0.5) : tok.sep.withValues(alpha: tok.dark ? 0.14 : 0.06),
              width: selected ? 1.25 : 0.75,
            ),
          ),
          shadows: tok.cardShadow,
        ),
        padding: const EdgeInsets.all(Tok.cardPadding),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (selectionMode) ...[
                Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2, right: 12),
                    child: Icon(
                      selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: selected ? tok.accent : tok.label3,
                    ),
                  ),
                ),
              ],
              Container(
                width: Tok.highlightBarWidth,
                decoration: ShapeDecoration(
                  color: barColor,
                  shape: Fx.squircle(1.5),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text.rich(
                            UiFormatters.highlightedSpan(
                              text: quoteText,
                              query: query,
                              baseStyle: tok.excerptStyle.copyWith(fontSize: 15, height: 1.55),
                              tok: tok,
                            ),
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (hasNote) ...[
                          const SizedBox(width: 8),
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: HasNoteDot(),
                          ),
                        ],
                      ],
                    ),
                    if (hasNote) ...[
                      const SizedBox(height: 10),
                      Text.rich(
                        UiFormatters.highlightedSpan(
                          text: notePreview,
                          query: query,
                          baseStyle: tok.bodyStyle.copyWith(fontSize: 14.5, height: 1.5),
                          tok: tok,
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 10),
                    _ExcerptMetaRow(
                      summary: summary,
                      showBookTitle: showBookTitle,
                      query: query,
                      tok: tok,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExcerptMetaRow extends StatelessWidget {
  final NoteSummary summary;
  final bool showBookTitle;
  final String query;
  final Tok tok;

  const _ExcerptMetaRow({
    required this.summary,
    required this.showBookTitle,
    required this.query,
    required this.tok,
  });

  @override
  Widget build(BuildContext context) {
    final hl = summary.highlight;
    final parts = <String>[];
    if (showBookTitle && summary.bookTitle != null && summary.bookTitle!.isNotEmpty) {
      parts.add(context.l.bookTitleQuoted(summary.bookTitle!));
    }
    if (hl != null && hl.chapter.trim().isNotEmpty) {
      parts.add(hl.chapter.trim());
    }
    if (hl != null) {
      parts.add('${UiFormatters.progressPercent(hl.fraction)}%');
    }
    if (summary.bookDeleted) {
      parts.add(context.l.bookDeleted);
    }
    parts.add(UiFormatters.formatDate(summary.note.updatedAt));
    final text = parts.join(' · ');

    return Text.rich(
      UiFormatters.highlightedSpan(
        text: text,
        query: query,
        baseStyle: tok.metaStyle.copyWith(fontSize: 12),
        tok: tok,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
