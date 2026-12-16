import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/note_text.dart';
import 'package:shujian/contracts/repositories.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/notes/note_detail_page.dart';
import 'package:shujian/ui/notes/rich_note_controller.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

/// 模拟一次输入：在末尾追加 [s]（逐个字符，就像键盘一个个敲）。
void _type(RichNoteEditingController c, String s) {
  for (final ch in s.split('')) {
    final t = c.text + ch;
    c.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

void main() {
  tearDown(ShujianToast.dismiss);

  group('撤回历史（控制器）', () {
    late DateTime now;
    RichNoteEditingController make() {
      now = DateTime(2026, 12, 14, 12);
      return RichNoteEditingController(clock: () => now);
    }

    test('连续打字合成一步，停顿超过 0.9 秒另起一步', () {
      final c = make();
      _type(c, '你好');
      now = now.add(const Duration(milliseconds: 300));
      _type(c, '世界');
      now = now.add(const Duration(seconds: 2));
      _type(c, '！');
      expect(c.text, '你好世界！');
      expect(c.undo(), isTrue);
      expect(c.text, '你好世界');
      expect(c.undo(), isTrue);
      expect(c.text, '');
      expect(c.undo(), isFalse);
    });

    test('换行收住一段：换行后的字单独撤回', () {
      final c = make();
      _type(c, '第一行\n第二行');
      c.undo();
      expect(c.text, '第一行\n');
      c.undo();
      expect(c.text, '');
    });

    test('改样式算一步；撤回后可重做；重做后再输入会清空重做', () {
      final c = make();
      _type(c, '加粗这几个字');
      c.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
      expect(c.toggleBold(), isTrue);
      expect(c.marks, contains(const NoteMark(NoteMarkType.bold, 0, 2)));

      expect(c.undo(), isTrue);
      expect(c.marks, isEmpty);
      expect(c.text, '加粗这几个字');
      expect(c.canRedo, isTrue);

      expect(c.redo(), isTrue);
      expect(c.marks, contains(const NoteMark(NoteMarkType.bold, 0, 2)));

      c.undo();
      now = now.add(const Duration(seconds: 2));
      _type(c, '新');
      expect(c.canRedo, isFalse);
    });

    test('自动排版（setContent recordUndo）是一步；初始加载不进历史', () {
      final c = make();
      c.setContent('1.标题\n正文', const []);
      expect(c.canUndo, isFalse);
      final (t, m) = NoteText.tidy(c.text, c.marks);
      c.setContent(t, m, recordUndo: true);
      expect(c.text, isNot('1.标题\n正文'));
      c.undo();
      expect(c.text, '1.标题\n正文');
    });
  });

  group('编辑页', () {
    Widget host(FakeAppEnv env, String id) => AppScope(
          services: env.services,
          child: MaterialApp(theme: ShujianTheme.light, home: NoteDetailPage(noteId: id)),
        );

    Future<Set<String>> aliveIds(FakeAppEnv env) async =>
        (await env.store.notes(const NoteQuery(limit: 1000))).map((n) => n.note.id).toSet();

    testWidgets('新建后什么都没写就离开：这条空白便签不留下', (tester) async {
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);
      final created = await env.store.createSticky(folderId: kDefaultFolderId);
      expect(await aliveIds(env), contains(created.id));

      await tester.pumpWidget(host(env, created.id));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox()); // 离开编辑页
      await tester.pumpAndSettle();

      expect(await aliveIds(env), isNot(contains(created.id)));
    });

    testWidgets('只写了标题也算有内容：离开后保留', (tester) async {
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);
      final created = await env.store.createSticky(title: '只有标题');

      await tester.pumpWidget(host(env, created.id));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      expect(await aliveIds(env), contains(created.id));
    });

    testWidgets('工具栏撤回：加粗后点撤回，样式回到加粗前并保存；重做钮随之出现', (tester) async {
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);
      final created = await env.store.createSticky(title: '撤回测试', body: '这是一段文字');

      await tester.pumpWidget(host(env, created.id));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('note_toolbar_redo')), findsNothing);

      final bodyFinder = find.byKey(const ValueKey('note_detail_body_field'));
      await tester.tap(bodyFinder);
      await tester.pump();
      final ctrl = tester.widget<TextField>(bodyFinder).controller!;
      ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('note_toolbar_bold')));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(env.store.updateNoteCalls.last.marks, contains(const NoteMark(NoteMarkType.bold, 0, 2)));

      await tester.tap(find.byKey(const ValueKey('note_toolbar_undo')));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(env.store.updateNoteCalls.last.marks?.where((m) => m.type == NoteMarkType.bold), isEmpty);
      expect(find.byKey(const ValueKey('note_toolbar_redo')), findsOneWidget);
    });
  });
}
