import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/notes/note_detail_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

Widget _wrapDetail(FakeAppEnv env, String noteId) {
  return AppScope(
    services: env.services,
    child: MaterialApp(
      theme: ShujianTheme.light,
      home: NoteDetailPage(noteId: noteId),
    ),
  );
}

void main() {
  tearDown(() {
    ShujianToast.dismiss();
  });

  testWidgets('书摘详情点整块原文卡片，调用 reader.openBook 且带上 cfi 和 highlightId（作者 12-14：不要单独的「回到原文」）', (tester) async {
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapDetail(env, 'note-xt-1'));
    await tester.pumpAndSettle();

    expect(find.textContaining('《乡土中国（修订本）》'), findsOneWidget);
    expect(find.textContaining('第四章 差序格局'), findsOneWidget);
    expect(find.textContaining('42%'), findsOneWidget);
    expect(find.textContaining('回到原文'), findsNothing);
    expect(find.byKey(const ValueKey('excerpt_jump_badge')), findsOneWidget);

    // 原文块与笔记输入框均可见
    expect(find.textContaining('我们的格局不是一捆一捆扎清楚的柴'), findsOneWidget);
    expect(find.byKey(const ValueKey('note_detail_body_field')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('excerpt_quote_card')));
    await tester.pumpAndSettle();

    expect(env.reader.openCalls, hasLength(1));
    final call = env.reader.openCalls.first;
    expect(call.bookId, 'book-xiangtu');
    expect(call.cfi, 'epubcfi(/6/8!/4/2,/1:0,/1:42)');
    expect(call.highlightId, 'hl-xt-1');
  });

  testWidgets('原书已删除时，书摘详情顶部显示「书已删除」且点击不触发 reader.openBook', (tester) async {
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapDetail(env, 'note-del-1'));
    await tester.pumpAndSettle();

    expect(find.text('《二次吸引》 · 书已删除'), findsOneWidget);
    expect(find.text('回到原文 ›'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('excerpt_quote_card')));
    await tester.pumpAndSettle();

    expect(env.reader.openCalls, isEmpty);
  });

  testWidgets('便签详情编辑正文后 600ms 防抖自动调用 updateNote（任务书 08：编辑页改用 updateNote）', (tester) async {
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapDetail(env, 'note-sticky-2'));
    await tester.pumpAndSettle();

    const updatedText = '本周阅读计划\n今天把差序格局读完了。';
    await tester.enterText(find.byKey(const ValueKey('note_detail_body_field')), updatedText);

    // 300ms 时不应触发保存
    await tester.pump(const Duration(milliseconds: 300));
    expect(env.store.updateNoteCalls, isEmpty);

    // 再过 400ms（累计 700ms > 600ms）后触发自动保存
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(env.store.updateNoteCalls, hasLength(1));
    expect(env.store.updateNoteCalls.first.noteId, 'note-sticky-2');
    expect(env.store.updateNoteCalls.first.body, updatedText);
  });
}
