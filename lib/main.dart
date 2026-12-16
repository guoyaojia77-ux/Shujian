// 书笺 · 正式入口（主控组装）：打开数据库 → 拼 AppServices → AppScope + AppShell。
// 各层只经由 lib/contracts 的接口相连；具体实现只在这里出现一次。
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'contracts/services.dart';
import 'data/database.dart';
import 'design/appearance.dart';
import 'design/fx.dart';
import 'diagnostics/file_diagnostics.dart';
import 'intake/android_intake.dart';
import 'data/sqlite_repositories.dart';
import 'formats/book_importer.dart';
import 'reader/reader_services.dart';
import 'ui/app_shell.dart';
import 'ui/notes/note_launcher_impl.dart';
import 'ui/theme/tokens.dart';
import 'report/email_reporter.dart';
import 'update/github_updater.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppServices? services;
  AppearanceController? appearance;
  Object? startError;
  StackTrace? startStack;
  try {
    services = await _assemble();
    _hookErrors(services.diagnostics);
    appearance = AppearanceController(services.settings);
    await appearance.load();
  } catch (e, st) {
    // 起不来就把原话摆在屏幕上，不吞、不猜
    startError = e;
    startStack = st;
  }
  runApp(ShujianApp(services: services, appearance: appearance, startError: startError, startStack: startStack));
}

/// 没人接住的错误也记进诊断日志；原来的处理照旧（控制台照样打印、调试时照样红屏），不吞。
void _hookErrors(Diagnostics diag) {
  final prevFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    diag.record(DiagLevel.error, 'flutter', details.exceptionAsString(), stack: details.stack);
    (prevFlutter ?? FlutterError.presentError)(details);
  };
  final prevPlatform = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    diag.record(DiagLevel.error, 'async', '未处理的异步错误', error: error, stack: stack);
    return prevPlatform?.call(error, stack) ?? false;
  };
}

Future<AppServices> _assemble() async {
  final support = await getApplicationSupportDirectory();
  // 诊断日志放外部文件目录：连上电脑能直接 adb pull（拿不到外部目录时退回应用私有目录）
  final ext = Platform.isAndroid ? await getExternalStorageDirectory() : null;
  final diagnostics = await FileDiagnostics.open(p.join((ext ?? support).path, 'diagnostics.log'));
  final dataDir = p.join(support.path, 'shujian');
  final tmp = await getTemporaryDirectory();
  final db = AppDatabase.open(dataDir);
  final store = SqliteRepositories(db);
  final importer = DefaultBookImporter(
    repository: store,
    probe: EngineMetadataProbe(),
    decoder: AndroidCharsetDecoder(),
    dataDir: dataDir,
    extras: store,
    // file_picker 把选中的文件复制到缓存目录；导入完由导入器清掉（P-25）
    cacheDir: Platform.isAndroid ? p.join(tmp.path, 'file_picker') : null,
    log: (m) => diagnostics.record(DiagLevel.info, 'import', m),
  );
  return AppServices(
    library: store,
    annotations: store,
    notes: store,
    importer: importer,
    reader: ReaderLauncherImpl(),
    noteLauncher: const NoteLauncherImpl(),
    settings: store,
    diagnostics: diagnostics,
    intake: AndroidIntake(diagnostics),
    updater: GitHubUpdater(settings: store, diagnostics: diagnostics),
    reporter: EmailErrorReporter(),
  );
}

class ShujianApp extends StatelessWidget {
  final AppServices? services;
  final AppearanceController? appearance;
  final Object? startError;
  final StackTrace? startStack;
  const ShujianApp({super.key, this.services, this.appearance, this.startError, this.startStack});

  @override
  Widget build(BuildContext context) {
    final s = services;
    final a = appearance;
    Widget app(ThemeMode mode) => MaterialApp(
          title: '书笺',
          debugShowCheckedModeBanner: false,
          // 系统控件（文本框的复制/粘贴/全选菜单、返回钮朗读、日期等）的文字。
          // 不配这三项时 Flutter 一律用英文默认值；书笺界面只有中文，所以固定简体中文。
          locale: Tok.zhLocale,
          supportedLocales: const [Tok.zhLocale],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ShujianTheme.light,
          darkTheme: ShujianTheme.dark,
          themeMode: mode,
          // 明暗切换时整套颜色平滑过渡，不是一下闪过去
          themeAnimationDuration: Appearance.transition,
          themeAnimationCurve: Fx.fluid,
          home: s == null ? _StartFailed(error: startError, stack: startStack) : const AppShell(),
        );
    if (s == null || a == null) return app(ThemeMode.system);
    return AppScope(
      services: s,
      child: Appearance(
        controller: a,
        child: ValueListenableBuilder<ThemeMode>(valueListenable: a, builder: (_, mode, _) => app(mode)),
      ),
    );
  }
}

class _StartFailed extends StatelessWidget {
  final Object? error;
  final StackTrace? stack;
  const _StartFailed({this.error, this.stack});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const Text('书笺没能启动', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          const Text('下面是原始报错，截图发给开发者即可：'),
          const SizedBox(height: 12),
          SelectableText('$error\n\n$stack', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
        ]),
      ),
    );
  }
}
