// 书笺 · 软件内更新：从 GitHub Releases 查新版、下载、校验，再交给安卓系统安装器。
//
// 只连两处：api.github.com（查最新发布）和发布附件的下载地址；不带任何用户数据。
// 失败一律按原话抛出（HTTP 状态码 + GitHub 返回的 message），不猜成别的说法（D-026）。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../contracts/diagnostics.dart';
import '../contracts/repositories.dart';
import '../contracts/update.dart';
import '../net/http_download.dart';

/// 发布仓库（GitHub 用户名/仓库名）。
const String kReleaseRepo = 'guoyaojia77-ux/Shujian';

const String kUpdateAutoCheckKey = 'update.auto_check';
const String kUpdateLastCheckKey = 'update.last_check_ms';

/// 平台相关的部分（读版本号、下载目录、调起安装），测试里可以换成假的。
abstract interface class UpdatePlatform {
  Future<String> currentVersion();
  Future<Directory> downloadDir();

  /// 返回 `started` 或 `needs_permission`。
  Future<String> install(String apkPath);

  /// 这台手机能跑的处理器架构，最合适的在前（安卓 Build.SUPPORTED_ABIS，如 arm64-v8a）。
  Future<List<String>> supportedAbis();
}

/// 取「最新发布」的原始 JSON，测试里可以换成假的。
typedef ReleaseFetcher = Future<Map<String, dynamic>> Function(String repo);

/// 下载函数，测试里可以换成假的。
typedef FileDownloader = Future<void> Function(
  Uri url,
  File dest, {
  required void Function(int received, int? total) onProgress,
  required DownloadCancel cancel,
});

class GitHubUpdater implements AppUpdater {
  final String repo;
  final SettingsStore settings;
  final Diagnostics diagnostics;
  final UpdatePlatform platform;
  final ReleaseFetcher fetchLatest;
  final FileDownloader downloader;
  final DateTime Function() now;

  GitHubUpdater({
    this.repo = kReleaseRepo,
    required this.settings,
    required this.diagnostics,
    UpdatePlatform? platform,
    ReleaseFetcher? fetchLatest,
    FileDownloader? downloader,
    DateTime Function()? now,
  })  : platform = platform ?? const AndroidUpdatePlatform(),
        fetchLatest = fetchLatest ?? fetchGitHubLatestRelease,
        downloader = downloader ?? downloadToFile,
        now = now ?? DateTime.now;

  @override
  Future<String> currentVersion() => platform.currentVersion();

  @override
  Future<AppRelease?> checkLatest() async {
    final json = await fetchLatest(repo);
    final release = parseRelease(json, abis: await platform.supportedAbis());
    await settings.set(kUpdateLastCheckKey, '${now().millisecondsSinceEpoch}');
    final current = await platform.currentVersion();
    return compareVersions(release.version, current) > 0 ? release : null;
  }

  @override
  Future<bool> autoCheckEnabled() async => (await settings.get(kUpdateAutoCheckKey)) != '0';

  @override
  Future<void> setAutoCheckEnabled(bool enabled) => settings.set(kUpdateAutoCheckKey, enabled ? '1' : '0');

  @override
  Future<AppRelease?> autoCheck() async {
    try {
      if (!await autoCheckEnabled()) return null;
      final last = int.tryParse(await settings.get(kUpdateLastCheckKey) ?? '') ?? 0;
      if (now().millisecondsSinceEpoch - last < const Duration(hours: 24).inMilliseconds) return null;
      return await checkLatest();
    } catch (e, st) {
      // 自动检查不打扰用户，但失败要留下原话，诊断页里看得到
      diagnostics.record(DiagLevel.warning, 'update', '自动检查更新失败', error: e, stack: st);
      return null;
    }
  }

  @override
  UpdateDownloadCancel newCancelToken() => _CancelToken();

  @override
  Future<File> download(
    AppRelease release, {
    required void Function(int received, int? total) onProgress,
    required UpdateDownloadCancel cancel,
  }) async {
    final token = cancel is _CancelToken ? cancel : (throw ArgumentError('取消令牌要用 newCancelToken() 创建'));
    final dir = await platform.downloadDir();
    await dir.create(recursive: true);
    final dest = File(p.join(dir.path, 'shujian-${release.version}.apk'));
    if (await dest.exists()) await dest.delete();
    try {
      await downloader(release.apkUrl, dest, onProgress: onProgress, cancel: token);
      final size = await dest.length();
      if (release.apkSize != null && size != release.apkSize) {
        throw StateError('安装包大小不对：应为 ${release.apkSize} 字节，实际 $size 字节');
      }
      if (release.sha256 != null) {
        final digest = (await sha256.bind(dest.openRead()).first).toString();
        if (digest != release.sha256) {
          throw StateError('安装包校验不通过：sha256 应为 ${release.sha256}，实际 $digest');
        }
      }
      return dest;
    } catch (_) {
      // 半截或校验不过的包绝不留给安装器
      if (await dest.exists()) await dest.delete();
      rethrow;
    }
  }

  @override
  Future<InstallOutcome> install(File apk) async {
    final r = await platform.install(apk.path);
    switch (r) {
      case 'started':
        return InstallOutcome.started;
      case 'needs_permission':
        return InstallOutcome.needsPermission;
      default:
        throw StateError('安装器返回了没见过的结果：$r');
    }
  }
}

class _CancelToken implements UpdateDownloadCancel, DownloadCancel {
  bool _cancelled = false;
  final List<void Function()> _actions = [];

  @override
  bool get isCancelled => _cancelled;

  @override
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final a in List.of(_actions)) {
      a();
    }
    _actions.clear();
  }

  @override
  void onCancel(void Function() action) => _cancelled ? action() : _actions.add(action);

  @override
  Exception cancelledError() => UpdateCancelledException();
}

/// 发布里按机型分的安装包：文件名以「-<架构>.apk」结尾。
const List<String> kApkAbis = ['arm64-v8a', 'armeabi-v7a', 'x86_64'];

/// 把 GitHub「最新发布」的 JSON 解析成 [AppRelease]。缺字段或没有合适的 apk 附件时按原样报错。
///
/// 挑安装包：按 [abis]（手机支持的架构，最合适的在前）找「-<架构>.apk」；都没有就用通用包
/// （文件名不带架构的 .apk，发布里叫 -all.apk）。GitHub 按文件名排序列附件，-all 排第一，
/// 0.1.2 及更早的版本只认第一个 .apk，拿到的就是通用包。
AppRelease parseRelease(Map<String, dynamic> json, {List<String> abis = const []}) {
  final tag = json['tag_name'];
  if (tag is! String || tag.isEmpty) throw FormatException('发布信息里没有 tag_name', jsonEncode(json));
  final version = tag.startsWith('v') || tag.startsWith('V') ? tag.substring(1) : tag;
  parseVersion(version); // 版本号不合格式就在这里报出来
  final assets = (json['assets'] as List?) ?? const [];
  final apk = assets.cast<Map<String, dynamic>>().where((a) => (a['name'] as String? ?? '').toLowerCase().endsWith('.apk')).toList();
  if (apk.isEmpty) throw StateError('发布 $tag 里没有 .apk 安装包');
  String nameOf(Map<String, dynamic> a) => (a['name'] as String).toLowerCase();
  Map<String, dynamic>? pick;
  for (final abi in abis) {
    pick = apk.where((a) => nameOf(a).endsWith('-${abi.toLowerCase()}.apk')).firstOrNull;
    if (pick != null) break;
  }
  pick ??= apk.where((a) => !kApkAbis.any((abi) => nameOf(a).endsWith('-$abi.apk'))).firstOrNull;
  if (pick == null) {
    throw StateError('发布 $tag 里没有适合这台手机（${abis.join(', ')}）的安装包，'
        '只有：${apk.map((a) => a['name']).join('、')}');
  }
  final a = pick;
  final digest = a['digest'] as String?;
  return AppRelease(
    version: version,
    notes: (json['body'] as String?)?.trim() ?? '',
    apkUrl: Uri.parse(a['browser_download_url'] as String),
    apkSize: a['size'] as int?,
    sha256: digest != null && digest.startsWith('sha256:') ? digest.substring(7).toLowerCase() : null,
    pageUrl: Uri.parse(json['html_url'] as String? ?? 'https://github.com/$kReleaseRepo/releases'),
  );
}

/// `1.2.3` → [1, 2, 3]；只认点分数字（可带 `+构建号`，比较时忽略）。
List<int> parseVersion(String v) {
  final core = v.split('+').first.trim();
  final parts = core.split('.');
  final nums = parts.map(int.tryParse).toList();
  if (parts.isEmpty || nums.any((n) => n == null)) throw FormatException('看不懂的版本号', v);
  return nums.cast<int>();
}

/// a 比 b 新返回正数，相同返回 0，旧返回负数。
int compareVersions(String a, String b) {
  final x = parseVersion(a), y = parseVersion(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// 调 GitHub API 取最新发布。非 200 时带上 GitHub 返回的 message 原话。
Future<Map<String, dynamic>> fetchGitHubLatestRelease(String repo) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$repo/releases/latest'));
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    req.headers.set(HttpHeaders.userAgentHeader, 'ShujianReader/1.0');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != HttpStatus.ok) {
      String detail = body;
      try {
        detail = (jsonDecode(body) as Map)['message']?.toString() ?? body;
      } catch (_) {
        // 不是 JSON 就用原文
      }
      throw HttpException('HTTP ${res.statusCode} ${res.reasonPhrase}：$detail');
    }
    return jsonDecode(body) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}

/// 安卓实现：版本号和安装都走原生通道 `shujian/update`，下载放在缓存目录的 updates/ 下。
class AndroidUpdatePlatform implements UpdatePlatform {
  static const _channel = MethodChannel('shujian/update');
  const AndroidUpdatePlatform();

  @override
  Future<String> currentVersion() async {
    final v = await _channel.invokeMethod<String>('version');
    if (v == null || v.isEmpty) throw StateError('读不到当前版本号');
    return v;
  }

  @override
  Future<Directory> downloadDir() async => Directory(p.join((await getTemporaryDirectory()).path, 'updates'));

  @override
  Future<String> install(String apkPath) async {
    final r = await _channel.invokeMethod<String>('install', {'path': apkPath});
    return r ?? '';
  }

  @override
  Future<List<String>> supportedAbis() async => await _channel.invokeListMethod<String>('abis') ?? const [];
}
