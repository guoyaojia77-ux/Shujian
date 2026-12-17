// 便签「添加」：表格、涂鸦插进正文，长按移除（进撤回历史）。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/attachments.dart';
import 'package:shujian/contracts/note_text.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/contracts/vision.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/notes/note_detail_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

Future<TextEditingController> _open(WidgetTester tester, FakeAppEnv env, String noteId) async {
  await tester.pumpWidget(AppScope(
    services: env.services,
    child: MaterialApp(theme: ShujianTheme.light, home: NoteDetailPage(noteId: noteId)),
  ));
  await tester.pumpAndSettle();
  final field = find.byKey(const ValueKey('note_detail_body_field'));
  await tester.tap(field);
  await tester.pump();
  return tester.widget<TextField>(field).controller!;
}

void main() {
  tearDown(ShujianToast.dismiss);
  visionTests();

  testWidgets('添加面板：七项都在；没有扫描/识字能力时那两项不出现', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    addTearDown(env.attachments.dispose);
    final note = await env.store.createSticky(title: '清单', body: '第一行');
    await _open(tester, env, note.id);

    await tester.tap(find.byKey(const ValueKey('note_toolbar_add')));
    await tester.pumpAndSettle();
    for (final k in ['album', 'camera', 'doodle', 'table', 'file']) {
      expect(find.byKey(ValueKey('add_$k')), findsOneWidget, reason: k);
    }
    // 开发环境没给 vision，扫描/提取文字不显示（不放点了没反应的按钮）
    expect(find.byKey(const ValueKey('add_scan')), findsNothing);
    expect(find.byKey(const ValueKey('add_extractText')), findsNothing);
  });

  testWidgets('插一张表格：写好格子回来，正文里多一个附件，存进库；长按能移除、撤回能回来', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    addTearDown(env.attachments.dispose);
    final note = await env.store.createSticky(title: '清单', body: '第一行');
    final ctrl = await _open(tester, env, note.id);
    ctrl.selection = const TextSelection.collapsed(offset: 3);

    await tester.tap(find.byKey(const ValueKey('note_toolbar_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add_table')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('table_cell_0_0')), '名字');
    await tester.enterText(find.byKey(const ValueKey('table_cell_1_0')), '苹果');
    await tester.tap(find.byKey(const ValueKey('table_add_row')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('table_done')));
    await tester.pumpAndSettle();

    final a = env.attachments.items.values.single;
    expect(a.kind, AttachmentKind.table);
    final t = TableData.fromJson(jsonDecode(a.data));
    expect(t.rowCount, 4);
    expect(t.rows[0][0], '名字');
    expect(t.rows[1][0], '苹果');
    expect(ctrl.text, '第一行\n$kEmbedChar\n');
    expect(find.text('苹果'), findsOneWidget, reason: '正文里直接看得到表格');

    await tester.pump(const Duration(milliseconds: 700));
    final saved = env.store.updateNoteCalls.last;
    expect(saved.body, '第一行\n$kEmbedChar\n');
    expect(NoteText.embedRefs(saved.marks!), [a.id]);

    // 长按 → 从便签里移除
    await tester.longPress(find.byKey(ValueKey('attachment_${a.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('attachment_remove')));
    await tester.pumpAndSettle();
    expect(ctrl.text, '第一行\n');
    expect(find.text('苹果'), findsNothing);
    expect(env.attachments.items, contains(a.id), reason: '附件本身留着，撤回能回来');

    await tester.tap(find.byKey(const ValueKey('note_toolbar_undo')));
    await tester.pumpAndSettle();
    expect(ctrl.text, '第一行\n$kEmbedChar\n');
    expect(find.text('苹果'), findsOneWidget);
  });

  testWidgets('涂鸦：画一笔点完成，存一张 PNG 和笔画数据；什么都没画就不插', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    addTearDown(env.attachments.dispose);
    final note = await env.store.createSticky(title: '画画');
    final ctrl = await _open(tester, env, note.id);

    // 没画直接返回：不插东西
    await tester.tap(find.byKey(const ValueKey('note_toolbar_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add_doodle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('doodle_done')));
    await tester.pumpAndSettle();
    expect(env.attachments.items, isEmpty);
    expect(ctrl.text, isNot(contains(kEmbedChar)));

    await tester.tap(find.byKey(const ValueKey('note_toolbar_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add_doodle')));
    await tester.pumpAndSettle();
    final canvas = find.byKey(const ValueKey('doodle_canvas'));
    await tester.drag(canvas, const Offset(120, 80));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('doodle_done')));
      for (var i = 0; i < 100 && env.attachments.items.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    final a = env.attachments.items.values.single;
    expect(a.kind, AttachmentKind.doodle);
    expect(a.mime, 'image/png');
    expect(a.width, 1080);
    expect(jsonDecode(a.data)['s'], hasLength(1));
    final bytes = env.attachments.fileOf(a).readAsBytesSync();
    expect(bytes.sublist(1, 4), 'PNG'.codeUnits);
    expect(ctrl.text, contains(kEmbedChar));
  });
}

class _FakeVision implements DocumentVision {
  int scans = 0;
  final List<File> pages;
  _FakeVision(this.pages);
  @override
  Future<List<File>> scanDocument() async {
    scans++;
    return pages;
  }

  @override
  Future<String> recognizeText(File image) async => '认出来的字';
}

void visionTests() {
  testWidgets('扫描文档：第一次先说明会发用量统计；取消就不扫，继续才扫，之后不再问', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    addTearDown(env.attachments.dispose);
    final icon = File('android/app/src/main/res/mipmap-mdpi/ic_launcher.png');
    final vision = _FakeVision([icon]);
    final s = env.services;
    final services = AppServices(
      library: s.library, annotations: s.annotations, notes: s.notes, importer: s.importer, reader: s.reader,
      noteLauncher: s.noteLauncher, settings: s.settings, diagnostics: s.diagnostics, intake: s.intake,
      attachments: s.attachments, vision: vision,
    );
    final note = await env.store.createSticky(title: '扫描');
    await tester.pumpWidget(AppScope(
      services: services,
      child: MaterialApp(theme: ShujianTheme.light, home: NoteDetailPage(noteId: note.id)),
    ));
    await tester.pumpAndSettle();

    Future<void> tapScan() async {
      await tester.tap(find.byKey(const ValueKey('note_toolbar_add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add_scan')));
      await tester.pumpAndSettle();
    }

    await tapScan();
    expect(find.textContaining('Google'), findsWidgets);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(vision.scans, 0);

    await tapScan();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('vision_notice_continue')));
      for (var i = 0; i < 100 && env.attachments.items.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(vision.scans, 1);
    final a = env.attachments.items.values.single;
    expect(a.kind, AttachmentKind.image);
    expect(a.width, greaterThan(0));

    // 第二次直接扫，不再弹说明
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('note_toolbar_add')));
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('add_scan')));
      for (var i = 0; i < 100 && env.attachments.items.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('vision_notice_continue')), findsNothing);
    expect(vision.scans, 2);
  });
}
