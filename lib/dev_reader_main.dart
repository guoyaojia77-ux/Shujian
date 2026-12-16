// 开发用入口（不进正式包）：只组装数据层 + 导入器 + 阅读页，绕开 lib/ui，
// 用来在界面层返工期间上真机测阅读页。运行：flutter run -t lib/dev_reader_main.dart
// 书放在 /sdcard/Android/data/<包名>/files/test/ 下。
import 'intake/android_intake.dart';
import 'diagnostics/file_diagnostics.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'contracts/models.dart';
import 'contracts/services.dart';
import 'data/database.dart';
import 'data/sqlite_repositories.dart';
import 'formats/book_importer.dart';
import 'reader/reader_services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  final dataDir = p.join(support.path, 'shujian');
  final store = SqliteRepositories(AppDatabase.open(dataDir));
  final s = AppServices(
    library: store,
    annotations: store,
    notes: store,
    importer: DefaultBookImporter(
      repository: store,
      probe: EngineMetadataProbe(),
      decoder: AndroidCharsetDecoder(),
      dataDir: dataDir,
      extras: store,
      log: (m) => debugPrint('[import] $m'),
    ),
    reader: ReaderLauncherImpl(),
    noteLauncher: const _DevNoteLauncher(),
    diagnostics: MemoryDiagnostics(),
    intake: ManualIntake(),
    settings: store,
  );
  runApp(AppScope(services: s, child: const MaterialApp(
      locale: Locale('zh', 'CN'),
      supportedLocales: [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: _DevShelf(),
    )));
}

class _DevNoteLauncher implements NoteLauncher {
  const _DevNoteLauncher();
  @override
  Future<void> openNote(BuildContext context, String noteId, {bool focusInput = false}) async {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('调试入口不含便签页：$noteId')));
  }
}

class _DevShelf extends StatefulWidget {
  const _DevShelf();
  @override
  State<_DevShelf> createState() => _DevShelfState();
}

class _DevShelfState extends State<_DevShelf> {
  List<Book> books = [];
  final log = <String>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (log.isEmpty) _load();
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    try {
      final dir = await getExternalStorageDirectory();
      final test = Directory('${dir!.path}/test');
      if (test.existsSync()) {
        final files = test.listSync().whereType<File>().map((f) => f.path).toList()..sort();
        final rs = await s.importer.importFiles(files);
        for (var i = 0; i < rs.length; i++) {
          log.add('${p.basename(files[i])}: ${rs[i].ok ? '导入/已存在' : '失败 ${rs[i].failure}'}');
        }
      } else {
        log.add('没有 ${test.path}');
      }
      final list = await s.library.books();
      setState(() => books = list);
    } catch (e, st) {
      setState(() => log.add('出错：$e\n$st'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('阅读页调试')),
      body: ListView(children: [
        for (final b in books)
          ListTile(
            title: Text(b.title),
            subtitle: Text('${(b.progressFraction * 100).floor()}% · ${b.format.name}'),
            onTap: () async {
              await s.reader.openBook(context, b.id);
              _load();
            },
          ),
        for (final l in log) Padding(padding: const EdgeInsets.all(8), child: Text(l, style: const TextStyle(fontSize: 11))),
      ]),
    );
  }
}
