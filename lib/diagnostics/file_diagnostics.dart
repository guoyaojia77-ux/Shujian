// 书笺 · 诊断日志实现（主控所有）：内存里留最近 500 条，同时逐行追加到文件（每行一条 JSON）。
// 文件放在应用的外部文件目录，连上电脑后可直接拉：
//   adb pull /sdcard/Android/data/com.shujian.shujian/files/diagnostics.log
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../contracts/diagnostics.dart';

class FileDiagnostics implements Diagnostics {
  static const _keep = 500;
  final File _file;
  final List<DiagEntry> _entries = [];
  final _Notifier _changes = _Notifier();
  IOSink? _sink;

  FileDiagnostics._(this._file);

  /// 读回上次留下的日志（只留最后 500 条并重写文件，避免越积越大）。读不了就从空开始，并把原因记成第一条。
  static Future<FileDiagnostics> open(String path) async {
    final d = FileDiagnostics._(File(path));
    Object? loadError;
    try {
      if (await d._file.exists()) {
        final lines = await d._file.readAsLines();
        for (final line in lines.length > _keep ? lines.sublist(lines.length - _keep) : lines) {
          if (line.trim().isEmpty) continue;
          try {
            final e = DiagEntry.fromJson(jsonDecode(line) as Map<String, dynamic>);
            if (e != null) d._entries.add(e);
          } catch (_) {
            // 单行坏了（比如上次写到一半断电）：跳过这一行，其余照读
          }
        }
        await d._file.writeAsString(d._entries.map((e) => '${jsonEncode(e.toJson())}\n').join());
      } else {
        await d._file.parent.create(recursive: true);
      }
      d._sink = d._file.openWrite(mode: FileMode.append);
    } catch (e) {
      loadError = e;
    }
    if (loadError != null) {
      d.record(DiagLevel.warning, 'diagnostics', '日志文件打不开，本次只记在内存里', error: loadError);
    }
    return d;
  }

  @override
  void record(DiagLevel level, String source, String message, {Object? error, StackTrace? stack}) {
    try {
      final msg = error == null ? message : '$message：$error';
      final e = DiagEntry(
        time: DateTime.now().toUtc().millisecondsSinceEpoch,
        level: level,
        source: source,
        message: msg,
        detail: stack?.toString(),
      );
      _entries.add(e);
      if (_entries.length > _keep) _entries.removeRange(0, _entries.length - _keep);
      _sink?.writeln(jsonEncode(e.toJson()));
      debugPrint('[diag/${level.name}/$source] $msg');
      _changes.ping();
    } catch (e) {
      debugPrint('[diagnostics] 记录失败：$e');
    }
  }

  @override
  List<DiagEntry> get entries => List.unmodifiable(_entries);

  @override
  Listenable get changes => _changes;

  @override
  String get logPath => _file.path;

  @override
  String exportText() {
    final b = StringBuffer();
    for (final e in _entries) {
      final t = DateTime.fromMillisecondsSinceEpoch(e.time, isUtc: true).toLocal().toIso8601String();
      b.writeln('$t [${e.level.name}] ${e.source}: ${e.message}');
      if (e.detail != null) b.writeln(e.detail!.trimRight().split('\n').map((l) => '    $l').join('\n'));
    }
    return b.toString();
  }

  @override
  Future<void> clear() async {
    _entries.clear();
    await _sink?.flush();
    await _sink?.close();
    await _file.writeAsString('');
    _sink = _file.openWrite(mode: FileMode.append);
    _changes.ping();
  }
}

/// 测试和开发页用：只记在内存里。
class MemoryDiagnostics implements Diagnostics {
  final List<DiagEntry> _entries = [];
  final _Notifier _changes = _Notifier();

  @override
  void record(DiagLevel level, String source, String message, {Object? error, StackTrace? stack}) {
    _entries.add(DiagEntry(
      time: DateTime.now().toUtc().millisecondsSinceEpoch,
      level: level,
      source: source,
      message: error == null ? message : '$message：$error',
      detail: stack?.toString(),
    ));
    _changes.ping();
  }

  @override
  List<DiagEntry> get entries => List.unmodifiable(_entries);
  @override
  Listenable get changes => _changes;
  @override
  String get logPath => '（内存，无文件）';
  @override
  String exportText() => _entries.map((e) => '[${e.level.name}] ${e.source}: ${e.message}').join('\n');
  @override
  Future<void> clear() async {
    _entries.clear();
    _changes.ping();
  }
}

/// ChangeNotifier.notifyListeners 是受保护的，包一层才能从外面触发。
class _Notifier extends ChangeNotifier {
  void ping() => notifyListeners();
}
