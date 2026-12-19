import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/repositories.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/app_shell.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/notes/note_detail_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

/// 主页一键新建便签（作者 12-19）：「便签」标签上方的「＋」只在主页出现，点了直接在默认笔记库建一条并打开。
void main() {
  tearDown(ShujianToast.dismiss);

  testWidgets('主页「＋」新建便签进默认笔记库并打开；切到书库时「＋」收起', (tester) async {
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
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const AppShell(),
      ),
    ));
    await tester.pumpAndSettle();

    const query = NoteQuery(folderId: kDefaultFolderId, kind: NoteKind.sticky);
    final before = await env.store.noteCount(query);
    final plus = find.byKey(const ValueKey('home_quick_new_note'));
    expect(plus, findsOneWidget);

    // 「＋」在「便签」标签的正上方
    final nav = find.byKey(const ValueKey('phone_bottom_nav_capsule'));
    final notesTab = find.descendant(of: nav, matching: find.text('便签'));
    expect((tester.getCenter(plus).dx - tester.getCenter(notesTab).dx).abs(), lessThan(4));
    expect(tester.getBottomLeft(plus).dy, lessThan(tester.getTopLeft(nav).dy));

    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(find.byType(NoteDetailPage), findsOneWidget);
    expect(await env.store.noteCount(query), before + 1);

    Navigator.of(tester.element(find.byType(NoteDetailPage))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: nav, matching: find.text('书库')));
    await tester.pumpAndSettle();
    expect(plus, findsNothing);
  });
}
