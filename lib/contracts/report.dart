// 书笺 · 错误报告的契约（主控所有）。
// 界面只认这里：把诊断日志交给 ErrorReporter，由它整理成报告、打开邮件 App 发给作者。
// 发不发、发什么由用户在邮件 App 里最后确认，书笺自己不在后台上传任何东西。

/// 错误报告收件邮箱（作者 2026-12-16 指定，公开的反馈地址）。
const String kReportEmail = 'guoyaojia77@gmail.com';

/// 发报告时用户会看到的两句话，由界面按当前语言给。
/// （报告本身和邮件标题是写给作者看的，固定用中文，不随界面语言变。）
class ReportPrompts {
  final String bodyHint; // 邮件正文开头，请用户补一句当时的情况
  final String chooserTitle; // 系统「用哪个 App 发送」面板的标题
  const ReportPrompts({required this.bodyHint, required this.chooserTitle});
}

abstract interface class ErrorReporter {
  /// 把 [diagnosticsText]（诊断页的全部日志）整理成报告，打开邮件 App 并填好收件人、标题和附件。
  /// 手机上没有能发邮件的 App 等情况按原话抛出。
  Future<void> send(String diagnosticsText, ReportPrompts prompts);
}
