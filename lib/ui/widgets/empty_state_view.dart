import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';

enum EmptyArtKind { books, notes, notebooks, search }

/// 视觉 v2 空状态组件：用叠放玻璃卡片 / 封面剪影等质感元素配合有温度的文案，不再只放一句灰字。
class EmptyStateView extends StatelessWidget {
  final EmptyArtKind art;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  const EmptyStateView({
    super.key,
    required this.art,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _EmptyArtwork(art: art, still: still),
            const SizedBox(height: 22),
            Text(
              title,
              textAlign: TextAlign.center,
              style: tok.groupTitleStyle.copyWith(fontSize: 19),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: tok.metaStyle.copyWith(height: 1.55, color: tok.label2),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 24),
              Pressable(
                onTap: onAction,
                pressedScale: 0.95,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tok.ink,
                    shape: Fx.squircle(22),
                    shadows: tok.cardShadow,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (actionIcon != null) ...[
                          Icon(actionIcon, size: 18, color: tok.onInk),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          actionLabel!,
                          style: tok.actionStyle.copyWith(color: tok.onInk),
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
    );
  }
}

class _EmptyArtwork extends StatelessWidget {
  final EmptyArtKind art;
  final bool still;

  const _EmptyArtwork({required this.art, required this.still});

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final tiltLeft = still ? 0.0 : -0.11;
    final tiltRight = still ? 0.0 : 0.09;

    return SizedBox(
      width: 140,
      height: 112,
      child: Stack(
        alignment: Alignment.center,
        children: switch (art) {
          EmptyArtKind.books => _buildBookSilhouettes(tok, tiltLeft, tiltRight),
          EmptyArtKind.notes => _buildNoteCards(tok, tiltLeft, tiltRight),
          EmptyArtKind.notebooks => _buildNotebookLayers(tok, tiltLeft, tiltRight),
          EmptyArtKind.search => _buildSearchGlass(tok, tiltLeft, tiltRight),
        },
      ),
    );
  }

  List<Widget> _buildBookSilhouettes(Tok tok, double tiltLeft, double tiltRight) {
    final backA = tok.folderBack;
    final backB = Color.lerp(tok.fill, tok.accent, tok.dark ? 0.16 : 0.10)!;
    return [
      Positioned(
        left: 22,
        top: 16,
        child: Transform.rotate(
          angle: tiltLeft,
          child: Container(
            width: 52,
            height: 74,
            decoration: ShapeDecoration(
              color: backA,
              shape: Fx.squircle(11),
            ),
          ),
        ),
      ),
      Positioned(
        right: 20,
        top: 18,
        child: Transform.rotate(
          angle: tiltRight,
          child: Container(
            width: 52,
            height: 74,
            decoration: ShapeDecoration(
              color: backB,
              shape: Fx.squircle(11),
            ),
          ),
        ),
      ),
      Glass(
        radius: 14,
        blur: 20,
        child: SizedBox(
          width: 64,
          height: 88,
          child: Stack(
            children: [
              // 书脊细线
              Positioned(
                left: 11,
                top: 0,
                bottom: 0,
                child: Container(width: 1, color: tok.sep),
              ),
              // 朱砂小书签
              Positioned(
                right: 12,
                top: 0,
                child: Container(
                  width: 9,
                  height: 22,
                  decoration: BoxDecoration(
                    color: tok.accent,
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(3)),
                  ),
                ),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(left: 6, top: 8),
                  child: Icon(Icons.auto_stories_outlined, size: 24, color: tok.label2),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildNoteCards(Tok tok, double tiltLeft, double tiltRight) {
    final backCard = tok.folderBack;
    return [
      Positioned(
        top: 12,
        child: Transform.rotate(
          angle: tiltRight * 0.9,
          child: Container(
            width: 92,
            height: 68,
            decoration: ShapeDecoration(
              color: backCard,
              shape: Fx.squircle(18),
            ),
          ),
        ),
      ),
      Transform.rotate(
        angle: tiltLeft * 0.45,
        child: Glass(
          radius: 20,
          blur: 20,
          child: SizedBox(
            width: 102,
            height: 76,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 3,
                        height: 16,
                        decoration: ShapeDecoration(
                          color: Tok.highlightYellow,
                          shape: Fx.squircle(1.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          height: 6,
                          decoration: ShapeDecoration(
                            color: tok.label3.withValues(alpha: 0.45),
                            shape: Fx.squircle(3),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: tok.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: 66,
                    height: 5,
                    decoration: ShapeDecoration(
                      color: tok.label3.withValues(alpha: 0.32),
                      shape: Fx.squircle(2.5),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Container(
                    width: 48,
                    height: 5,
                    decoration: ShapeDecoration(
                      color: tok.label3.withValues(alpha: 0.22),
                      shape: Fx.squircle(2.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildNotebookLayers(Tok tok, double tiltLeft, double tiltRight) {
    return [
      Positioned(
        top: 12,
        left: 24,
        child: Container(
          width: 44,
          height: 18,
          decoration: ShapeDecoration(
            gradient: LinearGradient(
              colors: [Tok.folderOrange, tok.folderGradientEnd(FolderColor.orange)],
            ),
            shape: Fx.squircle(8),
          ),
        ),
      ),
      Positioned(
        top: 22,
        child: Transform.rotate(
          angle: tiltLeft * 0.3,
          child: Glass(
            radius: 20,
            blur: 20,
            child: SizedBox(
              width: 104,
              height: 74,
              child: Center(
                child: Icon(Icons.folder_outlined, size: 28, color: tok.label2),
              ),
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildSearchGlass(Tok tok, double tiltLeft, double tiltRight) {
    final halo = tok.folderBack;
    return [
      Positioned(
        left: 20,
        top: 18,
        child: Transform.rotate(
          angle: tiltLeft * 0.7,
          child: Container(
            width: 58,
            height: 68,
            decoration: ShapeDecoration(
              color: halo,
              shape: Fx.squircle(16),
            ),
          ),
        ),
      ),
      Positioned(
        right: 22,
        bottom: 14,
        child: Transform.rotate(
          angle: math.max(tiltRight * 0.7, 0),
          child: Container(
            width: 58,
            height: 56,
            decoration: ShapeDecoration(
              color: tok.accent.withValues(alpha: tok.dark ? 0.24 : 0.14),
              shape: Fx.squircle(16),
            ),
          ),
        ),
      ),
      Glass(
        radius: 28,
        blur: 22,
        child: SizedBox(
          width: 64,
          height: 64,
          child: Icon(Icons.search_rounded, size: 28, color: tok.label2),
        ),
      ),
    ];
  }
}
