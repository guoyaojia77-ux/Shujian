import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/library/library_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

Widget _wrapLibrary(FakeAppEnv env, {bool dark = false}) {
  return AppScope(
    services: env.services,
    child: MaterialApp(
      theme: dark ? ShujianTheme.dark : ShujianTheme.light,
      home: const Scaffold(body: LibraryPage()),
    ),
  );
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  tearDown(() {
    ShujianToast.dismiss();
  });

  testWidgets('长按封面多选后点书架胶囊批量移动，调用 moveBooks 且参数正确，并可撤销', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapLibrary(env));
    await tester.pumpAndSettle();

    // 长按「小岛经济学」（默认书架）进入多选
    await tester.longPress(find.text('小岛经济学').first);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('library_batch_dock')), findsOneWidget);
    expect(find.text('已选 1 本'), findsOneWidget);

    // 再点选「人类简史从动物到上帝(完整版)」
    await tester.tap(find.text('人类简史从动物到上帝(完整版)').first);
    await tester.pumpAndSettle();
    expect(find.text('已选 2 本'), findsOneWidget);

    // 点底部胶囊中的「围棋」书架
    await tester.tap(find.byKey(const ValueKey('batch_shelf_shelf-go')));
    await tester.pumpAndSettle();

    expect(env.store.moveCalls, hasLength(1));
    expect(env.store.moveCalls.first.shelfId, 'shelf-go');
    expect(
      env.store.moveCalls.first.bookIds,
      unorderedEquals(['book-island', 'book-sapiens']),
    );

    // 弹出底部深色提示条，带「撤销」
    expect(find.text('已移到 围棋'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);

    // 点击撤销，验证移回原书架
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();

    final restored = await env.store.book('book-island');
    expect(restored?.shelfId, 'default');
  });

  testWidgets('多选后点「＋ 新建书架」，建好后立即把选中的书移入新书架', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapLibrary(env));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('小岛经济学').first);
    await tester.pumpAndSettle();

    final newShelfChip = find.byKey(const ValueKey('batch_new_shelf_chip'));
    await tester.ensureVisible(newShelfChip);
    await tester.tap(newShelfChip);
    await tester.pumpAndSettle();

    // 在底部输入面板输入新书架名
    await tester.enterText(find.byType(TextField), '经济学');
    await tester.tap(find.text('新建并移入'));
    await tester.pumpAndSettle();

    final shelves = await env.store.shelves();
    final created = shelves.firstWhere((s) => s.name == '经济学');
    expect(env.store.moveCalls, hasLength(1));
    expect(env.store.moveCalls.first.shelfId, created.id);
    expect(env.store.moveCalls.first.bookIds, ['book-island']);

    final movedBook = await env.store.book('book-island');
    expect(movedBook?.shelfId, created.id);
    expect(find.text('已移到 经济学'), findsOneWidget);
  });

  // 作者 12-14：撤销保护不该把一次操作变成两次 → 改为点一次就软删除，靠提示条撤销兜底（原「两步确认」断言随之改）
  testWidgets('多选删除点一次即软删除，可通过提示条撤销', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapLibrary(env));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('史记').first);
    await tester.pumpAndSettle();

    final deleteBtn = find.byKey(const ValueKey('library_batch_delete_btn'));
    await tester.tap(deleteBtn);
    await tester.pumpAndSettle();
    expect(find.text('确认删除？'), findsNothing);
    expect(env.store.deleteBookCalls, hasLength(1));
    expect(env.store.deleteBookCalls.first, ['book-shiji']);
    expect(await env.store.book('book-shiji'), isNull);

    // 点撤销恢复
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(await env.store.book('book-shiji'), isNotNull);
  });

  testWidgets('书库可在平铺与手风琴视图之间切换，手风琴支持折叠与展开', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapLibrary(env));
    await tester.pumpAndSettle();

    // 切到手风琴视图
    await tester.tap(find.byKey(const ValueKey('library_view_toggle_btn')));
    await tester.pumpAndSettle();

    // 手风琴标题行显示书架名与本数
    expect(find.text('社科历史'), findsOneWidget);
    expect(find.text('2 本'), findsOneWidget);
    expect(find.text('史记'), findsWidgets);

    // 点「社科历史」折叠
    await tester.tap(find.text('社科历史'));
    await tester.pumpAndSettle();
    expect(find.text('史记'), findsNothing);

    // 再次点击展开
    await tester.tap(find.text('社科历史'));
    await tester.pumpAndSettle();
    expect(find.text('史记'), findsWidgets);
  });

  testWidgets('单本书 ⋯ 菜单支持标记为已读完与编辑书名和作者，右上 ⋯ 菜单可切换排序', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapLibrary(env));
    await tester.pumpAndSettle();

    // 打开《小岛经济学》的 ⋯ 菜单，标记为已读完
    await tester.tap(find.byKey(const ValueKey('book_more_book-island')));
    await tester.pumpAndSettle();

    expect(find.text('移到书架…'), findsOneWidget);
    expect(find.text('标记为已读完'), findsOneWidget);
    expect(find.text('编辑书名和作者…'), findsOneWidget);

    await tester.tap(find.text('标记为已读完'));
    await tester.pumpAndSettle();

    final updated = await env.store.book('book-island');
    expect(updated?.progressFraction, 1.0);
    expect(find.text('已读完'), findsWidgets);

    // 打开右上 ⋯ 菜单，验证三组项并切排序
    await tester.tap(find.byKey(const ValueKey('library_more_btn')));
    await tester.pumpAndSettle();

    expect(find.text('选择'), findsOneWidget);
    expect(find.text('网格'), findsOneWidget);
    expect(find.text('手风琴'), findsOneWidget);
    expect(find.text('最近阅读'), findsOneWidget);
    expect(find.text('书名'), findsOneWidget);
    expect(find.text('作者'), findsOneWidget);
    expect(find.text('手动'), findsOneWidget);
    expect(find.text('导入书'), findsOneWidget);

    await tester.tap(find.text('书名'));
    await tester.pumpAndSettle();
    expect(await env.store.get('library.sort_mode'), 'title');
  });
}
