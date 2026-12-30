// 书笺 · 阅读引擎桥协议（主控所有、主控实现）。
// WebView 里的 assets/reader/bridge.js 与 Dart 端 lib/reader/ 之间只通过这些 JSON 消息对话。
//
// JS → Dart：window.Shujian.postMessage(JSON.stringify({type, ...}))
// Dart → JS：controller.runJavaScript('bridge.handle(<json>)')

/// JS → Dart 的事件类型。
abstract final class ReaderEvent {
  /// 引擎页面加载完成，可以发 open。 {}
  static const ready = 'ready';

  /// 书打开了。{title, author, toc:[{label, href, subitems:[...]}], sectionFractions:[..], fixedLayout:bool, hasText:bool}
  static const opened = 'opened';

  /// 翻页/跳转后。{cfi, fraction, tocLabel, tocHref, pageLabel?}
  static const relocate = 'relocate';

  /// 用户选中了文字（手指抬起后）。{cfiRange, text, rect:{x,y,w,h}}（rect 是 WebView 内 CSS 像素）
  /// merge：新选区和书上已有划线重叠时给出并集 {cfiRange, text, absorbed:[被并进来的划线的 cfiRange]}，否则 null。
  static const selection = 'selection';
  static const selectionCleared = 'selectionCleared';

  /// 跨页选字（foliate P11）：拖选区一端顶在页尾停住了（松手就翻到下一页接着选）。{}
  static const selectionEdgeHold = 'selectionEdgeHold';

  /// 跨页选字：已翻到下一页，选区接上了下一页第一个字。{}
  static const selectionCrossedPage = 'selectionCrossedPage';

  /// 点到了已有高亮。{cfiRange, rect}
  static const annotationTap = 'annotationTap';

  /// 点空白处。{zone: 'left'|'center'|'right', y: 0–1 竖直位置}
  static const tap = 'tap';

  /// 仿真翻页的横滑手势。{phase:'start', dir:1|-1, x, y, y0} / {phase:'move', x, y} / {phase:'end', x, y, vx}
  /// 坐标是 WebView 视口 CSS 像素（= Flutter 逻辑像素）。
  static const curl = 'curl';

  /// 搜索结果（流式）。{done:bool, items:[{cfi, excerpt:{pre, match, post}, label}]}
  static const search = 'search';

  /// 出错。{stage, message, stack?}：原样显示，不改写。
  static const error = 'error';

  /// 不影响读书的问题（照原话进诊断日志，不在读书页上弹）。{stage, message}
  static const warn = 'warn';

  /// 用户改了字号，但书里大部分正文没跟着变（书在自己的 CSS / style 属性里把字号写成了 px、pt 等绝对值）。
  /// {fontSize, ratio: 没变的正文占比 %, rules: [书里写死字号的规则原文，最多 3 条], section}
  static const fontSizeIgnored = 'fontSizeIgnored';

  /// probe 的结果。{title, author, coverBase64?, coverMime?}
  static const probed = 'probed';

  /// 固定版式的一页加载后：{index, hasText}。hasText=false 表示扫描页，不能划线（P-02）。
  static const pageText = 'pageText';

  /// 逐行导读移出当前页首/页末时请求翻页：{dir: 1 | -1}。
  static const lineGuideTurn = 'lineGuideTurn';
  static const lineGuideDim = 'lineGuideDim'; // {opacity}：导读遮罩当前实际压暗多少（没显示时为 0）
}

/// Dart → JS 的命令类型。
abstract final class ReaderCommand {
  /// {url, lastCfi?, annotations:[{value:cfiRange, color, style}], style:ReaderStyle}
  static const open = 'open';
  static const probe = 'probe'; // {url}
  static const goTo = 'goTo'; // {target: cfi | href} 或 {fraction}
  static const next = 'next';
  static const prev = 'prev';
  static const addAnnotation = 'addAnnotation'; // {value, color, style}
  static const removeAnnotation = 'removeAnnotation'; // {value}
  static const setStyle = 'setStyle'; // ReaderStyle
  /// 拖动字号滑杆时的实时预览：{fontSize}。只改 CSS 变量、不触发整章重排与 relocate。
  static const previewFontSize = 'previewFontSize';
  /// 逐行导读移动一行：{delta: 1 | -1}。
  static const lineGuideStep = 'lineGuideStep';
  static const search = 'search'; // {query}
  static const clearSearch = 'clearSearch';
  static const clearSelection = 'clearSelection';
  /// 选区稳定（长按松手 / 拖把手结束，原生信号见 selection_settle.dart）：引擎把越出当前页的选区端点夹回本页。
  static const settleSelection = 'settleSelection';
  static const flash = 'flash'; // {value: cfiRange}：回到原文后闪烁约 1 秒
}

/// 逐行导读档位：关闭，或开启后的背景压暗程度（none = 只有导读条不压暗）。
/// 显示名由界面按语言给（lib/reader/reader_l10n.dart）。
enum LineGuide {
  off(0.0),
  high(0.55),
  mid(0.38),
  low(0.20),
  none(0.0);

  final double dimOpacity;
  bool get enabled => this != LineGuide.off;
  const LineGuide(this.dimOpacity);

  static LineGuide byName(String? name) =>
      LineGuide.values.firstWhere((v) => v.name == name, orElse: () => LineGuide.off);
}

/// 排版设置（Aa 面板）。
/// 翻页方式。前三种是左右分页，后两种是上下排版。
/// 显示名和说明由界面按语言给（lib/reader/reader_l10n.dart）。
enum PageTurn {
  curl(scrolled: false),
  slide(scrolled: false),
  fade(scrolled: false),
  scroll(scrolled: true),
  tapScroll(scrolled: true);

  final bool scrolled;
  const PageTurn({required this.scrolled});

  static PageTurn byName(String? name) =>
      PageTurn.values.firstWhere((p) => p.name == name, orElse: () => PageTurn.slide);
}

class ReaderStyle {
  final double fontSize; // px，默认 19（范围 12–40）
  final double lineHeight; // 默认 1.7
  final String fontFamily; // 字体 id：'serif'（宋体）| 'sans'（黑体）| 下载字体 id（如 'lxgw-wenkai'）
  final String background; // '#RRGGBB'
  final String foreground;
  final PageTurn pageTurn;
  bool get scrolled => pageTurn.scrolled;
  // 以下照 Apple Books「自定义主题」（docs/design/阅读页-照苹果图书.md）
  final bool bold; // 粗体文本
  final double letterSpacing; // 字符间距，em，0–0.2
  final double margin; // 页边空白：foliate 的栏间距 gap，占页宽百分比，2–20，默认 7
  final bool justify; // 两端对齐，默认 true（中文排版习惯）
  final bool volumeKeys; // 音量键翻页（下 = 下一页，上 = 上一页），默认开；只在阅读页生效
  final bool quickHighlight; // 选中即高亮：松手、选区停稳就直接划线（同时生成书摘），默认关
  final bool fullscreen; // 全屏沉浸阅读：隐藏顶部状态栏，并在底角显示时间与电量，默认关
  final LineGuide lineGuide; // 逐行导读（off | high | mid | low | none）
  const ReaderStyle({
    this.fontSize = 19,
    this.lineHeight = 1.7,
    this.fontFamily = 'serif',
    this.background = '#FBFAF7',
    this.foreground = '#1F1E1C',
    this.pageTurn = PageTurn.slide,
    this.bold = false,
    this.letterSpacing = 0,
    this.margin = 7,
    this.justify = true,
    this.volumeKeys = true,
    this.quickHighlight = false,
    this.fullscreen = false,
    this.lineGuide = LineGuide.off,
  });

  ReaderStyle copyWith({
    double? fontSize,
    double? lineHeight,
    String? fontFamily,
    String? background,
    String? foreground,
    PageTurn? pageTurn,
    bool? bold,
    double? letterSpacing,
    double? margin,
    bool? justify,
    bool? volumeKeys,
    bool? quickHighlight,
    bool? fullscreen,
    LineGuide? lineGuide,
  }) =>
      ReaderStyle(
        fontSize: fontSize ?? this.fontSize,
        lineHeight: lineHeight ?? this.lineHeight,
        fontFamily: fontFamily ?? this.fontFamily,
        background: background ?? this.background,
        foreground: foreground ?? this.foreground,
        pageTurn: pageTurn ?? this.pageTurn,
        bold: bold ?? this.bold,
        letterSpacing: letterSpacing ?? this.letterSpacing,
        margin: margin ?? this.margin,
        justify: justify ?? this.justify,
        volumeKeys: volumeKeys ?? this.volumeKeys,
        quickHighlight: quickHighlight ?? this.quickHighlight,
        fullscreen: fullscreen ?? this.fullscreen,
        lineGuide: lineGuide ?? this.lineGuide,
      );

  Map<String, Object> toJson() => {
        'fontSize': fontSize,
        'lineHeight': lineHeight,
        'fontFamily': fontFamily,
        'background': background,
        'foreground': foreground,
        'pageTurn': pageTurn.name,
        'scrolled': scrolled, // 引擎按它切排版方向
        'bold': bold,
        'letterSpacing': letterSpacing,
        'margin': margin,
        'justify': justify,
        'volumeKeys': volumeKeys,
        'quickHighlight': quickHighlight,
        'fullscreen': fullscreen,
        'lineGuide': lineGuide.name,
        'lineGuideDim': lineGuide.dimOpacity, // 压暗值唯一来源，引擎照用
      };

  /// 旧版本存的设置缺字段时用默认值补齐。
  factory ReaderStyle.fromJson(Map<String, dynamic> m) {
    const d = ReaderStyle();
    double n(String k, double v) => (m[k] as num?)?.toDouble() ?? v;
    final rawFamily = m['fontFamily'] as String?;
    return ReaderStyle(
      fontSize: n('fontSize', d.fontSize),
      lineHeight: n('lineHeight', d.lineHeight),
      fontFamily: rawFamily != null && rawFamily.isNotEmpty ? rawFamily : d.fontFamily,
      background: m['background'] as String? ?? d.background,
      foreground: m['foreground'] as String? ?? d.foreground,
      // 旧版只存了 scrolled：true 对应「上下滚动」
      pageTurn: m['pageTurn'] != null
          ? PageTurn.byName(m['pageTurn'] as String?)
          : (m['scrolled'] == true ? PageTurn.scroll : d.pageTurn),
      bold: m['bold'] as bool? ?? d.bold,
      letterSpacing: n('letterSpacing', d.letterSpacing),
      margin: n('margin', d.margin),
      justify: m['justify'] as bool? ?? d.justify,
      volumeKeys: m['volumeKeys'] as bool? ?? d.volumeKeys,
      quickHighlight: m['quickHighlight'] as bool? ?? d.quickHighlight,
      fullscreen: m['fullscreen'] as bool? ?? d.fullscreen,
      lineGuide: LineGuide.byName(m['lineGuide'] as String?),
    );
  }
}
