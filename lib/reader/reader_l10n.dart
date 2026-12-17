// 阅读器里各种「选项」的显示名：翻页方式、逐行导读档位、阅读主题、字体。
// 选项本身（枚举、字体清单、主题色）只存身份和数据；显示给人看的名字在这里按界面语言取，
// 文字都在 lib/l10n/strings.jsonl 里。
import '../contracts/reader_bridge.dart' show LineGuide, PageTurn;
import '../l10n/l10n.dart';
import 'reader_fonts.dart' show ReaderFontSpec;
import 'reader_sheets.dart' show ReaderTheme;

extension ReaderL10n on L10n {
  String pageTurnLabel(PageTurn p) => switch (p) {
        PageTurn.curl => turnCurl,
        PageTurn.slide => turnSlide,
        PageTurn.fade => turnFade,
        PageTurn.scroll => turnScroll,
        PageTurn.tapScroll => turnTapScroll,
      };

  String pageTurnHint(PageTurn p) => switch (p) {
        PageTurn.curl => turnCurlHint,
        PageTurn.slide => turnSlideHint,
        PageTurn.fade => turnFadeHint,
        PageTurn.scroll => turnScrollHint,
        PageTurn.tapScroll => turnTapScrollHint,
      };

  String lineGuideLabel(LineGuide g) => switch (g) {
        LineGuide.off => guideOff,
        LineGuide.high => guideHigh,
        LineGuide.mid => guideMid,
        LineGuide.low => guideLow,
        LineGuide.none => guideNone,
      };

  String readerThemeName(ReaderTheme t) => switch (t.id) {
        'original' => themeOriginal,
        'quiet' => themeQuiet,
        'paper' => themePaper,
        'bold' => themeBold,
        'calm' => themeCalm,
        'night' => themeNight,
        _ => t.id,
      };

  /// 清单里的字体按语言给名字；清单以外的（测试里临时造的）用它自己带的名字。
  String fontName(ReaderFontSpec f) => switch (f.id) {
        'serif' => fontSystemSerif,
        'sans' => fontSystemSans,
        'lxgw-wenkai' => fontLxgwWenkai,
        'lxgw-neo-zhisong' => fontLxgwNeoZhisong,
        'zhuque-fangsong' => fontZhuqueFangsong,
        'lxgw-neo-xihei' => fontLxgwNeoXihei,
        _ => f.name,
      };

  String fontSubtitle(ReaderFontSpec f) => switch (f.id) {
        'serif' => fontSystemSerifSub,
        'sans' => fontSystemSansSub,
        'lxgw-wenkai' => fontLxgwWenkaiSub,
        'lxgw-neo-zhisong' => fontLxgwNeoZhisongSub,
        'zhuque-fangsong' => fontZhuqueFangsongSub,
        'lxgw-neo-xihei' => fontLxgwNeoXiheiSub,
        _ => f.subtitle,
      };

  /// 字体的估算大小；没有大小信息时返回空串。
  String fontSize(ReaderFontSpec f) {
    final b = f.approxBytes;
    if (b == null || b <= 0) return '';
    final mb = b / (1024 * 1024);
    return approxMb(mb >= 10 ? '${mb.round()}' : mb.toStringAsFixed(1));
  }
}
