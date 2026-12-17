// 书笺 · 界面与各模块之间的服务契约（主控所有）。
// 界面（lib/ui/，反重力）只通过 AppServices 拿到一切，不直接 new 任何实现。

import 'package:flutter/widgets.dart';

import 'diagnostics.dart';
import 'formats.dart';
import 'repositories.dart';
import 'report.dart';
import 'share.dart';
import 'attachments.dart';
import 'vision.dart';
import 'update.dart';

export 'diagnostics.dart';
export 'report.dart';
export 'update.dart';

/// 打开阅读页（主控实现，lib/reader/）。
abstract interface class ReaderLauncher {
  /// 打开一本书。[cfi] 非空时跳到该位置（便签「回到原文」用，跳过去后闪一下那条高亮）。
  Future<void> openBook(BuildContext context, String bookId, {String? cfi, String? highlightId});
}

/// 打开便签详情（界面实现，lib/ui/notes/；阅读页的「笔记」按钮会调用）。
abstract interface class NoteLauncher {
  Future<void> openNote(BuildContext context, String noteId, {bool focusInput = false});
}

class AppServices {
  final LibraryRepository library;
  final AnnotationRepository annotations;
  final NotesRepository notes;
  final BookImporter importer;
  final ReaderLauncher reader;
  final NoteLauncher noteLauncher;
  final SettingsStore settings;
  final Diagnostics diagnostics;
  final ExternalIntake intake;

  /// 软件内更新；为 null 时界面不显示更新入口（开发预览、测试）。
  final AppUpdater? updater;

  /// 错误报告（发给作者邮箱）；为 null 时诊断页不显示「发给作者」。
  final ErrorReporter? reporter;

  /// 分享（系统分享面板）；为 null 时界面不显示分享入口（开发预览、测试）。
  final Sharer? sharer;

  /// 便签附件（图片、涂鸦、表格、文件）；为 null 时编辑页不显示「添加」。
  final AttachmentStore? attachments;

  /// 扫描文档、提取文字；为 null 时「添加」面板里这两项不出现。
  final DocumentVision? vision;
  const AppServices({
    required this.library,
    required this.annotations,
    required this.notes,
    required this.importer,
    required this.reader,
    required this.noteLauncher,
    required this.settings,
    required this.diagnostics,
    required this.intake,
    this.updater,
    this.reporter,
    this.sharer,
    this.attachments,
    this.vision,
  });
}

/// 全局注入：AppScope.of(context) 拿 AppServices。
class AppScope extends InheritedWidget {
  final AppServices services;
  const AppScope({super.key, required this.services, required super.child});
  static AppServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 不在组件树里');
    return scope!.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => services != oldWidget.services;
}
