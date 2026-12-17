import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../design/cover_tones.dart';
import '../../design/fx.dart';

/// 书笺外观令牌（视觉语言 v2，docs/design/视觉语言-v2.md）：
/// - 去掉 Material 默认蓝紫：强调色改为家族朱砂 / 墨色，并支持由封面取色（[CoverTones]）派生动态强调色；
/// - 全部圆角改走连续曲率超椭圆（[Fx.squircle]）；
/// - 浮层与玻璃底色令牌集中管理，页面中不得写死色值；
/// - 标题粗而紧（w600、字距 -0.5），副标题浅色拉开层次，全 App 不使用 w700 及以上字重。
@immutable
class Tok extends ThemeExtension<Tok> {
  // ---- 字号 ----
  static const double titleSize = 30.0;
  static const double groupSize = 18.0;
  static const double bodySize = 16.0;
  static const double actionSize = 15.0;
  static const double metaSize = 13.0;
  static const double microSize = 11.5;

  // ---- 间距与尺寸 ----
  static const double pageInset = 20.0;
  static const double cardPadding = 16.0;
  static const double chipHeight = 36.0;
  static const double touchSize = 44.0;
  static const double navCapsuleHeight = 62.0;
  static const double navBottomMargin = 16.0;
  static const double highlightBarWidth = 3.0;
  static const double tabletBreakpoint = 700.0;
  static const double circleBtnSize = 40.0;

  // ---- 超椭圆圆角（视觉语言 v2：卡片 22–28，胶囊取高度的一半，封面 10） ----
  static const double cardRadius = 24.0;
  static const double sheetRadius = 28.0;
  static const double controlRadius = 14.0;
  static const double coverRadius = 10.0;
  static const double chipRadius = 18.0;
  static const double navRadius = 31.0;

  static ShapeBorder cardShape({BorderSide side = BorderSide.none}) =>
      Fx.squircle(cardRadius, side: side);

  static ShapeBorder sheetShape({BorderSide side = BorderSide.none}) =>
      Fx.squircle(sheetRadius, side: side);

  static ShapeBorder controlShape({BorderSide side = BorderSide.none}) =>
      Fx.squircle(controlRadius, side: side);

  static ShapeBorder coverShape({BorderSide side = BorderSide.none}) =>
      Fx.squircle(coverRadius, side: side);

  static ShapeBorder pillShape(double height, {BorderSide side = BorderSide.none}) =>
      Fx.squircle(height / 2, side: side);

  // ---- 家族自有记号与固定语义色 ----
  /// 家族朱砂红：用于主强调色与「有笔记」小圆点标记。
  static const Color cinnabar = Color(0xFFC23F2A);

  /// 深色模式朱砂亮调。
  static const Color cinnabarDark = Color(0xFFE05D49);

  /// 底部提示条撤销按钮琥珀色（保留兼容常量；新提示条按明暗取 `tok.toastActionFg`）。
  static const Color toastAction = Color(0xFFF0C36A);

  /// 浅色警示琥珀色 / 深色警示琥珀色（诊断页警告级别）。
  static const Color diagWarningLight = Color(0xFFC87A14);
  static const Color diagWarningDark = Color(0xFFF0B44A);

  /// 提示条前景白色（保留兼容常量，亦用作危险实心按钮前景）。
  static const Color toastFg = Color(0xFFFFFFFF);

  /// 透明色常量，避免页面里引用 Colors.transparent。
  static const Color transparent = Color(0x00000000);

  /// 书摘原文使用的宋体族名（系统自带思源宋体）。
  static const String serifFamily = 'serif';

  /// 默认的汉字字形（简体中文）。界面是日文时换成日文字形，见 [hanLocaleFor]。
  static const Locale defaultHanLocale = Locale('zh', 'CN');

  // ---- 高亮五色（与阅读引擎一致） ----
  static const Color highlightYellow = Color(0xFFF7D154);
  static const Color highlightGreen = Color(0xFF8FD19E);
  static const Color highlightBlue = Color(0xFF8EC5F2);
  static const Color highlightPink = Color(0xFFF4A3C0);
  static const Color highlightPurple = Color(0xFFC3A6F0);

  // ---- 笔记库七色（对应 FolderColor，照 ColorOS 笔记新建笔记库） ----
  static const Color folderOrange = Color(0xFFF59532);
  static const Color folderRed = Color(0xFFEC675B);
  static const Color folderYellow = Color(0xFFF7C631);
  static const Color folderGreen = Color(0xFF4DB86B);
  static const Color folderBlue = Color(0xFF3B9EFF);
  static const Color folderPurple = Color(0xFF8B7AF5);
  static const Color folderGray = Color(0xFFA3A8B2);

  // ---- 普通便签富文本字色（对应 NoteInk，家族印泥/墨色系，浅深色各一套） ----
  static const Color noteInkRedLight = Color(0xFFC23F2A);
  static const Color noteInkOrangeLight = Color(0xFFC86A1B);
  static const Color noteInkGreenLight = Color(0xFF2D7D53);
  static const Color noteInkBlueLight = Color(0xFF2665A8);
  static const Color noteInkPurpleLight = Color(0xFF7B4DA8);

  static const Color noteInkRedDark = Color(0xFFEB6F5C);
  static const Color noteInkOrangeDark = Color(0xFFF09D4F);
  static const Color noteInkGreenDark = Color(0xFF5DC48B);
  static const Color noteInkBlueDark = Color(0xFF69AEF5);
  static const Color noteInkPurpleDark = Color(0xFFB790E8);

  // ---- 低饱和度占位封面色板（书名哈希决定） ----
  static const List<Color> coverPalettesLight = [
    Color(0xFF6B7B8C), // 青灰
    Color(0xFF8A7A6A), // 陶褐
    Color(0xFF6E8275), // 松绿
    Color(0xFF8C727D), // 藕荷
    Color(0xFF7A6F62), // 棕灰
    Color(0xFF8C8265), // 枯草
    Color(0xFF687E85), // 黛蓝
    Color(0xFF857068), // 赭灰
  ];

  static const List<Color> coverPalettesDark = [
    Color(0xFF475361),
    Color(0xFF5E5247),
    Color(0xFF49594F),
    Color(0xFF614D56),
    Color(0xFF594F45),
    Color(0xFF5E5742),
    Color(0xFF435459),
    Color(0xFF5B4A44),
  ];

  /// 占位封面上的文字颜色与书脊压痕色。
  static const Color coverInk = Color(0xFFF7F6F2);
  static const Color coverInkMuted = Color(0xCCF7F6F2);
  static const Color coverSpineShade = Color(0x28000000);
  static const Color coverSpineHighlight = Color(0x1EFFFFFF);

  const Tok({
    required this.bg,
    required this.card,
    required this.cardTranslucent,
    required this.fill,
    required this.fill2,
    required this.label,
    required this.label2,
    required this.label3,
    required this.accent,
    required this.onAccent,
    required this.ink,
    required this.onInk,
    required this.sep,
    required this.danger,
    required this.shadow,
    required this.toastBg,
    required this.toastText,
    required this.toastActionFg,
    required this.diagWarning,
    required this.glassSheetTint,
    required this.glassPillActiveFill,
    required this.glassPillActiveRim,
    required this.excerptBg,
    required this.excerptText,
    required this.matchBg,
    required this.matchText,
    required this.navBg,
    required this.navBorder,
    required this.scrim,
    required this.folderBack,
    required this.dark,
    this.hanLocale = defaultHanLocale,
  });

  final Color bg;
  final Color card;
  final Color cardTranslucent;
  final Color fill;
  final Color fill2;
  final Color label;
  final Color label2;
  final Color label3;
  final Color accent;
  final Color onAccent;
  final Color ink;
  final Color onInk;
  final Color sep;
  final Color danger;
  final Color shadow;
  final Color toastBg;
  final Color toastText;
  final Color toastActionFg;
  final Color diagWarning;
  final Color glassSheetTint;
  final Color glassPillActiveFill;
  final Color glassPillActiveRim;
  final Color excerptBg;
  final Color excerptText;
  final Color matchBg;
  final Color matchText;
  final Color navBg;
  final Color navBorder;
  final Color scrim;
  final Color folderBack;
  final bool dark;

  /// 汉字按哪种语言的字形画（同一个字中日字形不同）。跟着界面语言走，由 [ShujianTheme.localized] 设定。
  final Locale hanLocale;

  /// 换一种汉字字形，其余不变。
  Tok withHanLocale(Locale locale) => locale == hanLocale
      ? this
      : Tok(
          bg: bg,
          card: card,
          cardTranslucent: cardTranslucent,
          fill: fill,
          fill2: fill2,
          label: label,
          label2: label2,
          label3: label3,
          accent: accent,
          onAccent: onAccent,
          ink: ink,
          onInk: onInk,
          sep: sep,
          danger: danger,
          shadow: shadow,
          toastBg: toastBg,
          toastText: toastText,
          toastActionFg: toastActionFg,
          diagWarning: diagWarning,
          glassSheetTint: glassSheetTint,
          glassPillActiveFill: glassPillActiveFill,
          glassPillActiveRim: glassPillActiveRim,
          excerptBg: excerptBg,
          excerptText: excerptText,
          matchBg: matchBg,
          matchText: matchText,
          navBg: navBg,
          navBorder: navBorder,
          scrim: scrim,
          folderBack: folderBack,
          dark: dark,
          hanLocale: locale,
        );

  /// 浅色主题（暖宣纸钛白 + 家族墨色/朱砂，去掉蓝紫模板感）
  static const Tok light = Tok(
    bg: Color(0xFFF4F3EF),
    card: Color(0xFFFFFFFF),
    cardTranslucent: Color(0xE6FFFFFF),
    fill: Color(0xFFE6E4DE),
    fill2: Color(0xFFEFEDE8),
    label: Color(0xFF1A1B1E),
    label2: Color(0xFF63656B),
    label3: Color(0xFF9C9E9F),
    accent: cinnabar,
    onAccent: Color(0xFFFFFFFF),
    ink: Color(0xFF1D1D1F),
    onInk: Color(0xFFFFFFFF),
    sep: Color(0x14000000),
    danger: Color(0xFFD2453B),
    shadow: Color(0x16000000),
    toastBg: Color(0xE8FAF9F6),
    toastText: Color(0xFF1A1B1E),
    toastActionFg: cinnabar,
    diagWarning: diagWarningLight,
    glassSheetTint: Color(0xDCFAF9F6),
    glassPillActiveFill: Color(0xCCFFFFFF),
    glassPillActiveRim: Color(0xE6FFFFFF),
    excerptBg: Color(0xFFEFEDE8),
    excerptText: Color(0xFF494B52),
    matchBg: Color(0x55F7D154),
    matchText: Color(0xFF1A1B1E),
    navBg: Color(0x9EFFFFFF),
    navBorder: Color(0x14000000),
    scrim: Color(0x3D000000),
    folderBack: Color(0xFFE3E0D8),
    dark: false,
  );

  /// 深色主题（玄墨深灰 + 亮朱砂/素白墨色，透出暗部色光）
  static const Tok darkTok = Tok(
    bg: Color(0xFF0E0F12),
    card: Color(0xFF1A1B1F),
    cardTranslucent: Color(0xDB1C1D22),
    fill: Color(0xFF2B2C32),
    fill2: Color(0xFF222328),
    label: Color(0xFFF0EFF2),
    label2: Color(0xFF999BA3),
    label3: Color(0xFF62656D),
    accent: cinnabarDark,
    onAccent: Color(0xFFFFFFFF),
    ink: Color(0xFFF2F0EC),
    onInk: Color(0xFF141518),
    sep: Color(0x18FFFFFF),
    danger: Color(0xFFE5685E),
    shadow: Color(0x66000000),
    toastBg: Color(0xE022232A),
    toastText: Color(0xFFF0EFF2),
    toastActionFg: Color(0xFFF0C36A),
    diagWarning: diagWarningDark,
    glassSheetTint: Color(0xDB1A1B1F),
    glassPillActiveFill: Color(0x2BFFFFFF),
    glassPillActiveRim: Color(0x2EFFFFFF),
    excerptBg: Color(0xFF222328),
    excerptText: Color(0xFFB7B9C0),
    matchBg: Color(0x4DF7D154),
    matchText: Color(0xFFF0EFF2),
    navBg: Color(0x941C1D21),
    navBorder: Color(0x1CFFFFFF),
    scrim: Color(0x6B000000),
    folderBack: Color(0xFF292B31),
    dark: true,
  );

  static Tok of(BuildContext context) {
    final ext = Theme.of(context).extension<Tok>();
    if (ext != null) return ext;
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.dark ? darkTok : light;
  }

  /// 由封面取色派生的动态强调色：浅色压暗保对比，深色提亮保通透；无封面取色时回落家族朱砂。
  Color dynamicAccent(CoverTones? tones) {
    if (tones == null) return accent;
    final hsl = HSLColor.fromColor(tones.main);
    final sat = hsl.saturation.clamp(0.32, 0.72);
    final light = dark ? hsl.lightness.clamp(0.56, 0.72) : hsl.lightness.clamp(0.34, 0.48);
    return hsl.withSaturation(sat).withLightness(light).toColor();
  }

  /// 为 [AmbientBackdrop] 调和过的流动背景色组（2–3 色），深浅模式都柔和自然不刺眼。
  List<Color> ambientColors(CoverTones tones) {
    Color tune(Color raw, {required double satMin, required double satMax, required double lightMin, required double lightMax}) {
      final hsl = HSLColor.fromColor(raw);
      return hsl
          .withSaturation(hsl.saturation.clamp(satMin, satMax))
          .withLightness(hsl.lightness.clamp(lightMin, lightMax))
          .toColor();
    }

    if (dark) {
      return [
        tune(tones.main, satMin: 0.28, satMax: 0.56, lightMin: 0.24, lightMax: 0.36),
        tune(tones.second, satMin: 0.24, satMax: 0.50, lightMin: 0.20, lightMax: 0.32),
      ];
    }
    return [
      tune(tones.main, satMin: 0.28, satMax: 0.58, lightMin: 0.64, lightMax: 0.78),
      tune(tones.second, satMin: 0.24, satMax: 0.52, lightMin: 0.68, lightMax: 0.82),
    ];
  }

  /// 高亮五色映射。
  Color highlightColor(HighlightColor c) => switch (c) {
        HighlightColor.yellow => highlightYellow,
        HighlightColor.green => highlightGreen,
        HighlightColor.blue => highlightBlue,
        HighlightColor.pink => highlightPink,
        HighlightColor.purple => highlightPurple,
      };

  /// 笔记库七色映射（对应 FolderColor）。
  Color folderColor(FolderColor c) => switch (c) {
        FolderColor.orange => folderOrange,
        FolderColor.red => folderRed,
        FolderColor.yellow => folderYellow,
        FolderColor.green => folderGreen,
        FolderColor.blue => folderBlue,
        FolderColor.purple => folderPurple,
        FolderColor.gray => folderGray,
      };

  /// 便签富文本字色映射（浅色和深色各一套，深色下提亮保清晰度）。
  Color noteInkColor(NoteInk ink) => switch (ink) {
        NoteInk.red => dark ? noteInkRedDark : noteInkRedLight,
        NoteInk.orange => dark ? noteInkOrangeDark : noteInkOrangeLight,
        NoteInk.green => dark ? noteInkGreenDark : noteInkGreenLight,
        NoteInk.blue => dark ? noteInkBlueDark : noteInkBlueLight,
        NoteInk.purple => dark ? noteInkPurpleDark : noteInkPurpleLight,
      };

  /// 笔记库七色对应的柔和渐变终色。
  Color folderGradientEnd(FolderColor c) {
    final base = folderColor(c);
    final hsl = HSLColor.fromColor(base);
    return hsl
        .withHue((hsl.hue + 18) % 360)
        .withLightness((hsl.lightness + (dark ? -0.08 : 0.14)).clamp(0.25, 0.85))
        .toColor();
  }

  /// 按书名确定性哈希取低饱和占位封面底色。
  Color coverColorForTitle(String title) {
    var hash = 2166136261;
    for (final unit in title.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    final list = dark ? coverPalettesDark : coverPalettesLight;
    return list[hash % list.length];
  }

  // ---- 排版预设（最高字重 w600，绝不用 w700+） ----
  TextStyle get pageTitleStyle => TextStyle(
        fontSize: titleSize,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.5,
        color: label,
        height: 1.2,
        locale: hanLocale,
      );

  TextStyle get groupTitleStyle => TextStyle(
        fontSize: groupSize,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.25,
        color: label,
        height: 1.28,
        locale: hanLocale,
      );

  TextStyle get cardTitleStyle => TextStyle(
        fontSize: bodySize,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.15,
        color: label,
        height: 1.35,
        locale: hanLocale,
      );

  TextStyle get bodyStyle => TextStyle(
        fontSize: bodySize,
        fontWeight: FontWeight.w400,
        color: label,
        height: 1.6,
        locale: hanLocale,
      );

  TextStyle get actionStyle => TextStyle(
        fontSize: actionSize,
        fontWeight: FontWeight.w500,
        color: label,
        height: 1.3,
        locale: hanLocale,
      );

  TextStyle get metaStyle => TextStyle(
        fontSize: metaSize,
        fontWeight: FontWeight.w400,
        color: label2,
        height: 1.4,
        locale: hanLocale,
      );

  TextStyle get microStyle => TextStyle(
        fontSize: microSize,
        fontWeight: FontWeight.w400,
        color: label2,
        height: 1.3,
        locale: hanLocale,
      );

  TextStyle get excerptStyle => TextStyle(
        fontFamily: serifFamily,
        fontSize: 15.5,
        fontWeight: FontWeight.w400,
        color: excerptText,
        height: 1.65,
        locale: hanLocale,
      );

  // ---- 阴影预设 ----
  List<BoxShadow> get cardShadow => dark
      ? [
          BoxShadow(
            color: shadow.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ]
      : [
          BoxShadow(
            color: shadow.withValues(alpha: 0.06),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ];

  List<BoxShadow> get floatingShadow => [
        BoxShadow(
          color: shadow.withValues(alpha: dark ? 0.48 : 0.12),
          blurRadius: 28,
          offset: const Offset(0, 10),
        ),
      ];

  @override
  Tok copyWith() => this;

  @override
  Tok lerp(Tok? other, double t) => (other == null || t < 0.5) ? this : other;
}

/// 汉字用哪种字形：日文界面用日文字形；中文界面用简体中文字形；
/// 英文界面看手机语言里排在前面的中文或日文，都没有就用简体中文（书笺的书和便签大多是中文）。
Locale hanLocaleFor(Locale ui, List<Locale> deviceLocales) {
  if (ui.languageCode == 'ja') return const Locale('ja', 'JP');
  if (ui.languageCode == 'zh') return Tok.defaultHanLocale;
  for (final d in deviceLocales) {
    if (d.languageCode == 'ja') return const Locale('ja', 'JP');
    if (d.languageCode == 'zh') return Tok.defaultHanLocale;
  }
  return Tok.defaultHanLocale;
}

/// 书笺 ThemeData 工厂，供主控在 MaterialApp 中配置浅色/深色（跟随系统）。
/// 彻底移除 Material 默认紫色，所有控件与进度条统一走家族朱砂 / 墨色与超椭圆圆角。
abstract final class ShujianTheme {
  static ThemeData get light => build(Tok.light);
  static ThemeData get dark => build(Tok.darkTok);

  /// 把（可能正在明暗过渡中的）主题换成 [han] 的汉字字形：书笺自己的文字样式和系统控件的文字一起换。
  static ThemeData localized(ThemeData theme, Locale han) {
    final tok = theme.extension<Tok>();
    if (tok == null || tok.hanLocale == han) return theme;
    return theme.copyWith(
      textTheme: _textTheme(theme.textTheme, han),
      extensions: [tok.withHanLocale(han)],
    );
  }

  static ThemeData build(Tok t) {
    final brightness = t.dark ? Brightness.dark : Brightness.light;
    final base = t.dark ? ThemeData.dark() : ThemeData.light();
    final scheme = ColorScheme(
      brightness: brightness,
      primary: t.accent,
      onPrimary: t.onAccent,
      primaryContainer: t.fill,
      onPrimaryContainer: t.label,
      secondary: t.ink,
      onSecondary: t.onInk,
      secondaryContainer: t.fill2,
      onSecondaryContainer: t.label,
      tertiary: Tok.cinnabar,
      onTertiary: Tok.toastFg,
      error: t.danger,
      onError: Tok.toastFg,
      surface: t.card,
      onSurface: t.label,
      onSurfaceVariant: t.label2,
      surfaceContainerHighest: t.fill,
      surfaceContainerHigh: t.fill2,
      surfaceContainer: t.card,
      surfaceContainerLow: t.bg,
      surfaceContainerLowest: t.bg,
      outline: t.sep,
      outlineVariant: t.sep,
      surfaceTint: Tok.transparent,
    );

    return base.copyWith(
      brightness: brightness,
      scaffoldBackgroundColor: t.bg,
      canvasColor: t.bg,
      colorScheme: scheme,
      primaryColor: t.accent,
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: t.accent,
        linearTrackColor: t.fill2,
        circularTrackColor: t.fill2,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: t.accent,
        selectionColor: t.accent.withValues(alpha: 0.18),
        selectionHandleColor: t.accent,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: t.ink,
          foregroundColor: t.onInk,
          elevation: 0,
          shape: Fx.squircle(22),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: t.label,
          side: BorderSide(color: t.sep),
          shape: Fx.squircle(22),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: t.accent,
          shape: Fx.squircle(18),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Tok.transparent,
        surfaceTintColor: Tok.transparent,
        elevation: 0,
        shape: Tok.sheetShape(),
      ),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Tok.transparent,
      hoverColor: Tok.transparent,
      dividerColor: t.sep,
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: Tok.transparent,
        surfaceTintColor: Tok.transparent,
        elevation: 0,
        dragHandleColor: t.label3,
        shape: Tok.sheetShape(),
      ),
      textTheme: _textTheme(base.textTheme.apply(bodyColor: t.label, displayColor: t.label), t.hanLocale),
      extensions: [t],
    );
  }

  static TextTheme _textTheme(TextTheme x, Locale han) => x.copyWith(
        displayLarge: x.displayLarge?.copyWith(
          locale: han,
          fontSize: Tok.titleSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.5,
        ),
        displayMedium: x.displayMedium?.copyWith(
          locale: han,
          fontSize: Tok.titleSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.5,
        ),
        displaySmall: x.displaySmall?.copyWith(
          locale: han,
          fontSize: Tok.titleSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.5,
        ),
        headlineLarge: x.headlineLarge?.copyWith(
          locale: han,
          fontSize: Tok.titleSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.5,
        ),
        headlineMedium: x.headlineMedium?.copyWith(
          locale: han,
          fontSize: Tok.groupSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.25,
        ),
        headlineSmall: x.headlineSmall?.copyWith(
          locale: han,
          fontSize: Tok.groupSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.25,
        ),
        titleLarge: x.titleLarge?.copyWith(
          locale: han,
          fontSize: Tok.groupSize,
          fontWeight: FontWeight.w600,
        ),
        titleMedium: x.titleMedium?.copyWith(
          locale: han,
          fontSize: Tok.bodySize,
          fontWeight: FontWeight.w500,
        ),
        titleSmall: x.titleSmall?.copyWith(
          locale: han,
          fontSize: Tok.actionSize,
          fontWeight: FontWeight.w500,
        ),
        bodyLarge: x.bodyLarge?.copyWith(
          locale: han,
          fontSize: Tok.bodySize,
          fontWeight: FontWeight.w400,
        ),
        bodyMedium: x.bodyMedium?.copyWith(
          locale: han,
          fontSize: Tok.actionSize,
          fontWeight: FontWeight.w400,
        ),
        bodySmall: x.bodySmall?.copyWith(
          locale: han,
          fontSize: Tok.metaSize,
          fontWeight: FontWeight.w400,
        ),
        labelLarge: x.labelLarge?.copyWith(
          locale: han,
          fontSize: Tok.actionSize,
          fontWeight: FontWeight.w500,
        ),
        labelMedium: x.labelMedium?.copyWith(
          locale: han,
          fontSize: Tok.metaSize,
          fontWeight: FontWeight.w500,
        ),
        labelSmall: x.labelSmall?.copyWith(
          locale: han,
          fontSize: Tok.microSize,
          fontWeight: FontWeight.w400,
        ),
      );
}
