// 软件内更新的界面：设置面板有/没有更新入口；已是最新给提示；有新版弹面板，下载后交给安装器；出错给原话。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/design/appearance.dart';
import 'package:shujian/l10n/l10n.dart';
import 'package:shujian/ui/app_shell.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/home/settings_sheet.dart';
import 'package:shujian/ui/home/update_ui.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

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
  Future<AppRelease?> autoCheck() async => autoFound;
  @override
  Future<bool> autoCheckEnabled() async => auto;
  @override
  Future<void> setAutoCheckEnabled(bool enabled) async => auto = enabled;
  @override
  final ValueNotifier<UpdateTask?> task = ValueNotifier(null);
  AutoDownloadMode autoDownload = AutoDownloadMode.wifi;
  bool silentAllowed = true;
  bool noticeDue = true;
  int resumes = 0, cancels = 0;
  AppRelease? autoFound;
  void emit(UpdatePhase phase, {int received = 5, Object? error}) => task.value = UpdateTask(
      release: _release, phase: phase, received: received, total: 10, error: error,
      apk: phase == UpdatePhase.ready ? File('${dir.path}/x.apk') : null);

  @override
  Future<AutoDownloadMode> autoDownloadMode() async => autoDownload;
  @override
  Future<void> setAutoDownloadMode(AutoDownloadMode mode) async => autoDownload = mode;
  @override
  Future<void> startDownload(AppRelease release) async => emit(UpdatePhase.downloading);
  @override
  Future<bool> startSilentDownload(AppRelease release) async {
    if (silentAllowed) emit(UpdatePhase.downloading);
    return silentAllowed;
  }

  @override
  Future<void> resumeDownload() async => resumes++;
  @override
  Future<void> cancelDownload() async {
    cancels++;
    task.value = null;
  }

  @override
  Future<bool> takeReadyNotice() async {
    final due = noticeDue && task.value?.phase == UpdatePhase.ready;
    if (due) noticeDue = false;
    return due;
  }

  @override
  Future<InstallOutcome> install(File apk) async {
    installed.add(apk.path);
    return InstallOutcome.started;
  }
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
    expect(u.installed, isEmpty);
    u.emit(UpdatePhase.ready, received: 10);
    await tester.pumpAndSettle();
    expect(u.installed, hasLength(1));
    expect(find.textContaining('已交给系统安装器'), findsOneWidget);
  });

  testWidgets('下载中关掉面板：任务照旧，设置里看得到进度；再点开接着看，下好后不会自己弹安装器', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    final u = _FakeUpdater(tmp)..latest = _release;
    await _openSettings(tester, _withUpdater(env, u));
    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('update_primary')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('后台下载'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('update_sheet')), findsNothing);
    expect(u.cancels, 0);
    expect(find.text('正在后台下载 0.1.1 · 50%'), findsOneWidget);
    u.emit(UpdatePhase.ready, received: 10);
    await tester.pumpAndSettle();
    expect(find.text('0.1.1 已下载好，点这里安装'), findsOneWidget);
    expect(u.installed, isEmpty);
    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pumpAndSettle();
    expect(u.checks, 1, reason: '已经下好，不用再联网查');
    await tester.tap(find.byKey(const ValueKey('update_primary')));
    await tester.pumpAndSettle();
    expect(u.installed, hasLength(1));
  });

  testWidgets('面板开着时下载出错：弹原话，并能从断点继续；取消会真的取消', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    final u = _FakeUpdater(tmp)..latest = _release;
    await _openSettings(tester, _withUpdater(env, u));
    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('update_primary')));
    await tester.pumpAndSettle();
    u.emit(UpdatePhase.paused, error: const HttpException('Connection closed while receiving data'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Connection closed while receiving data'), findsWidgets);
    Navigator.of(tester.element(find.byKey(const ValueKey('update_sheet'))), rootNavigator: true).pop();
    await tester.pumpAndSettle();
    expect(find.text('继续下载'), findsOneWidget);
    await tester.tap(find.text('继续下载'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('update_secondary')));
    await tester.pumpAndSettle();
    expect(u.cancels, 1);
    expect(find.text('下载并安装'), findsOneWidget);
  });

  testWidgets('「自动下载新版本」三选一：会存下来，说明跟着变', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    final u = _FakeUpdater(tmp);
    await _openSettings(tester, _withUpdater(env, u));
    expect(find.textContaining('用流量时只提醒'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('settings_auto_download_always')));
    await tester.tap(find.byKey(const ValueKey('settings_auto_download_always')));
    await tester.pumpAndSettle();
    expect(u.autoDownload, AutoDownloadMode.always);
    expect(find.textContaining('会消耗流量'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings_auto_download_off')));
    await tester.pumpAndSettle();
    expect(u.autoDownload, AutoDownloadMode.off);
    expect(find.textContaining('由你自己点下载'), findsOneWidget);
  });

  for (final lang in [AppLanguage.zh, AppLanguage.en, AppLanguage.ja]) {
    for (final size in const [Size(360, 640), Size(780, 360)]) {
      testWidgets('小屏放得下：${lang.name} ${size.width.toInt()}×${size.height.toInt()}，设置能滚到底，更新面板按钮点得到', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final env = FakeAppEnv.empty();
        addTearDown(env.store.dispose);
        final u = _FakeUpdater(tmp);
        final release = AppRelease(
            version: '0.1.1', notes: '更新说明\n' * 30, apkUrl: _release.apkUrl, apkSize: 10, sha256: 'x', pageUrl: _release.pageUrl);
        final language = LanguageController(env.services.settings)..value = lang;
        addTearDown(language.dispose);
        final appearance = AppearanceController(env.services.settings);
        addTearDown(appearance.dispose);
        late BuildContext page;
        await tester.pumpWidget(AppScope(
          services: _withUpdater(env, u),
          child: Language(
            controller: language,
            child: Appearance(
              controller: appearance,
              child: MaterialApp(
                locale: localeFor(lang),
                supportedLocales: kSupportedLocales,
                localizationsDelegates: kLocalizationsDelegates,
                theme: ShujianTheme.light,
                home: Scaffold(body: Builder(builder: (c) {
                  page = c;
                  return const SizedBox();
                })),
              ),
            ),
          ),
        ));
        showSettingsSheet(page);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byKey(const ValueKey('settings_auto_download_always')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('settings_auto_download_always')));
        await tester.pumpAndSettle();
        expect(u.autoDownload, AutoDownloadMode.always);
        await tester.ensureVisible(find.byKey(const ValueKey('settings_copyright')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('settings_copyright')).hitTestable(), findsOneWidget);
        Navigator.of(page).pop();
        await tester.pumpAndSettle();

        showUpdateSheet(page, updater: u, release: release, currentVersion: '0.1.0');
        await tester.pumpAndSettle();
        u.emit(UpdatePhase.paused, error: const HttpException('Connection closed while receiving data'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('update_primary')).hitTestable(), findsOneWidget);
      });
    }
  }

  group('主界面的更新提示', () {
    // 主页有常驻的环境动画，永远等不到「静止」，只能按固定时长推进
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> openShell(WidgetTester tester, _FakeUpdater u) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      addTearDown(ShujianToast.dismiss);
      final env = FakeAppEnv.empty();
      addTearDown(env.store.dispose);
      await tester.pumpWidget(AppScope(
        services: _withUpdater(env, u),
        child: MaterialApp(theme: ShujianTheme.light, home: const AppShell()),
      ));
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
    }

    testWidgets('能静默下载就不出声，下好才提示', (tester) async {
      final u = _FakeUpdater(tmp)..autoFound = _release;
      await openShell(tester, u);
      expect(u.resumes, 1);
      expect(find.textContaining('0.1.1'), findsNothing);
      u.emit(UpdatePhase.ready, received: 10);
      await settle(tester);
      expect(find.text('新版本 0.1.1 已下载好'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
    });

    testWidgets('不该自动下载时，照旧提示有新版', (tester) async {
      final u = _FakeUpdater(tmp)
        ..autoFound = _release
        ..silentAllowed = false;
      await openShell(tester, u);
      expect(find.text('书笺有新版本 0.1.1'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
    });

    testWidgets('看书时下好了不打扰，回到主界面再提示', (tester) async {
      final u = _FakeUpdater(tmp)..autoFound = _release;
      await openShell(tester, u);
      final nav = Navigator.of(tester.element(find.byType(AppShell)));
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('正在看书'))));
      await settle(tester);
      u.emit(UpdatePhase.ready, received: 10);
      await settle(tester);
      expect(find.text('新版本 0.1.1 已下载好'), findsNothing);
      nav.pop();
      await settle(tester);
      expect(find.text('新版本 0.1.1 已下载好'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
    });

    testWidgets('从后台回到书笺时接着下', (tester) async {
      final u = _FakeUpdater(tmp);
      await openShell(tester, u);
      final before = u.resumes;
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
          AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await settle(tester);
      expect(u.resumes, before + 1);
    });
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
