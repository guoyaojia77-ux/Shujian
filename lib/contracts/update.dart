// 书笺 · 软件内更新的契约（主控所有）。
// 界面只认这里的接口；从哪里查新版（GitHub Releases）、怎么下载、怎么调起安装，都在 lib/update/ 的实现里。

import 'dart:io';

/// 一个可下载的新版本。
class AppRelease {
  /// 版本号，如 `0.1.1`（已去掉 tag 前面的 v）。
  final String version;

  /// 更新说明（发布页正文，原样展示）。
  final String notes;

  /// 安装包下载地址。
  final Uri apkUrl;

  /// 安装包字节数；发布方没给时为 null。
  final int? apkSize;

  /// 安装包 sha256（十六进制小写）；发布方没给时为 null，此时不做摘要校验，界面要如实说明。
  final String? sha256;

  /// 发布页地址（给用户「在浏览器里看」）。
  final Uri pageUrl;

  const AppRelease({
    required this.version,
    required this.notes,
    required this.apkUrl,
    required this.apkSize,
    required this.sha256,
    required this.pageUrl,
  });
}

/// 调起安装的结果。
enum InstallOutcome {
  /// 已交给系统安装器，接下来由用户在系统界面确认。
  started,

  /// 系统还没允许书笺安装应用：已打开对应的系统设置页，用户允许后再点一次安装。
  needsPermission,
}

/// 下载取消令牌（界面持有，点「取消」时调 [cancel]）。
abstract interface class UpdateDownloadCancel {
  void cancel();
}

abstract interface class AppUpdater {
  /// 当前安装的版本号，如 `0.1.0`。
  Future<String> currentVersion();

  /// 查最新版本。比当前新就返回它，已是最新返回 null。联网或解析失败按原话抛出。
  Future<AppRelease?> checkLatest();

  /// 启动时的自动检查：开关关着、或 24 小时内查过，直接返回 null 且不联网；
  /// 出错也返回 null（自动检查不打扰用户），但错误要记进诊断。
  Future<AppRelease?> autoCheck();

  /// 自动检查开关（默认开）。
  Future<bool> autoCheckEnabled();
  Future<void> setAutoCheckEnabled(bool enabled);

  /// 新建一个下载取消令牌。
  UpdateDownloadCancel newCancelToken();

  /// 下载安装包并校验（大小、sha256）。校验不过就删掉文件并抛错，绝不交给安装器。
  Future<File> download(
    AppRelease release, {
    required void Function(int received, int? total) onProgress,
    required UpdateDownloadCancel cancel,
  });

  /// 交给系统安装器。
  Future<InstallOutcome> install(File apk);
}

/// 用户点了取消下载。
class UpdateCancelledException implements Exception {
  @override
  String toString() => '已取消下载';
}
