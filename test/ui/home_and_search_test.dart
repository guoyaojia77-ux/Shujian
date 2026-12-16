import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/formats.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/app_shell.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/home/home_page.dart';
import 'package:shujian/ui/search/search_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/import_flow.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// 视觉 v2 主页挂载了持续循环漂移的 [AmbientBackdrop]（24s repeat），
/// 在未开启减少动态效果时 `pumpAndSettle` 会因无限帧调度而超时；用定步长推进完成异步加载与有限过渡动画。
Future<void> _pumpWithAmbient(
  WidgetTester tester, {
  Duration total = const Duration(milliseconds: 800),
}) async {
  const step = Duration(milliseconds: 100);
  var elapsed = Duration.zero;
  while (elapsed < total) {
    await tester.pump(step);
    elapsed += step;
  }
}

void main() {
  tearDown(() {
    ShujianToast.dismiss();
  });

  testWidgets('阅读主页空状态显示导入按钮，有书时显示继续阅读大卡和最近读过', (tester) async {
    _setPhoneViewport(tester);
    final emptyEnv = FakeAppEnv.empty();
    addTearDown(emptyEnv.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: emptyEnv.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const Scaffold(body: HomePage()),
        ),
      ),
    );
    await _pumpWithAmbient(tester);

    expect(find.text('书架还是空的'), findsOneWidget);
    expect(find.text('导入书籍'), findsOneWidget);

    final populatedEnv = FakeAppEnv.populated();
    addTearDown(populatedEnv.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: populatedEnv.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const Scaffold(body: HomePage()),
        ),
      ),
    );
    await _pumpWithAmbient(tester);

    expect(find.text('继续阅读'), findsOneWidget);
    expect(find.text('乡土中国（修订本）'), findsWidgets);
    expect(find.text('最近读过'), findsOneWidget);
  });

  testWidgets('导入失败时逐条显示 userMessage 并在下方原样展示 detail（D-026）', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);

    final failImporter = FakeBookImporter(
      env.store,
      customHandler: (_) => const [
        ImportResult.failed(
          ImportFailure(
            fileName: '加密样书.epub',
            code: ImportFailureCode.drmProtected,
            userMessage: '这本书有版权加密，打不开',
            detail: 'META-INF/encryption.xml contains http://www.w3.org/2001/04/xmlenc#aes128-cbc',
          ),
        ),
      ],
    );

    final services = AppServices(
      library: env.store,
      annotations: env.store,
      notes: env.store,
      importer: failImporter,
      reader: env.reader,
      noteLauncher: env.noteLauncher,
      settings: env.store,
      diagnostics: env.diagnostics,
      intake: env.intake,
    );

    await tester.pumpWidget(
      AppScope(
        services: services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: Scaffold(
            body: HomePage(
              filePicker: () async => const [
                PickedBookFile(
                  name: '加密样书.epub',
                  path: '/tmp/加密样书.epub',
                  rawUri: 'file:///tmp/加密样书.epub',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await _pumpWithAmbient(tester);

    await tester.tap(find.text('导入书籍'));
    await _pumpWithAmbient(tester);
    // 任务书 09：导入改为三项面板，选「从手机文件选择」才走 file_picker
    await tester.tap(find.byKey(const ValueKey('import_option_local_files')));
    await _pumpWithAmbient(tester);

    expect(find.text('加密样书.epub'), findsOneWidget);
    expect(find.text('这本书有版权加密，打不开'), findsOneWidget);
    expect(
      find.text('META-INF/encryption.xml contains http://www.w3.org/2001/04/xmlenc#aes128-cbc'),
      findsOneWidget,
    );
  });

  testWidgets('搜索页分组展示「书」与「便签」且高亮命中词', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const Scaffold(body: SearchPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('search_input_field')), '乡土');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text('书 · 1'), findsOneWidget);
    expect(find.textContaining('便签 · '), findsOneWidget);
  });

  testWidgets('窄屏下超长中英文书名与作者名正常两行/单行截断不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const AppShell(),
        ),
      ),
    );
    await _pumpWithAmbient(tester);

    await tester.tap(find.text('书库').last);
    await _pumpWithAmbient(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('继续阅读大卡片显示 book.progressChapter，无章节时不显示', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const Scaffold(body: HomePage()),
        ),
      ),
    );
    await _pumpWithAmbient(tester);

    expect(find.text('第四章 差序格局'), findsOneWidget);

    final noChapterEnv = FakeAppEnv.empty();
    addTearDown(noChapterEnv.store.dispose);
    noChapterEnv.store.seedBook(
      const Book(
        id: 'book-no-ch',
        title: '无章节测试书',
        author: '测试作者',
        format: BookFormat.epub,
        filePath: '/books/no-ch/source.epub',
        readerFilePath: '/books/no-ch/source.epub',
        fileHash: 'hash-no-ch',
        sizeBytes: 1000,
        coverPath: null,
        shelfId: kDefaultShelfId,
        addedAt: 100,
        lastOpenedAt: 200,
        progressFraction: 0.25,
      ),
    );

    await tester.pumpWidget(
      AppScope(
        services: noChapterEnv.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const Scaffold(body: HomePage()),
        ),
      ),
    );
    await _pumpWithAmbient(tester);

    expect(find.text('无章节测试书'), findsWidgets);
    expect(find.text('第四章 差序格局'), findsNothing);
    expect(find.text('已读 25%'), findsOneWidget);
  });

  testWidgets('手机端 AppShell 底部三栏胶囊切换正常，右上角搜索可进入，深色模式下完整渲染无异常', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          darkTheme: ShujianTheme.dark,
          themeMode: ThemeMode.dark,
          home: const AppShell(),
        ),
      ),
    );
    await _pumpWithAmbient(tester);

    final bottomNav = find.byKey(const ValueKey('phone_bottom_nav_capsule'));
    expect(bottomNav, findsOneWidget);
    expect(find.byKey(const ValueKey('ipad_top_nav_capsule')), findsNothing);
    expect(find.descendant(of: bottomNav, matching: find.text('主页')), findsOneWidget);
    expect(find.descendant(of: bottomNav, matching: find.text('书库')), findsOneWidget);
    expect(find.descendant(of: bottomNav, matching: find.text('便签')), findsOneWidget);
    expect(find.descendant(of: bottomNav, matching: find.text('搜索')), findsNothing);

    await tester.tap(find.descendant(of: bottomNav, matching: find.text('书库')));
    await _pumpWithAmbient(tester);
    expect(find.text('小岛经济学'), findsWidgets);

    await tester.tap(find.descendant(of: bottomNav, matching: find.text('便签')));
    await _pumpWithAmbient(tester);
    expect(find.text('每日复述'), findsOneWidget);
    expect(find.byKey(const ValueKey('notes_new_sticky_fab')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('notes_search_btn')));
    await _pumpWithAmbient(tester);
    expect(find.byKey(const ValueKey('search_input_field')), findsOneWidget);
  });

  testWidgets('iPad 宽度下顶部正中胶囊导航（主页/书库/便签/🔍）与书架下拉浮层切换正常', (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const AppShell(),
        ),
      ),
    );
    await _pumpWithAmbient(tester);

    final topNav = find.byKey(const ValueKey('ipad_top_nav_capsule'));
    expect(topNav, findsOneWidget);
    expect(find.byKey(const ValueKey('phone_bottom_nav_capsule')), findsNothing);
    expect(find.descendant(of: topNav, matching: find.text('主页')), findsOneWidget);
    expect(find.descendant(of: topNav, matching: find.text('书库')), findsOneWidget);
    expect(find.descendant(of: topNav, matching: find.text('便签')), findsOneWidget);
    expect(find.byKey(const ValueKey('ipad_top_nav_search_btn')), findsOneWidget);

    // 切到书库，验证标题右侧书架下拉浮层
    await tester.tap(find.descendant(of: topNav, matching: find.text('书库')));
    await _pumpWithAmbient(tester);

    final shelfPicker = find.byKey(const ValueKey('ipad_shelf_picker_btn'));
    expect(shelfPicker, findsOneWidget);
    await tester.tap(shelfPicker);
    await _pumpWithAmbient(tester);

    expect(find.text('社科历史'), findsOneWidget);
    expect(find.text('新建书架…'), findsOneWidget);
    await tester.tap(find.text('社科历史'));
    await _pumpWithAmbient(tester);
    expect(find.descendant(of: shelfPicker, matching: find.text('社科历史')), findsOneWidget);

    // 切到便签
    await tester.tap(find.descendant(of: topNav, matching: find.text('便签')));
    await _pumpWithAmbient(tester);
    expect(find.text('每日复述'), findsOneWidget);

    // 点顶部胶囊里的 🔍 进入搜索
    await tester.tap(find.byKey(const ValueKey('ipad_top_nav_search_btn')));
    await _pumpWithAmbient(tester);
    expect(find.byKey(const ValueKey('search_input_field')), findsOneWidget);
  });
}
