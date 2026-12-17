import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/repositories.dart';

import 'test_db.dart';

void main() {
  late TestDb t;

  setUp(() {
    t = createTestDb();
  });

  tearDown(() async {
    await t.repo.close();
    t.dispose();
  });

  test('默认书架排第一，不能删也不能改名', () async {
    final shelves = await t.repo.shelves();
    expect(shelves.first.id, kDefaultShelfId);
    expect(shelves.first.name, '默认');

    await expectLater(t.repo.deleteShelf(kDefaultShelfId), throwsA(isA<DataException>()));
    await expectLater(t.repo.renameShelf(kDefaultShelfId, '新名字'), throwsA(isA<DataException>()));
    expect((await t.repo.shelves()).first.name, '默认');
  });

  test('新建书架去掉首尾空格，空名和重名都抛 DataException', () async {
    final shelf = await t.repo.createShelf('  待读  ');
    expect(shelf.name, '待读');
    expect(shelf.sortOrder, greaterThan(0));

    await expectLater(t.repo.createShelf('待读'), throwsA(isA<DataException>()));
    await expectLater(t.repo.createShelf('   '), throwsA(isA<DataException>()));

    // 大小写不同也算重名（COLLATE NOCASE）。
    await t.repo.createShelf('SciFi');
    await expectLater(t.repo.createShelf('scifi'), throwsA(isA<DataException>()));
  });

  test('重命名书架去空格；重名（含大小写不同）抛错', () async {
    final shelf = await t.repo.createShelf('待读');
    await t.repo.renameShelf(shelf.id, '  在读  ');
    expect((await t.repo.shelves()).firstWhere((s) => s.id == shelf.id).name, '在读');

    await t.repo.createShelf('SciFi');
    await expectLater(t.repo.renameShelf(shelf.id, 'scifi'), throwsA(isA<DataException>()));
    expect((await t.repo.shelves()).firstWhere((s) => s.id == shelf.id).name, '在读');
  });

  test('删除书架后，书架里的书全部回到默认书架', () async {
    final shelf = await t.repo.createShelf('小说');
    final keep = await insertTestBook(t, title: '留下的');
    final moved = await insertTestBook(t, title: '要回来的', shelfId: shelf.id);

    await t.repo.deleteShelf(shelf.id);

    expect((await t.repo.book(moved.id))!.shelfId, kDefaultShelfId);
    expect((await t.repo.book(keep.id))!.shelfId, kDefaultShelfId);
    expect((await t.repo.shelves()).map((s) => s.id), isNot(contains(shelf.id)));
  });

  test('批量移动到不存在的书架会抛错，而且一本都没移动', () async {
    final a = await insertTestBook(t, title: 'A');
    final b = await insertTestBook(t, title: 'B');

    await expectLater(t.repo.moveBooks([a.id, b.id], 'no-such-shelf'), throwsA(isA<DataException>()));
    expect((await t.repo.book(a.id))!.shelfId, kDefaultShelfId);
    expect((await t.repo.book(b.id))!.shelfId, kDefaultShelfId);

    // 目标书架存在、但书单里混了不存在的 id：也是全不动。
    final shelf = await t.repo.createShelf('目标');
    await expectLater(t.repo.moveBooks([a.id, 'missing-book'], shelf.id), throwsA(isA<DataException>()));
    expect((await t.repo.book(a.id))!.shelfId, kDefaultShelfId);

    // 正常批量移动。
    await t.repo.moveBooks([a.id, b.id], shelf.id);
    expect((await t.repo.book(a.id))!.shelfId, shelf.id);
    expect((await t.repo.book(b.id))!.shelfId, shelf.id);
    expect((await t.repo.books(shelfId: shelf.id)).length, 2);
  });

  test('书按最近翻开降序，没读过的按导入时间降序排在后面', () async {
    final older = await insertTestBook(t, title: '先导入', addedAt: 1000);
    final newer = await insertTestBook(t, title: '后导入', addedAt: 2000);

    var list = await t.repo.books();
    expect(list.map((b) => b.id), [newer.id, older.id]);

    await t.repo.saveProgress(older.id, 'epubcfi(/6/2)', 0.4);
    list = await t.repo.books();
    expect(list.first.id, older.id);
    expect(list.first.progressCfi, 'epubcfi(/6/2)');
    expect(list.first.progressFraction, closeTo(0.4, 1e-9));
    expect(list.first.lastOpenedAt, isNotNull);

    await expectLater(t.repo.saveProgress(older.id, 'x', 1.5), throwsA(isA<DataException>()));
  });

  test('saveProgress 存章节名；不传 chapter 不改原值', () async {
    final book = await insertTestBook(t, progressCfi: 'cfi-0', progressFraction: 0.05, progressChapter: '序章');
    var read = (await t.repo.book(book.id))!;
    expect(read.progressChapter, '序章'); // insertBook 也带上这一列
    expect(read.progressCfi, 'cfi-0');
    expect(read.progressFraction, closeTo(0.05, 1e-9));

    await t.repo.saveProgress(book.id, 'cfi-1', 0.1, chapter: '第一章 乡土本色');
    read = (await t.repo.book(book.id))!;
    expect(read.progressCfi, 'cfi-1');
    expect(read.progressFraction, closeTo(0.1, 1e-9));
    expect(read.progressChapter, '第一章 乡土本色');

    // 不传 chapter：cfi/fraction 照写，章节名保持原值。
    await t.repo.saveProgress(book.id, 'cfi-2', 0.2);
    read = (await t.repo.book(book.id))!;
    expect(read.progressCfi, 'cfi-2');
    expect(read.progressFraction, closeTo(0.2, 1e-9));
    expect(read.progressChapter, '第一章 乡土本色');

    await t.repo.saveProgress(book.id, 'cfi-3', 0.3, chapter: '第二章');
    expect((await t.repo.book(book.id))!.progressChapter, '第二章');

    // 空串也是「传了」，照样写进去（界面暂时拿不到章节名时可以为空）。
    await t.repo.saveProgress(book.id, 'cfi-4', 0.4, chapter: '');
    expect((await t.repo.book(book.id))!.progressChapter, '');
  });

  test('bookByHash 不返回软删除的书；restoreBookByHash 恢复它和书签', () async {
    final book = await insertTestBook(t, fileHash: 'same-hash');
    await t.repo.addBookmark(bookId: book.id, cfi: 'cfi-1', fraction: 0.1, label: '第一章');
    await t.repo.deleteBooks([book.id]);

    expect(await t.repo.bookByHash('same-hash'), isNull);
    expect(await t.repo.book(book.id), isNull);
    expect((await t.repo.book(book.id, includeDeleted: true))!.deletedAt, isNotNull);
    expect(await t.repo.bookmarks(book.id), isEmpty);

    final deleted = await t.repo.deletedBookByHash('same-hash');
    expect(deleted, isNotNull);

    final restored = await t.repo.restoreBookByHash(
      'same-hash',
      filePath: book.filePath,
      readerFilePath: book.readerFilePath,
      sizeBytes: book.sizeBytes,
      title: '恢复后的书名',
    );
    expect(restored, isNotNull);
    expect(restored!.id, book.id);
    expect(restored.deletedAt, isNull);
    expect(restored.title, '恢复后的书名');
    expect((await t.repo.bookByHash('same-hash'))!.id, book.id);
    expect((await t.repo.bookmarks(book.id)).length, 1);
  });

  test('deleteBooks 软删书和书签，undo 恢复两边', () async {
    final book = await insertTestBook(t);
    await t.repo.addBookmark(bookId: book.id, cfi: 'cfi', fraction: 0.2, label: '标签');

    final token = await t.repo.deleteBooks([book.id]);
    expect(token.kind, UndoKind.deletedBooks);
    expect(token.count, 1);
    expect(await t.repo.book(book.id), isNull);
    expect(await t.repo.bookmarks(book.id), isEmpty);

    await token.undo();
    expect((await t.repo.book(book.id))!.deletedAt, isNull);
    expect((await t.repo.bookmarks(book.id)).single.cfi, 'cfi');

    // 两次删除各自撤销互不干扰（时间戳单调）。
    final tokenA = await t.repo.deleteBooks([book.id]);
    await tokenA.undo();
    expect(await t.repo.book(book.id), isNotNull);
    await tokenA.undo(); // 重复撤销是幂等的
    expect(await t.repo.book(book.id), isNotNull);
  });

  test('库里的路径是相对路径，读出时拼成绝对路径（P-23）', () async {
    final book = await insertTestBook(t);
    final row = t.database.database.select('SELECT file_path, reader_file_path FROM books WHERE id = ?', [book.id]).first;
    final stored = row['file_path'] as String;
    expect(p.isAbsolute(stored), isFalse);
    expect(stored, startsWith('books/'));
    expect(stored, contains('source.epub'));

    final readBack = await t.repo.book(book.id);
    expect(p.isAbsolute(readBack!.filePath), isTrue);
    expect(readBack.filePath, p.joinAll([t.database.dataDir, ...stored.split('/')]));
  });

  test('书架排序：默认永远 0，其余按给定顺序；重复 id 抛错', () async {
    final a = await t.repo.createShelf('A');
    final b = await t.repo.createShelf('B');
    await t.repo.reorderShelves([b.id, a.id]);
    final shelves = await t.repo.shelves();
    expect(shelves.first.id, kDefaultShelfId);
    expect(shelves[1].id, b.id);
    expect(shelves[2].id, a.id);

    await expectLater(t.repo.reorderShelves([a.id, a.id]), throwsA(isA<DataException>()));
    await expectLater(t.repo.reorderShelves(['no-such']), throwsA(isA<DataException>()));
  });

  test('修改元数据与写入默认书架', () async {
    final book = await insertTestBook(t, title: '旧书名');
    await t.repo.updateBookMetadata(book.id, title: '新书名', author: '新作者');
    final updated = await t.repo.book(book.id);
    expect(updated!.title, '新书名');
    expect(updated.author, '新作者');
    expect(updated.shelfId, kDefaultShelfId);

    await expectLater(
      t.repo.updateBookMetadata('missing', title: 'x'),
      throwsA(isA<DataException>()),
    );
  });
}
