import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/app_shell.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/library/library_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/fluid_transition.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void _setTabletViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1024, 768);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// 当主页活跃且未开启减少动态效果时，`AmbientBackdrop` 会持续调度循环帧，
/// 因此使用定步长推进，避免 `pumpAndSettle` 因无限背景动画超时。
Future<void> _pumpDuration(
  WidgetTester tester, {
  Duration total = const Duration(milliseconds: 600),
  Duration step = const Duration(milliseconds: 50),
}) async {
  var elapsed = Duration.zero;
  while (elapsed < total) {
    await tester.pump(step);
    elapsed += step;
  }
}

Widget _buildShellApp(
  FakeAppEnv env, {
  int initialIndex = 0,
  bool disableAnimations = false,
}) {
  return AppScope(
    services: env.services,
    child: MaterialApp(
      theme: ShujianTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: AppShell(initialIndex: initialIndex),
    ),
  );
}

void main() {
  tearDown(() {
    ShujianToast.dismiss();
  });

  testWidgets('手机端切到便签后胶囊缩短且「＋」出现，切走后「＋」消失且胶囊恢复原宽', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_buildShellApp(env, initialIndex: 0));
    await _pumpDuration(tester, total: const Duration(milliseconds: 700));

    final capsuleFinder = find.byKey(const ValueKey('phone_bottom_nav_capsule'));
    final fabFinder = find.byKey(const ValueKey('notes_new_sticky_fab'));

    expect(capsuleFinder, findsOneWidget);
    expect(fabFinder, findsNothing);
    final fullWidth = tester.getSize(capsuleFinder).width;

    // 切到便签：胶囊弹性缩短，「＋」同步放大淡入
    await tester.tap(find.descendant(of: capsuleFinder, matching: find.text('便签')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(fabFinder, findsOneWidget);
    final midWidth = tester.getSize(capsuleFinder).width;
    expect(midWidth, lessThan(fullWidth));

    await tester.pumpAndSettle();
    expect(fabFinder, findsOneWidget);
    final compactWidth = tester.getSize(capsuleFinder).width;
    expect(compactWidth, lessThan(fullWidth));

    // 切走到书库：「＋」缩小淡出并从树上移除，胶囊伸长回原宽
    await tester.tap(find.descendant(of: capsuleFinder, matching: find.text('书库')));
    await tester.pumpAndSettle();

    expect(fabFinder, findsNothing);
    final restoredWidth = tester.getSize(capsuleFinder).width;
    expect(restoredWidth, closeTo(fullWidth, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('页面切换中启用模糊过渡且底栏/顶栏不参与模糊，动画结束后不残留 ImageFiltered', (tester) async {
    // 1. 手机端：书库 ↔ 便签
    _setPhoneViewport(tester);
    final phoneEnv = FakeAppEnv.populated();
    addTearDown(phoneEnv.store.dispose);

    await tester.pumpWidget(_buildShellApp(phoneEnv, initialIndex: 1));
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);

    final bottomNav = find.byKey(const ValueKey('phone_bottom_nav_capsule'));
    await tester.tap(find.descendant(of: bottomNav, matching: find.text('便签')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 切换进行中存在模糊滤镜，但底栏胶囊本身不在 ImageFiltered 之下
    expect(find.byType(ImageFiltered), findsWidgets);
    expect(
      find.ancestor(of: bottomNav, matching: find.byType(ImageFiltered)),
      findsNothing,
    );

    // 动画结束后滤镜彻底移除，绝不常驻
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);

    // 2. iPad 端：顶部胶囊切换走同一页面过渡，结束后同样不残留 ImageFiltered
    // 先卸掉手机那棵树：同结构重挂会复用 AppShell 状态，initialIndex 不再生效（界面会停在上一段的「便签」）
    await tester.pumpWidget(const SizedBox.shrink());
    _setTabletViewport(tester);
    final tabletEnv = FakeAppEnv.populated();
    addTearDown(tabletEnv.store.dispose);

    await tester.pumpWidget(_buildShellApp(tabletEnv, initialIndex: 1));
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);

    final topNav = find.byKey(const ValueKey('ipad_top_nav_capsule'));
    await tester.tap(find.descendant(of: topNav, matching: find.text('便签')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(ImageFiltered), findsWidgets);
    expect(
      find.ancestor(of: topNav, matching: find.byType(ImageFiltered)),
      findsNothing,
    );

    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);

    // iPad 切到搜索页也走同一过渡并在结束后撤除滤镜
    await tester.tap(find.byKey(const ValueKey('ipad_top_nav_search_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ImageFiltered), findsWidgets);

    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byKey(const ValueKey('search_input_field')), findsOneWidget);
  });

  testWidgets('打开减少动态效果后模块切换不出现 ImageFiltered，仅 120ms 淡入淡出', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_buildShellApp(env, initialIndex: 0, disableAnimations: true));
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);

    final bottomNav = find.byKey(const ValueKey('phone_bottom_nav_capsule'));

    // 主页 -> 便签：全程不出现 ImageFiltered
    await tester.tap(find.descendant(of: bottomNav, matching: find.text('便签')));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      expect(find.byType(ImageFiltered), findsNothing);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byKey(const ValueKey('notes_new_sticky_fab')), findsOneWidget);

    // 便签 -> 主页：全程不出现 ImageFiltered，且「＋」消失
    await tester.tap(find.descendant(of: bottomNav, matching: find.text('主页')));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      expect(find.byType(ImageFiltered), findsNothing);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byKey(const ValueKey('notes_new_sticky_fab')), findsNothing);
  });

  testWidgets('FluidPresence 与 FluidExpandable 退场后卸载子节点且不留挂起 Timer', (tester) async {
    var visible = true;
    var expanded = true;

    Widget buildHost() => MaterialApp(
          theme: ShujianTheme.light,
          home: StatefulBuilder(
            builder: (context, setState) {
              return Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () => setState(() {
                        visible = !visible;
                        expanded = !expanded;
                      }),
                      child: const Text('切换状态'),
                    ),
                    FluidPresence(
                      visible: visible,
                      beginScale: 0.5,
                      slideOffset: const Offset(0, 16),
                      child: const Text('浮动面板内容'),
                    ),
                    FluidExpandable(
                      expanded: expanded,
                      child: const Text('手风琴展开内容'),
                    ),
                  ],
                ),
              );
            },
          ),
        );

    await tester.pumpWidget(buildHost());
    await tester.pumpAndSettle();
    expect(find.text('浮动面板内容'), findsOneWidget);
    expect(find.text('手风琴展开内容'), findsOneWidget);

    await tester.tap(find.text('切换状态'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    // 退场过渡期间内容仍在平滑收起，不是第一帧突然消失
    expect(find.text('手风琴展开内容'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('浮动面板内容'), findsNothing);
    expect(find.text('手风琴展开内容'), findsNothing);

    // 再次展开并中途销毁页面，确认动画控制器安全释放无异常
    await tester.tap(find.text('切换状态'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('书库多选底栏出现与消失平滑过渡，退出多选后从树上卸载', (tester) async {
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
    expect(find.byKey(const ValueKey('library_batch_dock')), findsNothing);

    await tester.longPress(find.text('小岛经济学').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('library_batch_dock')), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library_batch_dock')), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library_batch_dock')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
