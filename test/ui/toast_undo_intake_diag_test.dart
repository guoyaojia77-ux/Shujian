import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/design/appearance.dart';
import 'package:shujian/design/fx.dart';
import 'package:shujian/ui/app_shell.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/home/diagnostics_page.dart';
import 'package:shujian/ui/home/home_page.dart';
import 'package:shujian/ui/library/library_page.dart';
import 'package:shujian/ui/notes/note_detail_page.dart';
import 'package:shujian/ui/notes/notes_page.dart';
import 'package:shujian/ui/search/search_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/error_dialog.dart';
import 'package:shujian/ui/widgets/fluid_transition.dart';
import 'package:shujian/ui/widgets/import_flow.dart';
import 'package:shujian/ui/widgets/shujian_logo.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _pumpWithAmbient(
  WidgetTester tester, {
  Duration total = const Duration(milliseconds: 800),
  Duration step = const Duration(milliseconds: 100),
}) async {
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

  group('ShujianToast 生命周期与明暗跟随（任务书 09 · 第 1、3 项）', () {
    testWidgets('提示条出现后切换明暗主题，样式跟随变化且到点照样消失', (tester) async {
      _setPhoneViewport(tester);
      final env = FakeAppEnv.empty();
      addTearDown(env.store.dispose);
      final appearance = AppearanceController(env.store);
      addTearDown(appearance.dispose);
      await appearance.set(ThemeMode.light);

      await tester.pumpWidget(
        AppScope(
          services: env.services,
          child: Appearance(
            controller: appearance,
            child: ValueListenableBuilder<ThemeMode>(
              valueListenable: appearance,
              builder: (_, mode, _) => MaterialApp(
                theme: ShujianTheme.light,
                darkTheme: ShujianTheme.dark,
                themeMode: mode,
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) => Center(
                      child: TextButton(
                        onPressed: () {
                          ShujianToast.show(
                            ctx,
                            message: '已删除 1 条便签',
                            actionLabel: '撤销',
                            onAction: () {},
                            duration: const Duration(seconds: 4),
                          );
                        },
                        child: const Text('触发提示'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('触发提示'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('已删除 1 条便签'), findsOneWidget);
      // 浅色模式下用浅色玻璃 + 深色字 + 朱砂撤销
      final lightGlass = tester.widget<Glass>(
        find.descendant(
          of: find.byKey(const ValueKey('shujian_toast_capsule')),
          matching: find.byType(Glass),
        ),
      );
      expect(lightGlass.tint, Tok.light.toastBg);
      final lightMsg = tester.widget<Text>(find.text('已删除 1 条便签'));
      expect(lightMsg.style?.color, Tok.light.toastText);
      final lightAction = tester.widget<Text>(find.text('撤销'));
      expect(lightAction.style?.color, Tok.light.toastActionFg);

      // 中途切换为深色模式
      await appearance.set(ThemeMode.dark);
      // 主题切换是 AnimatedTheme 的 200ms 渐变：先推一帧让动画开始，再推过渐变时长
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('已删除 1 条便签'), findsOneWidget);
      final darkGlass = tester.widget<Glass>(
        find.descendant(
          of: find.byKey(const ValueKey('shujian_toast_capsule')),
          matching: find.byType(Glass),
        ),
      );
      expect(darkGlass.tint, Tok.darkTok.toastBg);
      final darkMsg = tester.widget<Text>(find.text('已删除 1 条便签'));
      expect(darkMsg.style?.color, Tok.darkTok.toastText);
      final darkAction = tester.widget<Text>(find.text('撤销'));
      expect(darkAction.style?.color, Tok.darkTok.toastActionFg);

      // 推进至 4 秒到期，提示条必须自动消失
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('已删除 1 条便签'), findsNothing);
    });

    testWidgets('提示条出现后压一个新页面再返回，到点照样消失（不卡死成僵尸浮层）', (tester) async {
      _setPhoneViewport(tester);

      await tester.pumpWidget(
        MaterialApp(
          theme: ShujianTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: () {
                      ShujianToast.show(
                        ctx,
                        message: '已移到 围棋',
                        actionLabel: '撤销',
                        onAction: () {},
                        duration: const Duration(seconds: 4),
                      );
                    },
                    child: const Text('弹提示'),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(ctx).push(
                        MaterialPageRoute<void>(
                          builder: (pCtx) => Scaffold(
                            body: Center(
                              child: TextButton(
                                onPressed: () => Navigator.of(pCtx).pop(),
                                child: const Text('返回上页'),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('打开新页'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // 弹出提示条
      await tester.tap(find.text('弹提示'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('已移到 围棋'), findsOneWidget);

      // 压入一个不透明新页面，再返回
      await tester.tap(find.text('打开新页'));
      await tester.pumpAndSettle();
      expect(find.text('返回上页'), findsOneWidget);

      await tester.tap(find.text('返回上页'));
      await tester.pumpAndSettle();

      // 推进剩余时间到点，提示条必须按时消失，绝不会卡死
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('已移到 围棋'), findsNothing);
    });

    testWidgets('连续触发两次提示，只留最后一条，并且按时消失', (tester) async {
      _setPhoneViewport(tester);
      var counter = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: ShujianTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: TextButton(
                  onPressed: () {
                    counter++;
                    ShujianToast.show(
                      ctx,
                      message: '提示 #$counter',
                      duration: const Duration(seconds: 3),
                    );
                  },
                  child: const Text('连点提示'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('连点提示'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('提示 #1'), findsOneWidget);

      await tester.tap(find.text('连点提示'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('提示 #1'), findsNothing);
      expect(find.text('提示 #2'), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('提示 #2'), findsNothing);
    });
  });

  group('撤销一步化（任务书 09 · 第 2 项）', () {
    testWidgets('书库多选删除点一次直接软删除并弹出撤销提示条，可撤销且不点会按时消失', (tester) async {
      _setPhoneViewport(tester);
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);

      await tester.pumpWidget(
        AppScope(
          services: env.services,
          child: MaterialApp(
            theme: ShujianTheme.light,
            home: const Scaffold(body: LibraryPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPress(find.text('史记').first);
      await tester.pumpAndSettle();

      // 点一次删除即直接执行，无需点两次「确认删除？」
      await tester.tap(find.byKey(const ValueKey('library_batch_delete_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('确认删除？'), findsNothing);
      expect(env.store.deleteBookCalls, hasLength(1));
      expect(await env.store.book('book-shiji'), isNull);
      expect(find.text('撤销'), findsOneWidget);

      // 点击撤销恢复
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(await env.store.book('book-shiji'), isNotNull);

      // 再次删除但不点撤销，验证提示条到点自动消失
      await tester.longPress(find.text('史记').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('library_batch_delete_btn')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('撤销'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('撤销'), findsNothing);
    });

    testWidgets('便签详情删除点一次立即执行并返回，提示条可撤销', (tester) async {
      _setPhoneViewport(tester);
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);

      await tester.pumpWidget(
        AppScope(
          services: env.services,
          child: MaterialApp(
            theme: ShujianTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: TextButton(
                    onPressed: () {
                      Navigator.of(ctx).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const NoteDetailPage(noteId: 'note-sticky-2'),
                        ),
                      );
                    },
                    child: const Text('进详情'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('进详情'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('note_detail_delete_btn')));
      await tester.pumpAndSettle();

      expect(await env.store.note('note-sticky-2'), isNull);
      expect(find.text('撤销'), findsOneWidget);

      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(await env.store.note('note-sticky-2'), isNotNull);
    });
  });

  group('便签下拉整页遮罩与防跳动（任务书 09 · 第 4、5 项）', () {
    testWidgets('便签页点开「全部 ▾」后整页统一压暗（含标题区），点击顶部标题区域可关闭面板', (tester) async {
      _setPhoneViewport(tester);
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);

      await tester.pumpWidget(
        AppScope(
          services: env.services,
          child: MaterialApp(
            theme: ShujianTheme.light,
            home: const Scaffold(body: NotesPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('notes_category_dropdown_btn')));
      await tester.pumpAndSettle();

      final scrimFinder = find.byKey(const ValueKey('notes_dropdown_scrim'));
      expect(scrimFinder, findsOneWidget);
      expect(find.byKey(const ValueKey('notes_category_dropdown_panel')), findsOneWidget);

      // 遮罩顶部应与页面顶部对齐（不再把上方标题区留在亮处造成割裂）
      final scrimTopLeft = tester.getTopLeft(scrimFinder);
      final scrimSize = tester.getSize(scrimFinder);
      expect(scrimTopLeft.dy, equals(0.0));
      expect(scrimSize.height, equals(915.0));

      // 点击顶部标题区所在位置，遮罩拦截并收起下拉面板
      await tester.tapAt(const Offset(40, 48));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notes_category_dropdown_panel')), findsNothing);
    });

    testWidgets('FluidExpandable 展开完成时不销毁重建子组件 State', (tester) async {
      var expanded = false;
      var initCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: ShujianTheme.light,
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => setState(() => expanded = !expanded),
                    child: const Text('展开'),
                  ),
                  FluidExpandable(
                    expanded: expanded,
                    child: _InitCounterProbe(onInit: () => initCount++),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(initCount, 0);

      await tester.tap(find.text('展开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(initCount, 1);

      // 动画结束后必须复用同一个 Element，不能触发第二次 initState
      await tester.pumpAndSettle();
      expect(initCount, 1);
    });

    testWidgets('搜索页连续输入新词时保留旧结果直到新结果到达，不闪回加载圈', (tester) async {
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

      // 输入新词后在 200ms 防抖等待期内，不应切回全屏加载圈，旧结果继续稳定显示
      await tester.enterText(find.byKey(const ValueKey('search_input_field')), '乡土中');
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('书 · 1'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('书 · 1'), findsOneWidget);
    });
  });

  group('外部导入入口与 Intake 订阅（任务书 09 · 第 6 项）', () {
    testWidgets('主页 ＋ 点开「导入书籍」三项玻璃面板，点「从手机文件选择」触发 filePicker', (tester) async {
      _setPhoneViewport(tester);
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);

      var pickerCalls = 0;

      await tester.pumpWidget(
        AppScope(
          services: env.services,
          child: MaterialApp(
            theme: ShujianTheme.light,
            home: Scaffold(
              body: HomePage(
                filePicker: () async {
                  pickerCalls++;
                  return const [
                    PickedBookFile(
                      name: '测试样书.epub',
                      path: '/tmp/测试样书.epub',
                      rawUri: 'file:///tmp/测试样书.epub',
                    ),
                  ];
                },
              ),
            ),
          ),
        ),
      );
      await _pumpWithAmbient(tester);

      await tester.tap(find.byKey(const ValueKey('home_import_btn')));
      await _pumpWithAmbient(tester);

      expect(find.byKey(const ValueKey('book_import_sheet')), findsOneWidget);
      expect(find.text('导入书籍'), findsOneWidget);
      expect(find.text('从手机文件选择'), findsOneWidget);
      expect(find.text('从微信 / QQ 导入'), findsOneWidget);
      expect(find.textContaining('用其他应用打开'), findsOneWidget);
      expect(find.text('从谷歌云盘 / 网盘导入'), findsOneWidget);
      expect(find.textContaining('打开方式'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('import_option_local_files')));
      await _pumpWithAmbient(tester);

      expect(pickerCalls, 1);
      expect(env.importer.importCalls, hasLength(1));
      expect(env.importer.importCalls.first, ['/tmp/测试样书.epub']);
      expect(find.text('已导入 1 本'), findsOneWidget);
    });

    testWidgets('AppShell 收到 IntakeBatch 路径后交给 importer 导入并弹出结果提示条', (tester) async {
      _setPhoneViewport(tester);
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);

      await tester.pumpWidget(
        AppScope(
          services: env.services,
          child: MaterialApp(
            theme: ShujianTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const AppShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      env.intake.push(const IntakeBatch(['/cache/wechat_a.epub', '/cache/drive_b.pdf'], []));
      await tester.pumpAndSettle();

      expect(env.importer.importCalls, hasLength(1));
      expect(env.importer.importCalls.first, ['/cache/wechat_a.epub', '/cache/drive_b.pdf']);
      expect(find.text('已导入 2 本'), findsOneWidget);
    });

    testWidgets('AppShell 收到 IntakeBatch.errors 时界面照原话展示并记录到诊断日志', (tester) async {
      _setPhoneViewport(tester);
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);

      await tester.pumpWidget(
        AppScope(
          services: env.services,
          child: MaterialApp(
            theme: ShujianTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const AppShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      const rawError = 'SecurityException: Permission Denial reading content://com.tencent.mm/book.epub';
      env.intake.push(const IntakeBatch([], [rawError]));
      await tester.pumpAndSettle();

      expect(find.text('导入结果'), findsOneWidget);
      expect(find.text(rawError), findsOneWidget);
      expect(
        env.diagnostics.entries.any((e) => e.level == DiagLevel.error && e.message.contains(rawError)),
        isTrue,
      );
    });
  });

  group('设置 → 诊断页与品牌 Logo（任务书 09 · 第 7、8 项）', () {
    testWidgets('设置显示诊断未读 error 红点、进诊断页按最新在上展示并可展开堆栈/复制/清空，且清零未读', (tester) async {
      _setPhoneViewport(tester);
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);
      final appearance = AppearanceController(env.store);
      addTearDown(appearance.dispose);

      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      env.diagnostics.record(DiagLevel.info, 'import', '开始导入样书');
      env.diagnostics.record(DiagLevel.warning, 'reader', '字体回退提示');
      env.diagnostics.record(
        DiagLevel.error,
        'reader',
        '打开章节失败',
        error: StateError('bad spine index'),
        stack: StackTrace.fromString('#0 Reader.open (reader.dart:42)'),
      );
      env.diagnostics.record(DiagLevel.error, 'import', '解析目录失败');

      await tester.pumpWidget(
        AppScope(
          services: env.services,
          child: Appearance(
            controller: appearance,
            child: MaterialApp(
              theme: ShujianTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: const Scaffold(body: HomePage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 主页标题旁展示推荐书+风铃 Logo
      expect(find.byKey(const ValueKey('home_brand_logo')), findsOneWidget);
      expect(find.byType(ShujianLogo), findsOneWidget);

      // 打开设置面板：应看到「诊断」红点显示 2，底部有品牌 Logo 与「关于书笺」
      await tester.tap(find.byKey(const ValueKey('home_settings_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('settings_diagnostics_row')), findsOneWidget);
      final badge = find.byKey(const ValueKey('settings_diagnostics_badge'));
      expect(badge, findsOneWidget);
      expect(find.descendant(of: badge, matching: find.text('2')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings_brand_logo')), findsOneWidget);
      // 版权署名：作者与开源协议
      expect(find.text('© 2026 小郭奉孝 · MIT 开源协议'), findsOneWidget);

      // 进入诊断页
      await tester.tap(find.byKey(const ValueKey('settings_diagnostics_row')));
      await tester.pumpAndSettle();

      expect(find.byType(DiagnosticsPage), findsOneWidget);
      expect(find.text('连接电脑可用 adb 拉取'), findsOneWidget);
      expect(find.text(env.diagnostics.logPath), findsOneWidget);

      // 最新一条（「解析目录失败」）排在更早的「开始导入样书」上面
      final latestY = tester.getTopLeft(find.text('解析目录失败')).dy;
      final oldestY = tester.getTopLeft(find.text('开始导入样书')).dy;
      expect(latestY, lessThan(oldestY));

      // 展开堆栈查看原话
      expect(find.text('#0 Reader.open (reader.dart:42)'), findsNothing);
      await tester.tap(find.text('查看堆栈'));
      await tester.pumpAndSettle();
      expect(find.text('#0 Reader.open (reader.dart:42)'), findsOneWidget);

      // 点击「复制全部」写入剪贴板
      await tester.tap(find.byKey(const ValueKey('diag_copy_all_btn')));
      await tester.pumpAndSettle();
      expect(copiedText, contains('解析目录失败'));
      expect(copiedText, contains('打开章节失败'));

      // 已读位置写入 diag.lastSeen
      final savedLastSeen = await env.store.get(kDiagLastSeenKey);
      expect(savedLastSeen, isNotNull);
      expect(int.tryParse(savedLastSeen!), greaterThan(0));

      // 返回主页再开设置：未读红点已清零
      await tester.tap(find.byKey(const ValueKey('diag_back_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('home_settings_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings_diagnostics_badge')), findsNothing);

      // 再进诊断页测试不可撤销的「清空」（两步确认）
      await tester.tap(find.byKey(const ValueKey('settings_diagnostics_row')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('diag_clear_btn')));
      await tester.pump();
      expect(find.text('确认清空？'), findsOneWidget);
      expect(env.diagnostics.entries, isNotEmpty);

      await tester.tap(find.byKey(const ValueKey('diag_clear_btn')));
      await tester.pumpAndSettle();
      expect(env.diagnostics.entries, isEmpty);
      expect(find.text('运行状态正常'), findsOneWidget);
    });

    testWidgets('showErrorSheet 顺手将原始报错记入 services.diagnostics', (tester) async {
      _setPhoneViewport(tester);
      final env = FakeAppEnv.empty();
      addTearDown(env.store.dispose);

      await tester.pumpWidget(
        AppScope(
          services: env.services,
          child: MaterialApp(
            theme: ShujianTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: TextButton(
                    onPressed: () {
                      showErrorSheet(
                        ctx,
                        source: '打开书籍',
                        error: Exception('ENOENT: book missing'),
                      );
                    },
                    child: const Text('报错'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('报错'));
      await tester.pumpAndSettle();

      expect(find.text('打开书籍 失败'), findsOneWidget);
      expect(
        env.diagnostics.entries.any(
          (e) =>
              e.level == DiagLevel.error &&
              e.source == '打开书籍' &&
              e.message.contains('ENOENT: book missing'),
        ),
        isTrue,
      );
    });
  });
}

class _InitCounterProbe extends StatefulWidget {
  final VoidCallback onInit;
  const _InitCounterProbe({required this.onInit});

  @override
  State<_InitCounterProbe> createState() => _InitCounterProbeState();
}

class _InitCounterProbeState extends State<_InitCounterProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(height: 40, child: Text('探针'));
}
