import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/notes/notes_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

Widget _wrapNotes(FakeAppEnv env) {
  return AppScope(
    services: env.services,
    child: MaterialApp(
      theme: ShujianTheme.light,
      home: const Scaffold(body: NotesPage()),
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

  testWidgets('便签列表展示全部条数、卡片更新时间与书摘原文块，支持按类别筛选（任务书 08：「筛选」改为「全部 ▾」）', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapNotes(env));
    await tester.pumpAndSettle();

    expect(find.text('便签'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(find.text('每日复述'), findsOneWidget);
    expect(find.textContaining('更新'), findsWidgets);
    expect(find.textContaining('我们的格局不是一捆一捆扎清楚的柴'), findsOneWidget);

    // 打开「全部 ▾」，只看普通便签
    await tester.tap(find.byKey(const ValueKey('notes_category_dropdown_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notes_cat_sticky')));
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byKey(const ValueKey('notes_category_dropdown_btn')), matching: find.text('普通便签')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('notes_category_dropdown_btn')), matching: find.text('2')), findsOneWidget);
    expect(find.text('每日复述'), findsOneWidget);
    expect(find.textContaining('我们的格局不是一捆一捆扎清楚的柴'), findsNothing);
  });

  testWidgets('手风琴按笔记库分组（含自建库与书的笔记库），支持折叠与展开并记住选择', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapNotes(env));
    await tester.pumpAndSettle();

    // 通过右上 ⋮ 菜单切到手风琴视图
    await tester.tap(find.byKey(const ValueKey('notes_more_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notes_menu_accordion_view')));
    await tester.pumpAndSettle();

    expect(await env.store.get('notes.view_mode'), 'accordion');
    expect(find.byKey(const ValueKey('accordion_header_folder_folder-daily')), findsOneWidget);
    expect(find.byKey(const ValueKey('accordion_header_book_book-xiangtu')), findsOneWidget);

    // 默认展开：可见「每日复述」
    expect(find.text('每日复述'), findsOneWidget);

    // 点击「日常记录」组头折叠
    await tester.tap(find.byKey(const ValueKey('accordion_header_folder_folder-daily')));
    await tester.pumpAndSettle();
    expect(find.text('每日复述'), findsNothing);

    // 再次点击展开
    await tester.tap(find.byKey(const ValueKey('accordion_header_folder_folder-daily')));
    await tester.pumpAndSettle();
    expect(find.text('每日复述'), findsOneWidget);
  });

  testWidgets('笔记库网格展示自建文件夹与书的笔记库（已删书置灰），点击进入详情底栏正确', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapNotes(env));
    await tester.pumpAndSettle();

    // 点右上角笔记库按钮进入笔记库网格
    await tester.tap(find.byKey(const ValueKey('notes_open_notebooks_btn')));
    await tester.pumpAndSettle();

    expect(find.text('笔记库'), findsOneWidget);
    expect(find.text('全部 4'), findsOneWidget);
    expect(find.byKey(const ValueKey('notebook_card_folder_folder-daily')), findsOneWidget);
    expect(find.byKey(const ValueKey('notebook_card_book_book-xiangtu')), findsOneWidget);
    expect(find.byKey(const ValueKey('notebook_card_book_book-deleted')), findsOneWidget);
    expect(find.text('书已删除'), findsOneWidget);

    // 进入自建笔记库详情：底栏为「添加便签」
    await tester.tap(find.byKey(const ValueKey('notebook_card_folder_folder-daily')));
    await tester.pumpAndSettle();
    expect(find.text('日常记录'), findsOneWidget);
    expect(find.text('1 项内容'), findsOneWidget);
    expect(find.text('添加便签'), findsOneWidget);

    // 返回笔记库网格，进入书的笔记库详情：底栏为「继续阅读」
    await tester.tap(find.byKey(const ValueKey('notebook_detail_back_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('notebook_card_book_book-xiangtu')));
    await tester.pumpAndSettle();
    expect(find.text('3 项内容'), findsOneWidget);
    expect(find.text('继续阅读'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('notebook_detail_bottom_capsule')));
    await tester.pumpAndSettle();
    expect(env.reader.openCalls, hasLength(1));
    expect(env.reader.openCalls.first.bookId, 'book-xiangtu');
  });

  testWidgets('新建笔记库弹窗：空名时保存不可点，选色点同步图标颜色，保存写入 color 与 description', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapNotes(env));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('notes_open_notebooks_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('notebooks_create_btn')));
    await tester.pumpAndSettle();

    expect(find.text('新建笔记库'), findsOneWidget);

    // 名称为空时「保存」不可点
    final saveBtnFinder = find.byKey(const ValueKey('notebook_save_btn'));
    expect(tester.widget<FilledButton>(saveBtnFinder).onPressed, isNull);

    // 选中紫色色点，名称前面的文件夹图标同步变色
    await tester.tap(find.byKey(const ValueKey('folder_color_purple')));
    await tester.pump();
    final folderIcon = tester.widget<Icon>(find.byKey(const ValueKey('notebook_editor_folder_icon')));
    expect(folderIcon.color, Tok.folderPurple);

    // 输入名称和描述后「保存」可点
    await tester.enterText(find.byKey(const ValueKey('notebook_name_field')), '思考');
    await tester.enterText(find.byKey(const ValueKey('notebook_desc_field')), '读书与日常思考');
    await tester.pump();
    expect(tester.widget<FilledButton>(saveBtnFinder).onPressed, isNotNull);

    await tester.tap(saveBtnFinder);
    await tester.pumpAndSettle();

    final folders = await env.store.folders();
    final created = folders.firstWhere((f) => f.name == '思考');
    expect(created.color, FolderColor.purple);
    expect(created.description, '读书与日常思考');
    expect(find.text('思考'), findsOneWidget);
  });

  testWidgets('多选里含书摘时「移动」置灰且点击提示原因，仅选普通便签可正常移动', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapNotes(env));
    await tester.pumpAndSettle();

    // 长按书摘进入多选
    await tester.longPress(find.byKey(const ValueKey('note_card_note-xt-1')));
    await tester.pumpAndSettle();

    expect(find.text('已选择 1 项'), findsOneWidget);
    expect(find.text('复制全文'), findsOneWidget);
    expect(find.text('移动'), findsOneWidget);

    // 验证「移动」置灰（使用禁用色 label3）
    final moveBtn = find.byKey(const ValueKey('notes_batch_move_btn'));
    final moveIcon = tester.widget<Icon>(
      find.descendant(of: moveBtn, matching: find.byType(Icon)),
    );
    expect(moveIcon.color, Tok.light.label3);

    // 点击置灰的「移动」，不弹出选择笔记库，而是提示原因
    await tester.tap(moveBtn);
    await tester.pump();
    expect(find.text('选择笔记库'), findsNothing);
    expect(find.text('书摘便签属于原书笔记库，不能移动到其他笔记库'), findsOneWidget);

    // 取消多选，改选普通便签，验证可弹出「选择笔记库」并移动
    await tester.tap(find.byKey(const ValueKey('notes_multiselect_cancel')));
    await tester.pumpAndSettle();

    await tester.longPress(find.byKey(const ValueKey('note_card_note-sticky-1')));
    await tester.pumpAndSettle();

    await tester.tap(moveBtn);
    await tester.pumpAndSettle();

    expect(find.text('选择笔记库'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('select_notebook_default')));
    await tester.pumpAndSettle();

    final moved = await env.store.note('note-sticky-1');
    expect(moved?.note.folderId, kDefaultFolderId);
  });

  testWidgets('先选「默认」再切到按库分组：分组看全部笔记，别的库不显示 0（作者 12-14 截图）', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapNotes(env));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('notes_category_dropdown_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notes_cat_nb_folder_default')));
    await tester.pumpAndSettle();
    expect(find.text('每日复述'), findsNothing); // 它在「日常记录」库，不在默认库

    await tester.tap(find.byKey(const ValueKey('notes_more_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notes_menu_accordion_view')));
    await tester.pumpAndSettle();

    expect(find.text('每日复述'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('notes_category_dropdown_btn')), matching: find.text('全部')), findsOneWidget);
  });

  testWidgets('「全部 ▾」下拉末尾可直接新建笔记库，建好即切到该库', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(_wrapNotes(env));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('notes_category_dropdown_btn')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('notes_cat_create_notebook')));
    await tester.tap(find.byKey(const ValueKey('notes_cat_create_notebook')));
    await tester.pumpAndSettle();

    expect(find.text('新建笔记库'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('notebook_name_field')), '灵感');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('notebook_save_btn')));
    await tester.pumpAndSettle();

    final folders = await env.store.folders();
    expect(folders.where((f) => f.name == '灵感'), hasLength(1));
    expect(find.descendant(of: find.byKey(const ValueKey('notes_category_dropdown_btn')), matching: find.text('灵感')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // 提示条到点收起
  });
}
