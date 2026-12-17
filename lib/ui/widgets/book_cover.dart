import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import 'formatters.dart';

/// 书籍封面组件（视觉语言 v2 + 任务书 09 防跳动）：
/// - 统一 10 号连续曲率超椭圆圆角（[ClipRSuperellipse] + [Fx.squircle]），带层次投影；
/// - 缓存存在性检查并启用 `gaplessPlayback` 与解码前固定 2:3 占位，避免滚动/重建时封面闪烁或高度跳动；
/// - 默认 [preserveAspectRatio] 为 false：按 2:3 比例渲染（用于主页、搜索、小缩略图）；
/// - 当 [preserveAspectRatio] 为 true（书库网格照 Apple Books）：
///   有真实封面图时按原图比例显示并底边对齐、不裁切；无封面时画 2:3 低饱和书脊占位封面同样底边对齐。
class BookCover extends StatelessWidget {
  static final Set<String> _verifiedExistingFiles = {};

  static bool _fileExistsCached(String? path) {
    if (path == null || path.isEmpty) return false;
    if (_verifiedExistingFiles.contains(path)) return true;
    final exists = File(path).existsSync();
    if (exists) {
      if (_verifiedExistingFiles.length > 256) {
        _verifiedExistingFiles.clear();
      }
      _verifiedExistingFiles.add(path);
    }
    return exists;
  }

  static void _evictFileCache(String path) {
    _verifiedExistingFiles.remove(path);
  }

  final Book book;
  final double borderRadius;
  final bool showFormatBadge;
  final bool preserveAspectRatio;
  final bool elevated;

  const BookCover({
    super.key,
    required this.book,
    this.borderRadius = Tok.coverRadius,
    this.showFormatBadge = true,
    this.preserveAspectRatio = false,
    this.elevated = false,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final path = book.coverPath;
    final hasFile = _fileExistsCached(path);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final placeholder = _PlaceholderCover(
      title: book.title,
      author: book.author,
      formatBadge: showFormatBadge ? UiFormatters.formatBadge(book.format) : null,
      tok: tok,
    );

    if (preserveAspectRatio) {
      if (hasFile) {
        return Align(
          alignment: Alignment.bottomCenter,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final decodeW = constraints.maxWidth.isFinite && constraints.maxWidth > 0
                  ? (constraints.maxWidth * dpr).round().clamp(120, 640)
                  : null;
              return DecoratedBox(
                decoration: ShapeDecoration(
                  shape: Fx.squircle(borderRadius),
                  shadows: _coverShadows(tok, elevated: elevated),
                ),
                child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(borderRadius),
                  child: Image.file(
                    File(path!),
                    fit: BoxFit.contain,
                    alignment: Alignment.bottomCenter,
                    gaplessPlayback: true,
                    cacheWidth: decodeW,
                    frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                      if (wasSynchronouslyLoaded || frame != null) {
                        return child;
                      }
                      return AspectRatio(aspectRatio: 2 / 3, child: placeholder);
                    },
                    errorBuilder: (_, _, _) {
                      _evictFileCache(path);
                      return AspectRatio(aspectRatio: 2 / 3, child: placeholder);
                    },
                  ),
                ),
              );
            },
          ),
        );
      }
      return Align(
        alignment: Alignment.bottomCenter,
        child: AspectRatio(
          aspectRatio: 2 / 3,
          child: _FramedCoverBox(
            borderRadius: borderRadius,
            tok: tok,
            elevated: elevated,
            child: placeholder,
          ),
        ),
      );
    }

    return AspectRatio(
      aspectRatio: 2 / 3,
      child: _FramedCoverBox(
        borderRadius: borderRadius,
        tok: tok,
        elevated: elevated,
        child: hasFile
            ? LayoutBuilder(
                builder: (context, constraints) {
                  final decodeW = constraints.maxWidth.isFinite && constraints.maxWidth > 0
                      ? (constraints.maxWidth * dpr).round().clamp(96, 560)
                      : null;
                  return Image.file(
                    File(path!),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    cacheWidth: decodeW,
                    frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                      if (wasSynchronouslyLoaded || frame != null) {
                        return child;
                      }
                      return placeholder;
                    },
                    errorBuilder: (_, _, _) {
                      _evictFileCache(path);
                      return placeholder;
                    },
                  );
                },
              )
            : placeholder,
      ),
    );
  }

  static List<BoxShadow> _coverShadows(Tok tok, {required bool elevated}) {
    if (elevated) {
      return [
        BoxShadow(
          color: tok.shadow.withValues(alpha: tok.dark ? 0.55 : 0.24),
          blurRadius: 22,
          offset: const Offset(0, 10),
        ),
        BoxShadow(
          color: tok.shadow.withValues(alpha: tok.dark ? 0.28 : 0.10),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ];
    }
    return [
      BoxShadow(
        color: tok.shadow.withValues(alpha: tok.dark ? 0.40 : 0.15),
        blurRadius: 14,
        offset: const Offset(0, 5),
      ),
    ];
  }
}

/// 轻量封面缩略图（用于笔记库网格/手风琴组头等只有书名和 coverPath 的场景），统一超椭圆圆角。
class CoverThumb extends StatelessWidget {
  final String title;
  final String? coverPath;
  final double borderRadius;
  final bool dimmed;

  const CoverThumb({
    super.key,
    required this.title,
    this.coverPath,
    this.borderRadius = 8.0,
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final path = coverPath;
    final hasFile = BookCover._fileExistsCached(path);
    final placeholder = _PlaceholderCover(
      title: title,
      author: '',
      formatBadge: null,
      tok: tok,
    );

    Widget content = DecoratedBox(
      decoration: ShapeDecoration(
        shape: Fx.squircle(borderRadius),
        shadows: [
          BoxShadow(
            color: tok.shadow.withValues(alpha: tok.dark ? 0.34 : 0.14),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(borderRadius),
        child: hasFile
            ? Image.file(
                File(path!),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                cacheWidth: 240,
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded || frame != null) {
                    return child;
                  }
                  return placeholder;
                },
                errorBuilder: (_, _, _) {
                  BookCover._evictFileCache(path);
                  return placeholder;
                },
              )
            : placeholder,
      ),
    );

    if (dimmed) {
      content = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0, 0, 0, 0.65, 0,
        ]),
        child: content,
      );
    }

    return content;
  }
}

class _FramedCoverBox extends StatelessWidget {
  final double borderRadius;
  final Tok tok;
  final bool elevated;
  final Widget child;

  const _FramedCoverBox({
    required this.borderRadius,
    required this.tok,
    this.elevated = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: Fx.squircle(borderRadius),
        shadows: BookCover._coverShadows(tok, elevated: elevated),
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(borderRadius),
        child: child,
      ),
    );
  }
}

class _PlaceholderCover extends StatelessWidget {
  final String title;
  final String author;
  final String? formatBadge;
  final Tok tok;

  const _PlaceholderCover({
    required this.title,
    required this.author,
    required this.formatBadge,
    required this.tok,
  });

  @override
  Widget build(BuildContext context) {
    final baseColor = tok.coverColorForTitle(title);
    final darker = Color.lerp(baseColor, tok.shadow, 0.18) ?? baseColor;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final micro = w < 44 || h < 64;
        final compact = w < 90 || h < 138;
        final showAuthor = !compact && h >= 144 && author.trim().isNotEmpty;
        final showBadge = !compact && h >= 120 && formatBadge != null;

        final spineWidth = micro ? 3.0 : (compact ? 6.0 : 10.0);
        final padL = micro ? 5.0 : (compact ? 10.0 : 15.0);
        final padR = micro ? 3.0 : (compact ? 6.0 : 10.0);
        final padV = micro ? 4.0 : (compact ? 8.0 : 12.0);
        final titleFontSize = micro ? 8.5 : (compact ? 11.0 : 13.0);

        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [baseColor, darker],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 左侧书脊压痕线
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: spineWidth,
                child: const DecoratedBox(
                  decoration: BoxDecoration(color: Tok.coverSpineShade),
                ),
              ),
              Positioned(
                left: spineWidth,
                top: 0,
                bottom: 0,
                width: 1,
                child: const DecoratedBox(
                  decoration: BoxDecoration(color: Tok.coverSpineHighlight),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(padL, padV, padR, padV),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Text(
                          title,
                          maxLines: micro ? 2 : (compact ? 3 : 4),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: Tok.serifFamily,
                            fontSize: titleFontSize,
                            fontWeight: FontWeight.w500,
                            color: Tok.coverInk,
                            height: 1.28,
                            locale: Tok.of(context).hanLocale,
                          ),
                        ),
                      ),
                    ),
                    if (showAuthor)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 2),
                        child: Text(
                          author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w400,
                            color: Tok.coverInkMuted,
                            height: 1.25,
                            locale: Tok.of(context).hanLocale,
                          ),
                        ),
                      ),
                    if (showBadge)
                      Text(
                        formatBadge!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.6,
                          color: Tok.coverInkMuted,
                          height: 1.2,
                        ),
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
}
