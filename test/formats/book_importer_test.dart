import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shujian/contracts/formats.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/repositories.dart';
import 'package:shujian/formats/adapters.dart';
import 'package:shujian/formats/book_importer.dart';
import 'package:shujian/formats/import_extras.dart';
import 'package:shujian/formats/text_decoder_port.dart';
import 'package:shujian/formats/txt_adapter.dart';
import 'package:shujian/l10n/l10n.dart';

import 'fixtures.dart';

class FakeTextDecoder implements TextDecoderPort {
  final List<String> calls = <String>[];
  String result = '';
  Object? error;

  @override
  Future<String> decode(List<int> bytes, String charset) async {
    calls.add(charset);
    if (error != null) throw error!;
    return result;
  }
}

class FakeLibraryRepository implements LibraryRepository {
  final Map<String, Book> stored = <String, Book>{};
  final List<Book> inserted = <Book>[];
  Object? insertError;

  @override
  Stream<Set<String>> get changes => Stream<Set<String>>.empty();

  @override
  Future<List<Shelf>> shelves() async => const [
        Shelf(id: kDefaultShelfId, name: '默认', sortOrder: 0, createdAt: 0),
      ];

  @override
  Future<Shelf> createShelf(String name) async => throw UnimplementedError();

  @override
  Future<void> renameShelf(String id, String name) async => throw UnimplementedError();

  @override
  Future<void> deleteShelf(String id) async => throw UnimplementedError();

  @override
  Future<void> reorderShelves(List<String> orderedIds) async => throw UnimplementedError();

  @override
  Future<List<Book>> books({String? shelfId}) async => stored.values
      .where((book) => shelfId == null || book.shelfId == shelfId)
      .where((book) => book.deletedAt == null)
      .toList();

  @override
  Future<Book?> book(String id, {bool includeDeleted = false}) async {
    final book = stored[id];
    if (book == null) return null;
    if (!includeDeleted && book.deletedAt != null) return null;
    return book;
  }

  @override
  Future<Book?> bookByHash(String fileHash) async {
    for (final book in stored.values) {
      if (book.fileHash == fileHash && book.deletedAt == null) return book;
    }
    return null;
  }

  @override
  Future<void> insertBook(Book book) async {
    if (insertError != null) throw insertError!;
    stored[book.id] = book;
    inserted.add(book);
  }

  @override
  Future<void> updateBookMetadata(String id, {String? title, String? author, String? coverPath}) async =>
      throw UnimplementedError();

  @override
  Future<void> moveBooks(List<String> bookIds, String shelfId) async => throw UnimplementedError();

  @override
  Future<void> saveProgress(String bookId, String cfi, double fraction, {String? chapter}) async =>
      throw UnimplementedError();

  @override
  Future<UndoToken> deleteBooks(List<String> bookIds) async => throw UnimplementedError();
}

class FakeProbe implements MetadataProbe {
  ProbedMetadata? metadata;
  Object? error;
  String? lastName;
  int calls = 0;

  @override
  Future<ProbedMetadata> probe(String readerFilePath) async {
    calls++;
    lastName = readerFilePath;
    if (error != null) throw error!;
    return metadata ?? const ProbedMetadata();
  }
}

class FakeExtras implements BookImportExtras {
  FakeExtras(this.repository);

  final FakeLibraryRepository repository;
  final Map<String, Book> deleted = <String, Book>{};
  int restoreCalls = 0;
  String? generatorBookId;
  String? generatorVersion;

  @override
  Future<Book?> deletedBookByHash(String fileHash) async => deleted[fileHash];

  @override
  Future<Book?> restoreBookByHash(
    String fileHash, {
    required String filePath,
    required String readerFilePath,
    required int sizeBytes,
    String? coverPath,
    String? title,
    String? author,
    String? generatorVersion,
  }) async {
    restoreCalls++;
    final old = deleted.remove(fileHash);
    if (old == null) return null;
    final restored = Book(
      id: old.id,
      title: title ?? old.title,
      author: author ?? old.author,
      format: old.format,
      filePath: filePath,
      readerFilePath: readerFilePath,
      fileHash: fileHash,
      sizeBytes: sizeBytes,
      coverPath: coverPath,
      shelfId: old.shelfId,
      addedAt: old.addedAt,
    );
    repository.stored[restored.id] = restored;
    this.generatorBookId = restored.id;
    this.generatorVersion = generatorVersion;
    return restored;
  }

  @override
  Future<void> setGeneratorVersion(String bookId, String? version) async {
    generatorBookId = bookId;
    generatorVersion = version;
  }
}

void main() {
  late Directory root;
  late Directory dataDir;
  late Directory cacheDir;
  late FakeLibraryRepository repository;
  late FakeProbe probe;
  late FakeExtras extras;
  late FakeTextDecoder decoder;
  late List<String> logs;
  late DefaultBookImporter importer;

  setUp(() {
    root = tempDir('shujian_importer_test_');
    dataDir = Directory(p.join(root.path, 'data'))..createSync(recursive: true);
    cacheDir = Directory(p.join(root.path, 'cache'))..createSync(recursive: true);
    repository = FakeLibraryRepository();
    probe = FakeProbe();
    extras = FakeExtras(repository);
    decoder = FakeTextDecoder();
    logs = <String>[];
    importer = DefaultBookImporter(
      repository: repository,
      probe: probe,
      decoder: decoder,
      dataDir: dataDir.path,
      extras: extras,
      cacheDir: cacheDir.path,
      log: logs.add,
      adapters: [
        const EpubAdapter(),
        const PdfAdapter(),
        const MobiAdapter(BookFormat.mobi),
        const MobiAdapter(BookFormat.azw3),
        const Fb2Adapter(),
        const FbzAdapter(),
        const CbzAdapter(),
        TxtAdapter(decoder, markReadOnly: (path) async {}),
      ],
    );
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('MOBI / AZW3 / 长声明的 FB2 走完整导入流程能入库，加密 MOBI 报 DRM', () async {
    final fb2 = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<!-- ${'x' * 200} -->\n<FictionBook/>';
    final results = await importer.importFiles([
      writeFile(root, 'a.mobi', mobiBytes()).path,
      writeFile(root, 'b.azw3', mobiBytes(pdbName: 'Another_Long_Title')).path,
      writeFile(root, 'c.fb2', utf8.encode(fb2)).path,
      writeFile(root, 'd.mobi', mobiBytes(encryptionType: 2)).path,
    ]);
    expect(results.take(3).map((r) => r.failure?.detail), [null, null, null]);
    expect(results.take(3).map((r) => r.book!.format), [BookFormat.mobi, BookFormat.azw3, BookFormat.fb2]);
    expect(results[3].failure!.code, ImportFailureCode.drmProtected);
  });

  test('导入 PDF：复制到 books/<id>/source.pdf，元数据和封面来自探针，进默认书架', () async {
    final file = writeFile(root, '小岛经济学.pdf', utf8.encode('%PDF-1.4\n测试内容'));
    probe.metadata = const ProbedMetadata(
      title: '小岛经济学',
      author: '彼得·希夫',
      coverBytes: [9, 9, 9],
      coverMime: 'image/png',
    );

    final results = await importer.importFiles([file.path]);
    expect(results.single.ok, isTrue);
    final book = results.single.book!;

    expect(book.title, '小岛经济学');
    expect(book.author, '彼得·希夫');
    expect(book.format, BookFormat.pdf);
    expect(book.shelfId, kDefaultShelfId);
    expect(book.filePath, p.join(dataDir.path, 'books', book.id, 'source.pdf'));
    expect(book.readerFilePath, book.filePath);
    expect(File(book.filePath).existsSync(), isTrue);
    expect(book.coverPath, endsWith('cover.png'));
    expect(File(book.coverPath!).readAsBytesSync(), [9, 9, 9]);
    expect(repository.stored.length, 1);
    expect(probe.lastName, book.readerFilePath);
    expect(probe.calls, 1);
  });

  test('探针失败时用文件名兜底，探针的原始错误进日志（不吞）', () async {
    final file = writeFile(root, '史记 (司马迁) (Z-Library).epub', minimalEpubBytes());
    probe.error = Exception('引擎打不开：boom');

    final result = (await importer.importFiles([file.path])).single;
    expect(result.ok, isTrue);
    expect(result.book!.title, '史记');
    expect(result.book!.author, '司马迁');
    expect(logs.any((line) => line.contains('boom')), isTrue);
  });

  test('同一内容重复导入返回 duplicate，不复制第二份', () async {
    final file = writeFile(root, '书.pdf', utf8.encode('%PDF-1.4 duplicate'));
    final first = (await importer.importFiles([file.path])).single;
    final second = (await importer.importFiles([file.path])).single;

    expect(second.ok, isFalse);
    expect(second.failure!.code, ImportFailureCode.duplicate);
    expect(second.failure!.existingBookId, first.book!.id);
    expect(repository.stored.length, 1);
    expect(Directory(p.join(dataDir.path, 'books')).listSync().length, 1);
  });

  test('软删除的同哈希书会被恢复，复用原 id 和目录（P-26）', () async {
    final bytes = utf8.encode('%PDF-1.4 restore me');
    final hash = sha256.convert(bytes).toString();
    final original = Book(
      id: 'old-book',
      title: '旧书名',
      author: '旧作者',
      format: BookFormat.pdf,
      filePath: p.join(dataDir.path, 'books', 'old-book', 'source.pdf'),
      readerFilePath: p.join(dataDir.path, 'books', 'old-book', 'source.pdf'),
      fileHash: hash,
      sizeBytes: bytes.length,
      coverPath: null,
      shelfId: kDefaultShelfId,
      addedAt: 1,
      deletedAt: 123,
    );
    extras.deleted[hash] = original;
    final file = writeFile(root, '恢复.pdf', bytes);

    final result = (await importer.importFiles([file.path])).single;
    expect(result.ok, isTrue);
    expect(result.book!.id, 'old-book');
    expect(result.book!.filePath, p.join(dataDir.path, 'books', 'old-book', 'source.pdf'));
    expect(File(result.book!.filePath).existsSync(), isTrue);
    expect(extras.restoreCalls, 1);
    expect(repository.inserted, isEmpty);
  });

  test('DRM EPUB 返回 drmProtected，detail 保留判断依据，已复制的文件清理掉', () async {
    final file = writeFile(root, '加密的书.epub', minimalEpubBytes(encryptionXml: aesEncryptionXml));
    final result = (await importer.importFiles([file.path])).single;

    expect(result.ok, isFalse);
    expect(result.failure!.code, ImportFailureCode.drmProtected);
    expect(const L10nZh().importFailureMessage(result.failure!.code), contains('版权加密'));
    expect(result.failure!.detail, contains('aes128-cbc'));
    final booksDir = Directory(p.join(dataDir.path, 'books'));
    expect(booksDir.existsSync() ? booksDir.listSync() : const <FileSystemEntity>[], isEmpty);
    expect(repository.stored, isEmpty);
  });

  test('认不出的格式和空文件分别返回 unsupportedFormat / unreadable', () async {
    final unknown = writeFile(root, '奇怪的文件.xyz', utf8.encode('hello'));
    final unknownResult = (await importer.importFiles([unknown.path])).single;
    expect(unknownResult.failure!.code, ImportFailureCode.unsupportedFormat);
    expect(unknownResult.failure!.detail, contains('不认识的格式'));

    final empty = writeFile(root, '空.pdf', const []);
    final emptyResult = (await importer.importFiles([empty.path])).single;
    expect(emptyResult.failure!.code, ImportFailureCode.unreadable);
    expect(emptyResult.failure!.detail, contains('空'));

    final missing = (await importer.importFiles([p.join(root.path, '不存在.pdf')])).single;
    expect(missing.failure!.code, ImportFailureCode.unreadable);
    expect(missing.failure!.detail, contains('文件不存在'));
  });

  test('扩展名大写也能导入，副本扩展名统一小写（P-24）', () async {
    final file = writeFile(root, 'BOOK.PDF', utf8.encode('%PDF-1.4 upper'));
    final result = (await importer.importFiles([file.path])).single;
    expect(result.ok, isTrue);
    expect(result.book!.filePath, endsWith('source.pdf'));
  });

  test('TXT 编码解不开返回 decodeFailed，detail 保留解码器原话，目录清理掉', () async {
    decoder.error = Exception('GB18030 解码器说不行');
    final file = writeFile(root, '坏编码.txt', const [0xD6, 0xD0, 0xCE, 0xC4]);
    final result = (await importer.importFiles([file.path])).single;

    expect(result.ok, isFalse);
    expect(result.failure!.code, ImportFailureCode.decodeFailed);
    expect(result.failure!.detail, contains('GB18030 解码器说不行'));
    expect(repository.stored, isEmpty);
    final booksDir = Directory(p.join(dataDir.path, 'books'));
    expect(booksDir.existsSync() ? booksDir.listSync() : const <FileSystemEntity>[], isEmpty);
  });

  test('TXT 导入成功：生成 book.epub，并记录 generator 版本（P-22）', () async {
    final file = writeFile(root, '小岛.txt', utf8.encode('第一章 开始\n正文内容'));
    final result = (await importer.importFiles([file.path])).single;

    expect(result.ok, isTrue);
    final book = result.book!;
    expect(book.format, BookFormat.txt);
    expect(book.readerFilePath, endsWith('book.epub'));
    expect(File(book.readerFilePath).existsSync(), isTrue);
    expect(book.filePath, endsWith('source.txt'));
    expect(extras.generatorBookId, book.id);
    expect(extras.generatorVersion, TxtAdapter.generatorVersion);
  });

  test('复制完成后删 file_picker 缓存副本；不在缓存目录下的原文件不动（P-25）', () async {
    final cached = writeFile(cacheDir, 'picked.pdf', utf8.encode('%PDF-1.4 cache'));
    final cachedResult = (await importer.importFiles([cached.path])).single;
    expect(cachedResult.ok, isTrue);
    expect(File(cached.path).existsSync(), isFalse);

    final outside = writeFile(root, 'outside.pdf', utf8.encode('%PDF-1.4 outside'));
    final outsideResult = (await importer.importFiles([outside.path])).single;
    expect(outsideResult.ok, isTrue);
    expect(File(outside.path).existsSync(), isTrue);
  });

  test('写库失败返回 storageFailed，detail 保留原始错误，已复制文件清理掉', () async {
    repository.insertError = DataException('insertBook', '磁盘满了');
    final file = writeFile(root, '写不进去.pdf', utf8.encode('%PDF-1.4 db fail'));
    final result = (await importer.importFiles([file.path])).single;

    expect(result.ok, isFalse);
    expect(result.failure!.code, ImportFailureCode.storageFailed);
    expect(result.failure!.detail, contains('磁盘满了'));
    final booksDir = Directory(p.join(dataDir.path, 'books'));
    expect(booksDir.existsSync() ? booksDir.listSync() : const <FileSystemEntity>[], isEmpty);
    expect(logs.any((line) => line.contains('磁盘满了')), isTrue);
  });

  test('多文件逐个导入，进度回调 (done,total) 正确', () async {
    final a = writeFile(root, 'a.pdf', utf8.encode('%PDF-1.4 a'));
    final b = writeFile(root, 'b.pdf', utf8.encode('%PDF-1.4 b'));
    final progress = <(int, int)>[];

    final results = await importer.importFiles([a.path, b.path], onProgress: (done, total) => progress.add((done, total)));
    expect(results.every((r) => r.ok), isTrue);
    expect(progress, [(1, 2), (2, 2)]);
  });
}
