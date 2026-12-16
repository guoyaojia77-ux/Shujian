import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';
import '../theme/tokens.dart';

/// 顶部圆形毛玻璃小按钮（视觉语言 v2：使用 [Glass] + [Pressable] 回弹与触感）。
class CircleActionButton extends StatelessWidget {
  final IconData icon;
  final String? tooltip;
  final bool active;
  final double size;
  final double iconSize;
  final VoidCallback? onTap;

  const CircleActionButton({
    super.key,
    required this.icon,
    this.tooltip,
    this.active = false,
    this.size = Tok.circleBtnSize,
    this.iconSize = 20,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final button = Pressable(
      onTap: onTap,
      pressedScale: 0.90,
      child: Glass(
        radius: size / 2,
        blur: 24,
        tint: active ? tok.glassPillActiveFill : null,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(
            icon,
            size: iconSize,
            color: onTap == null
                ? tok.label3
                : active
                    ? tok.accent
                    : tok.label,
          ),
        ),
      ),
    );

    if (tooltip == null || tooltip!.isEmpty) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}
