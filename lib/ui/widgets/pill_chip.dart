import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';
import '../theme/tokens.dart';
import 'fluid_transition.dart';

/// 视觉 v2 胶囊标签：
/// - 选中项使用家族墨色实心（[Tok.ink] + [Tok.onInk]）；
/// - 未选中项支持 [useGlass]（书库顶栏书架胶囊使用 [Glass]；嵌套在玻璃底栏内部时用半透明实底，不嵌套玻璃）；
/// - 选中与未选中切换走流体过渡（色彩、底面与文字平滑渐变，避免一跳就变）；
/// - 全程使用 [Pressable] 按压回弹与超椭圆圆角（[Fx.squircle]）。
class PillChip extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? icon;
  final int? count;
  final bool compact;
  final bool useGlass;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const PillChip({
    super.key,
    required this.label,
    this.selected = false,
    this.icon,
    this.count,
    this.compact = false,
    this.useGlass = false,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final duration = still ? kReduceMotionFadeDuration : Fx.quick;
    final height = compact ? 34.0 : Tok.chipHeight;
    final radius = height / 2;
    final hPad = compact ? 10.0 : 14.0;

    final textColor = selected ? tok.onInk : tok.label;
    final iconColor = selected ? tok.onInk : tok.label2;
    final countColor = selected ? tok.onInk.withValues(alpha: 0.72) : tok.label2;

    final content = SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: compact ? 13.5 : 15, color: iconColor),
              SizedBox(width: compact ? 4 : 6),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: AnimatedDefaultTextStyle(
                duration: duration,
                curve: Fx.fluid,
                style: TextStyle(
                  fontSize: compact ? 13 : 13.5,
                  fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                  color: textColor,
                  locale: Tok.of(context).hanLocale,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 5),
              AnimatedDefaultTextStyle(
                duration: duration,
                curve: Fx.fluid,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: countColor,
                ),
                child: Text('$count'),
              ),
            ],
          ],
        ),
      ),
    );

    final Widget surface;
    if (useGlass) {
      surface = Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: duration,
              switchInCurve: Fx.fluid,
              switchOutCurve: Fx.fluid,
              layoutBuilder: (currentChild, previousChildren) => Stack(
                fit: StackFit.expand,
                children: [
                  ...previousChildren,
                  if (currentChild != null) currentChild,
                ],
              ),
              child: selected
                  ? DecoratedBox(
                      key: const ValueKey<bool>(true),
                      decoration: ShapeDecoration(
                        color: tok.ink,
                        shape: Fx.squircle(radius),
                        shadows: [
                          BoxShadow(
                            color: tok.shadow.withValues(alpha: tok.dark ? 0.30 : 0.14),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const SizedBox.expand(),
                    )
                  : Glass(
                      key: const ValueKey<bool>(false),
                      radius: radius,
                      blur: 20,
                      shadow: false,
                      child: const SizedBox.expand(),
                    ),
            ),
          ),
          content,
        ],
      );
    } else {
      surface = AnimatedContainer(
        duration: duration,
        curve: Fx.fluid,
        decoration: ShapeDecoration(
          color: selected ? tok.ink : tok.fill2.withValues(alpha: tok.dark ? 0.72 : 0.90),
          shape: Fx.squircle(
            radius,
            side: selected
                ? BorderSide.none
                : BorderSide(
                    color: tok.sep.withValues(alpha: tok.dark ? 0.12 : 0.06),
                    width: 0.75,
                  ),
          ),
          shadows: selected
              ? [
                  BoxShadow(
                    color: tok.shadow.withValues(alpha: tok.dark ? 0.30 : 0.14),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : const [],
        ),
        child: content,
      );
    }

    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: 0.95,
      child: surface,
    );
  }
}
