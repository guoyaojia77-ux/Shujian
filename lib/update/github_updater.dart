// 书笺 · 软件内更新：从 GitHub Releases 查新版、下载、校验，再交给安卓系统安装器。
//
// 查新版优先连 api.github.com，国内超时/失败时回退到 jsDelivr CDN 与 GitHub Pages 的 latest.json；
// 下载安装包优先连 GitHub Releases，失败时回退到公益镜像，每次下载均严格核对大小与 SHA-256。
// 全程不带任何用户数据；失败一律按原话抛出，不猜成别的说法（D-026）。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../contracts/diagnostics.dart';
import '../contracts/repositories.dart';
import '../contracts/update.dart';
import '../net/http_download.dart';
import 'background_download.dart';

/// 发布仓库（GitHub 用户名/仓库名）。
const String kReleaseRepo = 'guoyaojia77-ux/Shujian';

/// GitHub Releases 下载加速镜像前缀（仅在官方地址失败时按顺序回退，且每源必过大小 + SHA-256 校验）。
const List<String> kUpdateMirrorPrefixes = [
  'https://gh-proxy.com/',
  'https://ghfast.top/',
];

/// 查新版的候选地址：官方 API 优先，其次 jsDelivr CDN（国内直连稳定），最后 GitHub Pages。
List<Uri> releaseMetadataUrls(String repo) {
  final parts = repo.split('/');
  final owner = parts.isNotEmpty ? parts.first.toLowerCase() : '';
  final name = parts.length > 1 ? parts[1] : '';
  return [
    Uri.parse('https://api.github.com/repos/$repo/releases/latest'),
    Uri.parse('https://cdn.jsdelivr.net/gh/$repo@main/docs/latest.json'),
    if (owner.isNotEmpty && name.isNotEmpty) Uri.parse('https://$owner.github.io/$name/latest.json'),
  ];
}

/// 安装包下载候选地址：GitHub 官方链接在失败时依次尝试镜像前缀；其他域名保持单一地址。
List<Uri> apkDownloadCandidates(Uri primary) {
  final host = primary.host.toLowerCase();
  if (host != 'github.com' && host != 'objects.githubusercontent.com') return [primary];
  return [
    primary,
    for (final prefix in kUpdateMirrorPrefixes) Uri.parse('$prefix$primary'),
  ];
}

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

  /// 当前网络：没联网、计流量（移动网络、手机热点等）、不计流量。
  Future<NetworkKind> network();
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

/// 默认下载函数：文件已有半截就接着下。
Future<void> downloadResumable(
  Uri url,
  File dest, {
  required void Function(int received, int? total) onProgress,
  required DownloadCancel cancel,
}) =>
    downloadToFile(url, dest, onProgress: onProgress, cancel: cancel, resume: true);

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
        downloader = downloader ?? downloadResumable,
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

  UpdateDownloadCancel newCancelToken() => _CancelToken();

  late final BackgroundUpdateDownload _background = BackgroundUpdateDownload(
    settings: settings,
    diagnostics: diagnostics,
    now: now,
    download: download,
    newCancelToken: newCancelToken,
    pauseToken: (t) => (t as _CancelToken).cancel(keepPartial: true),
    network: platform.network,
    isNewer: (r) async => compareVersions(r.version, await platform.currentVersion()) > 0,
    findDownloaded: findDownloaded,
    partialSize: (r) async {
      final part = _partOf(await _apkFile(r));
      return await part.exists() ? await part.length() : 0;
    },
    clearFiles: () async => _removePackages(await platform.downloadDir()),
  );

  @override
  ValueListenable<UpdateTask?> get task => _background.task;
  @override
  Future<AutoDownloadMode> autoDownloadMode() => _background.mode();
  @override
  Future<void> setAutoDownloadMode(AutoDownloadMode mode) => _background.setMode(mode);
  @override
  Future<void> startDownload(AppRelease release) => _background.start(release, silent: false);
  @override
  Future<bool> startSilentDownload(AppRelease release) => _background.startSilent(release);
  @override
  Future<void> resumeDownload() => _background.resume();
  @override
  Future<void> cancelDownload() => _background.cancel();
  @override
  Future<bool> takeReadyNotice() => _background.takeReadyNotice();

  Future<File> _apkFile(AppRelease r) async =>
      File(p.join((await platform.downloadDir()).path, 'shujian-${r.version}.apk'));

  /// 没下完、没校验的都叫 .part；叫 .apk 的一定校验过。
  File _partOf(File apk) => File('${apk.path}.part');

  /// 删掉下载目录里的安装包和半截文件，[keep] 除外。只认自己起的名字。
  Future<void> _removePackages(Directory dir, {Set<String> keep = const {}}) async {
    if (!await dir.exists()) return;
    await for (final f in dir.list()) {
      final name = p.basename(f.path);
      if (f is File && !keep.contains(name) && RegExp(r'^shujian-.*\.apk(\.part)?$').hasMatch(name)) await f.delete();
    }
  }

  Future<void> _verify(AppRelease release, File f) async {
    final size = await f.length();
    if (release.apkSize != null && size != release.apkSize) {
      throw UpdateVerifyError('安装包大小不对：应为 ${release.apkSize} 字节，实际 $size 字节');
    }
    if (release.sha256 != null) {
      final digest = (await sha256.bind(f.openRead()).first).toString();
      if (digest != release.sha256) {
        throw UpdateVerifyError('安装包校验不通过：sha256 应为 ${release.sha256}，实际 $digest');
      }
    }
  }

  /// 之前下好的安装包：重新校验一遍才算数，对不上就删掉。
  Future<File?> findDownloaded(AppRelease release) async {
    final apk = await _apkFile(release);
    if (!await apk.exists()) return null;
    try {
      await _verify(release, apk);
      return apk;
    } on UpdateVerifyError catch (e, st) {
      diagnostics.record(DiagLevel.warning, 'update', '之前下好的安装包对不上，重新下载', error: e, stack: st);
      await apk.delete();
      return null;
    }
  }

  /// 下载安装包并校验（大小、sha256），按候选源依次尝试。
  /// 断线留着半截，换源和下次都接着下；取消或校验不过就删掉，绝不交给安装器。
  /// [beforeSource] 在每个源开始前调用，抛错就整个停下（半截保留）。
  Future<File> download(
    AppRelease release, {
    required void Function(int received, int? total) onProgress,
    required UpdateDownloadCancel cancel,
    Future<void> Function()? beforeSource,
  }) async {
    final token = cancel is _CancelToken ? cancel : (throw ArgumentError('取消令牌要用 newCancelToken() 创建'));
    final dir = await platform.downloadDir();
    await dir.create(recursive: true);
    final dest = await _apkFile(release);
    final part = _partOf(dest);
    final candidates = apkDownloadCandidates(release.apkUrl);
    final failures = <String>[];
    var verifyFailed = false;
    // 没有摘要就没法确认接起来的文件是好的，只能每次从头下
    final canResume = release.sha256 != null;

    Future<void> dropPart() async {
      if (await part.exists()) await part.delete();
    }

    await _removePackages(dir, keep: {p.basename(dest.path), p.basename(part.path)});
    final done = await findDownloaded(release);
    if (done != null) return done;

    for (final url in candidates) {
      if (token.isCancelled) {
        if (!token.keepPartial) await dropPart();
        throw UpdateCancelledException();
      }
      await beforeSource?.call();
      // 接着旧半截下完却对不上，可能是旧半截坏了：同一个源从头再来一次，不冤枉它
      for (var fresh = false;; fresh = true) {
        var offset = 0;
        try {
          if (!canResume || fresh) await dropPart();
          if (await part.exists()) offset = await part.length();
          if (release.apkSize == null || offset != release.apkSize) {
            await downloader(url, part, onProgress: onProgress, cancel: token);
          }
          if (token.isCancelled) throw UpdateCancelledException();
          await _verify(release, part);
          if (token.isCancelled) throw UpdateCancelledException();
          return await part.rename(dest.path);
        } catch (e) {
          if (token.isCancelled || e is UpdateCancelledException) {
            if (!token.keepPartial) await dropPart();
            throw UpdateCancelledException();
          }
          if (e is UpdateVerifyError) {
            await dropPart();
            if (offset > 0) continue;
            verifyFailed = true;
          }
          if (!canResume) await dropPart();
          if (candidates.length == 1) rethrow;
          failures.add('$url => $e');
          break;
        }
      }
    }
    final message = '所有更新下载源均失败：${failures.join('；')}';
    throw verifyFailed ? UpdateVerifyError(message) : StateError(message);
  }

  @override
  Future<InstallOutcome> install(File apk) async {
    if (!await apk.exists()) {
      _background.markFileLost();
      throw StateError('安装包不在了（可能被系统清理缓存时删掉），请重新下载：${apk.path}');
    }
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

  /// 取消后半截文件留不留。
  bool keepPartial = false;

  @override
  void cancel({bool keepPartial = false}) {
    if (_cancelled) {
      // 先暂停、后取消：以取消为准
      if (!keepPartial) this.keepPartial = false;
      return;
    }
    _cancelled = true;
    this.keepPartial = keepPartial;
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

/// 拉取单个 JSON 地址。非 200 时带上服务端返回的 message 原话。
Future<Map<String, dynamic>> fetchJsonFromUrl(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final req = await client.getUrl(url);
    req.followRedirects = true;
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json, application/json');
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
      throw HttpException('HTTP ${res.statusCode} ${res.reasonPhrase}：$detail', uri: url);
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw FormatException('发布信息不是 JSON 对象：$url');
    }
    return decoded;
  } finally {
    client.close(force: true);
  }
}

/// 查最新发布：优先 GitHub API，国内超时/失败自动回退到 jsDelivr CDN 与 GitHub Pages 的 latest.json。
/// 全部失败时保留每个源的原始报错，不吞不改写。
Future<Map<String, dynamic>> fetchGitHubLatestRelease(
  String repo, {
  Future<Map<String, dynamic>> Function(Uri url)? fetchUrl,
}) async {
  final fetcher = fetchUrl ?? fetchJsonFromUrl;
  final urls = releaseMetadataUrls(repo);
  final failures = <String>[];
  for (final url in urls) {
    try {
      return await fetcher(url);
    } catch (e) {
      failures.add('$url => $e');
    }
  }
  throw HttpException('所有更新检查源均失败：${failures.join('；')}');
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

  @override
  Future<NetworkKind> network() async {
    final r = await _channel.invokeMethod<String>('network');
    return NetworkKind.values.asNameMap()[r] ?? (throw StateError('系统返回了没见过的网络状态：$r'));
  }
}
