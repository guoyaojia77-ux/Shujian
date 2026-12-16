// 软件内更新的界面：设置面板有/没有更新入口；已是最新给提示；有新版弹面板，下载后交给安装器；出错给原话。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/home/settings_sheet.dart';
import 'package:shujian/ui/home/update_ui.dart';
import 'package:shujian/ui/theme/tokens.dart';

class _FakeUpdater implements AppUpdater {
  AppRelease? latest;
  Object? checkError;
  bool auto = true;
  int checks = 0;
  final List<String> installed = [];
  final Directory dir;
  _FakeUpdater(this.dir);

  @override
  Future<String> currentVersion() async => '0.1.0';
  @override
  Future<AppRelease?> checkLatest() async {
    checks++;
    if (checkError != null) throw checkError!;
    return latest;
  }

  @override
  Future<AppRelease?> autoCheck() async => null;
  @override
  Future<bool> autoCheckEnabled() async => auto;
  @override
  Future<void> setAutoCheckEnabled(bool enabled) async => auto = enabled;
  @override
  UpdateDownloadCancel newCancelToken() => _Token();
  @override
  Future<File> download(AppRelease release,
      {required void Function(int, int?) onProgress, required UpdateDownloadCancel cancel}) async {
    onProgress(5, 10);
    onProgress(10, 10);
    return File('${dir.path}/x.apk')..writeAsBytesSync([1]);
  }

  @override
  Future<InstallOutcome> install(File apk) async {
    installed.add(apk.path);
    return InstallOutcome.started;
  }
}

class _Token implements UpdateDownloadCancel {
  @override
  void cancel() {}
}

final _release = AppRelease(
  version: '0.1.1',
  notes: '修了这个，加了那个',
  apkUrl: Uri.parse('https://example.invalid/a.apk'),
  apkSize: 10,
  sha256: 'ab',
  pageUrl: Uri.parse('https://example.invalid/r'),
);

AppServices _withUpdater(FakeAppEnv env, AppUpdater? updater) => AppServices(
      library: env.services.library,
      annotations: env.services.annotations,
      notes: env.services.notes,
      importer: env.services.importer,
      reader: env.services.reader,
      noteLauncher: env.services.noteLauncher,
      settings: env.services.settings,
      diagnostics: env.services.diagnostics,
      intake: env.services.intake,
      updater: updater,
    );

Future<void> _openSettings(WidgetTester tester, AppServices services) async {
  tester.view.physicalSize = const Size(412, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    services: services,
    child: MaterialApp(
      theme: ShujianTheme.light,
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(onPressed: () => showSettingsSheet(c), child: const Text('open')),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('shujian_update_ui_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  testWidgets('没有 updater（开发预览/测试）时设置里不出现更新入口', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    await _openSettings(tester, _withUpdater(env, null));
    expect(find.byKey(const ValueKey('settings_check_update')), findsNothing);
  });

  testWidgets('设置里显示当前版本和自动检查开关；开关会存下来', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    final u = _FakeUpdater(tmp);
    await _openSettings(tester, _withUpdater(env, u));
    expect(find.text('当前版本 0.1.0'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings_auto_update')));
    await tester.pumpAndSettle();
    expect(u.auto, isFalse);
  });

  testWidgets('已是最新：给出提示，不弹面板', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    final u = _FakeUpdater(tmp);
    await _openSettings(tester, _withUpdater(env, u));
    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(u.checks, 1);
    expect(find.text('已是最新版本 0.1.0'), findsOneWidget);
    expect(find.byKey(const ValueKey('update_sheet')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('有新版：弹面板显示说明，点「下载并安装」后交给安装器', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    final u = _FakeUpdater(tmp)..latest = _release;
    await _openSettings(tester, _withUpdater(env, u));
    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 0.1.1'), findsOneWidget);
    expect(find.text('修了这个，加了那个'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('update_primary')));
    await tester.pumpAndSettle();
    expect(u.installed, hasLength(1));
    expect(find.textContaining('已交给系统安装器'), findsOneWidget);
  });

  testWidgets('检查失败：弹错误面板，带上原话', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    final u = _FakeUpdater(tmp)..checkError = const HttpException('HTTP 403 Forbidden：API rate limit exceeded');
    await _openSettings(tester, _withUpdater(env, u));
    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pumpAndSettle();
    expect(find.textContaining('API rate limit exceeded'), findsWidgets);
  });

  test('UpdateSettingsSection 只依赖契约（编译期检查）', () {
    expect(const UpdateSettingsSection(updater: _NeverUpdater()), isA<Widget>());
  });
}

class _NeverUpdater implements AppUpdater {
  const _NeverUpdater();
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
