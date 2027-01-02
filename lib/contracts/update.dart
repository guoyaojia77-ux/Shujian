// 书笺 · 软件内更新的契约（主控所有）。
// 界面只认这里的接口；从哪里查新版（GitHub Releases）、怎么下载、怎么调起安装，都在 lib/update/ 的实现里。

import 'dart:io';

import 'package:flutter/foundation.dart';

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

/// 发现新版后要不要自动在后台下载。
enum AutoDownloadMode {
  /// 只提醒，由用户自己点下载。
  off,

  /// 只在不计流量的网络下自动下（默认）。
  wifi,

  /// 移动网络也自动下，会消耗流量。
  always,
}

/// 更新包下载任务的阶段。没有任务时 [AppUpdater.task] 为 null。
enum UpdatePhase {
  downloading,

  /// 停在半路，已下的部分留着，可以接着下。[UpdateTask.error] 有值说明是出错停的，没有则是在等 Wi-Fi 或等用户继续。
  paused,

  /// 已下载好并通过校验，可以安装。
  ready,
}

/// 更新包下载任务的一份快照。任务在后台跑，和界面开没开着无关。
class UpdateTask {
  final AppRelease release;
  final UpdatePhase phase;
  final int received;
  final int? total;

  /// 只有 [UpdatePhase.ready] 时有值。
  final File? apk;
  final Object? error;
  final StackTrace? stack;

  const UpdateTask({
    required this.release,
    required this.phase,
    this.received = 0,
    this.total,
    this.apk,
    this.error,
    this.stack,
  });
}

/// 下载取消令牌（下载实现内部用）。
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

  /// 自动下载新版本的方式（默认 [AutoDownloadMode.wifi]）。
  Future<AutoDownloadMode> autoDownloadMode();

  /// 改了马上生效：不再允许的静默下载就地暂停（留着已下的部分），重新允许的接着下。
  Future<void> setAutoDownloadMode(AutoDownloadMode mode);

  /// 当前的下载任务，没有则为 null。
  ValueListenable<UpdateTask?> get task;

  /// 用户点了下载：在后台下载并校验（大小、sha256），什么网络都下。停下时完成，不抛错，结果看 [task]。
  /// 校验不过的文件会删掉，绝不会变成 [UpdatePhase.ready]。
  Future<void> startDownload(AppRelease release);

  /// 静默下载：按 [autoDownloadMode] 决定当前网络下不下。开始了返回 true；不该自动下载时返回 false，由界面改为提示用户。
  Future<bool> startSilentDownload(AppRelease release);

  /// 接上没下完的任务（启动时、回到书笺时调用）。出错只记诊断。
  Future<void> resumeDownload();

  /// 取消下载并删掉已下的部分；这个版本以后不再自动下载。
  Future<void> cancelDownload();

  /// 现在该不该提示「新版已下载好」：同一版本一天最多一次，返回 true 就算提示过了。
  Future<bool> takeReadyNotice();

  /// 交给系统安装器。
  Future<InstallOutcome> install(File apk);
}

/// 用户点了取消下载。
class UpdateCancelledException implements Exception {
  @override
  String toString() => '已取消下载';
}
