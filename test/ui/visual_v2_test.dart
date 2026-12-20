import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/design/cover_tones.dart';
import 'package:shujian/design/fx.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/home/home_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/floating_capsule_bar.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';
import 'package:shujian/ui/widgets/stagger_in.dart';

void main() {
  tearDown(() {
    ShujianToast.dismiss();
  });

  testWidgets('Pressable 点击和长按都能正确触发回调，未绑定回调时不报错', (tester) async {
    var tapped = 0;
    var longPressed = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: ShujianTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              Pressable(
                onTap: () => tapped++,
                onLongPress: () => longPressed++,
                child: const SizedBox(
                  width: 120,
                  height: 48,
                  child: Center(child: Text('按压按钮')),
                ),
              ),
              const Pressable(
                child: SizedBox(
                  width: 120,
                  height: 48,
                  child: Center(child: Text('禁用按钮')),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('按压按钮'));
    await tester.pumpAndSettle();
    expect(tapped, 1);

    await tester.longPress(find.text('按压按钮'));
    await tester.pumpAndSettle();
    expect(longPressed, 1);

    await tester.tap(find.text('禁用按钮'));
    await tester.pumpAndSettle();
    expect(tapped, 1);
  });

  testWidgets('打开减少动态效果后 AmbientBackdrop 停止动画，主页可平稳 settle', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 1. 直接验证 AmbientBackdrop：未开启减少动态效果时持续调度帧；开启后停止动画。
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: false),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: AmbientBackdrop(
            base: Color(0xFFF4F3EF),
            colors: [Color(0xFFB9A58A), Color(0xFF8A9BB0)],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: AmbientBackdrop(
            base: Color(0xFFF4F3EF),
            colors: [Color(0xFFB9A58A), Color(0xFF8A9BB0)],
          ),
        ),
      ),
    );
    // 打开减少动态效果后，循环动画停止，pumpAndSettle 能够立刻收敛且不超时
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);

    // 2. 验证挂载在 HomePage 的 AmbientBackdrop 同样遵循系统减少动态效果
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
          home: const Scaffold(body: HomePage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AmbientBackdrop), findsOneWidget);
    expect(find.text('继续阅读'), findsOneWidget);
  });

  testWidgets('毛玻璃底栏三栏胶囊切换栏目正常，选中滑块跟随滑动（浅色与深色均正常）', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const items = [
      NavTabItem(label: '主页', icon: Icons.auto_stories_outlined, activeIcon: Icons.auto_stories_rounded),
      NavTabItem(
        label: '书库',
        icon: Icons.collections_bookmark_outlined,
        activeIcon: Icons.collections_bookmark_rounded,
      ),
      NavTabItem(label: '便签', icon: Icons.sticky_note_2_outlined, activeIcon: Icons.sticky_note_2_rounded),
    ];

    var current = 0;

    Widget buildHost(ThemeMode mode) => MaterialApp(
          theme: ShujianTheme.light,
          darkTheme: ShujianTheme.dark,
          themeMode: mode,
          home: StatefulBuilder(
            builder: (context, setState) {
              return Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: FloatingCapsuleBar(
                    currentIndex: current,
                    items: items,
                    onTap: (i) => setState(() => current = i),
                  ),
                ),
              );
            },
          ),
        );

    await tester.pumpWidget(buildHost(ThemeMode.light));
    await tester.pumpAndSettle();

    expect(find.byType(Glass), findsOneWidget);
    final pillFinder = find.byKey(const ValueKey('phone_nav_sliding_pill'));
    final startLeft = tester.getTopLeft(pillFinder).dx;

    await tester.tap(find.text('书库'));
    await tester.pumpAndSettle();
    expect(current, 1);
    final midLeft = tester.getTopLeft(pillFinder).dx;
    expect(midLeft, greaterThan(startLeft));

    await tester.tap(find.text('便签'));
    await tester.pumpAndSettle();
    expect(current, 2);
    final endLeft = tester.getTopLeft(pillFinder).dx;
    expect(endLeft, greaterThan(midLeft));

    // 深色模式下同样切换正常无异常
    await tester.pumpWidget(buildHost(ThemeMode.dark));
    await tester.pumpAndSettle();
    await tester.tap(find.text('主页'));
    await tester.pumpAndSettle();
    expect(current, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('可用宽度不足 160 时底栏不崩（华为诊断 Invalid argument(s): 160.0）', (tester) async {
    const items = [
      NavTabItem(label: 'A', icon: Icons.circle_outlined, activeIcon: Icons.circle),
      NavTabItem(label: 'B', icon: Icons.circle_outlined, activeIcon: Icons.circle),
      NavTabItem(label: 'C', icon: Icons.circle_outlined, activeIcon: Icons.circle),
    ];
    for (final width in [80.0, 150.0, 200.0]) {
      for (final trailing in [false, true]) {
        await tester.pumpWidget(MaterialApp(
          theme: ShujianTheme.light,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: width,
                child: FloatingCapsuleBar(
                  currentIndex: 0,
                  items: items,
                  onTap: (_) {},
                  trailingAction: trailing ? const SizedBox.square(dimension: 40) : null,
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        final err = tester.takeException();
        // 只看 clamp 崩溃：窄到放不下图标时的 RenderFlex 溢出是另一回事（布局警告，不是崩溃）
        expect(err is ArgumentError, isFalse, reason: 'width=$width trailing=$trailing: $err');
      }
    }
  });

  testWidgets('StaggerIn 错落淡入不残留挂起 Timer，减少动态效果时直接呈现', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ShujianTheme.light,
        home: Scaffold(
          body: ListView.builder(
            itemCount: 15,
            itemBuilder: (_, i) => StaggerIn(
              index: i,
              child: Text('条目 $i'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('条目 0'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: ShujianTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const Scaffold(
          body: StaggerIn(index: 3, child: Text('静态条目')),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('静态条目'), findsOneWidget);
  });

  test('主题令牌采用家族朱砂/墨色与封面动态取色，不使用蓝紫默认强调色', () {
    expect(Tok.light.accent, Tok.cinnabar);
    expect(Tok.darkTok.accent, Tok.cinnabarDark);
    expect(ShujianTheme.light.colorScheme.primary, Tok.cinnabar);
    expect(ShujianTheme.dark.colorScheme.primary, Tok.cinnabarDark);
    expect(ShujianTheme.light.colorScheme.surfaceTint, Tok.transparent);

    const sampleTones = CoverTones(Color(0xFF3E7B6A), Color(0xFFB58654));
    expect(Tok.light.dynamicAccent(null), Tok.light.accent);
    expect(Tok.light.dynamicAccent(sampleTones), isNot(Tok.light.accent));
    expect(Tok.darkTok.ambientColors(sampleTones), hasLength(2));
  });
}
