import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';
import 'swipe_motion.dart';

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
/// - 给了 [onSwipe] 时可以在页面空白处左右滑动切到相邻页（作者 12-19）：页面跟手平移，被滑走的那页随进度虚化缩小，
///   松手按位置 / 速度决定翻过去还是弹回，走带一点过冲的弹簧；页面里用 [SwipeFollow] 包过的卡片按高度错落跟手。
///   页面里自己能横滑的东西（横向列表等）先拿到手势，不会被抢。
class FluidPageTransitionStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  final double maxBlurSigma;
  final double minScale;
  final Duration duration;

  /// 滑动换页完成后告诉外层新页序号（外层据此更新 index；容器已经在新页上，不会再播一次模糊淡入）。null = 不能滑。
  final ValueChanged<int>? onSwipe;

  /// 临时关掉滑动（多选中等）。
  final bool swipeEnabled;

  const FluidPageTransitionStack({
    super.key,
    required this.index,
    required this.children,
    this.maxBlurSigma = 12.0,
    this.minScale = 0.98,
    this.duration = Fx.medium,
    this.onSwipe,
    this.swipeEnabled = true,
  });

  @override
  State<FluidPageTransitionStack> createState() => _FluidPageTransitionStackState();
}

class _FluidPageTransitionStackState extends State<FluidPageTransitionStack>
    with TickerProviderStateMixin {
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
    if (nextIndex != _activeIndex && _swiping) {
      // 滑动换页途中外面点了标签：以外面为准，滑动作废，走普通的流体切换
      _cancelSwipe();
    }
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
    _swipeTicker?.dispose();
    _motion.dispose();
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  // ───────────── 左右滑换页 ─────────────
  // 弹簧：阻尼比约 0.68，翻过去 / 弹回时略微过冲再落定（作者要的「弹簧波动」），约 400ms 停稳。
  static final _spring = SpringDescription(mass: 1, stiffness: 260, damping: 22);
  final SwipeMotion _motion = SwipeMotion();
  Ticker? _swipeTicker;
  double _dx = 0;
  double _width = 1;
  bool _dragging = false;
  SpringSimulation? _sim;
  Duration _simStart = Duration.zero;
  Duration _elapsed = Duration.zero;

  // 「当前在哪一页」不挂在动画上（作者 12-19：滑过去后底栏明显慢半拍——原先要等弹簧停稳才通知外面）。
  // 松手判定翻页的那一刻就换当前页、通知外面；画面坐标随之换到新页上（新页 = 0），弹簧只管把画面带回 0。
  bool get _swiping => _dragging || _sim != null || _dx != 0;
  int? get _neighbor {
    if (_dx == 0) return null;
    final n = _activeIndex + (_dx < 0 ? 1 : -1);
    return n >= 0 && n < widget.children.length ? n : null;
  }

  void _tick(Duration elapsed) {
    _elapsed = elapsed;
    final sim = _sim;
    if (sim != null) {
      final t = (elapsed - _simStart).inMicroseconds / 1e6;
      if (sim.isDone(t)) {
        _dx = sim.x(double.infinity);
        _sim = null;
      } else {
        _dx = sim.x(t);
      }
    }
    _motion.add(elapsed, _dx);
    if (_sim == null && !_dragging && !_motion.settling) {
      _swipeTicker?.stop();
      setState(() => _dx = 0);
      _motion.reset();
      return;
    }
    setState(() {});
  }

  void _cancelSwipe() {
    _swipeTicker?.stop();
    _sim = null;
    _dragging = false;
    _dx = 0;
    _motion.reset();
  }

  void _ensureTicker() {
    final t = _swipeTicker ??= createTicker(_tick);
    if (!t.isActive) {
      _elapsed = Duration.zero;
      _motion.reset();
      t.start();
    }
  }

  void _onDragStart(DragStartDetails d) {
    if (_previousIndex != null) {
      _controller.value = 1.0;
      _previousIndex = null;
    }
    _sim = null;
    _dragging = true;
    _ensureTicker();
  }

  void _onDragUpdate(DragUpdateDetails d) {
    final next = _dx + d.delta.dx;
    final n = _activeIndex + (next < 0 ? 1 : -1);
    final hasNeighbor = n >= 0 && n < widget.children.length;
    // 两头没有页了：越拉越费劲（橡皮筋），松手弹回
    _dx = hasNeighbor ? next.clamp(-_width, _width) : _dx + d.delta.dx * 0.3;
  }

  void _onDragEnd(DragEndDetails d) {
    _dragging = false;
    final v = d.velocity.pixelsPerSecond.dx;
    final neighbor = _neighbor;
    final p = _dx / _width;
    final go = neighbor != null && (p.abs() > 0.33 || (v.abs() > 550 && v.sign == _dx.sign));
    if (go) {
      // 换到新页的坐标：新页此刻在 _dx ± 宽度处，旧页成了它旁边的邻页。卡片的位移历史一起平移，错落不断档。
      final shift = _dx < 0 ? _width : -_width;
      _dx += shift;
      _motion.shift(shift);
      setState(() {
        _activeIndex = neighbor;
        _previousIndex = null;
        _controller.value = 1.0;
      });
      widget.onSwipe?.call(neighbor);
    }
    _sim = SpringSimulation(_spring, _dx, 0, v, tolerance: const Tolerance(distance: 0.5, velocity: 20));
    _simStart = _elapsed;
  }

  // 每一页的虚化、缩放只看它自己离开原位多远：换当前页（坐标平移）的那一刻画面不跳。
  Widget _swipeLayer(int i, {required double dx, required bool still, required bool front}) {
    final p = (dx.abs() / _width).clamp(0.0, 1.0);
    final blur = still ? 0.0 : widget.maxBlurSigma * 0.6 * p;
    final scale = still ? 1.0 : 1 - (1 - widget.minScale) * 2 * p;
    Widget layer = _buildPageSubtree(i, tickerEnabled: true);
    if (blur > 0.05) {
      layer = ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: layer);
    }
    if (scale != 1) layer = Transform.scale(scale: scale, child: layer);
    layer = Transform.translate(offset: Offset(dx, 0), child: layer);
    return IgnorePointer(ignoring: !front, child: layer);
  }

  Widget _buildSwiping(bool still) {
    final neighbor = _neighbor;
    final otherDx = _dx + (_dx < 0 ? _width : -_width);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          if (i != _activeIndex && i != neighbor)
            Offstage(
              key: ValueKey<String>('fluid_page_offstage_$i'),
              offstage: true,
              child: _buildPageSubtree(i, tickerEnabled: false),
            ),
        // 被滑走的那页：跟手平移，同时虚化、微缩（像参考视频里被盖过去的桌面）
        // 当前页之外的那页先画（垫在下面），当前页在上、只有它接手势
        if (neighbor != null) _swipeLayer(neighbor, dx: otherDx, still: still, front: false),
        _swipeLayer(_activeIndex, dx: _dx, still: still, front: true),
      ],
    );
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
    if (widget.onSwipe == null) return _buildStatic(context);
    final canSwipe = widget.swipeEnabled && widget.children.length > 1;
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        if (canSwipe)
          HorizontalDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
            () => HorizontalDragGestureRecognizer(debugOwner: this),
            (r) => r
              ..onStart = _onDragStart
              ..onUpdate = _onDragUpdate
              ..onEnd = _onDragEnd
              ..onCancel = () => _onDragEnd(DragEndDetails(primaryVelocity: 0)),
          ),
      },
      child: LayoutBuilder(builder: (context, c) {
        _width = c.maxWidth.isFinite && c.maxWidth > 0 ? c.maxWidth : 1;
        return SwipeMotionScope(
          motion: _motion,
          child: _swiping ? _buildSwiping(Fx.reduceMotion(context)) : _buildStatic(context),
        );
      }),
    );
  }

  Widget _buildStatic(BuildContext context) {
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
