import 'dart:io';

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

  test('settings 读写与覆盖，存在同一个 SQLite 文件里', () async {
    expect(await t.repo.get('reader.fontSize'), isNull);
    await t.repo.set('reader.fontSize', '18');
    expect(await t.repo.get('reader.fontSize'), '18');
    await t.repo.set('reader.fontSize', '20');
    expect(await t.repo.get('reader.fontSize'), '20');
    expect(t.database.database.select('SELECT COUNT(*) AS c FROM settings').first['c'], 1);

    final events = <Set<String>>[];
    final sub = t.repo.changes.listen(events.add);
    addTearDown(sub.cancel);
    await t.repo.set('library.view', 'grid');
    await Future<void>.delayed(Duration.zero);
    expect(events, isNotEmpty);
    expect(events.last, contains('settings'));
  });

  test('purgeDeleted 只物理删除超过 7 天的软删除便签和高亮，新的不删', () async {
    final book = await insertTestBook(t);
    final (oldHighlight, oldNote) = await t.repo.createHighlight(
      bookId: book.id,
      cfiRange: 'cfi-old',
      text: '旧的',
      color: HighlightColor.yellow,
      style: HighlightStyle.highlight,
      chapter: '一',
      fraction: 0.1,
    );
    await t.repo.deleteHighlight(oldHighlight.id);
    backdateDeletedAt(t, 'highlights', oldHighlight.id);
    backdateDeletedAt(t, 'notes', oldNote.id);

    final (newHighlight, newNote) = await t.repo.createHighlight(
      bookId: book.id,
      cfiRange: 'cfi-new',
      text: '新的',
      color: HighlightColor.blue,
      style: HighlightStyle.highlight,
      chapter: '二',
      fraction: 0.2,
    );
    await t.repo.deleteHighlight(newHighlight.id);

    final cleaned = await t.repo.purgeDeleted();
    expect(cleaned, greaterThanOrEqualTo(2));

    expect(await t.repo.highlight(oldHighlight.id, includeDeleted: true), isNull);
    expect(await t.repo.note(oldNote.id), isNull);
    expect(t.database.database.select('SELECT COUNT(*) AS c FROM notes WHERE id = ?', [oldNote.id]).first['c'], 0);

    // 新删的还在（软删除状态），等 7 天后再清。
    expect(await t.repo.highlight(newHighlight.id, includeDeleted: true), isNotNull);
    expect(await t.repo.note(newNote.id), isNull);
    expect(
      (await t.repo.highlight(newHighlight.id, includeDeleted: true))!.deletedAt,
      isNotNull,
    );
  });

  test('purgeDeleted 清理 7 天前删的书：删文件、标记 purged、保留书名与书摘', () async {
    final book = await insertTestBook(t, title: '清理目标');
    await t.repo.createHighlight(
      bookId: book.id,
      cfiRange: 'cfi',
      text: '书摘原文',
      color: HighlightColor.pink,
      style: HighlightStyle.highlight,
      chapter: '一章',
      fraction: 0.5,
    );
    await t.repo.addBookmark(bookId: book.id, cfi: 'bm', fraction: 0.5, label: '书签');
    await t.repo.deleteBooks([book.id]);
    backdateDeletedAt(t, 'books', book.id);
    backdateBookmarkDeletedAt(t, book.id);

    final bookDir = Directory(p.join(t.database.dataDir, 'books', book.id));
    expect(bookDir.existsSync(), isTrue);

    final cleaned = await t.repo.purgeDeleted();
    expect(cleaned, greaterThan(0));

    expect(bookDir.existsSync(), isFalse, reason: 'purge 要删掉 books/<id>/ 整个目录');
    final row = t.database.database.select(
      'SELECT title, purged, file_path, reader_file_path, cover_path, deleted_at FROM books WHERE id = ?',
      [book.id],
    ).first;
    expect(row['title'], '清理目标');
    expect(row['purged'], 1);
    expect(row['file_path'], isNull);
    expect(row['reader_file_path'], isNull);
    expect(row['cover_path'], isNull);
    expect(row['deleted_at'], isNotNull);

    // 书摘便签还能显示书名。
    final summaries = await t.repo.notes(const NoteQuery(kind: NoteKind.excerpt));
    expect(summaries.length, 1);
    expect(summaries.single.bookTitle, '清理目标');
    expect(summaries.single.bookDeleted, isTrue);
    expect(summaries.single.highlight!.text, '书摘原文');

    // 已 purged 的行不会被重复清理（再跑一次计数为 0）。
    expect(await t.repo.purgeDeleted(), 0);
  });

  test('purgeDeleted 默认不碰 7 天内删的书', () async {
    final book = await insertTestBook(t);
    await t.repo.deleteBooks([book.id]);
    await t.repo.purgeDeleted();
    expect(Directory(p.join(t.database.dataDir, 'books', book.id)).existsSync(), isTrue);
    final row = t.database.database.select('SELECT purged FROM books WHERE id = ?', [book.id]).first;
    expect(row['purged'], 0);
  });
}
