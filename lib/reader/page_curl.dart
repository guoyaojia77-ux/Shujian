// 仿真翻页：把当前书页拍成快照（原生层只拍 WebView），叠在阅读页上，按手指位置卷起来。
//
// 下一页：底下的真实页面瞬间换成新页；快照（旧页）从右侧页角卷走，露出新页。
// 上一页：先拍当前页垫底，真实页面换成上一页后再拍一次，上一页从左边卷回来盖住当前页。
// 手势由 bridge.js 转来（WebView 自己收触摸，这一层不拦截点击）。
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/fx.dart';

const _channel = MethodChannel('shujian/snapshot');

/// 拍阅读页快照。失败照原话抛出（调用方降级为不带动画的翻页，并把原因写进日志）。
Future<ui.Image> captureReaderPage({double scale = .6}) async {
  final m = await _channel.invokeMapMethod<String, Object?>('capture', {'scale': scale});
  if (m == null) throw StateError('快照通道没有返回内容');
  final w = m['width'] as int, h = m['height'] as int;
  final px = m['pixels'] as Uint8List;
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

class PageCurlLayer extends StatefulWidget {
  /// 让底下的真实页面瞬间翻一页：1 下一页，-1 上一页。
  final Future<void> Function(int dir) turn;
  final Future<ui.Image> Function() capture;

  /// 快照失败时报给诊断日志（不吞）。
  final void Function(Object error, StackTrace stack)? onError;

  /// 书页背面的纸色（取阅读主题背景）。
  final Color paper;
  const PageCurlLayer({super.key, required this.turn, required this.capture, required this.paper, this.onError});

  @override
  State<PageCurlLayer> createState() => PageCurlLayerState();
}

class PageCurlLayerState extends State<PageCurlLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this);
  ui.Image? _top, _under;
  int _dir = 0;
  bool _busy = false, _ready = false, _ending = false;
  Size _size = Size.zero;
  Offset _corner = Offset.zero, _point = Offset.zero;
  double _x0 = 0, _y0 = 0;
  Offset? _pendingFinger;
  ({double x, double vx})? _pendingEnd;

  bool get active => _busy;

  @override
  void dispose() {
    _anim.dispose();
    _top?.dispose();
    _under?.dispose();
    super.dispose();
  }

  /// 手指开始横滑（或点按翻页）。
  Future<void> begin(int dir, {required double x, required double y0}) async {
    if (_busy || _size.isEmpty) return;
    _busy = true;
    _dir = dir;
    _x0 = x;
    _y0 = y0;
    _ready = false;
    _pendingFinger = null;
    _pendingEnd = null;
    final w = _size.width, h = _size.height;
    // 从手指按下的高度拎起书页：横着滑折线是竖直的，整页平平翻过去；
    // 只有按在上下边角附近（各 6%）才掀页角（作者 12-14：不要一律从斜下角翻）。
    final edge = h * .06;
    _corner = Offset(w, y0 < edge ? 0 : (y0 > h - edge ? h : y0));
    try {
      final now = await widget.capture();
      // 快照一到手就先盖住屏幕，再去换底下的真实页面——中间不留空当，不会闪出目标页
      if (dir > 0) {
        _top = now;
        if (mounted) setState(() {});
        await widget.turn(1);
        _point = _corner;
      } else {
        _under = now;
        if (mounted) setState(() {});
        await widget.turn(-1);
        await Future<void>.delayed(const Duration(milliseconds: 140)); // 等新页画出来再拍
        _top = await widget.capture();
        _point = Offset(-w, _corner.dy);
      }
    } catch (e, st) {
      // 拍不到快照：直接翻页，不演动画；原因写进诊断日志（不吞）
      debugPrint('[page_curl] 快照失败，改为直接翻页：$e');
      widget.onError?.call(e, st);
      if (_top == null && _under == null) await widget.turn(dir);
      _reset();
      return;
    }
    if (!mounted) return;
    setState(() => _ready = true);
    if (_pendingFinger != null) drag(_pendingFinger!.dx, _pendingFinger!.dy);
    if (_pendingEnd != null) end(_pendingEnd!.x, _pendingEnd!.vx);
  }

  void drag(double x, double y) {
    if (!_busy) return;
    if (!_ready) {
      _pendingFinger = Offset(x, y);
      return;
    }
    final w = _size.width;
    final px = (_dir > 0 ? w - (_x0 - x) * 1.1 : -w + (x - _x0) * 2.2).clamp(-w - 180, w);
    // 竖直方向只跟一点，且折线最多斜约 6°：横向还没拉开时，手指一点上下漂移不能把折线拧斜/拧横
    // （根因：横向位移≈0 时折线方向只由竖直位移决定，书页会被拎成一个斜角，甚至整个往上翻）
    final limit = (_corner.dx - px).abs() * .1;
    final py = _corner.dy + ((y - _y0) * .35).clamp(-limit, limit);
    setState(() => _point = Offset(px, py));
  }

  Future<void> end(double x, double vx) async {
    if (!_busy || _ending) return;
    if (!_ready) {
      _pendingEnd = (x: x, vx: vx);
      return;
    }
    _ending = true;
    final w = _size.width;
    final complete = _dir > 0 ? (_point.dx < w * .6 || vx < -.3) : (_point.dx > -w * .4 || vx > .3);
    final away = _away, flat = _corner;
    final target = _dir > 0 ? (complete ? away : flat) : (complete ? flat : away);
    // 规矩（作者 12-14）：手指离开后书页只能落在「翻过去」或「没翻」两种状态之一，不许停在半路。
    // 所以无论动画或换页出什么错，最后都回到静止；错误照原话进诊断日志。
    try {
      await _animateTo(target, Fx.reduceMotion(context) ? 1 : 340);
      if (!complete) {
        await widget.turn(-_dir); // 没翻过去：底下的页换回来
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    } catch (e, st) {
      widget.onError?.call(e, st);
    } finally {
      _reset();
    }
  }

  /// 点按翻页：从页面正中拎起，整页平平翻过去（不掀页角）。
  Future<void> auto(int dir) async {
    if (_busy || _size.isEmpty) return;
    final h = _size.height;
    final still = Fx.reduceMotion(context); // 在等快照之前读，别跨 await 用 context
    await begin(dir, x: dir > 0 ? _size.width : 0, y0: h / 2);
    if (!_busy || !_ready) return;
    try {
      await _animateTo(dir > 0 ? _away : _corner, still ? 1 : 520, curve: Curves.easeInOutCubic);
    } catch (e, st) {
      widget.onError?.call(e, st);
    } finally {
      _reset();
    }
  }

  /// 翻走的终点：越过左边缘一截，让折痕和阴影整个出屏，收尾不留一道边。
  Offset get _away => Offset(-_size.width - 180, _corner.dy);

  Future<void> _animateTo(Offset target, int ms, {Curve curve = Curves.easeOutCubic}) async {
    final from = _point;
    _anim
      ..stop()
      ..duration = Duration(milliseconds: ms)
      ..value = 0;
    void tick() {
      final t = curve.transform(_anim.value);
      setState(() => _point = Offset.lerp(from, target, t)!);
    }

    _anim.addListener(tick);
    try {
      await _anim.forward().orCancel;
    } on TickerCanceled {
      // 页面关掉了：不再画
    } finally {
      _anim.removeListener(tick);
    }
  }

  void _reset() {
    _top?.dispose();
    _under?.dispose();
    _top = null;
    _under = null;
    _busy = false;
    _ready = false;
    _ending = false;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(builder: (_, c) {
        _size = c.biggest;
        final top = _top;
        if (!_busy) return const SizedBox.expand();
        if (!_ready || top == null) {
          // 还在等快照/换页：先用手上已有的那张盖住（往后翻=旧页，往回翻=当前页）
          final cover = _dir > 0 ? top : _under;
          return cover == null ? const SizedBox.expand() : RawImage(image: cover, fit: BoxFit.fill);
        }
        return CustomPaint(
          size: c.biggest,
          painter: _CurlPainter(
            top: top,
            under: _under,
            corner: _corner,
            point: _point,
            paper: widget.paper,
          ),
        );
      }),
    );
  }
}

class _CurlPainter extends CustomPainter {
  final ui.Image top;
  final ui.Image? under;
  final Offset corner, point;
  final Color paper;
  _CurlPainter({required this.top, required this.under, required this.corner, required this.point, required this.paper});

  void _image(Canvas c, ui.Image img, Rect dst, {double opacity = 1}) {
    c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      dst,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, opacity),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (under != null) _image(canvas, under!, rect);
    final v = corner - point;
    final len = v.distance;
    if (len < .5) {
      _image(canvas, top, rect);
      return;
    }
    final n = v / len; // 指向页角的单位向量
    final m = (corner + point) / 2; // 折线经过的点
    double side(Offset p) => (p - m).dx * n.dx + (p - m).dy * n.dy;
    final page = [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft];
    final keep = _clip(page, side, keepPositive: false);
    final flap = _clip(page, side, keepPositive: true);
    final flapDepth = flap.isEmpty ? 0.0 : flap.map(side).reduce(math.max);

    // 1. 掀开处（露出底下的页）靠近折痕有一道阴影
    if (flap.isNotEmpty) {
      canvas.save();
      canvas.clipPath(_path(flap));
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(m, m + n * math.min(70, len / 2 + 8), [
            const Color(0x47000000),
            const Color(0x00000000),
          ]),
      );
      canvas.restore();
    }

    // 2. 还平铺着的那部分旧页
    if (keep.isNotEmpty) {
      canvas.save();
      canvas.clipPath(_path(keep));
      _image(canvas, top, rect);
      canvas.restore();
    }
    if (flap.isEmpty) return;

    // 3. 翻过来的那块纸：沿折线镜像
    final k = 2 * (m.dx * n.dx + m.dy * n.dy);
    final a = 1 - 2 * n.dx * n.dx, b = -2 * n.dx * n.dy, d = 1 - 2 * n.dy * n.dy;
    final reflect = Float64List.fromList([a, b, 0, 0, b, d, 0, 0, 0, 0, 1, 0, k * n.dx, k * n.dy, 0, 1]);
    Offset mirror(Offset p) {
      final s = 2 * side(p);
      return p - n * s;
    }

    final flapOnPage = _path(flap.map(mirror).toList());
    canvas.drawShadow(flapOnPage, const Color(0xFF000000), 9, false);

    canvas.save();
    canvas.transform(reflect);
    canvas.clipPath(_path(flap));
    canvas.drawRect(rect, Paint()..color = Color.lerp(paper, const Color(0xFFFFFFFF), .18)!);
    _image(canvas, top, rect, opacity: .1); // 透过纸背隐约看到反过来的字
    // 纸背的明暗：折痕处有一条亮边，越往外越暗一点，像纸是弯着的
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          m,
          m + n * math.max(flapDepth, 1),
          const [Color(0x22000000), Color(0x30FFFFFF), Color(0x14000000)],
          const [0, .28, 1],
        ),
    );
    canvas.restore();
  }

  static List<Offset> _clip(List<Offset> poly, double Function(Offset) side, {required bool keepPositive}) {
    bool inside(Offset p) => keepPositive ? side(p) >= 0 : side(p) <= 0;
    final out = <Offset>[];
    for (var i = 0; i < poly.length; i++) {
      final p = poly[i], q = poly[(i + 1) % poly.length];
      final pin = inside(p), qin = inside(q);
      if (pin) out.add(p);
      if (pin != qin) {
        final sp = side(p), sq = side(q);
        out.add(Offset.lerp(p, q, sp / (sp - sq))!);
      }
    }
    return out.length < 3 ? const [] : out;
  }

  static Path _path(List<Offset> pts) => Path()..addPolygon(pts, true);

  @override
  bool shouldRepaint(_CurlPainter old) =>
      old.point != point || old.top != top || old.under != under || old.paper != paper;
}
