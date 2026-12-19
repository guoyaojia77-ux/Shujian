import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/app_shell.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

/// 系统返回键：临时状态先收，主界面先回主页，主页才退到后台（作者 12-19 反馈：多选时按返回直接把软件切到后台）。
void main() {
  tearDown(ShujianToast.dismiss);

  Future<void> pumpShell(WidgetTester tester, FakeAppEnv env, int index) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppScope(
      services: env.services,
      child: MaterialApp(
        theme: ShujianTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: AppShell(initialIndex: index),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// 返回 true = 返回键被软件里面接住了（没把软件退到后台）
  Future<bool> pressBack(WidgetTester tester) async {
    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    return handled;
  }

  testWidgets('便签多选时按返回：先退出多选，停在便签页', (tester) async {
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);
    await pumpShell(tester, env, 2);

    await tester.longPress(find.byKey(const ValueKey('note_card_note-sticky-1')));
    await tester.pumpAndSettle();
    expect(find.text('已选择 1 项'), findsOneWidget);

    expect(await pressBack(tester), isTrue);
    expect(find.text('已选择 1 项'), findsNothing);
    expect(find.byKey(const ValueKey('note_card_note-sticky-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('phone_bottom_nav_capsule')), findsOneWidget);
  });

  testWidgets('在便签 / 书库页按返回先回主页，主页再按才交给系统', (tester) async {
    final env = FakeAppEnv.populated();
    addTearDown(env.store.dispose);
    await pumpShell(tester, env, 2);

    expect(await pressBack(tester), isTrue);
    final nav = find.byKey(const ValueKey('phone_bottom_nav_capsule'));
    await tester.tap(find.descendant(of: nav, matching: find.text('书库')));
    await tester.pumpAndSettle();
    expect(await pressBack(tester), isTrue);
    // 到主页了：再按返回，软件里没人接 → 交给系统（退到后台）
    expect(await pressBack(tester), isFalse);
  });
}
