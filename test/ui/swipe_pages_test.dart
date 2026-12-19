import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/app_shell.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/floating_capsule_bar.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';
import 'package:shujian/ui/widgets/swipe_motion.dart';

/// 主页 / 书库 / 便签左右滑切换（作者 12-19）：空白处横滑翻到相邻页，两头橡皮筋弹回，多选时不滑；
/// 卡片按高度错落跟手（越靠下越慢半拍）。
void main() {
  tearDown(ShujianToast.dismiss);

  Future<FakeAppEnv> pumpShell(WidgetTester tester, {int index = 0, bool still = false}) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);
    await tester.pumpWidget(AppScope(
      services: env.services,
      child: MaterialApp(
        theme: ShujianTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: AppShell(initialIndex: index),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    return env;
  }

  int currentTab(WidgetTester tester) => tester.widget<FloatingCapsuleBar>(find.byType(FloatingCapsuleBar)).currentIndex;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('主页往左滑到书库、再往左到便签；往右滑回来', (tester) async {
    await pumpShell(tester);
    expect(currentTab(tester), 0);
    await tester.timedDragFrom(const Offset(330, 140), const Offset(-260, 0), const Duration(milliseconds: 260));
    await settle(tester);
    expect(currentTab(tester), 1);
    // 书库顶上的书架筛选条自己能横滑（先拿到手势），所以从下面的书架区滑
    await tester.timedDragFrom(const Offset(330, 520), const Offset(-260, 0), const Duration(milliseconds: 260));
    await settle(tester);
    expect(currentTab(tester), 2);
    await tester.timedDragFrom(const Offset(80, 140), const Offset(260, 0), const Duration(milliseconds: 260));
    await settle(tester);
    expect(currentTab(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('滑得太少弹回原页；最左边再往右拉是橡皮筋，松手回到主页', (tester) async {
    await pumpShell(tester);
    await tester.timedDragFrom(const Offset(330, 140), const Offset(-60, 0), const Duration(milliseconds: 600));
    await settle(tester);
    expect(currentTab(tester), 0);
    await tester.timedDragFrom(const Offset(80, 140), const Offset(260, 0), const Duration(milliseconds: 260));
    await settle(tester);
    expect(currentTab(tester), 0);
  });

  testWidgets('松手判定翻页的那一帧底栏就切过去，不等回弹动画停稳', (tester) async {
    await pumpShell(tester);
    final gesture = await tester.startGesture(const Offset(330, 140));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(-24, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(currentTab(tester), 0);
    await gesture.up();
    await tester.pump(); // 只走一帧：弹簧才刚开始
    expect(currentTab(tester), 1);
    await settle(tester);
    expect(currentTab(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('便签多选时不能滑走', (tester) async {
    await pumpShell(tester, index: 2);
    await tester.longPress(find.byKey(const ValueKey('note_card_note-sticky-1')));
    await settle(tester);
    expect(find.text('已选择 1 项'), findsOneWidget);
    await tester.timedDragFrom(const Offset(80, 140), const Offset(260, 0), const Duration(milliseconds: 260));
    await settle(tester);
    expect(find.text('已选择 1 项'), findsOneWidget);
  });

  testWidgets('拖动中靠下的卡片比靠上的慢半拍（错落跟手）', (tester) async {
    await pumpShell(tester, index: 2);
    final gesture = await tester.startGesture(const Offset(330, 140));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final motion = SwipeMotionScope.maybeOf(tester.element(find.byType(SwipeFollow).first))!;
    expect(motion.current, lessThan(-100));
    // 屏幕底部那一刻取的是 maxLag 之前的位移：比现在少拉了一截
    expect(motion.valueAt(SwipeMotion.maxLag), greaterThan(motion.current + 20));
    await gesture.up();
    await settle(tester);
  });
}
