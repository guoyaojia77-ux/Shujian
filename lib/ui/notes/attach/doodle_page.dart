// 涂鸦：手指画。笔画存成 JSON（再次打开能接着改），同时导出一张白底 PNG 放进便签。
// 返回 DoodleResult；没画东西或没改动返回 null。
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../design/fx.dart';
import '../../../l10n/l10n.dart';
import '../../theme/tokens.dart';

class DoodleStroke {
  final int color;
  final double width;
  final List<Offset> points; // 归一化到 0..1（按画布宽度），换屏幕尺寸也能还原
  DoodleStroke(this.color, this.width, this.points);

  Map<String, Object> toJson() => {
        'c': color,
        'w': width,
        'p': [for (final o in points) ...[_r(o.dx), _r(o.dy)]],
      };

  static double _r(double v) => (v * 10000).roundToDouble() / 10000;

  static DoodleStroke fromJson(Map<String, dynamic> m) {
    final raw = (m['p'] as List).cast<num>();
    return DoodleStroke(
      (m['c'] as num).toInt(),
      (m['w'] as num).toDouble(),
      [for (var i = 0; i + 1 < raw.length; i += 2) Offset(raw[i].toDouble(), raw[i + 1].toDouble())],
    );
  }
}

class DoodleData {
  final double aspect; // 画布宽/高
  final List<DoodleStroke> strokes;
  const DoodleData(this.aspect, this.strokes);

  String encode() => jsonEncode({'v': 1, 'a': aspect, 's': [for (final s in strokes) s.toJson()]});

  static DoodleData decode(String s) {
    final m = jsonDecode(s) as Map<String, dynamic>;
    return DoodleData(
      (m['a'] as num).toDouble(),
      [for (final x in m['s'] as List) DoodleStroke.fromJson(x as Map<String, dynamic>)],
    );
  }
}

class DoodleResult {
  final DoodleData data;
  final Uint8List png;
  final int width;
  final int height;
  const DoodleResult(this.data, this.png, this.width, this.height);
}

/// 导出宽度（像素）。
const _exportWidth = 1080.0;

class DoodlePage extends StatefulWidget {
  final DoodleData? initial;
  const DoodlePage({super.key, this.initial});

  @override
  State<DoodlePage> createState() => _DoodlePageState();
}

class _DoodlePageState extends State<DoodlePage> {
  static const _inks = <int>[0xFF1C1D20, 0xFFC23F2A, 0xFFC86A1B, 0xFF2D7D53, 0xFF2665A8, 0xFF7B4DA8];
  static const _widths = <double>[0.006, 0.012, 0.024]; // 占画布宽度的比例

  late final List<DoodleStroke> _strokes = [...?widget.initial?.strokes];
  final List<DoodleStroke> _redo = [];
  DoodleStroke? _current;
  int _color = _inks.first;
  double _width = _widths[1];
  bool _eraser = false;
  bool _busy = false;
  late final double _aspect = widget.initial?.aspect ?? 3 / 4;
  late final int _initialCount = _strokes.length;
  bool _touched = false;

  Offset _norm(Offset local, Size size) => Offset(local.dx / size.width, local.dy / size.width);

  void _start(Offset p, Size size) {
    _touched = true;
    if (_eraser) {
      _eraseAt(_norm(p, size));
      return;
    }
    setState(() {
      _redo.clear();
      _current = DoodleStroke(_color, _width, [_norm(p, size)]);
    });
  }

  void _move(Offset p, Size size) {
    if (_eraser) {
      _eraseAt(_norm(p, size));
      return;
    }
    final c = _current;
    if (c == null) return;
    setState(() => c.points.add(_norm(p, size)));
  }

  void _end() {
    final c = _current;
    if (c == null) return;
    setState(() {
      _strokes.add(c);
      _current = null;
    });
  }

  /// 橡皮：碰到哪一笔就擦掉整笔。
  void _eraseAt(Offset n) {
    const reach = 0.025;
    final hit = _strokes.lastIndexWhere((s) => s.points.any((q) => (q - n).distance < reach + s.width / 2));
    if (hit >= 0) setState(() => _redo.add(_strokes.removeAt(hit)));
  }

  void _undo() {
    if (_strokes.isEmpty) return;
    setState(() => _redo.add(_strokes.removeLast()));
  }

  void _redoOne() {
    if (_redo.isEmpty) return;
    setState(() => _strokes.add(_redo.removeLast()));
  }

  void _clear() {
    if (_strokes.isEmpty) return;
    setState(() {
      _redo
        ..clear()
        ..addAll(_strokes.reversed);
      _strokes.clear();
      _touched = true;
    });
  }

  Future<void> _done() async {
    if (_busy) return;
    final unchanged = !_touched && _strokes.length == _initialCount;
    if (unchanged || _strokes.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _busy = true);
    final w = _exportWidth;
    final h = (w / _aspect).roundToDouble();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);
    _paintStrokes(canvas, Size(w, h), _strokes);
    final image = await rec.endRecording().toImage(w.toInt(), h.toInt());
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('PNG encoding returned null');
      if (!mounted) return;
      Navigator.of(context).pop(DoodleResult(
        DoodleData(_aspect, List.of(_strokes)),
        bytes.buffer.asUint8List(),
        w.toInt(),
        h.toInt(),
      ));
    } finally {
      image.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final l = context.l;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done();
      },
      child: Scaffold(
        backgroundColor: tok.bg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 14, 4),
                child: Row(
                  children: [
                    IconButton(tooltip: l.back, icon: const Icon(Icons.arrow_back_rounded), onPressed: _done),
                    Expanded(child: Text(l.attachDoodle, style: tok.groupTitleStyle)),
                    IconButton(
                        tooltip: l.undoEdit,
                        onPressed: _strokes.isEmpty ? null : _undo,
                        icon: const Icon(Icons.undo_rounded)),
                    IconButton(
                        tooltip: l.redo, onPressed: _redo.isEmpty ? null : _redoOne, icon: const Icon(Icons.redo_rounded)),
                    IconButton(
                        tooltip: l.doodleClear,
                        onPressed: _strokes.isEmpty ? null : _clear,
                        icon: const Icon(Icons.delete_sweep_outlined)),
                    TextButton(key: const ValueKey('doodle_done'), onPressed: _busy ? null : _done, child: Text(l.done)),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: AspectRatio(
                      aspectRatio: _aspect,
                      child: LayoutBuilder(builder: (context, c) {
                        final size = Size(c.maxWidth, c.maxHeight);
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: GestureDetector(
                            key: const ValueKey('doodle_canvas'),
                            onPanStart: (d) => _start(d.localPosition, size),
                            onPanUpdate: (d) => _move(d.localPosition, size),
                            onPanEnd: (_) => _end(),
                            onPanCancel: _end,
                            child: CustomPaint(
                              size: size,
                              painter: _DoodlePainter([..._strokes, ?_current]),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  children: [
                    for (final c in _inks)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Pressable(
                          onTap: () => setState(() {
                            _color = c;
                            _eraser = false;
                          }),
                          child: AnimatedContainer(
                            duration: Fx.quick,
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Color(c),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: !_eraser && _color == c ? tok.label : Colors.transparent,
                                width: 2.5,
                                strokeAlign: BorderSide.strokeAlignOutside,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    for (final w in _widths)
                      Pressable(
                        onTap: () => setState(() {
                          _width = w;
                          _eraser = false;
                        }),
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: Center(
                            child: Container(
                              width: 6 + w * 500,
                              height: 6 + w * 500,
                              decoration: BoxDecoration(
                                color: !_eraser && _width == w ? tok.label : tok.label3,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                      ),
                    IconButton(
                      key: const ValueKey('doodle_eraser'),
                      tooltip: l.doodleEraser,
                      isSelected: _eraser,
                      onPressed: () => setState(() => _eraser = !_eraser),
                      icon: const Icon(Icons.auto_fix_off_outlined),
                      selectedIcon: Icon(Icons.auto_fix_normal_rounded, color: tok.accent),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _paintStrokes(Canvas canvas, Size size, List<DoodleStroke> strokes) {
  for (final s in strokes) {
    final paint = Paint()
      ..color = Color(s.color)
      ..strokeWidth = math.max(1, s.width * size.width)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    final pts = [for (final q in s.points) Offset(q.dx * size.width, q.dy * size.width)];
    if (pts.length == 1) {
      canvas.drawCircle(pts.first, paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
      continue;
    }
    // 用中点二次曲线连起来，线条圆润不折
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = Offset((pts[i].dx + pts[i + 1].dx) / 2, (pts[i].dy + pts[i + 1].dy) / 2);
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    canvas.drawPath(path, paint);
  }
}

class _DoodlePainter extends CustomPainter {
  final List<DoodleStroke> strokes;
  _DoodlePainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    _paintStrokes(canvas, size, strokes);
  }

  @override
  bool shouldRepaint(_DoodlePainter old) => true;
}
