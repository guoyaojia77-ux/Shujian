// 书笺 · 导入器。
//
// 一个文件一条结果，失败不影响其他文件；所有失败都带上原始 detail（不改写）。
// 流程（任务书 01 第 56 行）：
//   读前 64 字节嗅探格式 → sha256 → 查重（在库 → duplicate；软删除 → 恢复）
//   → 复制到 books/<id>/source.<ext> → DRM 检测 → 适配器 prepare
//   → 探针读元数据（失败用文件名兜底，探针错误原文写日志）
//   → 封面写 books/<id>/cover.<ext> → insertBook（默认书架）。
//
// P-25：复制完成后删除 file_picker 的缓存副本，仅当原路径在注入的 cacheDir 下。

import 'dart:developer' as developer;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../contracts/formats.dart';
import '../contracts/models.dart';
import '../contracts/repositories.dart';
import '../data/ids.dart';
import 'adapters.dart';
import 'file_name_parser.dart';
import 'import_extras.dart';
import 'text_decoder_port.dart';
import 'txt_adapter.dart';

class DefaultBookImporter implements BookImporter {
  DefaultBookImporter({
    required this.repository,
    required this.probe,
    required this.decoder,
    required String dataDir,
    required this.extras,
    String? cacheDir,
    this.log,
    List<FormatAdapter>? adapters,
    FileNameParser? fileNameParser,
  })  : dataDir = p.normalize(p.absolute(dataDir)),
        cacheDir = cacheDir == null ? null : p.normalize(p.absolute(cacheDir)),
        adapters = adapters ?? createDefaultAdapters(decoder),
        fileNameParser = fileNameParser ?? const DefaultFileNameParser();

  final LibraryRepository repository;
  final MetadataProbe probe;
  final TextDecoderPort decoder;
  final BookImportExtras extras;

  /// App 数据根目录（绝对路径）。
  final String dataDir;

  /// file_picker 的缓存目录；原文件在这个目录下时，复制完成后删掉它（P-25）。
  final String? cacheDir;

  /// 日志出口（探针失败、缓存清理失败等）。默认写 dart:developer 日志。
  final void Function(String message)? log;

  final List<FormatAdapter> adapters;
  final FileNameParser fileNameParser;

  late final FormatResolver _resolver = FormatResolver(adapters);

  @override
  Future<List<ImportResult>> importFiles(List<String> paths, {void Function(int done, int total)? onProgress}) async {
    final results = <ImportResult>[];
    for (var i = 0; i < paths.length; i++) {
      results.add(await _importOne(paths[i]));
      onProgress?.call(i + 1, paths.length);
    }
    return results;
  }

  Future<ImportResult> _importOne(String path) async {
    final fileName = p.basename(path);
    Directory? bookDir;
    try {
      final file = File(path);
      if (!file.existsSync()) {
        return _failure(fileName, ImportFailureCode.unreadable, '这个文件读不了', '文件不存在：$path');
      }
      final int size;
      try {
        size = file.lengthSync();
      } catch (e) {
        return _failure(fileName, ImportFailureCode.unreadable, '这个文件读不了', '读取文件大小失败：$e');
      }
      if (size == 0) {
        return _failure(fileName, ImportFailureCode.unreadable, '这个文件读不了', '文件是空的：$path');
      }

      final List<int> head;
      try {
        head = await _readHead(file, 64);
      } catch (e) {
        return _failure(fileName, ImportFailureCode.unreadable, '这个文件读不了', '读取文件头失败：$e');
      }

      final resolution = _resolver.resolve(path, head);
      final adapter = resolution.adapter;
      if (adapter == null) {
        return _failure(fileName, ImportFailureCode.unsupportedFormat, '这个格式暂不支持', resolution.reason!);
      }

      final String fileHash;
      try {
        fileHash = (await sha256.bind(file.openRead()).first).toString();
      } catch (e) {
        return _failure(fileName, ImportFailureCode.unreadable, '这个文件读不了', '计算文件哈希失败：$e');
      }

      final existing = await repository.bookByHash(fileHash);
      if (existing != null) {
        return ImportResult.failed(ImportFailure(
          fileName: fileName,
          code: ImportFailureCode.duplicate,
          userMessage: '书库里已经有这本了',
          detail: 'sha256 相同，已有书 id=${existing.id}（${existing.title}）',
          existingBookId: existing.id,
        ));
      }

      // P-26：同哈希的书如果是软删除状态，复用它的 id 和位置，导入成功后恢复。
      final deleted = await extras.deletedBookByHash(fileHash);
      final id = deleted?.id ?? newId();
      final extension = adapter.extensions.first;

      final bookDirectory = Directory(p.join(dataDir, 'books', id));
      bookDir = bookDirectory;
      if (bookDirectory.existsSync()) bookDirectory.deleteSync(recursive: true);
      bookDirectory.createSync(recursive: true);

      final copyPath = p.join(bookDirectory.path, 'source.$extension');
      final copied = await file.copy(copyPath);
      // 复制完成，file_picker 的缓存副本可以删了（只在缓存目录里才删）。
      _deletePickerCache(path, copiedPath: copyPath);

      final String? drm;
      try {
        drm = await adapter.detectDrm(copied);
      } catch (e) {
        await _cleanup(bookDir);
        return _failure(fileName, ImportFailureCode.unreadable, '这个文件读不了', 'DRM 检测失败：$e');
      }
      if (drm != null) {
        await _cleanup(bookDir);
        return _failure(fileName, ImportFailureCode.drmProtected, '这本书有版权加密，打不开', drm);
      }

      final parsed = fileNameParser.parse(fileName);
      final String readerPath;
      try {
        if (adapter is TxtAdapter) {
          readerPath = await adapter.prepare(copied, bookDirectory, title: parsed.title, author: parsed.author);
        } else {
          readerPath = await adapter.prepare(copied, bookDirectory);
        }
      } on FormatException catch (e) {
        await _cleanup(bookDir);
        return _failure(
          fileName,
          adapter is TxtAdapter ? ImportFailureCode.decodeFailed : ImportFailureCode.unreadable,
          adapter is TxtAdapter ? '这个 TXT 的编码认不出来' : '这个文件读不了',
          '${e.message}',
        );
      } catch (e) {
        await _cleanup(bookDir);
        return _failure(fileName, ImportFailureCode.unreadable, '这个文件读不了', '适配器准备文件失败：$e');
      }

      ProbedMetadata? metadata;
      try {
        metadata = await probe.probe(readerPath);
      } catch (e, stack) {
        // 不吞：探针的原始错误进日志，元数据退回文件名解析的结果。
        _log('读取元数据失败，改用文件名兜底：$fileName\n$e\n$stack');
      }

      final metaTitle = metadata?.title?.trim();
      final metaAuthor = metadata?.author?.trim();
      final title = (metaTitle != null && metaTitle.isNotEmpty) ? metaTitle : parsed.title;
      final author = (metaAuthor != null && metaAuthor.isNotEmpty) ? metaAuthor : parsed.author;

      String? coverPath;
      final coverBytes = metadata?.coverBytes;
      if (coverBytes != null && coverBytes.isNotEmpty) {
        coverPath = p.join(bookDirectory.path, 'cover.${_coverExtension(metadata?.coverMime)}');
        await File(coverPath).writeAsBytes(coverBytes, flush: true);
      }

      final generatorVersion = adapter is TxtAdapter ? TxtAdapter.generatorVersion : null;
      final book = Book(
        id: id,
        title: title,
        author: author,
        format: adapter.format,
        filePath: p.normalize(p.absolute(copied.path)),
        readerFilePath: p.normalize(p.absolute(readerPath)),
        fileHash: fileHash,
        sizeBytes: size,
        coverPath: coverPath,
        shelfId: kDefaultShelfId,
        addedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
      );

      if (deleted != null) {
        final restored = await extras.restoreBookByHash(
          fileHash,
          filePath: book.filePath,
          readerFilePath: book.readerFilePath,
          sizeBytes: book.sizeBytes,
          coverPath: book.coverPath,
          title: book.title,
          author: book.author,
          generatorVersion: generatorVersion,
        );
        if (restored != null) return ImportResult.ok(restored);
        // 极小概率：查重后到恢复前那本书被清理了，按新书落库。
        _log('要恢复的书 ${deleted.id} 在恢复时已不存在，按新书导入：$fileName');
      }

      await repository.insertBook(book);
      if (generatorVersion != null) {
        try {
          await extras.setGeneratorVersion(book.id, generatorVersion);
        } catch (e) {
          // 书已经入库，generator 版本写失败不能把整次导入判成失败（否则文件会被删、
          // 库里留下一条坏记录）。原话写日志，交给报告和后续迁移处理。
          _log('写入 TXT 生成器版本失败：book=${book.id} version=$generatorVersion：$e');
        }
      }
      return ImportResult.ok(book);
    } catch (e, stack) {
      _log('导入失败：$path\n$e\n$stack');
      await _cleanup(bookDir);
      return _failure(fileName, ImportFailureCode.storageFailed, '导入失败（复制或写库出错）', '$e');
    }
  }

  ImportResult _failure(String fileName, ImportFailureCode code, String userMessage, String detail) =>
      ImportResult.failed(ImportFailure(
        fileName: fileName,
        code: code,
        userMessage: userMessage,
        detail: detail,
      ));

  Future<List<int>> _readHead(File file, int count) async {
    final raf = await file.open();
    try {
      return await raf.read(count);
    } finally {
      await raf.close();
    }
  }

  Future<void> _cleanup(Directory? dir) async {
    if (dir == null || !dir.existsSync()) return;
    try {
      dir.deleteSync(recursive: true);
    } catch (e) {
      // 清理失败要留痕，不能假装干净。
      _log('清理导入失败的文件失败：${dir.path}：$e');
    }
  }

  void _deletePickerCache(String originalPath, {required String copiedPath}) {
    final cache = cacheDir;
    if (cache == null) return;
    final original = p.normalize(p.absolute(originalPath));
    final copied = p.normalize(p.absolute(copiedPath));
    if (p.equals(original, copied)) return;
    if (!(p.equals(original, cache) || p.isWithin(cache, original))) return;
    try {
      final file = File(original);
      if (file.existsSync()) file.deleteSync();
    } catch (e) {
      _log('删除 file_picker 缓存副本失败：$original：$e');
    }
  }

  static String _coverExtension(String? mime) {
    final lower = mime?.toLowerCase();
    if (lower == 'image/png') return 'png';
    if (lower == 'image/gif') return 'gif';
    if (lower == 'image/webp') return 'webp';
    return 'jpg';
  }

  void _log(String message) {
    final sink = log;
    if (sink != null) {
      sink(message);
    } else {
      developer.log(message, name: 'shujian.importer');
    }
  }
}
