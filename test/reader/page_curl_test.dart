// 仿真翻页的规矩（作者 12-14）：手指离开后，书页只能是「翻过去」或「没翻」，不许停在半路。
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/reader/page_curl.dart';

Future<ui.Image> _blank() async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = const Color(0xFFFFFFFF));
  return rec.endRecording().toImage(4, 4);
}

void main() {
  Future<GlobalKey<PageCurlLayerState>> pump(WidgetTester t, {required Future<void> Function(int) turn, List<Object>? errors}) async {
    final key = GlobalKey<PageCurlLayerState>();
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: PageCurlLayer(
        key: key,
        paper: const Color(0xFFF0E4CC),
        capture: _blank,
        turn: turn,
        onError: (e, _) => errors?.add(e),
      ),
    ));
    return key;
  }

  testWidgets('拖到一半松手：动画结束后回到静止，不停在半路', (t) async {
    final turns = <int>[];
    final key = await pump(t, turn: (d) async => turns.add(d));
    await t.runAsync(() => key.currentState!.begin(1, x: 780, y0: 400));
    key.currentState!.drag(500, 400);
    await t.pump();
    expect(key.currentState!.active, isTrue);
    key.currentState!.end(500, 0);
    await t.pumpAndSettle();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(key.currentState!.active, isFalse);
  });

  testWidgets('还没拍好快照就松手（快速一甩）：快照到了立刻收尾', (t) async {
    final key = await pump(t, turn: (d) async {});
    final f = key.currentState!.begin(1, x: 780, y0: 400);
    key.currentState!.end(300, -1); // 此时还没就绪，记作待办
    await t.runAsync(() => f);
    await t.pumpAndSettle();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(key.currentState!.active, isFalse);
  });

  testWidgets('换回原页时引擎报错：照样回到静止，错误交给 onError（不吞）', (t) async {
    final errors = <Object>[];
    var n = 0;
    final key = await pump(t, errors: errors, turn: (d) async {
      if (n++ > 0) throw StateError('引擎没响应');
    });
    await t.runAsync(() => key.currentState!.begin(1, x: 780, y0: 400));
    key.currentState!.drag(760, 400); // 只拉了一点：松手应弹回，要把底下的页换回来
    key.currentState!.end(760, 0);
    await t.pumpAndSettle();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(key.currentState!.active, isFalse);
    expect(errors.single.toString(), contains('引擎没响应'));
  });
}
