import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../contracts/models.dart';
import '../contracts/reader_bridge.dart' show LineGuide, PageTurn;
import '../design/fx.dart';
import '../l10n/l10n.dart';
import 'reader_l10n.dart';

/// 阅读页与所有阅读浮层共用的单色主题：明暗只跟随当前阅读纸色，不跟应用主题走。
ThemeData readerThemeData({required bool dark}) => ThemeData(
      brightness: dark ? Brightness.dark : Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF55565B),
        brightness: dark ? Brightness.dark : Brightness.light,
        dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
      ),
    );

/// 统一判断阅读纸色深浅的唯一入口。
bool isReaderPaperDark(String backgroundHex) {
  final c = Color(int.parse('FF${backgroundHex.substring(1)}', radix: 16));
  return c.computeLuminance() < 0.4;
}

/// 阅读页配色（钛白，与 Deeply 同源）。集成时改为从 lib/ui/theme/tokens.dart 取。
abstract final class RC {
  static const card = Color(0xFFFFFFFF);
  static const cardDark = Color(0xFF26282C);
  static const label = Color(0xFF1C1D20);
  static const labelDark = Color(0xFFECEDEF);
  static const label2 = Color(0xFF63666D);
  static const label2Dark = Color(0xFF9A9DA4);
  static const sep = Color(0x1F000000);
  static const sepDark = Color(0x26FFFFFF);
  static const accent = Color(0xFFC23F2A); // 家族朱砂；不用通用蓝紫（视觉 v2 去 AI 味）
  static const cinnabar = Color(0xFFC23F2A);
  static const danger = Color(0xFFE5484D);
  static const amber = Color(0xFFF0B35A);
  static const highlight = {
    HighlightColor.yellow: Color(0xFFF7D154),
    HighlightColor.green: Color(0xFF8FD19E),
    HighlightColor.blue: Color(0xFF8EC5F2),
    HighlightColor.pink: Color(0xFFF4A3C0),
    HighlightColor.purple: Color(0xFFC3A6F0),
  };
}

IconData _turnIcon(PageTurn p) => switch (p) {
      PageTurn.curl => Icons.auto_stories_outlined,
      PageTurn.slide => Icons.swipe_outlined,
      PageTurn.fade => Icons.opacity_rounded,
      PageTurn.scroll => Icons.view_day_outlined,
      PageTurn.tapScroll => Icons.touch_app_outlined,
    };

/// 逐行导读图标：几条横线中间一条被圆角框住（对照 Apple Books 实拍）。
class LineGuideGlyph extends StatelessWidget {
  final Color color;
  final double size;
  const LineGuideGlyph({super.key, required this.color, this.size = 20});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _LineGuidePainter(color)),
      );
}

class _LineGuidePainter extends CustomPainter {
  final Color color;
  _LineGuidePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final muted = Paint()
      ..color = color.withValues(alpha: .42)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final strong = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final box = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    // 上下两条较淡的文字行
    canvas.drawLine(Offset(w * .20, h * .22), Offset(w * .80, h * .22), muted);
    canvas.drawLine(Offset(w * .20, h * .78), Offset(w * .68, h * .78), muted);
    // 中间一行被圆角框住
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * .08, h * .37, w * .92, h * .63),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(rect, box);
    canvas.drawLine(Offset(w * .22, h * .50), Offset(w * .78, h * .50), strong);
  }

  @override
  bool shouldRepaint(_LineGuidePainter o) => o.color != color;
}

/// 依次弹出：缩放 + 淡入，第 [index] 个延后 35ms；系统减少动态效果时直接出现。
class _StaggerIn extends StatelessWidget {
  final int index;
  final Widget child;
  final Alignment from;
  const _StaggerIn({required this.index, required this.child, this.from = Alignment.bottomRight});
  @override
  Widget build(BuildContext context) {
    if (Fx.reduceMotion(context)) return child;
    final delay = index * 35;
    final total = 300 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Fx.spring),
      builder: (_, v, c) => Opacity(
        opacity: v.clamp(0, 1),
        child: Transform.scale(scale: .82 + .18 * v, alignment: from, child: c),
      ),
      child: child,
    );
  }
}

/// 极简横向矢量小电池（仿 iOS / 苹果图书比例）：圆角机身 + 右侧正极头 + 按电量比例填充。
class _HorizontalBattery extends StatelessWidget {
  final int level;
  final Color color;
  const _HorizontalBattery({required this.level, required this.color});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 21,
        height: 11,
        child: CustomPaint(painter: _HorizontalBatteryPainter(level: level.clamp(0, 100), color: color)),
      );
}

class _HorizontalBatteryPainter extends CustomPainter {
  final int level;
  final Color color;
  const _HorizontalBatteryPainter({required this.level, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 1.1;
    const capW = 1.8;
    const capGap = 1.0;
    final bodyW = size.width - capW - capGap;
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(stroke / 2, stroke / 2, bodyW - stroke, size.height - stroke),
      const Radius.circular(2.8),
    );
    final border = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawRRect(bodyRect, border);

    // 右侧正极小凸起
    final capH = size.height * 0.42;
    final capRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(bodyW + capGap, (size.height - capH) / 2, capW, capH),
      topRight: const Radius.circular(1.2),
      bottomRight: const Radius.circular(1.2),
    );
    canvas.drawRRect(capRect, Paint()..color = color);

    // 内部电量填充（与外框留出均匀细缝）
    const inset = 2.2;
    final maxFillW = (bodyW - inset * 2).clamp(0.0, bodyW);
    final fillW = maxFillW * (level / 100.0);
    if (fillW > 0.6) {
      final fillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(inset, inset, fillW, size.height - inset * 2),
        const Radius.circular(1.2),
      );
      canvas.drawRRect(fillRect, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_HorizontalBatteryPainter old) => old.level != level || old.color != color;
}

/// 安静状态（Apple Books 06）：顶上一行灰色小字，底下一个百分比；
/// 沉浸全屏时底部为极简三段式「时间｜进度｜横向小电池」，呼出操作层时电池平滑左移避让右下菜单钮。
class ReaderAmbient extends StatelessWidget {
  final String top;
  final String bottom;
  final Color color;
  final bool fullscreen;
  final bool chromeVisible;
  final String? timeText;
  final int? batteryLevel;
  final bool batteryCharging;
  const ReaderAmbient({
    super.key,
    required this.top,
    required this.bottom,
    required this.color,
    this.fullscreen = false,
    this.chromeVisible = false,
    this.timeText,
    this.batteryLevel,
    this.batteryCharging = false,
  }) : assert(batteryLevel == null || (batteryLevel >= 0 && batteryLevel <= 100));

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final safe = fullscreen ? MediaQuery.viewPaddingOf(context) : pad;
    final style = TextStyle(fontSize: 12, color: color, height: 1.2);
    final still = Fx.reduceMotion(context);
    final bottomY = safe.bottom + 14;
    return IgnorePointer(
      child: Stack(children: [
        Positioned(
          top: fullscreen ? safe.top + 10 : pad.top + 14,
          left: 72,
          right: 72,
          child: Text(top, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: style),
        ),
        if (!fullscreen)
          Positioned(
            bottom: pad.bottom + 14,
            left: 72,
            right: 72,
            child: Text(bottom, textAlign: TextAlign.center, style: style),
          )
        else ...[
          if (timeText?.trim().isNotEmpty ?? false)
            Positioned(
              bottom: bottomY,
              left: safe.left + 18,
              child: Text(timeText!, key: const ValueKey('ambient_time'), style: style),
            ),
          Positioned(
            bottom: bottomY,
            left: 96,
            right: 96,
            child: Text(bottom, textAlign: TextAlign.center, style: style),
          ),
          if (batteryLevel != null)
            AnimatedPositioned(
              duration: still ? Duration.zero : const Duration(milliseconds: 220),
              curve: Fx.spring,
              bottom: bottomY,
              // 呼出右下菜单钮时平滑左移到按钮旁边，绝不重叠遮挡
              right: chromeVisible ? safe.right + 58 : safe.right + 18,
              child: Row(
                key: const ValueKey('ambient_battery'),
                mainAxisSize: MainAxisSize.min,
                textDirection: TextDirection.ltr,
                children: [
                  if (batteryCharging) ...[
                    Icon(Icons.bolt_rounded, size: 12, color: color),
                    const SizedBox(width: 1),
                  ],
                  _HorizontalBattery(level: batteryLevel!, color: color),
                  const SizedBox(width: 4),
                  Text('$batteryLevel%', style: style),
                ],
              ),
            ),
        ],
      ]),
    );
  }
}

/// 呼出状态（Apple Books 07）：顶部轻亚克力磨砂衬底 + 右上小圆 ✕ + 右下圆角小方块菜单钮。
/// 浮在 WebView 上面，不改 WebView 尺寸（P-12）；状态栏出现时顶部亚克力柔和渐显，右下钮在电池旁渐显不遮挡。
class ReaderChrome extends StatelessWidget {
  final bool visible;
  final Color paper;
  final Color ink;
  final VoidCallback onClose;
  final VoidCallback onMenu;
  const ReaderChrome({
    super.key,
    required this.visible,
    required this.paper,
    required this.ink,
    required this.onClose,
    required this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    final fill = Color.lerp(paper, ink, .08)!.withValues(alpha: .78);
    final glyph = Color.lerp(paper, ink, .62)!;
    final topStripH = safe.top + 46;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        child: Stack(children: [
          // 顶部状态栏出现时的轻亚克力磨砂衬底，柔和过渡不割裂
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topStripH,
            child: IgnorePointer(
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          paper.withValues(alpha: .86),
                          paper.withValues(alpha: .58),
                          paper.withValues(alpha: 0),
                        ],
                        stops: const [0, .68, 1],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: safe.top + 4,
            right: safe.right + 8,
            child: _CornerHit(
              tooltip: context.l.close,
              onTap: onClose,
              child: Glass(
                key: const ValueKey('reader_close'),
                radius: 15,
                blur: 14,
                tint: fill,
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: Icon(Icons.close_rounded, size: 17, color: glyph),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: safe.bottom + 4,
            right: safe.right + 8,
            child: _CornerHit(
              tooltip: context.l.menu,
              onTap: onMenu,
              child: Glass(
                key: const ValueKey('reader_menu'),
                radius: 9,
                blur: 14,
                tint: fill,
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: _LinesGlyph(color: glyph, play: visible),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// 钮画得小，手指可点的范围仍是 44×44。
class _CornerHit extends StatelessWidget {
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;
  const _CornerHit({required this.tooltip, required this.onTap, required this.child});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Pressable(
          onTap: onTap,
          pressedScale: .86,
          child: SizedBox(width: 44, height: 44, child: Center(child: child)),
        ),
      );
}

/// 菜单钮里的图案：三条长短不一的「文字行」。每次呼出时依次划出来，像一页字刚写上。
class _LinesGlyph extends StatelessWidget {
  final Color color;
  final bool play;
  const _LinesGlyph({required this.color, required this.play});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        key: ValueKey(play),
        tween: Tween(begin: play ? 0 : 1, end: 1),
        duration: const Duration(milliseconds: 520),
        curve: Curves.linear,
        builder: (_, t, _) => CustomPaint(painter: _LinesPainter(color, t)),
      );
}

class _LinesPainter extends CustomPainter {
  final Color color;
  final double t;
  _LinesPainter(this.color, this.t);
  static const _lens = [1.0, .58, .82];
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;
    const left = 9.5, right = 22.5, gap = 5.0;
    final top = size.height / 2 - gap;
    for (var i = 0; i < 3; i++) {
      // 三条错开 0.18 起跑，各自带一点回弹
      final local = ((t - i * .18) / .64).clamp(0.0, 1.0);
      final k = Curves.easeOutBack.transform(local);
      final len = (right - left) * _lens[i] * k;
      if (len <= 0) continue;
      final y = top + i * gap;
      canvas.drawLine(Offset(left, y), Offset(left + len, y), p);
    }
  }

  @override
  bool shouldRepaint(_LinesPainter o) => o.t != t || o.color != color;
}

/// 逐行导读开启后的左下角小方钮：与右下菜单钮同款纸色底。
class LineGuideCornerButton extends StatelessWidget {
  final Color paper;
  final Color ink;
  final VoidCallback onTap;
  const LineGuideCornerButton({super.key, required this.paper, required this.ink, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final fill = Color.lerp(paper, ink, .07)!;
    final glyph = Color.lerp(paper, ink, .58)!;
    return Positioned(
      bottom: pad.bottom + 4,
      left: 8,
      child: _CornerHit(
        tooltip: context.l.lineGuideSettings,
        onTap: onTap,
        child: Container(
          key: const ValueKey('reader_line_guide_btn'),
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(9)),
          child: Center(child: LineGuideGlyph(color: glyph, size: 19)),
        ),
      ),
    );
  }
}

/// 左下角小方钮弹出的逐行导读菜单：背景调暗（高/中/低/无）+ 关闭逐行导读。
class LineGuideMenu extends StatelessWidget {
  final bool dark;
  final LineGuide current;
  final ValueChanged<LineGuide> onSelect;
  final VoidCallback onDismiss;
  const LineGuideMenu({
    super.key,
    required this.dark,
    required this.current,
    required this.onSelect,
    required this.onDismiss,
  });

  static const _levels = [LineGuide.high, LineGuide.mid, LineGuide.low, LineGuide.none];

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final label = dark ? RC.labelDark : RC.label;
    final label2 = dark ? RC.label2Dark : RC.label2;
    final sep = dark ? RC.sepDark : RC.sep;
    return Stack(children: [
      Positioned.fill(child: GestureDetector(onTap: onDismiss, behavior: HitTestBehavior.opaque)),
      Positioned(
        left: 14,
        bottom: pad.bottom + 54,
        width: 224,
        child: _StaggerIn(
          index: 0,
          from: Alignment.bottomLeft,
          child: Glass(
            radius: 18,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Text(context.l.dimBackground, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: label2)),
              ),
              for (final level in _levels)
                Pressable(
                  onTap: () => onSelect(level),
                  pressedScale: .97,
                  child: Container(
                    key: ValueKey('line_guide_opt_${level.name}'),
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(children: [
                      Expanded(child: Text(context.l.lineGuideLabel(level), style: TextStyle(fontSize: 15.5, color: label))),
                      if (current == level) Icon(Icons.check_rounded, size: 19, color: RC.cinnabar),
                    ]),
                  ),
                ),
              Divider(height: 1, color: sep),
              Pressable(
                onTap: () => onSelect(LineGuide.off),
                pressedScale: .97,
                child: Container(
                  key: const ValueKey('line_guide_opt_off'),
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    Expanded(child: Text(context.l.turnOffLineGuide, style: TextStyle(fontSize: 15.5, color: RC.danger))),
                    const Icon(Icons.close_rounded, size: 18, color: RC.danger),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// 右下菜单（Apple Books 12）：目录·x%（深色行按阅读进度填充）/ 书签与高亮 N / 在书中搜索 / 主题与设置；底排方钮：翻页方式、逐行导读、书签。
class ReaderMenu extends StatelessWidget {
  final bool dark;
  final double fraction;
  final int annotationCount;
  final bool bookmarked;
  final PageTurn pageTurn;
  final LineGuide lineGuide;
  final VoidCallback onContents;
  final VoidCallback onAnnotations;
  final VoidCallback onSearch;
  final VoidCallback onStyle;
  final VoidCallback onToggleFlow;
  final VoidCallback? onLineGuide;
  final VoidCallback onBookmark;
  final VoidCallback onDismiss;
  const ReaderMenu({
    super.key,
    required this.dark,
    required this.fraction,
    required this.annotationCount,
    required this.bookmarked,
    required this.pageTurn,
    this.lineGuide = LineGuide.off,
    required this.onContents,
    required this.onAnnotations,
    required this.onSearch,
    required this.onStyle,
    required this.onToggleFlow,
    this.onLineGuide,
    required this.onBookmark,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final label = dark ? RC.labelDark : RC.label;
    final label2 = dark ? RC.label2Dark : RC.label2;
    final clampedFraction = fraction.clamp(0.0, 1.0);
    final still = Fx.reduceMotion(context);
    var order = 0;
    // 每一行从右下角依次弹出（错开 35ms），像一叠玻璃片散开
    Widget stagger(Widget child) => _StaggerIn(index: order++, child: child);

    Widget tocRow() => stagger(Pressable(
          onTap: onContents,
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Glass(
              radius: 18,
              tint: dark ? const Color(0xE6141518) : const Color(0xE62A2420),
              child: SizedBox(
                key: const ValueKey('menu_toc_row'),
                height: 52,
                child: Stack(children: [
                  Positioned.fill(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: clampedFraction),
                      duration: still ? Duration.zero : const Duration(milliseconds: 450),
                      curve: Fx.spring,
                      builder: (_, v, _) => Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          key: const ValueKey('menu_toc_progress_fill'),
                          widthFactor: v.clamp(0.0, 1.0),
                          heightFactor: 1,
                          child: ColoredBox(
                            color: dark ? const Color(0x3DFFFFFF) : const Color(0x38FFFFFF),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 文字层要铺满整行：Stack 里不定位的子件只按自身高度放在左上角，字会贴顶（主控真机发现）
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(children: [
                        Expanded(
                          child: Text(
                            context.l.tocWithPercent((clampedFraction * 100).floor()),
                            style: const TextStyle(fontSize: 16, color: Colors.white),
                          ),
                        ),
                        const Icon(Icons.format_list_bulleted_rounded, size: 22, color: Colors.white),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ));

    Widget row(String text, Widget trailing, VoidCallback onTap) => stagger(Pressable(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Glass(
              radius: 18,
              child: Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(
                    child: Text(text, style: TextStyle(fontSize: 16, color: label)),
                  ),
                  DefaultTextStyle(
                    style: TextStyle(fontSize: 15, color: label2),
                    child: IconTheme(data: IconThemeData(size: 22, color: label), child: trailing),
                  ),
                ]),
              ),
            ),
          ),
        ));
    Widget squareWidget(Widget icon, String tip, VoidCallback onTap, {Key? key}) => Expanded(
          child: Tooltip(
            message: tip,
            child: Pressable(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Glass(
                  radius: 18,
                  child: SizedBox(key: key, height: 52, child: Center(child: icon)),
                ),
              ),
            ),
          ),
        );
    Widget square(IconData icon, String tip, VoidCallback onTap, {Color? color, Key? key}) =>
        squareWidget(Icon(icon, size: 22, color: color ?? label), tip, onTap, key: key);
    return Stack(children: [
      Positioned.fill(child: GestureDetector(onTap: onDismiss, behavior: HitTestBehavior.opaque)),
      Positioned(
        right: 14,
        bottom: pad.bottom + 54,
        width: 260,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          tocRow(),
          row(context.l.bookmarksAndHighlights, Text('$annotationCount'), onAnnotations),
          row(context.l.searchInBook, const Icon(Icons.search_rounded), onSearch),
          row(context.l.themesAndSettings, Text(context.l.sizeGlyph, style: TextStyle(fontFamily: 'serif', fontSize: 17, color: label)), onStyle),
          stagger(Row(children: [
            square(_turnIcon(pageTurn), context.l.pageTurnModeTapNext(context.l.pageTurnLabel(pageTurn)), onToggleFlow),
            if (onLineGuide != null) ...[
              const SizedBox(width: 8),
              squareWidget(
                LineGuideGlyph(color: lineGuide.enabled ? RC.cinnabar : label, size: 22),
                lineGuide.enabled ? context.l.lineGuideOnTapOff : context.l.lineGuide,
                onLineGuide!,
                key: const ValueKey('menu_line_guide'),
              ),
            ],
            const SizedBox(width: 8),
            square(bookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, bookmarked ? context.l.removeBookmark : context.l.addBookmark,
                onBookmark,
                color: bookmarked ? RC.cinnabar : null),
          ])),
        ]),
      ),
    ]);
  }
}

// ---------------- 选字 / 划线菜单（Apple Books 08–10） ----------------

/// 浅色分段胶囊，放在选区上方，空间不够放下方；带一个小三角指向选区。
class _FloatingMenu extends StatelessWidget {
  final Rect anchor;
  final bool dark;
  final List<Widget> children;
  const _FloatingMenu({required this.anchor, required this.dark, required this.children});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    const h = 46.0;
    final above = anchor.top - h - 12 > pad.top + 8;
    final y = above ? anchor.top - h - 12 : anchor.bottom + 12;
    final sep = dark ? RC.sepDark : RC.sep;
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) items.add(Container(width: 1, height: h, color: sep));
      items.add(children[i]);
    }
    return Positioned(
      top: y.clamp(pad.top + 8, size.height - h - pad.bottom - 8),
      left: 10,
      right: 10,
      child: Center(
        child: _StaggerIn(
          index: 0,
          from: above ? Alignment.bottomCenter : Alignment.topCenter,
          child: Glass(
            radius: 18,
            child: SizedBox(
              height: h,
              // 放不下（窄屏、系统字号大）时整体等比缩小，所有项都看得见，不藏到滚动里
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: items),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  final String text;
  final Color? color;
  final VoidCallback onTap;
  final bool dark;
  const _Item(this.text, this.onTap, {required this.dark, this.color});
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        pressedScale: .92,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Text(text, style: TextStyle(fontSize: 15, color: color ?? (dark ? RC.labelDark : RC.label))),
        ),
      );
}

/// 选中文字后的第一层菜单：高亮标记 | 添加笔记 | 拷贝 | 搜索。
class SelectionMenu extends StatelessWidget {
  final Rect anchor;
  final bool dark;
  final VoidCallback onHighlight;
  final VoidCallback onNote;
  final VoidCallback onCopy;
  final VoidCallback onSearch;
  const SelectionMenu({
    super.key,
    required this.anchor,
    required this.dark,
    required this.onHighlight,
    required this.onNote,
    required this.onCopy,
    required this.onSearch,
  });
  @override
  Widget build(BuildContext context) => _FloatingMenu(anchor: anchor, dark: dark, children: [
        _Item(context.l.highlight, onHighlight, dark: dark),
        _Item(context.l.addNoteToHighlight, onNote, dark: dark),
        _Item(context.l.copy, onCopy, dark: dark),
        _Item(context.l.search, onSearch, dark: dark),
      ]);
}

/// 选色：五个色点 + 下划线（Apple Books 09）。当前色描一圈。
class PaletteMenu extends StatelessWidget {
  final Rect anchor;
  final bool dark;
  final Highlight highlight;
  final ValueChanged<HighlightColor> onColor;
  final VoidCallback onUnderline;
  const PaletteMenu({
    super.key,
    required this.anchor,
    required this.dark,
    required this.highlight,
    required this.onColor,
    required this.onUnderline,
  });
  @override
  Widget build(BuildContext context) {
    final under = highlight.style == HighlightStyle.underline;
    return _FloatingMenu(anchor: anchor, dark: dark, children: [
      for (final c in HighlightColor.values)
        Pressable(
          onTap: () => onColor(c),
          pressedScale: .8,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            // 当前色略放大，换色时弹一下
            child: AnimatedScale(
              scale: !under && highlight.color == c ? 1.18 : 1,
              duration: Fx.medium,
              curve: Fx.spring,
              child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: RC.highlight[c],
                shape: BoxShape.circle,
                border: Border.all(
                  color: !under && highlight.color == c ? (dark ? Colors.white : RC.label) : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            ),
          ),
        ),
      Pressable(
        onTap: onUnderline,
        pressedScale: .8,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13),
          child: Icon(Icons.format_underlined_rounded,
              size: 22, color: under ? RC.accent : (dark ? RC.labelDark : RC.label)),
        ),
      ),
    ]);
  }
}

/// 点已有高亮（Apple Books 10）：高亮标记 | 添加笔记 | 移除 | 拷贝 | 搜索。
/// 移除两步确认；这条写过笔记时，确认层多一个「只去掉划线」（P-30）。
class HighlightMenu extends StatefulWidget {
  final Rect anchor;
  final bool dark;
  final bool hasNote;
  final VoidCallback onPalette;
  final VoidCallback onNote;
  final ValueChanged<bool> onRemove; // true = 保留笔记
  final VoidCallback onCopy;
  final VoidCallback onSearch;
  const HighlightMenu({
    super.key,
    required this.anchor,
    required this.dark,
    required this.hasNote,
    required this.onPalette,
    required this.onNote,
    required this.onRemove,
    required this.onCopy,
    required this.onSearch,
  });
  @override
  State<HighlightMenu> createState() => _HighlightMenuState();
}

class _HighlightMenuState extends State<HighlightMenu> {
  bool confirming = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dark;
    if (confirming) {
      return _FloatingMenu(anchor: widget.anchor, dark: d, children: [
        if (widget.hasNote) ...[
          _Item(context.l.removeHighlightAndNote, () => widget.onRemove(false), dark: d, color: RC.danger),
          _Item(context.l.removeHighlightOnly, () => widget.onRemove(true), dark: d),
        ] else
          _Item(context.l.confirmRemove, () => widget.onRemove(false), dark: d, color: RC.danger),
      ]);
    }
    return _FloatingMenu(anchor: widget.anchor, dark: d, children: [
      _Item(context.l.highlight, widget.onPalette, dark: d),
      _Item(widget.hasNote ? context.l.viewNote : context.l.addNoteToHighlight, widget.onNote, dark: d),
      _Item(context.l.remove, () {
        setState(() => confirming = true);
        _reset = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => confirming = false);
        });
      }, dark: d, color: RC.danger),
      _Item(context.l.copy, widget.onCopy, dark: d),
      _Item(context.l.search, widget.onSearch, dark: d),
    ]);
  }
}

class ReaderHint extends StatelessWidget {
  final String text;
  const ReaderHint({super.key, required this.text});
  @override
  Widget build(BuildContext context) => Positioned(
        left: 0,
        right: 0,
        bottom: MediaQuery.paddingOf(context).bottom + 64,
        child: IgnorePointer(
          child: Center(
            child: _StaggerIn(
              index: 0,
              from: Alignment.bottomCenter,
              child: Glass(
                radius: 20,
                tint: const Color(0xB82A2C30),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 14)),
              ),
            ),
          ),
        ),
      );
}

/// 错误横幅：原样显示错误（D-026），可选中复制。
class ReaderErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onClose;
  const ReaderErrorBanner({super.key, required this.message, required this.onClose});
  @override
  Widget build(BuildContext context) => Positioned(
        top: MediaQuery.paddingOf(context).top + 56,
        left: 16,
        right: 16,
        child: Material(
          color: const Color(0xFF2A2C30),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(Icons.error_outline_rounded, color: Color(0xFFFF8A7A), size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SelectableText(message, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4)),
              ),
              IconButton(
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                tooltip: context.l.close,
              ),
            ]),
          ),
        ),
      );
}

