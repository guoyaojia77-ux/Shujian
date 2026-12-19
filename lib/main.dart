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
import 'share/android_sharer.dart';
import 'data/attachment_store.dart';
import 'share/android_vision.dart';
import 'update/github_updater.dart';
import 'l10n/l10n.dart';
import 'ui/widgets/glass_menu.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  TapOrigin.install(); // 就地小菜单贴着刚点的地方弹出
  AppServices? services;
  AppearanceController? appearance;
  LanguageController? language;
  Object? startError;
  StackTrace? startStack;
  try {
    services = await _assemble();
    _hookErrors(services.diagnostics);
    appearance = AppearanceController(services.settings);
    await appearance.load();
    language = LanguageController(services.settings);
    await language.load();
  } catch (e, st) {
    // 起不来就把原话摆在屏幕上，不吞、不猜
    startError = e;
    startStack = st;
  }
  runApp(ShujianApp(
      services: services, appearance: appearance, language: language, startError: startError, startStack: startStack));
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
    sharer: const AndroidSharer(),
    attachments: SqliteAttachmentStore(db),
    vision: const AndroidVision(),
  );
}

class ShujianApp extends StatelessWidget {
  final AppServices? services;
  final AppearanceController? appearance;
  final LanguageController? language;
  final Object? startError;
  final StackTrace? startStack;
  const ShujianApp({super.key, this.services, this.appearance, this.language, this.startError, this.startStack});

  @override
  Widget build(BuildContext context) {
    final s = services;
    final a = appearance;
    final lang = language;
    Widget app(ThemeMode mode, AppLanguage language) => MaterialApp(
          onGenerateTitle: (context) => context.l.appName,
          debugShowCheckedModeBanner: false,
          // 界面语言：书笺自己的文字 + 系统控件（复制/粘贴/全选菜单等）一起切换。
          // 不配这几项时 Flutter 系统控件一律英文（0.1.0 便签页复制粘贴是英文的根因）。
          // 选「跟随系统」时 locale 为 null，由 localeListResolutionCallback 按手机语言挑。
          locale: localeFor(language),
          supportedLocales: kSupportedLocales,
          localeListResolutionCallback: (deviceLocales, _) => resolveSystemLocale(deviceLocales),
          localizationsDelegates: kLocalizationsDelegates,
          theme: ShujianTheme.light,
          darkTheme: ShujianTheme.dark,
          themeMode: mode,
          // 明暗切换时整套颜色平滑过渡，不是一下闪过去
          themeAnimationDuration: Appearance.transition,
          themeAnimationCurve: Fx.fluid,
          // 汉字字形跟着界面语言走（日文界面用日文字形）。放在 builder 里改：拿到的是 MaterialApp
          // 已解析好的语言和正在明暗过渡的主题，两样都不打断。
          builder: (context, child) => Theme(
            data: ShujianTheme.localized(
              Theme.of(context),
              hanLocaleFor(Localizations.localeOf(context), WidgetsBinding.instance.platformDispatcher.locales),
            ),
            child: child!,
          ),
          home: s == null ? _StartFailed(error: startError, stack: startStack) : const AppShell(),
        );
    if (s == null || a == null || lang == null) return app(ThemeMode.system, AppLanguage.system);
    return AppScope(
      services: s,
      child: Appearance(
        controller: a,
        child: Language(
          controller: lang,
          child: ListenableBuilder(
            listenable: Listenable.merge([a, lang]),
            builder: (_, _) => app(a.value, lang.value),
          ),
        ),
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
          Text(context.l.startFailed, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Text(context.l.startFailedHint),
          const SizedBox(height: 12),
          SelectableText('$error\n\n$stack', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
        ]),
      ),
    );
  }
}
