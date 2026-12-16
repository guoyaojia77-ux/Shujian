// 书笺 · 视觉底座 v2（docs/design/视觉语言-v2.md）
//
// 界面层（lib/ui）和阅读页（lib/reader）共用的「质感」原件：玻璃、超椭圆圆角、按压回弹、
// 流动背景。所有页面只从这里取效果，不各自手搓 BackdropFilter / 动画参数，保证一套手感。
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 动效与形状的统一参数。
abstract final class Fx {
  /// 连续曲率圆角（超椭圆），比普通圆角更像苹果的「圆润」，不是生硬的四分之一圆。
  // 返回具体类型（OutlinedBorder 子类），按钮的 shape 等参数可以直接用
  static RoundedSuperellipseBorder squircle(double r, {BorderSide side = BorderSide.none}) =>
      RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(r), side: side);

  /// 弹性曲线：轻微回弹，用于出现、按压回弹、指示器滑动。
  static const Curve spring = Curves.easeOutBack;

  /// 流体曲线：无回弹，用于展开收起、页面过渡。
  static const Curve fluid = Cubic(.22, 1, .36, 1);

  static const Duration quick = Duration(milliseconds: 180);
  static const Duration medium = Duration(milliseconds: 320);
  static const Duration slow = Duration(milliseconds: 520);

  /// 系统开了「减少动态效果」时一律不动。
  static bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// 毛玻璃面：底栏胶囊、浮动按钮、菜单、面板都用它。
/// 构成：背景模糊 + 半透明底色 + 顶亮底暗的一像素描边（像玻璃边缘的反光）+ 柔和投影。
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;

  /// 底色；不给就按明暗取默认（浅：白 62%，深：#1C1D21 58%）。
  final Color? tint;
  final double blur;
  final bool shadow;
  const Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding,
    this.tint,
    this.blur = 28,
    this.shadow = true,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = tint ?? (dark ? const Color(0x941C1D21) : const Color(0x9EFFFFFF));
    final shape = Fx.squircle(radius);
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .45 : .10),
                  blurRadius: 30,
                  offset: const Offset(0, 12),
                ),
              ]
            : null,
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: CustomPaint(
            foregroundPainter: _RimPainter(radius: radius, dark: dark),
            child: ColoredBox(
              color: fill,
              child: padding == null ? child : Padding(padding: padding!, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// 玻璃边缘的反光：上沿亮、下沿几乎透明的渐变描边。
class _RimPainter extends CustomPainter {
  final double radius;
  final bool dark;
  _RimPainter({required this.radius, required this.dark});
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? [Colors.white.withValues(alpha: .22), Colors.white.withValues(alpha: .04)]
            : [Colors.white.withValues(alpha: .95), Colors.white.withValues(alpha: .25)],
      ).createShader(rect);
    canvas.drawRSuperellipse(
      RSuperellipse.fromRectAndRadius(rect.deflate(.5), Radius.circular(radius)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius || old.dark != dark;
}

/// 按压回弹：按下缩到 0.96，松手弹回；替代 Material 的灰色水波纹（「AI 味」来源之一）。
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final bool haptic;
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = .96,
    this.haptic = true,
  });
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool down = false;
  void _set(bool v) {
    if (down != v) setState(() => down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final still = Fx.reduceMotion(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _set(false);
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: down && !still ? widget.pressedScale : 1,
        duration: down ? const Duration(milliseconds: 90) : Fx.medium,
        curve: down ? Curves.easeOut : Fx.spring,
        child: widget.child,
      ),
    );
  }
}

/// 流动背景：几团大而虚的色光缓慢漂移，颜色取自当前内容（例如正在读的书的封面）。
/// 放在页面最底层；上面的内容用 [Glass] 时就能透出颜色的流动。
class AmbientBackdrop extends StatefulWidget {
  final List<Color> colors; // 2–3 个
  final Color base;
  final Widget? child;
  const AmbientBackdrop({super.key, required this.colors, required this.base, this.child});
  @override
  State<AmbientBackdrop> createState() => _AmbientBackdropState();
}

class _AmbientBackdropState extends State<AmbientBackdrop> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 24));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Fx.reduceMotion(context)) {
      c.stop();
    } else if (!c.isAnimating) {
      c.repeat();
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      ColoredBox(color: widget.base),
      // 颜色切换时淡入淡出，而不是一跳
      TweenAnimationBuilder<double>(
        key: ValueKey(widget.colors.map((c) => c.toARGB32()).join(',')),
        tween: Tween(begin: 0, end: 1),
        duration: Fx.slow,
        builder: (_, fade, _) => Opacity(
          opacity: fade,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: c,
              builder: (_, _) => CustomPaint(painter: _BlobPainter(widget.colors, c.value)),
            ),
          ),
        ),
      ),
      if (widget.child != null) widget.child!,
    ]);
  }
}

class _BlobPainter extends CustomPainter {
  final List<Color> colors;
  final double t;
  _BlobPainter(this.colors, this.t);
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    for (var i = 0; i < colors.length; i++) {
      final phase = t * 2 * math.pi + i * 2.1;
      final center = Offset(
        w * (.25 + .5 * ((i * .37) % 1) + .12 * math.sin(phase)),
        h * (.18 + .28 * i + .06 * math.cos(phase * .8)),
      );
      final r = w * (.65 + .1 * math.sin(phase * .6));
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(colors: [
            colors[i].withValues(alpha: .55),
            colors[i].withValues(alpha: 0),
          ]).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(_BlobPainter old) => old.t != t || old.colors != colors;
}
