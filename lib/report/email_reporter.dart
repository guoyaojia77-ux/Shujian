// 书笺 · 错误报告：整理诊断日志 + 版本与机型 → 写成附件 → 交给邮件 App（收件人是作者的反馈邮箱）。

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../contracts/report.dart';

/// 平台相关部分，测试里可以换成假的。
abstract interface class ReportPlatform {
  /// 版本号、安卓版本、机型等，键值原样写进报告头。
  Future<Map<String, String>> deviceInfo();
  Future<Directory> reportDir();

  /// 打开邮件 App：收件人、标题、正文、附件路径；[chooserTitle] 是系统选 App 面板的标题。
  Future<void> openEmail(
      {required String to,
      required String subject,
      required String body,
      required String attachmentPath,
      required String chooserTitle});
}

/// 报告正文（也是附件的开头）。纯函数，便于测试。
String buildReport(Map<String, String> info, String diagnosticsText, DateTime now) {
  final b = StringBuffer()
    ..writeln('书笺错误报告')
    ..writeln('生成时间：${now.toIso8601String()}');
  info.forEach((k, v) => b.writeln('$k：$v'));
  b
    ..writeln()
    ..writeln('—— 诊断日志（原样）——')
    ..writeln(diagnosticsText.trim().isEmpty ? '（诊断日志为空）' : diagnosticsText);
  return b.toString();
}

class EmailErrorReporter implements ErrorReporter {
  final ReportPlatform platform;
  final DateTime Function() now;
  EmailErrorReporter({ReportPlatform? platform, DateTime Function()? now})
      : platform = platform ?? const AndroidReportPlatform(),
        now = now ?? DateTime.now;

  @override
  Future<void> send(String diagnosticsText, ReportPrompts prompts) async {
    final info = await platform.deviceInfo();
    final t = now();
    final report = buildReport(info, diagnosticsText, t);
    final dir = await platform.reportDir();
    await dir.create(recursive: true);
    // 只留最新一份，旧报告删掉，不在手机里越攒越多
    for (final f in dir.listSync().whereType<File>()) {
      await f.delete();
    }
    final stamp = t.toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    final file = File(p.join(dir.path, 'shujian-report-$stamp.txt'));
    await file.writeAsString(report);
    await platform.openEmail(
      to: kReportEmail,
      subject: '书笺错误报告 ${info['版本'] ?? ''}'.trim(),
      body: '${prompts.bodyHint}\n\n'
          '${info.entries.map((e) => '${e.key}：${e.value}').join('\n')}\n',
      attachmentPath: file.path,
      chooserTitle: prompts.chooserTitle,
    );
  }
}

class AndroidReportPlatform implements ReportPlatform {
  static const _channel = MethodChannel('shujian/report');
  const AndroidReportPlatform();

  @override
  Future<Map<String, String>> deviceInfo() async {
    final m = await _channel.invokeMapMethod<String, String>('deviceInfo');
    if (m == null) throw StateError('读不到设备信息');
    return m;
  }

  @override
  Future<Directory> reportDir() async => Directory(p.join((await getTemporaryDirectory()).path, 'reports'));

  @override
  Future<void> openEmail(
          {required String to,
          required String subject,
          required String body,
          required String attachmentPath,
          required String chooserTitle}) =>
      _channel.invokeMethod<void>(
          'email', {'to': to, 'subject': subject, 'body': body, 'path': attachmentPath, 'chooser': chooserTitle});
}
