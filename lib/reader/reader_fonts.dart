// 书笺 · 阅读器字体清单与按需下载管理。
//
// 除系统内置宋体（serif）与黑体（sans）外，额外提供 4 款柔和开源中文字体与用户导入的本地字体。
// 内置字体优先从官方 GitHub Releases 下载，失败时按 mirrorUrls 依次回退到镜像；下载到应用文档
// 目录 fonts/ 后经严格 SHA-256 校验才启用，不打进安装包。无网或网络受限时照原话报错（D-026）。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../net/http_download.dart';

/// 一款阅读字体的规格说明。
class ReaderFontSpec {
  final String id;
  /// 正式名（拉丁写法），日志和兜底用；界面显示名按语言取（reader_l10n.dart）。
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
  /// 是否为用户导入的本地字体。
  final bool custom;
  /// 内置字体下载失败时依次尝试的镜像地址。
  final List<String> mirrorUrls;

  const ReaderFontSpec({
    required this.id,
    required this.name,
    this.subtitle = '',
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
    this.custom = false,
    this.mirrorUrls = const [],
  });

}

/// 全部可选字体（官方 GitHub Releases 下载地址集中写在此处常量表）。
const List<ReaderFontSpec> kReaderFonts = [
  ReaderFontSpec(
    id: 'serif',
    name: 'System Serif',
    cssFamily: 'serif',
    fallbackFamily: 'serif',
    builtin: true,
  ),
  ReaderFontSpec(
    id: 'sans',
    name: 'System Sans',
    cssFamily: 'sans-serif',
    fallbackFamily: 'sans-serif',
    builtin: true,
  ),
  ReaderFontSpec(
    id: 'lxgw-wenkai',
    name: 'LXGW WenKai',
    cssFamily: 'Shujian-LXGWWenKai',
    fallbackFamily: 'serif',
    fileName: 'LXGWWenKai-Regular.ttf',
    downloadUrl: 'https://github.com/lxgw/LxgwWenKai/releases/download/v1.530/LXGWWenKai-Regular.ttf',
    mirrorUrls: [
      'https://gh-proxy.com/https://github.com/lxgw/LxgwWenKai/releases/download/v1.530/LXGWWenKai-Regular.ttf',
      'https://ghfast.top/https://github.com/lxgw/LxgwWenKai/releases/download/v1.530/LXGWWenKai-Regular.ttf',
    ],
    sha256: '2d73eea94ad808999d90c0000c239a84a33b09d4bc6ab6c5b8bbf1eda8a7fc8b',
    approxBytes: 25900000,
    licenseName: 'SIL OFL 1.1',
    licenseUrl: 'https://github.com/lxgw/LxgwWenKai/blob/main/OFL.txt',
  ),
  ReaderFontSpec(
    id: 'lxgw-neo-zhisong',
    name: 'LXGW Neo ZhiSong',
    cssFamily: 'Shujian-LXGWNeoZhiSong',
    fallbackFamily: 'serif',
    fileName: 'LXGWNeoZhiSong.ttf',
    downloadUrl: 'https://github.com/lxgw/LxgwNeoZhiSong/releases/download/v1.071/LXGWNeoZhiSong.ttf',
    mirrorUrls: [
      'https://gh-proxy.com/https://github.com/lxgw/LxgwNeoZhiSong/releases/download/v1.071/LXGWNeoZhiSong.ttf',
      'https://ghfast.top/https://github.com/lxgw/LxgwNeoZhiSong/releases/download/v1.071/LXGWNeoZhiSong.ttf',
    ],
    sha256: 'fd5856f9e43513ab1ed6e50abd057b37b50f15faae1ff292c028049f168cb44f',
    approxBytes: 10485760,
    licenseName: 'IPA Font License 1.0',
    licenseUrl: 'https://github.com/lxgw/LxgwNeoZhiSong/blob/main/LICENSE_CHS.md',
  ),
  ReaderFontSpec(
    id: 'zhuque-fangsong',
    name: 'Zhuque Fangsong',
    cssFamily: 'Shujian-ZhuqueFangsong',
    fallbackFamily: 'serif',
    fileName: 'ZhuqueFangsong-Regular.ttf',
    downloadUrl: 'https://github.com/TrionesType/zhuque/releases/download/v0.212/ZhuqueFangsong-v0.212.zip',
    mirrorUrls: [
      'https://gh-proxy.com/https://github.com/TrionesType/zhuque/releases/download/v0.212/ZhuqueFangsong-v0.212.zip',
      'https://ghfast.top/https://github.com/TrionesType/zhuque/releases/download/v0.212/ZhuqueFangsong-v0.212.zip',
    ],
    zipEntryName: 'ZhuqueFangsong-Regular.ttf',
    sha256: '558c62730844fe54ba220146ed62f859d4e2880188d92d985f8921c6e3743bc4',
    approxBytes: 5242880,
    licenseName: 'SIL OFL 1.1',
    licenseUrl: 'https://github.com/TrionesType/zhuque/blob/main/OFL.txt',
  ),
  ReaderFontSpec(
    id: 'lxgw-neo-xihei',
    name: 'LXGW Neo XiHei',
    cssFamily: 'Shujian-LXGWNeoXiHei',
    fallbackFamily: 'sans-serif',
    fileName: 'LXGWNeoXiHei.ttf',
    downloadUrl: 'https://github.com/lxgw/LxgwNeoXiHei/releases/download/v1.309/LXGWNeoXiHei.ttf',
    mirrorUrls: [
      'https://gh-proxy.com/https://github.com/lxgw/LxgwNeoXiHei/releases/download/v1.309/LXGWNeoXiHei.ttf',
      'https://ghfast.top/https://github.com/lxgw/LxgwNeoXiHei/releases/download/v1.309/LXGWNeoXiHei.ttf',
    ],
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
class FontCancelToken implements DownloadCancel {
  bool _cancelled = false;

  @override
  Exception cancelledError() => FontCancelledException();
  final List<VoidCallback> _listeners = [];

  @override
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final fn in List<VoidCallback>.of(_listeners)) {
      fn();
    }
    _listeners.clear();
  }

  @override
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
  String toString() => 'font download cancelled'; // 只进日志：界面在 reader_sheets 单独接住取消，不显示这句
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

/// 基于 dart:io HttpClient 的直连下载器：只连官方地址，失败按原话抛出（实现在 net/http_download.dart，与软件更新共用）。
class HttpFontDownloader implements FontDownloader {
  const HttpFontDownloader();

  @override
  Future<void> download(
    Uri url,
    File dest, {
    required void Function(int received, int? total) onProgress,
    required FontCancelToken cancel,
  }) =>
      downloadToFile(url, dest, onProgress: onProgress, cancel: cancel);
}

typedef FlutterFontLoader = Future<void> Function(String family, Uint8List bytes);

Future<void> _defaultFlutterFontLoader(String family, Uint8List bytes) async {
  final loader = FontLoader(family);
  loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  await loader.load();
}

/// 管理应用文档目录 `fonts/` 下的下载字体与用户本地字体：安装检查、带进度与取消的下载、
/// SHA-256 校验、自定义字体清单与 Flutter 预览注册。
class FontManager {
  FontManager({
    this.downloader = const HttpFontDownloader(),
    Future<Directory> Function()? fontsDirProvider,
    FlutterFontLoader? flutterFontLoader,
  })  : _fontsDirProvider = fontsDirProvider ?? _defaultFontsDir,
        _flutterFontLoader = flutterFontLoader ?? _defaultFlutterFontLoader;

  static final FontManager instance = FontManager();
  static const String _customManifestName = 'custom_fonts.json';

  final FontDownloader downloader;
  final Future<Directory> Function() _fontsDirProvider;
  final FlutterFontLoader _flutterFontLoader;
  final Set<String> _loadedFamilies = {};
  final Map<String, ReaderFontSpec> _customFontCache = {};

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
    var spec = readerFontById(fontId);
    if (spec == null) {
      for (final custom in await customFonts()) {
        if (custom.id == fontId) {
          spec = custom;
          break;
        }
      }
    }
    if (spec == null || spec.builtin || spec.fileName == null) return null;
    final dir = await _fontsDirProvider();
    final file = File(p.join(dir.path, spec.fileName!));
    if (await file.exists() && await file.length() > 0) return file;
    return null;
  }

  Future<Set<String>> installedIds() async {
    final out = <String>{};
    final dir = await _fontsDirProvider();
    for (final spec in kReaderFonts) {
      if (spec.builtin) {
        out.add(spec.id);
      } else if (spec.fileName != null) {
        final file = File(p.join(dir.path, spec.fileName!));
        if (await file.exists() && await file.length() > 0) out.add(spec.id);
      }
    }
    for (final spec in await customFonts()) {
      if (spec.fileName != null && await _customFontFileUsable(dir, spec.fileName!)) {
        out.add(spec.id);
      }
    }
    return out;
  }

  /// 读取 `fonts/custom_fonts.json` 中的自定义字体清单；磁盘文件已不存在的孤儿条目会被过滤，
  /// 并同步更新内存缓存与清单。清单不存在返回空列表；JSON 损坏抛出 [FormatException]。
  Future<List<ReaderFontSpec>> customFonts() async {
    final dir = await _fontsDirProvider();
    final manifest = File(p.join(dir.path, _customManifestName));
    if (!await manifest.exists()) {
      for (final spec in _customFontCache.values) {
        _loadedFamilies.remove(spec.cssFamily);
      }
      _customFontCache.clear();
      return <ReaderFontSpec>[];
    }
    final raw = await manifest.readAsString();
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw FormatException('自定义字体清单 $_customManifestName 损坏：${e.message}');
    }
    final List<dynamic> entries;
    if (decoded is List) {
      entries = decoded;
    } else if (decoded is Map && decoded['fonts'] is List) {
      entries = decoded['fonts'] as List;
    } else {
      throw const FormatException('自定义字体清单 custom_fonts.json 顶层必须是字体数组');
    }
    final parsed = <ReaderFontSpec>[];
    for (final entry in entries) {
      parsed.add(_specFromManifestEntry(entry));
    }
    final alive = <ReaderFontSpec>[];
    final dropped = <ReaderFontSpec>[];
    for (final spec in parsed) {
      if (await _customFontFileUsable(dir, spec.fileName!)) {
        alive.add(spec);
      } else {
        dropped.add(spec);
      }
    }
    if (dropped.isNotEmpty) {
      await _writeCustomManifest(dir, alive);
      for (final spec in dropped) {
        _loadedFamilies.remove(spec.cssFamily);
      }
    }
    _customFontCache
      ..clear()
      ..addEntries(alive.map((spec) => MapEntry(spec.id, spec)));
    return alive;
  }

  /// 返回全部可选字体：内置字体在前，自定义字体在后。
  Future<List<ReaderFontSpec>> allFonts() async => [...kReaderFonts, ...await customFonts()];

  /// 先查内置字体，找不到再查自定义字体。
  Future<ReaderFontSpec?> fontById(String id) async {
    final builtin = readerFontById(id);
    if (builtin != null) return builtin;
    for (final spec in await customFonts()) {
      if (spec.id == id) return spec;
    }
    return null;
  }

  /// 同步查询已读/已导入字体的 CSS family；未加载过的自定义字体返回 null。
  String? cachedCssFamily(String id) {
    final builtin = readerFontById(id);
    if (builtin != null) return builtin.cssFamily;
    return _customFontCache[id]?.cssFamily;
  }

  /// 导入用户本地字体（.ttf / .otf / .woff2）：扩展名与文件头魔数校验通过后原子复制到 `fonts/`，
  /// 更新 `fonts/custom_fonts.json` 与内存缓存，并尽量注册 Flutter 预览（预览失败不阻断落盘）。
  Future<ReaderFontSpec> importCustomFont(File sourceFile, {String? displayName}) async {
    if (!await sourceFile.exists()) {
      throw FormatException('字体文件不存在：${sourceFile.path}');
    }
    if (await sourceFile.length() <= 0) {
      throw FormatException('字体文件为空：${sourceFile.path}');
    }
    final rawExt = p.extension(sourceFile.path);
    final ext = rawExt.toLowerCase();
    if (ext != '.ttf' && ext != '.otf' && ext != '.woff2') {
      throw FormatException('不支持的字体文件扩展名「$rawExt」，仅支持 .ttf、.otf、.woff2');
    }
    final raf = await sourceFile.open();
    List<int> header;
    try {
      header = await raf.read(4);
    } finally {
      await raf.close();
    }
    if (header.length < 4) {
      throw FormatException('无法读取完整的字体文件头魔数（需要 4 字节，实际 ${header.length} 字节）：${sourceFile.path}');
    }
    final magicOk = switch (ext) {
      '.ttf' => _hasMagic(header, const [0x00, 0x01, 0x00, 0x00]) ||
          _hasMagic(header, const [0x74, 0x72, 0x75, 0x65]) ||
          _hasMagic(header, const [0x74, 0x74, 0x63, 0x66]),
      '.otf' => _hasMagic(header, const [0x4F, 0x54, 0x54, 0x4F]),
      '.woff2' => _hasMagic(header, const [0x77, 0x4F, 0x46, 0x32]),
      _ => false,
    };
    if (!magicOk) {
      throw FormatException('字体文件头魔数不匹配：扩展名 $ext，实际文件头 ${_hexBytes(header)}（${sourceFile.path}）');
    }

    final existing = await customFonts();
    final dir = await fontsDir();
    final usedIds = <String>{
      for (final spec in kReaderFonts) spec.id,
      for (final spec in existing) spec.id,
    };
    var stamp = DateTime.now().microsecondsSinceEpoch;
    late String id;
    late File target;
    do {
      id = 'custom-$stamp';
      stamp += 1;
      target = File(p.join(dir.path, 'custom_$id.${ext.substring(1)}'));
    } while (usedIds.contains(id) || await target.exists());

    final sourceStem = p.basenameWithoutExtension(sourceFile.path).trim();
    final trimmedDisplayName = displayName?.trim();
    final name = (trimmedDisplayName != null && trimmedDisplayName.isNotEmpty)
        ? trimmedDisplayName
        : (sourceStem.isNotEmpty ? sourceStem : id);
    final spec = ReaderFontSpec(
      id: id,
      name: name,
      cssFamily: 'Shujian-Custom-$id',
      fallbackFamily: 'serif',
      fileName: p.basename(target.path),
      custom: true,
    );

    final part = File('${target.path}.part');
    try {
      await sourceFile.copy(part.path);
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
    } catch (_) {
      if (await part.exists()) {
        try {
          await part.delete();
        } catch (_) {}
      }
      rethrow;
    }

    try {
      await _writeCustomManifest(dir, [...existing, spec]);
    } catch (_) {
      if (await target.exists()) {
        try {
          await target.delete();
        } catch (_) {}
      }
      rethrow;
    }
    _customFontCache[spec.id] = spec;
    try {
      final bytes = await target.readAsBytes();
      await _flutterFontLoader(spec.cssFamily, bytes);
      _loadedFamilies.add(spec.cssFamily);
    } catch (_) {
      // 渲染层预览注册失败不影响磁盘落盘与清单记录
    }
    return spec;
  }

  /// 删除指定自定义字体的磁盘文件、清单记录与内存缓存。
  Future<void> deleteCustomFont(String id) async {
    if (readerFontById(id) != null) {
      throw ArgumentError('内置字体 $id 不能作为自定义字体删除');
    }
    final previous = _customFontCache[id];
    final existing = await customFonts();
    ReaderFontSpec? match;
    for (final spec in existing) {
      if (spec.id == id) {
        match = spec;
        break;
      }
    }
    if (match == null) {
      _customFontCache.remove(id);
      if (previous != null) _loadedFamilies.remove(previous.cssFamily);
      return;
    }
    final dir = await fontsDir();
    final file = File(p.join(dir.path, match.fileName!));
    if (await file.exists()) await file.delete();
    final remaining = existing.where((spec) => spec.id != id).toList();
    await _writeCustomManifest(dir, remaining);
    _customFontCache.remove(id);
    _loadedFamilies.remove(match.cssFamily);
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

  /// 下载、解压（如为 zip）、核对 SHA-256 并原子落盘；依次尝试主地址与镜像地址，
  /// 失败或取消时必定清理半截临时文件。全部地址失败时保留每个地址的原始报错。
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
      await Future.wait([
        for (final f in [part, extractedPart])
          () async {
            if (await f.exists()) {
              try {
                await f.delete();
              } catch (_) {}
            }
          }(),
      ]);
    }

    final candidates = <String>[spec.downloadUrl!, ...spec.mirrorUrls];
    final failures = <String>[];
    await cleanup();

    for (final url in candidates) {
      if (token.isCancelled) {
        await cleanup();
        throw FontCancelledException();
      }
      try {
        await downloader.download(
          Uri.parse(url),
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
        if (token.isCancelled) throw FontCancelledException();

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
      } on FontCancelledException {
        await cleanup();
        rethrow;
      } catch (e) {
        await cleanup();
        if (token.isCancelled) throw FontCancelledException();
        failures.add('$url => $e');
      }
    }
    throw Exception('字体 ${spec.id} 所有下载源均失败：${failures.join('；')}');
  }

  static Future<bool> _customFontFileUsable(Directory dir, String fileName) async {
    final file = File(p.join(dir.path, fileName));
    if (!await file.exists()) return false;
    return await file.length() > 0;
  }

  static Future<void> _writeCustomManifest(Directory dir, List<ReaderFontSpec> specs) async {
    if (!await dir.exists()) await dir.create(recursive: true);
    final manifest = File(p.join(dir.path, _customManifestName));
    final tmp = File('${manifest.path}.tmp');
    try {
      final content = JsonEncoder.withIndent('  ').convert(specs.map(_specToJson).toList());
      await tmp.writeAsString(content, flush: true);
      if (await manifest.exists()) await manifest.delete();
      await tmp.rename(manifest.path);
    } catch (_) {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Map<String, dynamic> _specToJson(ReaderFontSpec spec) => {
        'id': spec.id,
        'name': spec.name,
        'subtitle': spec.subtitle,
        'cssFamily': spec.cssFamily,
        'fallbackFamily': spec.fallbackFamily,
        'builtin': spec.builtin,
        'fileName': spec.fileName,
        'downloadUrl': spec.downloadUrl,
        'zipEntryName': spec.zipEntryName,
        'sha256': spec.sha256,
        'approxBytes': spec.approxBytes,
        'licenseName': spec.licenseName,
        'licenseUrl': spec.licenseUrl,
        'custom': spec.custom,
        'mirrorUrls': spec.mirrorUrls,
      };

  static ReaderFontSpec _specFromManifestEntry(dynamic entry) {
    if (entry is! Map) {
      throw const FormatException('自定义字体清单条目必须是对象');
    }
    final map = entry;
    final idRaw = map['id'];
    if (idRaw is! String || idRaw.trim().isEmpty) {
      throw const FormatException('自定义字体清单条目缺少有效 id');
    }
    final id = idRaw.trim();
    final fileRaw = map['fileName'];
    if (fileRaw is! String || fileRaw.trim().isEmpty) {
      throw FormatException('自定义字体清单条目 $id 缺少有效 fileName');
    }
    final fileName = fileRaw.trim();
    if (p.basename(fileName) != fileName || fileName.contains('/') || fileName.contains('\\')) {
      throw FormatException('自定义字体清单条目 $id 的 fileName 非法：$fileName');
    }
    String? optString(String key) {
      final value = map[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('自定义字体清单条目 $id 的 $key 必须是字符串');
      }
      return value;
    }

    final nameRaw = map['name'];
    final name = nameRaw is String && nameRaw.trim().isNotEmpty ? nameRaw : id;
    final cssRaw = map['cssFamily'];
    final cssFamily = cssRaw is String && cssRaw.trim().isNotEmpty ? cssRaw : 'Shujian-Custom-$id';
    final fallbackRaw = map['fallbackFamily'];
    final fallback = fallbackRaw is String && fallbackRaw.trim().isNotEmpty ? fallbackRaw : 'serif';
    final mirrorRaw = map['mirrorUrls'];
    List<String> mirrorUrls = const [];
    if (mirrorRaw != null) {
      if (mirrorRaw is! List) {
        throw FormatException('自定义字体清单条目 $id 的 mirrorUrls 必须是数组');
      }
      mirrorUrls = mirrorRaw.map((item) {
        if (item is! String) {
          throw FormatException('自定义字体清单条目 $id 的 mirrorUrls 只能包含字符串');
        }
        return item;
      }).toList(growable: false);
    }
    final approxRaw = map['approxBytes'];
    if (approxRaw != null && approxRaw is! int) {
      throw FormatException('自定义字体清单条目 $id 的 approxBytes 必须是整数');
    }
    final customRaw = map['custom'];

    return ReaderFontSpec(
      id: id,
      name: name,
      subtitle: optString('subtitle') ?? '',
      cssFamily: cssFamily,
      fallbackFamily: fallback,
      builtin: false,
      fileName: fileName,
      downloadUrl: optString('downloadUrl'),
      zipEntryName: optString('zipEntryName'),
      sha256: optString('sha256'),
      approxBytes: approxRaw as int?,
      licenseName: optString('licenseName'),
      licenseUrl: optString('licenseUrl'),
      custom: customRaw is bool ? customRaw : true,
      mirrorUrls: mirrorUrls,
    );
  }

  static bool _hasMagic(List<int> header, List<int> magic) {
    if (header.length < magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (header[i] != magic[i]) return false;
    }
    return true;
  }

  static String _hexBytes(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');

  static Future<String> _sha256OfFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }
}
