import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import '../../l10n/l10n.dart';

/// 书笺品牌标志（推荐方案 A ·「风起书笺」）：
/// 上方一盏轻盈通透的风铃弧罩，中悬一缕随风轻摆的朱砂纸笺（短册/书签），
/// 下方以大片留白托起两翼舒展的翻开书页。纯 CustomPainter 矢量绘制，无需额外依赖。
class ShujianLogo extends StatelessWidget {
  final double size;
  final Color? inkColor;
  final Color? accentColor;

  const ShujianLogo({
    super.key,
    this.size = 28,
    this.inkColor,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Semantics(
      label: context.l.logoLabel,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ShujianLogoPainter(
            ink: inkColor ?? tok.ink,
            accent: accentColor ?? tok.accent,
          ),
        ),
      ),
    );
  }
}

class _ShujianLogoPainter extends CustomPainter {
  final Color ink;
  final Color accent;

  const _ShujianLogoPainter({
    required this.ink,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 归一化到 128x128 画布坐标系，与 assets/brand/logo-a.svg 几何一致
    canvas.save();
    canvas.scale(size.width / 128.0, size.height / 128.0);

    final mainStroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final softStroke = Paint()
      ..color = ink.withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fineCord = Paint()
      ..color = ink.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    // 1. 风铃顶部悬环
    canvas.drawCircle(
      const Offset(64, 18.5),
      3.8,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6,
    );

    // 2. 风铃玻璃穹顶（圆润呼吸感弧线，不封闭底部留出通透气口）
    final dome = Path()
      ..moveTo(45, 48)
      ..cubicTo(45, 31, 53, 23, 64, 23)
      ..cubicTo(75, 23, 83, 31, 83, 48);
    canvas.drawPath(dome, mainStroke);

    // 风铃下沿柔弧
    final rim = Path()
      ..moveTo(41.5, 48.5)
      ..quadraticBezierTo(64, 54.5, 86.5, 48.5);
    canvas.drawPath(rim, softStroke);

    // 3. 铃舌圆珠与随风轻摆的细绳
    canvas.drawCircle(const Offset(64, 53.5), 3.1, Paint()..color = ink);
    final cord = Path()
      ..moveTo(64, 56.5)
      ..quadraticBezierTo(64.5, 62.5, 67.2, 66.5);
    canvas.drawPath(cord, fineCord);

    // 4. 随风微倾的朱砂风铃短册 / 书签纸笺（点题「书笺」）
    final tanzaku = Path()
      ..moveTo(62.5, 65.5)
      ..lineTo(72.5, 64.2)
      ..quadraticBezierTo(75.5, 76.0, 77.6, 86.2)
      ..lineTo(67.2, 88.2)
      ..quadraticBezierTo(64.6, 77.5, 62.5, 65.5)
      ..close();
    canvas.drawPath(tanzaku, Paint()..color = accent);

    // 5. 下方大片留白托起的翻开书页（双翼轻盈展开）
    final openBook = Path()
      ..moveTo(21, 87)
      ..cubicTo(35, 79, 50.5, 82.5, 64, 96)
      ..cubicTo(77.5, 82.5, 93, 79, 107, 87);
    canvas.drawPath(openBook, mainStroke);

    // 书页下方轻描一笔，衬出纸张叠层质感
    final lowerPages = Path()
      ..moveTo(29, 98.5)
      ..cubicTo(42, 93.5, 53.5, 96.5, 64, 106.5)
      ..cubicTo(74.5, 96.5, 86, 93.5, 99, 98.5);
    canvas.drawPath(lowerPages, softStroke);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShujianLogoPainter oldDelegate) =>
      oldDelegate.ink != ink || oldDelegate.accent != accent;
}
