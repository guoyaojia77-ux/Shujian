import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// 左右滑切页时的「错落跟手」（作者 12-19 给的参考：负一屏里每张卡片各带延迟和弹性，拖动 / 松手回弹时彼此错开，像波浪）。
///
/// 做法：页面整体的横向位移只有一个来源（[SwipeMotion.current]），并记下最近一小段时间的位移历史。
/// 卡片用 [SwipeFollow] 包一层，按自己在屏幕上的高度取「稍早一点的位移」：越靠下的卡片取得越早，
/// 于是拖动时下面的卡片慢半拍，松手弹簧过冲回弹时它们晚一点到——不用给每张卡片各跑一个动画。
/// 位移源由页切换容器（FluidPageTransitionStack）驱动；页面只管包卡片，不知道滑动的存在。
class SwipeMotion extends ChangeNotifier {
  /// 最靠下的卡片比页面晚多久（屏幕顶端的不晚）。
  static const Duration maxLag = Duration(milliseconds: 60);

  final List<(Duration, double)> _samples = [];
  Duration _now = Duration.zero;
  double _current = 0;

  double get current => _current;

  /// 有没有卡片还没追上（还在历史窗口里动着）。
  bool get settling {
    if (_samples.isEmpty) return false;
    return _samples.any((s) => (s.$2 - _current).abs() > 0.5 && _now - s.$1 <= maxLag);
  }

  /// 记一帧位移（时间用 Ticker 给的时间，测试里可控）。
  void add(Duration at, double value) {
    _now = at;
    _current = value;
    _samples.add((at, value));
    final cutoff = at - maxLag - const Duration(milliseconds: 40);
    while (_samples.length > 2 && _samples[1].$1 < cutoff) {
      _samples.removeAt(0);
    }
    notifyListeners();
  }

  /// 换页完成、位移归零时清空历史：这一下跳变不是手势，卡片不能跟着「追」。
  void reset() {
    _samples.clear();
    _current = 0;
    notifyListeners();
  }

  /// 坐标系平移（换当前页时整体加 [by]）：历史一起挪，卡片之间的错落不变、不会去「追」这一下跳变。
  void shift(double by) {
    for (var i = 0; i < _samples.length; i++) {
      _samples[i] = (_samples[i].$1, _samples[i].$2 + by);
    }
    _current += by;
    notifyListeners();
  }

  /// [lag] 之前那一刻的位移（线性插值）。
  double valueAt(Duration lag) {
    if (_samples.isEmpty || lag <= Duration.zero) return _current;
    final t = _now - lag;
    if (t <= _samples.first.$1) return _samples.first.$2;
    for (var i = _samples.length - 1; i > 0; i--) {
      final (t0, v0) = _samples[i - 1];
      final (t1, v1) = _samples[i];
      if (t >= t0 && t <= t1) {
        final span = (t1 - t0).inMicroseconds;
        if (span == 0) return v1;
        return v0 + (v1 - v0) * (t - t0).inMicroseconds / span;
      }
    }
    return _current;
  }
}

/// 页切换容器把 [SwipeMotion] 交给页面子树。
class SwipeMotionScope extends InheritedWidget {
  final SwipeMotion motion;
  const SwipeMotionScope({super.key, required this.motion, required super.child});

  static SwipeMotion? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SwipeMotionScope>()?.motion;

  @override
  bool updateShouldNotify(SwipeMotionScope oldWidget) => motion != oldWidget.motion;
}

/// 卡片包一层就会在左右滑切页时按自己在屏幕上的高度慢半拍跟手。不在滑动中时什么都不做（不重绘、不挪位置）。
/// 只影响绘制位置，不影响布局和点按区域（滑动时手指在拖页面，不会点卡片）。
class SwipeFollow extends SingleChildRenderObjectWidget {
  const SwipeFollow({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSwipeFollow(SwipeMotionScope.maybeOf(context), MediaQuery.sizeOf(context).height);

  @override
  void updateRenderObject(BuildContext context, _RenderSwipeFollow renderObject) {
    renderObject
      ..motion = SwipeMotionScope.maybeOf(context)
      ..screenHeight = MediaQuery.sizeOf(context).height;
  }
}

class _RenderSwipeFollow extends RenderProxyBox {
  _RenderSwipeFollow(this._motion, this.screenHeight);

  SwipeMotion? _motion;
  double screenHeight;

  set motion(SwipeMotion? m) {
    if (identical(m, _motion)) return;
    if (attached) _motion?.removeListener(markNeedsPaint);
    _motion = m;
    if (attached) _motion?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _motion?.removeListener(markNeedsPaint);
    super.detach();
  }

  double _lagOffset() {
    final m = _motion;
    if (m == null || screenHeight <= 0) return 0;
    final y = localToGlobal(Offset(0, size.height / 2)).dy;
    // 前缓后急：上半屏几乎不晚，越往下才明显晚一些
    final r = (y / screenHeight).clamp(0.0, 1.0);
    final f = r * r;
    final lag = SwipeMotion.maxLag * f;
    return m.valueAt(lag) - m.current;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final dx = _lagOffset();
    super.paint(context, dx.abs() < 0.01 ? offset : offset.translate(dx, 0));
  }
}
