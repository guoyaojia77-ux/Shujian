// 书笺 · 更新包的后台下载任务（2027-01-02，作者：镜像慢，要能后台静默下载）。
//
// 任务由更新模块持有，不属于任何界面：关掉面板、去看书都不影响它，界面只看 [task]。
// - 断了留着半截文件，接着下；重开书笺也能接上（待下载的版本记在设置里）。
// - 静默下载按设置来（关闭 / 仅 Wi-Fi / 任何网络），每换一个下载源前都重新看一次；用户自己点的下载不受这个限制。
// - 校验不通过不自动重试：坏的是下载源，反复整包重下只会白费流量。下次查到新版再说。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../contracts/diagnostics.dart';
import '../contracts/repositories.dart';
import '../contracts/update.dart';

/// '0' 关闭、'1' 仅 Wi-Fi、'2' 任何网络；没存过按仅 Wi-Fi。（0.2.6 是开关，存的也是 '0' / '1'，含义不变）
const String kUpdateAutoDownloadKey = 'update.auto_download';

/// 当前网络。计流量：移动网络、手机热点等。
enum NetworkKind { none, metered, unmetered }

/// 还没装上的那个版本（JSON），重开书笺后据此接着下或提示安装。
const String kUpdatePendingKey = 'update.pending';

/// 用户取消过的版本：不再自动下载它（手动点仍可以）。
const String kUpdateSkippedKey = 'update.skip_silent_version';

/// 「已下载好」上次提示的版本和时间：`版本|毫秒`。
const String kUpdateNoticeKey = 'update.ready_notice';

/// 下载完但大小或摘要对不上。
class UpdateVerifyError extends StateError {
  UpdateVerifyError(super.message);
}

/// 静默下载途中网络不再允许（比如离开了 Wi-Fi）：停下，留着已下的部分。
class _NetworkPause implements Exception {}

/// 真正干活的下载函数（GitHubUpdater 提供）：换源、续传、校验都在里面，交出的一定是校验过的文件。
typedef ReleaseDownload = Future<File> Function(
  AppRelease release, {
  required void Function(int received, int? total) onProgress,
  required UpdateDownloadCancel cancel,
  Future<void> Function()? beforeSource,
});

class BackgroundUpdateDownload {
  final SettingsStore settings;
  final Diagnostics diagnostics;
  final DateTime Function() now;
  final ReleaseDownload download;
  final UpdateDownloadCancel Function() newCancelToken;

  /// 停下但留着半截文件（令牌由 [newCancelToken] 创建）。
  final void Function(UpdateDownloadCancel token) pauseToken;
  final Future<NetworkKind> Function() network;

  /// 这个版本是否仍比当前安装的新。
  final Future<bool> Function(AppRelease release) isNewer;

  /// 已经下好并重新校验通过的文件，没有就 null。
  final Future<File?> Function(AppRelease release) findDownloaded;

  /// 半截文件有多大。
  final Future<int> Function(AppRelease release) partialSize;

  /// 删掉所有下载过的安装包和半截文件。
  final Future<void> Function() clearFiles;

  final ValueNotifier<UpdateTask?> task = ValueNotifier(null);
  UpdateDownloadCancel? _token;
  Future<void>? _running;
  bool _silent = true;
  bool _resuming = false;

  BackgroundUpdateDownload({
    required this.settings,
    required this.diagnostics,
    required this.now,
    required this.download,
    required this.newCancelToken,
    required this.pauseToken,
    required this.network,
    required this.isNewer,
    required this.findDownloaded,
    required this.partialSize,
    required this.clearFiles,
  });

  Future<AutoDownloadMode> mode() async => switch (await settings.get(kUpdateAutoDownloadKey)) {
        '0' => AutoDownloadMode.off,
        '2' => AutoDownloadMode.always,
        _ => AutoDownloadMode.wifi,
      };

  Future<void> setMode(AutoDownloadMode mode) async {
    await settings.set(
        kUpdateAutoDownloadKey,
        switch (mode) {
          AutoDownloadMode.off => '0',
          AutoDownloadMode.wifi => '1',
          AutoDownloadMode.always => '2',
        });
    final phase = task.value?.phase;
    if (phase == UpdatePhase.paused) {
      if (mode != AutoDownloadMode.off) await resume();
    } else if (phase == UpdatePhase.downloading && _silent && !await _networkAllowed()) {
      final token = _token;
      // 等待期间用户可能刚好自己点了下载，或者已经下完
      if (_silent && token != null && task.value?.phase == UpdatePhase.downloading) pauseToken(token);
    }
  }

  /// 开始（或接着）下载。返回的 Future 在这次下载停下时完成，不抛错：结果看 [task]。
  Future<void> start(AppRelease release, {required bool silent}) {
    final current = task.value;
    final same = current?.release.version == release.version;
    if (same && current!.phase == UpdatePhase.ready) return Future.value();
    if (same && current!.phase == UpdatePhase.downloading) {
      if (!silent) _silent = false; // 用户亲自点了，就不再受自动下载设置的限制
      return _running!;
    }
    _token?.cancel();
    final previous = _running;
    final token = newCancelToken();
    _token = token;
    _silent = silent;
    task.value = UpdateTask(
      release: release,
      phase: UpdatePhase.downloading,
      received: same ? current!.received : 0,
      total: release.apkSize,
    );
    return _running = _run(release, token, previous);
  }

  Future<void> _run(AppRelease release, UpdateDownloadCancel token, Future<void>? previous) async {
    await previous; // 上一个任务收完尾再动同一个目录
    bool mine() => identical(_token, token);
    var lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
    void update(UpdatePhase phase, {File? apk, Object? error, StackTrace? stack}) {
      if (!mine()) return;
      task.value = UpdateTask(
        release: release,
        phase: phase,
        received: task.value?.received ?? 0,
        total: release.apkSize ?? task.value?.total,
        apk: apk,
        error: error,
        stack: stack,
      );
    }

    try {
      await settings.set(kUpdatePendingKey, jsonEncode(_toJson(release)));
      final apk = await download(
        release,
        cancel: token,
        beforeSource: () async {
          if (_silent && !await _networkAllowed()) throw _NetworkPause();
        },
        onProgress: (received, total) {
          if (!mine()) return;
          final t = now();
          if (received != total && t.difference(lastNotify).inMilliseconds.abs() < 200) return;
          lastNotify = t;
          task.value = UpdateTask(
            release: release,
            phase: UpdatePhase.downloading,
            received: received,
            total: release.apkSize ?? total,
          );
        },
      );
      update(UpdatePhase.ready, apk: apk);
    } on UpdateCancelledException {
      // 取消由 cancel() 收尾、被新版本顶替由新任务接管，这两种都不再是 mine()；剩下的是改设置后的暂停
      update(UpdatePhase.paused);
    } on _NetworkPause {
      update(UpdatePhase.paused);
    } catch (e, st) {
      if (mine()) diagnostics.record(DiagLevel.warning, 'update', '下载更新 ${release.version} 中断', error: e, stack: st);
      if (e is UpdateVerifyError && mine()) await settings.set(kUpdatePendingKey, '');
      update(UpdatePhase.paused, error: e, stack: st);
    }
  }

  /// 发现新版后静默下载。自动下载关着、当前网络不允许、或这个版本被用户取消过，返回 false（由界面改为提示）。
  Future<bool> startSilent(AppRelease release) async {
    if (!await _silentAllowed(release)) return false;
    unawaited(start(release, silent: true));
    return true;
  }

  Future<bool> _silentAllowed(AppRelease release) async =>
      await settings.get(kUpdateSkippedKey) != release.version && await _networkAllowed();

  /// 按当前设置和网络，允不允许静默下载。
  Future<bool> _networkAllowed() async {
    final m = await mode();
    if (m == AutoDownloadMode.off) return false;
    try {
      return switch (await network()) {
        NetworkKind.none => false,
        NetworkKind.metered => m == AutoDownloadMode.always,
        NetworkKind.unmetered => true,
      };
    } catch (e, st) {
      // 判断不了就不自动下，宁可少下，不偷跑流量
      diagnostics.record(DiagLevel.warning, 'update', '读取当前网络失败', error: e, stack: st);
      return false;
    }
  }

  /// 接上没下完的：启动时、回到书笺时调用。已下好的恢复成「可安装」，已经装上的清掉文件。
  Future<void> resume() async {
    final before = task.value;
    if (_resuming || (before != null && before.phase != UpdatePhase.paused)) return;
    if (before?.error is UpdateVerifyError) return;
    _resuming = true;
    try {
      final release = before?.release ?? _fromJson(await settings.get(kUpdatePendingKey));
      if (release == null) return;
      bool untouched() => identical(task.value, before); // 等待期间用户可能已经自己点了下载或取消
      if (!await isNewer(release)) {
        if (!untouched()) return;
        await clearFiles();
        await settings.set(kUpdatePendingKey, '');
        task.value = null;
        return;
      }
      final manual = before != null && !_silent;
      final apk = await findDownloaded(release);
      final received = apk == null ? await partialSize(release) : await apk.length();
      final go = apk == null && (manual || await _silentAllowed(release));
      if (!untouched()) return;
      task.value = UpdateTask(
        release: release,
        phase: apk == null ? UpdatePhase.paused : UpdatePhase.ready,
        received: received,
        total: release.apkSize,
        apk: apk,
        error: before?.error,
        stack: before?.stack,
      );
      if (go) unawaited(start(release, silent: !manual));
    } catch (e, st) {
      diagnostics.record(DiagLevel.warning, 'update', '接着下载更新失败', error: e, stack: st);
    } finally {
      _resuming = false;
    }
  }

  /// 用户取消：停下、删掉文件，这个版本以后不再自动下载。
  Future<void> cancel() async {
    final release = task.value?.release;
    final token = _token;
    _token = null;
    task.value = null;
    token?.cancel();
    await _running;
    if (task.value != null) return; // 收尾期间又开始了新的下载
    await clearFiles();
    await settings.set(kUpdatePendingKey, '');
    if (release != null) await settings.set(kUpdateSkippedKey, release.version);
  }

  /// 下好的安装包不在了（放在缓存目录，系统清缓存会删）：退回「可以重新下载」，不停在装不了的状态。
  void markFileLost() {
    final t = task.value;
    if (t?.phase != UpdatePhase.ready) return;
    task.value = UpdateTask(release: t!.release, phase: UpdatePhase.paused, total: t.total);
  }

  /// 现在该不该提示「已下载好」。同一个版本一天最多提示一次；返回 true 就算提示过了。
  Future<bool> takeReadyNotice() async {
    final t = task.value;
    if (t == null || t.phase != UpdatePhase.ready) return false;
    final last = (await settings.get(kUpdateNoticeKey) ?? '').split('|');
    final ms = now().millisecondsSinceEpoch;
    final recent = last.length == 2 &&
        last[0] == t.release.version &&
        ms - (int.tryParse(last[1]) ?? 0) < const Duration(hours: 24).inMilliseconds;
    if (recent) return false;
    await settings.set(kUpdateNoticeKey, '${t.release.version}|$ms');
    return true;
  }
}

Map<String, Object?> _toJson(AppRelease r) => {
      'version': r.version,
      'notes': r.notes,
      'apkUrl': '${r.apkUrl}',
      'apkSize': r.apkSize,
      'sha256': r.sha256,
      'pageUrl': '${r.pageUrl}',
    };

AppRelease? _fromJson(String? text) {
  if (text == null || text.isEmpty) return null;
  final j = jsonDecode(text) as Map<String, dynamic>;
  return AppRelease(
    version: j['version'] as String,
    notes: j['notes'] as String,
    apkUrl: Uri.parse(j['apkUrl'] as String),
    apkSize: j['apkSize'] as int?,
    sha256: j['sha256'] as String?,
    pageUrl: Uri.parse(j['pageUrl'] as String),
  );
}
