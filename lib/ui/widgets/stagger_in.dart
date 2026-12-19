import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';
import 'swipe_motion.dart';

/// 列表首次出现时的逐项错落淡入：每项间隔 35ms，最多错开前 12 项。
///
/// 使用 [TweenAnimationBuilder] 与 [Interval] 驱动，不创建任何独立 [Timer]，
/// 组件销毁或测试结束时不会残留挂起的计时器；系统开启「减少动态效果」时立即直接呈现。
class StaggerIn extends StatelessWidget {
  static const int maxStaggeredItems = 12;
  static const int stepMs = 35;
  static const int baseDurationMs = 280;

  final int index;
  final Widget child;
  final double offsetY;

  /// 为 false 时跳过入场位移动画（列表滚动回收或数据刷新时设为 false，避免反复跳动）。
  final bool animate;

  const StaggerIn({
    super.key,
    required this.index,
    required this.child,
    this.offsetY = 12.0,
    this.animate = true,
  });

  @override
  Widget build(BuildContext context) {
    if (Fx.reduceMotion(context)) return child;
    // 进场错落之外，左右滑切页时也按高度错落跟手（卡片统一从这里接上，页面不用各自处理）
    return SwipeFollow(child: _entrance(context));
  }

  Widget _entrance(BuildContext context) {
    if (!animate || index >= maxStaggeredItems) {
      return child;
    }
    final clampedIndex = index < 0 ? 0 : index;
    final delayMs = clampedIndex * stepMs;
    final totalMs = baseDurationMs + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(delayMs / totalMs, 1.0, curve: Fx.fluid),
      builder: (_, v, c) {
        final t = v.clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * offsetY),
            child: c,
          ),
        );
      },
      child: child,
    );
  }
}
