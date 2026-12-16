import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/ui/fast_scroller.dart';

Widget _host(ScrollController c, int n) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 600,
          child: FastScroller(
            controller: c,
            accent: Colors.red,
            dark: false,
            labelAt: (f) => '第${(f * (n - 1)).round() + 1}章',
            child: ListView.builder(
              controller: c,
              itemCount: n,
              itemExtent: 52,
              itemBuilder: (_, i) => Text('第${i + 1}章'),
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('几千章：拖右缘按比例跳到底，拖动时气泡显示当前章名', (tester) async {
    final c = ScrollController();
    await tester.pumpWidget(_host(c, 1842));
    await tester.pump(); // 首帧后判断出现
    final gutter = find.byKey(const ValueKey('fast_scroller_gutter'));
    final box = tester.getRect(gutter);
    final g = await tester.startGesture(Offset(box.center.dx, box.top + 30));
    await g.moveTo(Offset(box.center.dx, box.bottom - 2));
    await tester.pump();
    expect(c.offset, closeTo(c.position.maxScrollExtent, 1));
    expect(find.byKey(const ValueKey('fast_scroller_bubble')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('fast_scroller_bubble')), matching: find.text('第1842章')), findsOneWidget);
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('fast_scroller_bubble')), findsNothing);
    await tester.pump(const Duration(seconds: 2)); // 让淡出计时器走完
  });

  testWidgets('不到三屏的短目录：滚动条不出现，右缘也不抢手势', (tester) async {
    final c = ScrollController();
    await tester.pumpWidget(_host(c, 12));
    await tester.pump();
    final gutter = find.byKey(const ValueKey('fast_scroller_gutter'));
    await tester.dragFrom(tester.getCenter(gutter), const Offset(0, 200));
    await tester.pump();
    expect(find.byKey(const ValueKey('fast_scroller_bubble')), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });
}
