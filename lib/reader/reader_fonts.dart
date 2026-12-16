// 书笺 · 阅读器字体清单与按需下载管理。
//
// 除系统内置宋体（serif）与黑体（sans）外，额外提供 4 款柔和开源中文字体，
// 全部按需从官方 GitHub Releases 下载到应用文档目录 fonts/，经 SHA-256 校验后启用，
// 不打进安装包，也不偷偷换源；无网或网络受限时照原话报错（D-026）。
import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 一款阅读字体的规格说明。
class ReaderFontSpec {
  final String id;
  final String name;
  final String subtitle;
  final String cssFamily;
  final String fallbackFamily; // 'serif' | 'sans-serif'
  final bool builtin;
  final String? fileName;
  final String? downloadUrl;
  final String? zipEntryName;
  final String? sha256;
  final int? approxBytes;
  final String? licenseName;
  final String? licenseUrl;

  const ReaderFontSpec({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.cssFamily,
    required this.fallbackFamily,
    this.builtin = false,
    this.fileName,
    this.downloadUrl,
    this.zipEntryName,
    this.sha256,
    this.approxBytes,
    this.licenseName,
    this.licenseUrl,
  });

  /// 供界面展示的估算大小文案。
  String get sizeLabel {
    final b = approxBytes;
    if (b == null || b <= 0) return '';
    final mb = b / (1024 * 1024);
    return mb >= 10 ? '约 ${mb.round()} MB' : '约 ${mb.toStringAsFixed(1)} MB';
  }
}

/// 全部可选字体（官方 GitHub Releases 下载地址集中写在此处常量表）。
const List<ReaderFontSpec> kReaderFonts = [
  ReaderFontSpec(
    id: 'serif',
    name: '系统宋体',
    subtitle: '系统默认衬线',
    cssFamily: 'serif',
    fallbackFamily: 'serif',
    builtin: true,
  ),
  ReaderFontSpec(
    id: 'sans',
    name: '系统黑体',
    subtitle: '系统默认无衬线',
    cssFamily: 'sans-serif',
    fallbackFamily: 'sans-serif',
    builtin: true,
  ),
  ReaderFontSpec(
    id: 'lxgw-wenkai',
    name: '霞鹜文楷',
    subtitle: '楷意、柔和',
    cssFamily: 'Shujian-LXGWWenKai',
    fallbackFamily: 'serif',
    fileName: 'LXGWWenKai-Regular.ttf',
    downloadUrl: 'https://github.com/lxgw/LxgwWenKai/releases/download/v1.530/LXGWWenKai-Regular.ttf',
    sha256: '2d73eea94ad808999d90c0000c239a84a33b09d4bc6ab6c5b8bbf1eda8a7fc8b',
    approxBytes: 25900000,
    licenseName: 'SIL OFL 1.1',
    licenseUrl: 'https://github.com/lxgw/LxgwWenKai/blob/main/OFL.txt',
  ),
  ReaderFontSpec(
    id: 'lxgw-neo-zhisong',
    name: '霞鹜新致宋',
    subtitle: '柔和宋体',
    cssFamily: 'Shujian-LXGWNeoZhiSong',
    fallbackFamily: 'serif',
    fileName: 'LXGWNeoZhiSong.ttf',
    downloadUrl: 'https://github.com/lxgw/LxgwNeoZhiSong/releases/download/v1.071/LXGWNeoZhiSong.ttf',
    sha256: 'fd5856f9e43513ab1ed6e50abd057b37b50f15faae1ff292c028049f168cb44f',
    approxBytes: 10485760,
    licenseName: 'IPA Font License 1.0',
    licenseUrl: 'https://github.com/lxgw/LxgwNeoZhiSong/blob/main/LICENSE_CHS.md',
  ),
  ReaderFontSpec(
    id: 'zhuque-fangsong',
    name: '朱雀仿宋',
    subtitle: '舒缓仿宋',
    cssFamily: 'Shujian-ZhuqueFangsong',
    fallbackFamily: 'serif',
    fileName: 'ZhuqueFangsong-Regular.ttf',
    downloadUrl: 'https://github.com/TrionesType/zhuque/releases/download/v0.212/ZhuqueFangsong-v0.212.zip',
    zipEntryName: 'ZhuqueFangsong-Regular.ttf',
    sha256: '558c62730844fe54ba220146ed62f859d4e2880188d92d985f8921c6e3743bc4',
    approxBytes: 5242880,
    licenseName: 'SIL OFL 1.1',
    licenseUrl: 'https://github.com/TrionesType/zhuque/blob/main/OFL.txt',
  ),
  ReaderFontSpec(
    id: 'lxgw-neo-xihei',
    name: '霞鹜新晰黑',
    subtitle: '圆润无衬线',
    cssFamily: 'Shujian-LXGWNeoXiHei',
    fallbackFamily: 'sans-serif',
    fileName: 'LXGWNeoXiHei.ttf',
    downloadUrl: 'https://github.com/lxgw/LxgwNeoXiHei/releases/download/v1.309/LXGWNeoXiHei.ttf',
    sha256: '2e938517d1bb2d23c452829bac6c2830a4577d9eebbad22445c5c4191eb4308f',
    approxBytes: 7340000,
    licenseName: 'IPA Font License 1.0',
    licenseUrl: 'https://github.com/lxgw/LxgwNeoXiHei/blob/main/LICENSE_CHS.md',
  ),
];

/// 按 id 查找字体规格；未知 id 返回 null（旧数据兼容时回落到系统宋体）。
ReaderFontSpec? readerFontById(String id) {
  for (final f in kReaderFonts) {
    if (f.id == id) return f;
  }
  return null;
}

/// 下载取消令牌。
class FontCancelToken {
  bool _cancelled = false;
  final List<VoidCallback> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final fn in List<VoidCallback>.of(_listeners)) {
      fn();
    }
    _listeners.clear();
  }

  void onCancel(VoidCallback cb) {
    if (_cancelled) {
      cb();
    } else {
      _listeners.add(cb);
    }
  }
}

class FontCancelledException implements Exception {
  @override
  String toString() => '已取消下载';
}

/// 下载器抽象，便于单测注入假下载器而不触网。
abstract interface class FontDownloader {
  Future<void> download(
    Uri url,
    File dest, {
    required void Function(int received, int? total) onProgress,
    required FontCancelToken cancel,
  });
}

/// 基于 dart:io HttpClient 的直连下载器：只连官方地址，失败按原话抛出。
class HttpFontDownloader implements FontDownloader {
  const HttpFontDownloader();

  @override
  Future<void> download(
    Uri url,
    File dest, {
    required void Function(int received, int? total) onProgress,
    required FontCancelToken cancel,
  }) async {
    if (cancel.isCancelled) throw FontCancelledException();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    cancel.onCancel(() => client.close(force: true));
    IOSink? sink;
    try {
      final req = await client.getUrl(url);
      req.followRedirects = true;
      req.headers.set(HttpHeaders.userAgentHeader, 'ShujianReader/1.0');
      final res = await req.close();
      if (cancel.isCancelled) throw FontCancelledException();
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${res.statusCode} ${res.reasonPhrase}', uri: url);
      }
      final total = res.contentLength > 0 ? res.contentLength : null;
      sink = dest.openWrite();
      var received = 0;
      await for (final chunk in res) {
        if (cancel.isCancelled) throw FontCancelledException();
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (cancel.isCancelled) throw FontCancelledException();
    } catch (e) {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      if (cancel.isCancelled) throw FontCancelledException();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}

typedef FlutterFontLoader = Future<void> Function(String family, Uint8List bytes);

Future<void> _defaultFlutterFontLoader(String family, Uint8List bytes) async {
  final loader = FontLoader(family);
  loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  await loader.load();
}

/// 管理应用文档目录 `fonts/` 下的下载字体：安装检查、带进度与取消的下载、SHA-256 校验、Flutter 预览注册。
class FontManager {
  FontManager({
    this.downloader = const HttpFontDownloader(),
    Future<Directory> Function()? fontsDirProvider,
    FlutterFontLoader? flutterFontLoader,
  })  : _fontsDirProvider = fontsDirProvider ?? _defaultFontsDir,
        _flutterFontLoader = flutterFontLoader ?? _defaultFlutterFontLoader;

  static final FontManager instance = FontManager();

  final FontDownloader downloader;
  final Future<Directory> Function() _fontsDirProvider;
  final FlutterFontLoader _flutterFontLoader;
  final Set<String> _loadedFamilies = {};

  static Future<Directory> _defaultFontsDir() async {
    final doc = await getApplicationDocumentsDirectory();
    return Directory(p.join(doc.path, 'fonts'));
  }

  Future<Directory> fontsDir() async {
    final dir = await _fontsDirProvider();
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File?> installedFile(String fontId) async {
    final spec = readerFontById(fontId);
    if (spec == null || spec.builtin || spec.fileName == null) return null;
    final dir = await _fontsDirProvider();
    final file = File(p.join(dir.path, spec.fileName!));
    if (await file.exists() && await file.length() > 0) return file;
    return null;
  }

  Future<Set<String>> installedIds() async {
    final out = <String>{};
    for (final spec in kReaderFonts) {
      if (spec.builtin) {
        out.add(spec.id);
      } else if (await installedFile(spec.id) != null) {
        out.add(spec.id);
      }
    }
    return out;
  }

  /// 将已下载字体注册进 Flutter 渲染引擎，使设置面板中的「大小」预览直接呈现真实字形。
  Future<bool> ensureFlutterLoaded(ReaderFontSpec spec) async {
    if (spec.builtin) return true;
    if (_loadedFamilies.contains(spec.cssFamily)) return true;
    final file = await installedFile(spec.id);
    if (file == null) return false;
    final bytes = await file.readAsBytes();
    await _flutterFontLoader(spec.cssFamily, bytes);
    _loadedFamilies.add(spec.cssFamily);
    return true;
  }

  /// 下载、解压（如为 zip）、核对 SHA-256 并原子落盘；失败或取消时必定清理半截临时文件。
  Future<File> downloadFont(
    ReaderFontSpec spec, {
    void Function(double? fraction, int received, int? total)? onProgress,
    FontCancelToken? cancel,
  }) async {
    if (spec.builtin || spec.downloadUrl == null || spec.fileName == null || spec.sha256 == null) {
      throw ArgumentError('字体 ${spec.id} 不需要下载');
    }
    final token = cancel ?? FontCancelToken();
    final dir = await fontsDir();
    final target = File(p.join(dir.path, spec.fileName!));
    final part = File(p.join(dir.path, '${spec.fileName!}.part'));
    final extractedPart = File(p.join(dir.path, '${spec.fileName!}.extract.part'));

    Future<void> cleanup() async {
      for (final f in [part, extractedPart]) {
        if (await f.exists()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    }

    try {
      await cleanup();
      await downloader.download(
        Uri.parse(spec.downloadUrl!),
        part,
        onProgress: (received, total) {
          final effectiveTotal = total ?? spec.approxBytes;
          final frac = effectiveTotal != null && effectiveTotal > 0 ? (received / effectiveTotal).clamp(0.0, 1.0) : null;
          onProgress?.call(frac, received, total);
        },
        cancel: token,
      );
      if (token.isCancelled) throw FontCancelledException();

      File candidate = part;
      if (spec.zipEntryName != null) {
        final rawZip = await part.readAsBytes();
        final archive = ZipDecoder().decodeBytes(rawZip);
        ArchiveFile? match;
        for (final entry in archive) {
          if (!entry.isFile) continue;
          if (p.basename(entry.name) == spec.zipEntryName) {
            match = entry;
            break;
          }
        }
        if (match == null) {
          throw FormatException('压缩包中未找到字体文件 ${spec.zipEntryName}');
        }
        await extractedPart.writeAsBytes(match.content, flush: true);
        candidate = extractedPart;
      }

      if (token.isCancelled) throw FontCancelledException();
      final actual = await _sha256OfFile(candidate);
      final expected = spec.sha256!.toLowerCase();
      if (actual != expected) {
        throw FormatException('字体文件校验失败（SHA-256 不匹配）：期望 $expected，实际 $actual');
      }

      if (await target.exists()) await target.delete();
      final saved = await candidate.rename(target.path);
      await cleanup();
      // 尽量立刻加载进 Flutter 以便预览卡片马上显示真实字形
      try {
        final bytes = await saved.readAsBytes();
        await _flutterFontLoader(spec.cssFamily, bytes);
        _loadedFamilies.add(spec.cssFamily);
      } catch (_) {
        // 渲染层注册失败不影响磁盘安装与 WebView @font-face 使用
      }
      return saved;
    } catch (_) {
      await cleanup();
      rethrow;
    }
  }

  static Future<String> _sha256OfFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }
}
