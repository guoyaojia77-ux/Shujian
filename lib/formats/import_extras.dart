// 书笺 · 导入器需要的两个「契约外」能力。
//
// 它们不属于 lib/contracts 的接口，是实现层（lib/data/SqliteRepositories）额外提供的：
// - P-26：导入时命中一本软删除的同哈希书，要恢复它（连同书签），而不是新建一本；
// - P-22：TXT 生成的 EPUB 要记下 generator 版本，换切章规则时只对新导入生效。
//
// 导入器通过构造注入拿到实现；不把 lib/data 的具体类写进 lib/formats 的签名里。

import '../contracts/models.dart';

abstract interface class BookImportExtras {
  /// 按哈希找一本软删除的书（没有返回 null）。
  Future<Book?> deletedBookByHash(String fileHash);

  /// 恢复软删除的书：换成本次导入复制好的文件路径，清掉 deletedAt，
  /// 同时恢复这本书被一起软删除的书签。没有可恢复的返回 null。
  Future<Book?> restoreBookByHash(
    String fileHash, {
    required String filePath,
    required String readerFilePath,
    required int sizeBytes,
    String? coverPath,
    String? title,
    String? author,
    String? generatorVersion,
  });

  /// 记录生成物版本（非 TXT 传 null 表示不记）。
  Future<void> setGeneratorVersion(String bookId, String? version);
}
