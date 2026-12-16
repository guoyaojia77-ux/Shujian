// 书笺 · 诊断日志与外部导入（主控所有）。
//
// 诊断日志：App 里出过的错、引擎报的错、导入失败等，原话记下来（不改写、不猜）。
// 作者在「设置 → 诊断」里能看、能复制；主控连上手机用 adb 直接拉日志文件来查（作者 12-14：
// 「设置里加后台检测，出了问题你也能看到，后续可以连手机自我校准」）。

import 'package:flutter/foundation.dart';

enum DiagLevel { info, warning, error }

class DiagEntry {
  final int time; // UTC 毫秒
  final DiagLevel level;
  final String source; // 哪一块报的：reader / import / notes / flutter / …
  final String message; // 原话
  final String? detail; // 堆栈等
  const DiagEntry({required this.time, required this.level, required this.source, required this.message, this.detail});

  Map<String, Object?> toJson() => {'t': time, 'l': level.name, 's': source, 'm': message, if (detail != null) 'd': detail};

  static DiagEntry? fromJson(Map<String, dynamic> j) {
    final level = DiagLevel.values.asNameMap()[j['l']];
    final t = j['t'], s = j['s'], m = j['m'];
    if (level == null || t is! int || s is! String || m is! String) return null;
    return DiagEntry(time: t, level: level, source: s, message: m, detail: j['d'] as String?);
  }
}

abstract interface class Diagnostics {
  /// 记一条。[error] 原样转成字符串，不改写；[stack] 存进 detail。记录本身失败不能再抛（日志不能把 App 拖垮），
  /// 但会 debugPrint 出原因。
  void record(DiagLevel level, String source, String message, {Object? error, StackTrace? stack});

  /// 最近的若干条（旧的在前），最多保留 500 条。
  List<DiagEntry> get entries;

  /// 有新记录或被清空时通知（界面据此刷新）。
  Listenable get changes;

  /// 日志文件在手机上的路径（adb 能直接拉；界面显示给作者看）。
  String get logPath;

  /// 整份日志转成纯文本（「复制给开发者」用）。
  String exportText();

  Future<void> clear();
}

/// 一批外部交来的文件。[paths] 已复制到应用缓存，直接交给 BookImporter.importFiles；
/// [errors] 是没拷出来的文件的原话（界面要照原话告诉作者，不吞）。
class IntakeBatch {
  final List<String> paths;
  final List<String> errors;
  const IntakeBatch(this.paths, this.errors);
}

/// 别的 App 交给书笺的文件：微信 / QQ / 谷歌云盘 / 文件管理里点「用其他应用打开」或「分享」选书笺。
abstract interface class ExternalIntake {
  /// 每批收到的文件。App 是被别的 App 拉起时，第一次监听就会收到那一批。只允许一个监听者（AppShell）。
  Stream<IntakeBatch> get incoming;
}
