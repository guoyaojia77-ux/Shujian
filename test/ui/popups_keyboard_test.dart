import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/l10n/l10n.dart';
import 'package:shujian/reader/reader_sheets.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/glass_menu.dart';
import 'package:shujian/ui/widgets/glass_sheet.dart';

/// 作者 12-19：① 弹窗被输入法盖住；② 几行动作的菜单改成就地小弹窗。
void main() {
  const screen = Size(412, 915);

  Future<BuildContext> pumpHost(WidgetTester tester, {double keyboard = 0}) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: ShujianTheme.light,
      localizationsDelegates: kLocalizationsDelegates,
      supportedLocales: kSupportedLocales,
      locale: const Locale('zh', 'CN'),
      home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold(body: SizedBox.expand());
      }),
    ));
    return ctx;
  }

  testWidgets('底部面板：输入法弹起时整块浮到输入法上面', (tester) async {
    final ctx = await pumpHost(tester, keyboard: 320);
    showGlassBottomSheet<void>(
      context: ctx,
      builder: (_) => const Padding(padding: EdgeInsets.all(20), child: TextField(key: ValueKey('f'))),
    );
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byKey(const ValueKey('f'))).dy, lessThanOrEqualTo(screen.height - 320));
  });

  testWidgets('阅读页写笔记面板：输入法弹起时写字的地方不被盖住', (tester) async {
    final ctx = await pumpHost(tester, keyboard: 360);
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);
    const h = Highlight(
      id: 'h',
      bookId: 'b',
      cfiRange: 'c',
      text: '我们要尽量遵守一条法则，即在建议改变某事之前，一定要了解其存在的原因。',
      color: HighlightColor.yellow,
      style: HighlightStyle.highlight,
      chapter: '',
      fraction: 0,
      createdAt: 0,
      updatedAt: 0,
    );
    const note = Note(
      id: 'n', kind: NoteKind.excerpt, folderId: null, bookId: 'b', highlightId: 'h', body: '',
      pinned: false, createdAt: 0, updatedAt: 0,
    );
    showExcerptNoteSheet(ctx, env.services, h, note, '书', dark: true);
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    expect(tester.getTopLeft(field).dy, lessThan(screen.height - 360));
    expect(tester.getBottomLeft(find.byKey(const ValueKey('reader_panel_glass'))).dy, lessThanOrEqualTo(screen.height - 360 + 0.5));
  });

  testWidgets('就地小菜单：点在右上就在下面右对齐弹出，点在下面就往上弹', (tester) async {
    final ctx = await pumpHost(tester);
    Widget menu(BuildContext c) => const SizedBox(key: ValueKey('m'), height: 160);

    const top = Rect.fromLTWH(360, 120, 40, 40);
    showGlassMenu<void>(context: ctx, anchor: top, builder: menu);
    await tester.pumpAndSettle();
    final r1 = tester.getRect(find.byKey(const ValueKey('m')));
    expect(r1.top, greaterThanOrEqualTo(top.bottom));
    expect(r1.right, lessThanOrEqualTo(screen.width - 12 + 0.5));
    expect(r1.right, greaterThan(top.left));
    Navigator.of(ctx).pop();
    await tester.pumpAndSettle();

    const low = Rect.fromLTWH(20, 820, 40, 40);
    showGlassMenu<void>(context: ctx, anchor: low, builder: menu);
    await tester.pumpAndSettle();
    final r2 = tester.getRect(find.byKey(const ValueKey('m')));
    expect(r2.bottom, lessThanOrEqualTo(low.top));
    expect(r2.left, lessThan(low.right));
    // 点菜单外面就收起
    await tester.tapAt(const Offset(300, 100));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('m')), findsNothing);
  });
}
