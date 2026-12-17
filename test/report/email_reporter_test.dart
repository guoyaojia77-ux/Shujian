// 错误报告：报告内容、收件人、附件、旧报告清理、出错带原话；诊断页「发给作者」按钮。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/report/email_reporter.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/home/diagnostics_page.dart';
import 'package:shujian/ui/theme/tokens.dart';

class _FakePlatform implements ReportPlatform {
  final Directory dir;
  Object? emailError;
  final List<Map<String, String>> sent = [];
  _FakePlatform(this.dir);
  @override
  Future<Map<String, String>> deviceInfo() async => {'版本': '0.1.1 (2)', '安卓': '14 (API 34)', '机型': 'Test Phone'};
  @override
  Future<Directory> reportDir() async => dir;
  @override
  Future<void> openEmail(
      {required String to,
      required String subject,
      required String body,
      required String attachmentPath,
      required String chooserTitle}) async {
    if (emailError != null) throw emailError!;
    sent.add({'to': to, 'subject': subject, 'body': body, 'path': attachmentPath, 'chooser': chooserTitle});
  }
}

class _FakeReporter implements ErrorReporter {
  final List<String> got = [];
  Object? error;
  @override
  Future<void> send(String diagnosticsText, ReportPrompts prompts) async {
    if (error != null) throw error!;
    got.add(diagnosticsText);
  }
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('shujian_report_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('收件邮箱是作者指定的地址', () {
    expect(kReportEmail, 'guoyaojia77@gmail.com');
  });

  test('报告带版本、机型和原样的诊断日志；日志为空时如实写空', () {
    final t = DateTime.utc(2026, 12, 16, 20);
    final r = buildReport({'版本': '0.1.1 (2)', '机型': 'X'}, 'ERROR 打开书失败：FileSystemException', t);
    expect(r, contains('版本：0.1.1 (2)'));
    expect(r, contains('机型：X'));
    expect(r, contains('ERROR 打开书失败：FileSystemException'));
    expect(buildReport({}, '  ', t), contains('（诊断日志为空）'));
  });

  test('发送：收件人、标题带版本、附件是完整报告；旧报告只留最新一份', () async {
    final pf = _FakePlatform(tmp);
    File('${tmp.path}/old.txt').writeAsStringSync('old');
    await EmailErrorReporter(platform: pf, now: () => DateTime.utc(2026, 12, 16)).send('日志第一行', const ReportPrompts(bodyHint: '补一句', chooserTitle: '选 App'));
    expect(pf.sent, hasLength(1));
    final s = pf.sent.single;
    expect(s['to'], 'guoyaojia77@gmail.com');
    expect(s['subject'], '书笺错误报告 0.1.1 (2)');
    expect(s['body'], startsWith('补一句'));
    expect(s['chooser'], '选 App');
    expect(File(s['path']!).readAsStringSync(), contains('日志第一行'));
    expect(tmp.listSync().map((e) => e.path), [s['path']]);
  });

  test('打不开邮件 App 时原话抛出', () async {
    final pf = _FakePlatform(tmp)..emailError = PlatformException(code: 'email_failed', message: 'ActivityNotFoundException: No Activity found');
    await expectLater(EmailErrorReporter(platform: pf).send('x', const ReportPrompts(bodyHint: '', chooserTitle: '')),
        throwsA(isA<PlatformException>().having((e) => e.message, 'message', contains('No Activity found'))));
  });

  AppServices withReporter(FakeAppEnv env, ErrorReporter? r) => AppServices(
        library: env.services.library,
        annotations: env.services.annotations,
        notes: env.services.notes,
        importer: env.services.importer,
        reader: env.services.reader,
        noteLauncher: env.services.noteLauncher,
        settings: env.services.settings,
        diagnostics: env.services.diagnostics,
        intake: env.services.intake,
        reporter: r,
      );

  Future<void> pumpDiag(WidgetTester tester, AppServices s) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(theme: ShujianTheme.light, home: const DiagnosticsPage()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('没有 reporter 时诊断页不显示「发给作者」', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    await pumpDiag(tester, withReporter(env, null));
    expect(find.byKey(const ValueKey('diag_send_report_btn')), findsNothing);
  });

  testWidgets('诊断页写明收件邮箱，点「发给作者」把全部日志交给 reporter', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    env.diagnostics.record(DiagLevel.error, 'test', '导入失败', error: 'FormatException: bad epub');
    final r = _FakeReporter();
    await pumpDiag(tester, withReporter(env, r));
    expect(find.textContaining('guoyaojia77@gmail.com'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('diag_send_report_btn')));
    await tester.pumpAndSettle();
    expect(r.got.single, contains('bad epub'));
  });

  testWidgets('发送失败弹错误面板带原话', (tester) async {
    final env = FakeAppEnv.empty();
    addTearDown(env.store.dispose);
    final r = _FakeReporter()..error = PlatformException(code: 'email_failed', message: 'No Activity found to handle Intent');
    await pumpDiag(tester, withReporter(env, r));
    await tester.tap(find.byKey(const ValueKey('diag_send_report_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No Activity found'), findsWidgets);
  });
}
