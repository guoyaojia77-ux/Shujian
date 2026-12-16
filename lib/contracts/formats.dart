// 书笺 · 导入与格式适配契约（主控所有）。实现在 lib/formats/（DeepSeek）。

import 'dart:io';

import 'models.dart';

/// 导入失败的原因。界面显示 [userMessage]，并且**必须**同时显示 [detail]（原始错误，不改写）。
enum ImportFailureCode {
  unsupportedFormat, // 扩展名和文件头都认不出
  drmProtected, // 识别到加密（EPUB 有 META-INF/encryption.xml 且含非字体加密、KFX 等）
  duplicate, // 同一文件（sha256 相同）已在书库
  unreadable, // 读不了文件（权限、损坏、空文件）
  decodeFailed, // TXT 编码无法识别
  storageFailed, // 复制进私有目录或写库失败
}

class ImportFailure {
  final String fileName;
  final ImportFailureCode code;
  final String userMessage; // 说人话的一句，如「这本书有版权加密，打不开」
  final String detail; // 原始异常或判断依据，原样
  final String? existingBookId; // duplicate 时指向已有的书
  const ImportFailure({required this.fileName, required this.code, required this.userMessage, required this.detail, this.existingBookId});
}

class ImportResult {
  final Book? book;
  final ImportFailure? failure;
  const ImportResult.ok(Book this.book) : failure = null;
  const ImportResult.failed(ImportFailure this.failure) : book = null;
  bool get ok => book != null;
}

/// 引擎读出的书籍元数据（由阅读引擎桥实现 [MetadataProbe]，主控负责）。
class ProbedMetadata {
  final String? title;
  final String? author;
  final List<int>? coverBytes;
  final String? coverMime; // image/jpeg | image/png ...
  const ProbedMetadata({this.title, this.author, this.coverBytes, this.coverMime});
}

abstract interface class MetadataProbe {
  /// 用阅读引擎打开文件读书名、作者、封面。打不开就抛异常（原样带上引擎的错误）。
  Future<ProbedMetadata> probe(String readerFilePath);
}

/// 一种格式的适配器：把用户的文件变成引擎能打开的文件。
abstract interface class FormatAdapter {
  BookFormat get format;
  Set<String> get extensions; // 小写、不带点，如 {'epub'}

  /// 文件头嗅探（扩展名不可靠时用）。只看前 [head] 个字节。
  bool sniff(List<int> head);

  /// 在 [bookDir] 里准备引擎要打开的文件，返回其绝对路径。
  /// - 原生格式直接返回 [source] 的路径。
  /// - TXT：识别编码（UTF-8 / UTF-8 BOM / UTF-16 LE/BE / GB18030）→ 切章节 → 生成 book.epub。
  /// 失败抛 [FormatException]（message 写清原因），由导入器转成 [ImportFailure]。
  Future<String> prepare(File source, Directory bookDir);

  /// 加密检测。检测到就返回说明（作为 detail），没有返回 null。
  Future<String?> detectDrm(File source);
}

/// 从文件名猜书名和作者（Z-Library 等命名，见 lib/formats 的测试样本）。
/// 引擎读不出元数据时作为兜底，也用于导入后立即显示。
abstract interface class FileNameParser {
  ({String title, String author}) parse(String fileName);
}

abstract interface class BookImporter {
  /// 逐个导入：去重 → 复制进 `books/<id>/` → 适配 → 读元数据 → 入库（默认书架）。
  /// 每个文件一个结果，一个失败不影响其他；[onProgress] 报告 (已完成, 总数)。
  Future<List<ImportResult>> importFiles(List<String> paths, {void Function(int done, int total)? onProgress});
}
