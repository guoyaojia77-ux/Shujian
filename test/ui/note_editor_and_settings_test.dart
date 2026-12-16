import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/design/appearance.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/home/home_page.dart';
import 'package:shujian/ui/notes/note_detail_page.dart';
import 'package:shujian/ui/notes/notes_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _pumpWithAmbient(
  WidgetTester tester, {
  Duration total = const Duration(milliseconds: 800),
}) async {
  const step = Duration(milliseconds: 100);
  var elapsed = Duration.zero;
  while (elapsed < total) {
    await tester.pump(step);
    elapsed += step;
  }
}

void main() {
  tearDown(() {
    ShujianToast.dismiss();
  });

  testWidgets('新建普通便签填写标题与正文后，600ms 防抖调用 updateNote 写入 title 与 body', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const Scaffold(body: NotesPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 点击「＋」新建普通便签，进入编辑页
    await tester.tap(find.byKey(const ValueKey('notes_new_sticky_fab')));
    await tester.pumpAndSettle();

    final titleField = find.byKey(const ValueKey('note_detail_title_field'));
    final bodyField = find.byKey(const ValueKey('note_detail_body_field'));
    expect(titleField, findsOneWidget);
    expect(bodyField, findsOneWidget);

    await tester.enterText(titleField, '周末读书随记');
    await tester.enterText(bodyField, '今天把差序格局重新理了一遍。');

    // 300ms 时防抖未到期
    await tester.pump(const Duration(milliseconds: 300));
    expect(env.store.updateNoteCalls, isEmpty);

    // 超过 600ms 后触发自动保存
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(env.store.updateNoteCalls, hasLength(1));
    final call = env.store.updateNoteCalls.last;
    expect(call.title, '周末读书随记');
    expect(call.body, '今天把差序格局重新理了一遍。');

    final saved = await env.store.note(call.noteId);
    expect(saved?.note.title, '周末读书随记');
    expect(saved?.note.body, '今天把差序格局重新理了一遍。');
  });

  testWidgets('选中文字点 B 加粗与再次点击取消，同时支持 U、字色及无选区待用样式', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    final created = await env.store.createSticky(title: '样式测试', body: '这是一段用来测试加粗的文字');

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: NoteDetailPage(noteId: created.id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bodyFinder = find.byKey(const ValueKey('note_detail_body_field'));
    await tester.tap(bodyFinder);
    await tester.pump();
    final bodyWidget = tester.widget<TextField>(bodyFinder);
    final ctrl = bodyWidget.controller!;

    // 选中「用来测试」（索引 4..8）并点击 B
    ctrl.selection = const TextSelection(baseOffset: 4, extentOffset: 8);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('note_toolbar_bold')));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(env.store.updateNoteCalls, isNotEmpty);
    expect(
      env.store.updateNoteCalls.last.marks,
      contains(const NoteMark(NoteMarkType.bold, 4, 8)),
    );

    // 再次点击 B → bold 区间消失
    await tester.tap(find.byKey(const ValueKey('note_toolbar_bold')));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(
      env.store.updateNoteCalls.last.marks?.where((m) => m.type == NoteMarkType.bold),
      isEmpty,
    );

    // 选同一段点 U 与字色（红 → 默认色）
    await tester.tap(find.byKey(const ValueKey('note_toolbar_underline')));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(
      env.store.updateNoteCalls.last.marks,
      contains(const NoteMark(NoteMarkType.underline, 4, 8)),
    );

    await tester.tap(find.byKey(const ValueKey('note_toolbar_ink')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('note_ink_red')));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(
      env.store.updateNoteCalls.last.marks,
      contains(const NoteMark(NoteMarkType.ink, 4, 8, ink: NoteInk.red)),
    );

    await tester.tap(find.byKey(const ValueKey('note_toolbar_ink')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('note_ink_default')));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(
      env.store.updateNoteCalls.last.marks?.where((m) => m.type == NoteMarkType.ink),
      isEmpty,
    );

    // 无选区时点 B，之后输入的文字自动带加粗
    final endOffset = ctrl.text.length;
    ctrl.selection = TextSelection.collapsed(offset: endOffset);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('note_toolbar_bold')));
    await tester.pump();

    await tester.enterText(bodyFinder, '${ctrl.text}重点');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(
      env.store.updateNoteCalls.last.marks,
      contains(NoteMark(NoteMarkType.bold, endOffset, endOffset + 2)),
    );
  });

  testWidgets('自动排版整理中文标点与多余空行，点击提示条「撤销」恢复原文', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    const rawText = '\n你好,世界!   \n\n\n第二段.\n';
    // 作者 12-14 新规则：正文段首缩进两个全角空格、段间空一行（见 NoteText.tidy）
    const tidiedText = '\u3000\u3000你好，世界！\n\n\u3000\u3000第二段。';
    final created = await env.store.createSticky(title: '排版测试', body: rawText);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: NoteDetailPage(noteId: created.id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('note_toolbar_tidy')));
    await tester.pumpAndSettle();

    final bodyField = tester.widget<TextField>(find.byKey(const ValueKey('note_detail_body_field')));
    expect(bodyField.controller!.text, tidiedText);
    expect(find.text('已排版'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);

    // 点击「撤销」恢复原文
    await tester.tap(find.text('撤销'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(bodyField.controller!.text, rawText);
    final saved = await env.store.note(created.id);
    expect(saved?.note.body, rawText);
  });

  testWidgets('书摘便签点击整块原文卡片触发 reader.openBook 带 cfi 与 highlightId，无「回到原文」按钮', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const NoteDetailPage(noteId: 'note-xt-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 不显示单独的「回到原文」按钮、标题框和富文本工具栏
    expect(find.textContaining('回到原文'), findsNothing);
    expect(find.byKey(const ValueKey('note_detail_title_field')), findsNothing);
    expect(find.byKey(const ValueKey('note_rich_toolbar')), findsNothing);

    // 原文卡片可见，右下角带「↗ 原文」角标
    final quoteCard = find.byKey(const ValueKey('excerpt_quote_card'));
    expect(quoteCard, findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('excerpt_jump_badge')), matching: find.text('原文')), findsOneWidget); // 箭头改为图标

    await tester.tap(quoteCard);
    await tester.pumpAndSettle();

    expect(env.reader.openCalls, hasLength(1));
    final call = env.reader.openCalls.first;
    expect(call.bookId, 'book-xiangtu');
    expect(call.cfi, 'epubcfi(/6/8!/4/2,/1:0,/1:42)');
    expect(call.highlightId, 'hl-xt-1');
    // 没有 replace/pop 掉当前笔记页
    expect(find.byType(NoteDetailPage), findsOneWidget);
  });

  testWidgets('便签页「全部 ▾」可切换至书摘类别并切换列表视图持久化到 notes.viewMode', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: MaterialApp(
          theme: ShujianTheme.light,
          home: const Scaffold(body: NotesPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dropdownBtn = find.byKey(const ValueKey('notes_category_dropdown_btn'));
    expect(dropdownBtn, findsOneWidget);
    expect(find.descendant(of: dropdownBtn, matching: find.text('全部')), findsOneWidget);
    expect(find.text('每日复述'), findsOneWidget);

    // 点开「全部 ▾」切到「书摘」
    await tester.tap(dropdownBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notes_category_dropdown_panel')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('notes_cat_excerpt')));
    await tester.pumpAndSettle();

    // 标题变成「书摘」，只显示书摘（不显示普通便签）
    expect(find.descendant(of: dropdownBtn, matching: find.text('书摘')), findsOneWidget);
    expect(find.text('每日复述'), findsNothing);
    expect(find.textContaining('我们的格局不是一捆一捆扎清楚的柴'), findsOneWidget);

    // 再点开下拉切换到「列表」视图，验证持久化到 notes.viewMode
    await tester.tap(dropdownBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notes_view_list_btn')));
    await tester.pumpAndSettle();

    expect(await env.store.get('notes.viewMode'), 'list');
    expect(find.byKey(const ValueKey('notes_list_view')), findsOneWidget);

    // 切回「平铺」视图，验证持久化更新
    await tester.tap(dropdownBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notes_view_grid_btn')));
    await tester.pumpAndSettle();

    expect(await env.store.get('notes.viewMode'), 'grid');
    expect(find.byKey(const ValueKey('notes_grid_view')), findsOneWidget);
  });

  testWidgets('主页左上角点齿轮打开设置面板，选「深色」后 AppearanceController 变为 ThemeMode.dark', (tester) async {
    _setPhoneViewport(tester);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);

    final appearance = AppearanceController(env.store);
    addTearDown(appearance.dispose);

    await tester.pumpWidget(
      AppScope(
        services: env.services,
        child: Appearance(
          controller: appearance,
          child: ValueListenableBuilder<ThemeMode>(
            valueListenable: appearance,
            builder: (_, mode, _) => MaterialApp(
              theme: ShujianTheme.light,
              darkTheme: ShujianTheme.dark,
              themeMode: mode,
              home: const Scaffold(body: HomePage()),
            ),
          ),
        ),
      ),
    );
    await _pumpWithAmbient(tester);

    expect(appearance.value, ThemeMode.system);
    final settingsBtn = find.byKey(const ValueKey('home_settings_btn'));
    expect(settingsBtn, findsOneWidget);

    await tester.tap(settingsBtn);
    await _pumpWithAmbient(tester);

    expect(find.text('设置'), findsOneWidget);
    expect(find.text('外观'), findsOneWidget);
    expect(find.text('关于书笺'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings_theme_dark')));
    await _pumpWithAmbient(tester);

    expect(appearance.value, ThemeMode.dark);
    expect(await env.store.get(kThemeModeKey), 'dark');
  });
}
