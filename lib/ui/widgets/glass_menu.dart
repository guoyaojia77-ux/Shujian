import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';
import '../theme/tokens.dart';

/// 就地弹出的毛玻璃小菜单（作者 12-19 参考 ColorOS 便签：点「⋮」就在按钮旁边弹一小块，不用整块面板从底下升上来）。
///
/// 用来放几行动作（切换视图、置顶、删除……）；要填表、选很多项、读长文字的仍用 [showGlassBottomSheet]。
/// [builder] 和底部面板的一样写（里面用 `Navigator.of(ctx).pop()` 关），换这一个函数名就能从底部面板换成小菜单。
///
/// 位置：默认贴着用户刚点的地方（[TapOrigin] 记的最后一次抬手点）；能给出按钮的位置就传 [anchor]，更准。
/// 下面放得下就往下弹，放不下往上；点在屏幕右半边就右对齐、左半边左对齐，从那个角弹性长出来。
Future<T?> showGlassMenu<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Rect? anchor,
  double width = 248,
}) {
  final origin = anchor ?? TapOrigin.lastRect;
  return Navigator.of(context).push<T>(_GlassMenuRoute<T>(
    builder: builder,
    anchor: origin,
    width: width,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  ));
}

/// 记最后一次手指抬起的位置（全局），给就地菜单定位。启动时装一次（main）；没装或还没点过时菜单落在屏幕右上方。
abstract final class TapOrigin {
  static Offset? _last;
  static bool _installed = false;

  static void install() {
    if (_installed) return;
    _installed = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
      if (event is PointerUpEvent) _last = event.position;
    });
  }

  static Rect? get lastRect {
    final p = _last;
    return p == null ? null : Rect.fromCenter(center: p, width: 1, height: 1);
  }
}

class _GlassMenuRoute<T> extends PopupRoute<T> {
  _GlassMenuRoute({required this.builder, required this.anchor, required this.width, required this.barrierLabel});

  final WidgetBuilder builder;
  final Rect? anchor;
  final double width;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => const Color(0x14000000);

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => Fx.medium;

  @override
  Duration get reverseTransitionDuration => Fx.quick;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final t = Tok.of(context);
    final mq = MediaQuery.of(context);
    final screen = mq.size;
    const margin = 12.0;
    final a = anchor ?? Rect.fromLTWH(screen.width - margin - 24, mq.padding.top + 56, 1, 1);
    final rightSide = a.center.dx > screen.width / 2;
    final top = mq.padding.top + margin;
    final bottom = screen.height - math.max(mq.padding.bottom, mq.viewInsets.bottom) - margin;
    final below = bottom - a.bottom - 6;
    final above = a.top - 6 - top;
    final down = below >= 220 || below >= above;
    final maxH = math.max(120.0, (down ? below : above));
    final w = math.min(width, screen.width - margin * 2);
    final left = (rightSide ? a.center.dx + 20 - w : a.center.dx - 20).clamp(margin, screen.width - margin - w);
    final align = Alignment(rightSide ? 1 : -1, down ? -1 : 1);
    final still = Fx.reduceMotion(context);

    final menu = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH, maxWidth: w, minWidth: w),
      child: Glass(
        radius: 22,
        blur: 34,
        tint: t.glassSheetTint,
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(child: builder(context)),
        ),
      ),
    );

    return Stack(children: [
      Positioned(
        left: left,
        width: w,
        top: down ? a.bottom + 6 : null,
        bottom: down ? null : screen.height - a.top + 6,
        child: AnimatedBuilder(
          animation: animation,
          child: menu,
          builder: (context, child) {
            final reversing = animation.status == AnimationStatus.reverse;
            final v = animation.value;
            if (still) return Opacity(opacity: v, child: child);
            final s = reversing ? Fx.fluid.transform(v) : Fx.spring.transform(v);
            return Opacity(
              opacity: Curves.easeOut.transform(v.clamp(0.0, 1.0)),
              child: Transform.scale(scale: 0.55 + 0.45 * s, alignment: align, child: child),
            );
          },
        ),
      ),
    ]);
  }
}
