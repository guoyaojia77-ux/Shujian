import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';

/// 系统开启「减少动态效果」时使用的轻量淡入淡出时长（不模糊、不缩放）。
const Duration kReduceMotionFadeDuration = Duration(milliseconds: 120);

/// 主模块页切换容器（主页 / 书库 / 便签 / iPad 搜索）：
/// - 保留各页 `State`（经由每页独立的 [GlobalKey] 复用元素，不重载、不丢滚动位置）；
/// - 切换时仅对「离开页」与「进入页」施加模糊（0 ↔ 12）、淡入淡出与轻微缩放（1.0 ↔ 0.98），
///   曲线 [Fx.fluid]、时长 [Fx.medium]（320ms）；
/// - 切换结束后立即移除 [ImageFiltered]、[Opacity] 与 [Transform]，绝不常驻模糊滤镜；
/// - 系统开启「减少动态效果」（[Fx.reduceMotion]）时不创建 [ImageFiltered]、不缩放，
///   仅执行 120ms 纯淡入淡出；
/// - 离屏页通过 [Offstage] 与 [TickerMode] 暂停渲染与动画，省电且不阻塞测试。
class FluidPageTransitionStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  final double maxBlurSigma;
  final double minScale;
  final Duration duration;

  const FluidPageTransitionStack({
    super.key,
    required this.index,
    required this.children,
    this.maxBlurSigma = 12.0,
    this.minScale = 0.98,
    this.duration = Fx.medium,
  });

  @override
  State<FluidPageTransitionStack> createState() => _FluidPageTransitionStackState();
}

class _FluidPageTransitionStackState extends State<FluidPageTransitionStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late List<GlobalKey> _slotKeys;
  late int _activeIndex;
  int? _previousIndex;
  bool _reduceMotionActive = false;

  int _clampIndex(int raw, int length) {
    if (length <= 0) return 0;
    return raw.clamp(0, length - 1);
  }

  @override
  void initState() {
    super.initState();
    _activeIndex = _clampIndex(widget.index, widget.children.length);
    _slotKeys = List<GlobalKey>.generate(widget.children.length, (_) => GlobalKey());
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _controller.addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _previousIndex != null) {
      setState(() => _previousIndex = null);
    }
  }

  @override
  void didUpdateWidget(covariant FluidPageTransitionStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.children.length != _slotKeys.length) {
      if (widget.children.length > _slotKeys.length) {
        _slotKeys = [
          ..._slotKeys,
          for (var i = _slotKeys.length; i < widget.children.length; i++) GlobalKey(),
        ];
      } else {
        _slotKeys = _slotKeys.sublist(0, widget.children.length);
      }
      _activeIndex = _clampIndex(_activeIndex, widget.children.length);
      if (_previousIndex != null && _previousIndex! >= widget.children.length) {
        _previousIndex = null;
      }
    }

    final nextIndex = _clampIndex(widget.index, widget.children.length);
    if (nextIndex != _activeIndex) {
      final oldActive = _activeIndex;
      final still = Fx.reduceMotion(context);
      _reduceMotionActive = still;
      final reversingBack = _previousIndex == nextIndex && _controller.isAnimating;
      final startValue = reversingBack ? (1.0 - _controller.value).clamp(0.0, 1.0) : 0.0;
      _activeIndex = nextIndex;
      if (startValue >= 1.0) {
        _previousIndex = null;
        _controller.value = 1.0;
      } else {
        _previousIndex = oldActive;
        _controller.duration = still ? kReduceMotionFadeDuration : widget.duration;
        _controller.forward(from: startValue);
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  Widget _buildPageSubtree(int i, {required bool tickerEnabled}) {
    return TickerMode(
      enabled: tickerEnabled,
      child: KeyedSubtree(
        key: _slotKeys[i],
        child: widget.children[i],
      ),
    );
  }

  Widget _buildTransitionLayer({
    required Widget child,
    required bool entering,
    required bool still,
  }) {
    return AnimatedBuilder(
      animation: _controller,
      child: child,
      builder: (context, pageChild) {
        final raw = _controller.value.clamp(0.0, 1.0);
        if (still) {
          final opacity = entering ? raw : (1.0 - raw).clamp(0.0, 1.0);
          return Opacity(opacity: opacity, child: pageChild);
        }

        final p = Fx.fluid.transform(raw).clamp(0.0, 1.0);
        final opacity = entering ? p : (1.0 - p).clamp(0.0, 1.0);
        final scale = entering
            ? widget.minScale + (1.0 - widget.minScale) * p
            : 1.0 - (1.0 - widget.minScale) * p;
        final sigma = entering ? widget.maxBlurSigma * (1.0 - p) : widget.maxBlurSigma * p;

        Widget layer = pageChild!;
        if (sigma > 0.05) {
          layer = ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: layer,
          );
        }
        layer = Transform.scale(scale: scale, child: layer);
        return Opacity(opacity: opacity, child: layer);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.children.isEmpty) return const SizedBox.shrink();

    final still = Fx.reduceMotion(context) || _reduceMotionActive;
    final transitioning = _previousIndex != null && _previousIndex != _activeIndex;
    final prev = transitioning ? _previousIndex! : null;

    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          if (i != _activeIndex && i != prev)
            Offstage(
              key: ValueKey<String>('fluid_page_offstage_$i'),
              offstage: true,
              child: _buildPageSubtree(i, tickerEnabled: false),
            ),
        if (prev != null)
          IgnorePointer(
            ignoring: true,
            child: _buildTransitionLayer(
              child: _buildPageSubtree(prev, tickerEnabled: false),
              entering: false,
              still: still,
            ),
          ),
        if (transitioning)
          _buildTransitionLayer(
            child: _buildPageSubtree(_activeIndex, tickerEnabled: true),
            entering: true,
            still: still,
          )
        else
          _buildPageSubtree(_activeIndex, tickerEnabled: true),
      ],
    );
  }
}

/// 控件出现 / 消失的弹性或流体过渡（用于多选底栏、浮动圆钮、底栏隐藏、搜索清除钮等）。
///
/// - 出现时沿 [curve] 位移、缩放并淡入；消失时沿 [reverseCurve] 反向退场并在结束后从树上移除；
/// - 系统开启「减少动态效果」时不做位移与缩放，仅执行 120ms 淡入淡出。
class FluidPresence extends StatefulWidget {
  final bool visible;
  final Widget child;
  final Duration duration;
  final Duration reverseDuration;
  final Curve curve;
  final Curve reverseCurve;
  final Offset slideOffset;
  final double beginScale;
  final Alignment scaleAlignment;

  const FluidPresence({
    super.key,
    required this.visible,
    required this.child,
    this.duration = Fx.medium,
    this.reverseDuration = Fx.quick,
    this.curve = Fx.spring,
    this.reverseCurve = Fx.fluid,
    this.slideOffset = Offset.zero,
    this.beginScale = 1.0,
    this.scaleAlignment = Alignment.center,
  });

  @override
  State<FluidPresence> createState() => _FluidPresenceState();
}

class _FluidPresenceState extends State<FluidPresence> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final GlobalKey _childKey = GlobalKey();
  Widget? _cachedChild;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      reverseDuration: widget.reverseDuration,
      value: widget.visible ? 1.0 : 0.0,
    );
    if (widget.visible) {
      _cachedChild = widget.child;
    }
    _controller.addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.visible && _cachedChild != null) {
      setState(() => _cachedChild = null);
    } else if (status == AnimationStatus.completed && widget.visible) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant FluidPresence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible) {
      _cachedChild = widget.child;
    }
    if (widget.visible != oldWidget.visible) {
      final still = Fx.reduceMotion(context);
      _controller.duration = still ? kReduceMotionFadeDuration : widget.duration;
      _controller.reverseDuration = still ? kReduceMotionFadeDuration : widget.reverseDuration;
      if (widget.visible) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeChild = widget.visible ? widget.child : _cachedChild;
    if (activeChild == null || (!widget.visible && _controller.isDismissed)) {
      return const SizedBox.shrink();
    }
    // 经由 _childKey 保持子树 Element 连续：动画结束从 AnimatedBuilder 切回裸节点时不卸载重挂，消除完成瞬间的跳动。
    final keyedChild = KeyedSubtree(key: _childKey, child: activeChild);
    if (widget.visible && _controller.isCompleted) {
      return keyedChild;
    }

    final still = Fx.reduceMotion(context);
    return IgnorePointer(
      ignoring: !widget.visible,
      child: AnimatedBuilder(
        animation: _controller,
        child: keyedChild,
        builder: (context, child) {
          final raw = _controller.value.clamp(0.0, 1.0);
          if (still) {
            return Opacity(opacity: raw, child: child);
          }
          final reversing = _controller.status == AnimationStatus.reverse;
          final t = reversing ? widget.reverseCurve.flipped.transform(raw) : widget.curve.transform(raw);
          final opacity = t.clamp(0.0, 1.0);

          Widget result = child!;
          if (widget.beginScale != 1.0) {
            final scale = (widget.beginScale + (1.0 - widget.beginScale) * t).clamp(0.01, 1.25);
            result = Transform.scale(
              scale: scale,
              alignment: widget.scaleAlignment,
              child: result,
            );
          }
          if (widget.slideOffset != Offset.zero) {
            result = Transform.translate(
              offset: widget.slideOffset * (1.0 - t),
              child: result,
            );
          }
          return Opacity(opacity: opacity, child: result);
        },
      ),
    );
  }
}

/// 流体展开 / 收起容器（用于手风琴分组、书架筛选胶囊行等）。
///
/// 收起过程中保留内容并同步做高度收拢与淡出，避免内容第一帧直接「一跳消失」；
/// 收起完成后再从树上卸载子内容，确保折叠态不残留不可见子节点。
class FluidExpandable extends StatefulWidget {
  final bool expanded;
  final Widget child;
  final Duration duration;
  final Curve curve;
  final double axisAlignment;

  const FluidExpandable({
    super.key,
    required this.expanded,
    required this.child,
    this.duration = Fx.medium,
    this.curve = Fx.fluid,
    this.axisAlignment = -1.0,
  });

  @override
  State<FluidExpandable> createState() => _FluidExpandableState();
}

class _FluidExpandableState extends State<FluidExpandable> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final GlobalKey _childKey = GlobalKey();
  Widget? _cachedChild;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.expanded ? 1.0 : 0.0,
    );
    if (widget.expanded) {
      _cachedChild = widget.child;
    }
    _controller.addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.expanded && _cachedChild != null) {
      setState(() => _cachedChild = null);
    } else if (status == AnimationStatus.completed && widget.expanded) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant FluidExpandable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded) {
      _cachedChild = widget.child;
    }
    if (widget.expanded != oldWidget.expanded) {
      final still = Fx.reduceMotion(context);
      _controller.duration = still ? kReduceMotionFadeDuration : widget.duration;
      if (widget.expanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeChild = widget.expanded ? widget.child : _cachedChild;
    if (activeChild == null || (!widget.expanded && _controller.isDismissed)) {
      return const SizedBox.shrink();
    }
    // 经由 _childKey 保持子树 Element 连续：展开动画结束时直接复用子列表与图片解码状态，不卸载重挂、不丢滚动位置。
    final keyedChild = KeyedSubtree(key: _childKey, child: activeChild);
    if (widget.expanded && _controller.isCompleted) {
      return keyedChild;
    }

    final still = Fx.reduceMotion(context);
    return IgnorePointer(
      ignoring: !widget.expanded,
      child: AnimatedBuilder(
        animation: _controller,
        child: keyedChild,
        builder: (context, child) {
          final raw = _controller.value.clamp(0.0, 1.0);
          if (still) {
            return Opacity(opacity: raw, child: child);
          }
          final collapsing = _controller.status == AnimationStatus.reverse;
          final t = (collapsing ? widget.curve.flipped.transform(raw) : widget.curve.transform(raw))
              .clamp(0.0, 1.0);
          return ClipRect(
            child: Align(
              alignment: Alignment(0.0, widget.axisAlignment),
              heightFactor: t,
              child: Opacity(opacity: t, child: child),
            ),
          );
        },
      ),
    );
  }
}
