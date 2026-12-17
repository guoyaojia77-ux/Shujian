// 界面语言：跟随系统时按手机语言挑；在设置里选了就用选的。书笺自己的文字和系统控件（复制/粘贴菜单等）一起切换。
// 0.1.0 的根因：MaterialApp 没配本地化代理，Flutter 系统控件默认英文。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/design/appearance.dart';
import 'package:shujian/l10n/l10n.dart';
import 'package:shujian/main.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/theme/tokens.dart';

MaterialLocalizations _material(WidgetTester tester) =>
    MaterialLocalizations.of(tester.element(find.byType(Scaffold).first));
L10n _ours(WidgetTester tester) => tester.element(find.byType(Scaffold).first).l;

void main() {
  Future<void> pumpWithSystem(WidgetTester tester, List<Locale> system) async {
    tester.platformDispatcher.localesTestValue = system;
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    // 不带服务启动会进「没能启动」页，用的是同一个 MaterialApp 配置（跟随系统）。
    await tester.pumpWidget(const ShujianApp(startError: 'test'));
    await tester.pumpAndSettle();
  }

  testWidgets('手机是中文：系统控件文字是简体中文（复制、粘贴、剪切、全选）', (tester) async {
    await pumpWithSystem(tester, const [Locale('zh', 'CN')]);
    final l = _material(tester);
    expect(l.copyButtonLabel, '复制');
    expect(l.pasteButtonLabel, '粘贴');
    expect(l.cutButtonLabel, '剪切');
    expect(l.selectAllButtonLabel, '全选');
    expect(_ours(tester).code, 'zh');
  });

  testWidgets('手机是繁体中文：用简体中文（书笺只有简体）', (tester) async {
    await pumpWithSystem(tester, const [Locale('zh', 'TW')]);
    expect(_material(tester).copyButtonLabel, '复制');
    expect(_ours(tester).code, 'zh');
  });

  testWidgets('手机是日文：系统控件和书笺文字都是日文', (tester) async {
    await pumpWithSystem(tester, const [Locale('ja', 'JP')]);
    expect(_material(tester).copyButtonLabel, 'コピー');
    expect(_ours(tester).code, 'ja');
    expect(find.text('書箋を起動できませんでした'), findsOneWidget);
  });

  testWidgets('手机是书笺没有的语言（法文）：用英文', (tester) async {
    await pumpWithSystem(tester, const [Locale('fr', 'FR')]);
    expect(_material(tester).copyButtonLabel, 'Copy');
    expect(_ours(tester).code, 'en');
  });

  testWidgets('设置里选了语言就不跟系统；切换后立刻生效并存下来', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    final appearance = AppearanceController(env.store);
    final language = LanguageController(env.store);
    await language.set(AppLanguage.ja);

    await tester.pumpWidget(ShujianApp(services: env.services, appearance: appearance, language: language));
    await tester.pump(const Duration(milliseconds: 800));
    expect(_material(tester).copyButtonLabel, 'コピー');
    expect(find.text('ホーム'), findsWidgets);

    await language.set(AppLanguage.en);
    await tester.pump(const Duration(milliseconds: 800));
    expect(_material(tester).copyButtonLabel, 'Copy');
    expect(find.text('Home'), findsWidgets);
    expect(await env.store.get(kLanguageKey), 'en');

    final reloaded = LanguageController(env.store);
    await reloaded.load();
    expect(reloaded.value, AppLanguage.en);
  });

  group('汉字字形跟着界面语言（同一个字中日写法不同，以前一律写死成简体中文字形）', () {
    Locale tokLocale(WidgetTester tester) => Tok.of(tester.element(find.byType(Scaffold).first)).hanLocale;
    // 页面上实际画出来的文字用的 locale（样式里带的那个）
    Locale? drawn(WidgetTester tester) {
      final rich = tester.widgetList<RichText>(find.byType(RichText)).first;
      return rich.text.style?.locale ?? (rich.text as TextSpan).children?.first.style?.locale;
    }

    testWidgets('日文界面：日文字形', (tester) async {
      await pumpWithSystem(tester, const [Locale('ja', 'JP')]);
      expect(tokLocale(tester), const Locale('ja', 'JP'));
      expect(Theme.of(tester.element(find.byType(Scaffold).first)).textTheme.bodyMedium?.locale, const Locale('ja', 'JP'));
      expect(drawn(tester), const Locale('ja', 'JP'));
    });

    testWidgets('中文界面：简体中文字形', (tester) async {
      await pumpWithSystem(tester, const [Locale('zh', 'CN')]);
      expect(tokLocale(tester), const Locale('zh', 'CN'));
      expect(drawn(tester), const Locale('zh', 'CN'));
    });

    test('英文界面：看手机语言里排前面的中文或日文，都没有用简体中文', () {
      const en = Locale('en', 'US');
      expect(hanLocaleFor(en, const [Locale('en', 'US'), Locale('ja', 'JP'), Locale('zh', 'CN')]), const Locale('ja', 'JP'));
      expect(hanLocaleFor(en, const [Locale('en', 'US'), Locale('zh', 'TW')]), const Locale('zh', 'CN'));
      expect(hanLocaleFor(en, const [Locale('fr', 'FR')]), const Locale('zh', 'CN'));
    });
  });
}
