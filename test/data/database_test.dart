import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/repositories.dart';
import 'package:shujian/data/database.dart';
import 'package:shujian/data/sqlite_repositories.dart';
import 'package:sqlite3/sqlite3.dart';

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

  test('首次建库：user_version=4（含附件表），默认书架和默认文件夹各一份，外键与 WAL 已开', () {
    final db = t.database.database;
    expect(db.select('PRAGMA user_version').first['user_version'], kSchemaVersion);
    expect(kSchemaVersion, 4);
    expect(db.select("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'attachments'"), isNotEmpty);
    expect(db.select('PRAGMA foreign_keys').first['foreign_keys'], 1);
    expect((db.select('PRAGMA journal_mode').first['journal_mode'] as String).toLowerCase(), 'wal');

    final shelves = db.select('SELECT id, name, sort_order FROM shelves');
    expect(shelves.length, 1);
    expect(shelves.first['id'], 'default');
    expect(shelves.first['name'], '默认');
    expect(shelves.first['sort_order'], 0);

    final folders = db.select('SELECT id, name, sort_order, color, description FROM folders');
    expect(folders.length, 1);
    expect(folders.first['id'], 'default');
    expect(folders.first['name'], '默认');
    expect(folders.first['color'], 'gray');
    expect(folders.first['description'], '');

    final bookColumns = db.select('PRAGMA table_info(books)').map((row) => row['name']).toSet();
    expect(bookColumns, contains('progress_chapter'));

    final noteColumns = db.select('PRAGMA table_info(notes)').map((row) => row['name']).toSet();
    expect(noteColumns, containsAll(['title', 'marks']));

    final tables = db
        .select("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
        .map((row) => row['name'])
        .toSet();
    expect(tables, containsAll(['shelves', 'books', 'bookmarks', 'highlights', 'folders', 'notes', 'settings']));
  });

  test('重复打开同一数据目录不会重复插入默认行，数据还在', () async {
    await insertTestBook(t, title: '留下来的书');
    final again = AppDatabase.open(t.dir.path);
    try {
      final shelves = again.database.select('SELECT COUNT(*) AS c FROM shelves').first['c'];
      final folders = again.database.select('SELECT COUNT(*) AS c FROM folders').first['c'];
      final books = again.database.select('SELECT COUNT(*) AS c FROM books').first['c'];
      expect(shelves, 1);
      expect(folders, 1);
      expect(books, 1);
    } finally {
      again.close();
    }
  });

  test('数据库文件就在 <dataDir>/shujian.db，路径是绝对路径', () {
    expect(t.database.path, endsWith('shujian.db'));
    expect(t.database.path, contains('shujian_data_test_'));
  });

  test('v1 库打开后逐级升到最新（v4）：加列、给默认值、旧数据还在', () async {
    final dir = Directory.systemTemp.createTempSync('shujian_migrate_test_');
    final Database raw = createV1Database(dir.path);
    try {
      raw.execute(
        'INSERT INTO books(id, title, author, format, file_path, reader_file_path, file_hash, size_bytes, '
        'shelf_id, added_at, progress_cfi, progress_fraction) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'legacy-book',
          '旧书',
          '旧作者',
          'epub',
          'books/legacy/source.epub',
          'books/legacy/source.epub',
          'legacy-hash',
          3,
          kDefaultShelfId,
          5000,
          'epubcfi(/6/2!/4/2)',
          0.42,
        ],
      );
      raw.execute(
        'INSERT INTO folders(id, name, sort_order, created_at) VALUES(?, ?, ?, ?)',
        ['legacy-folder', '旧笔记库', 1, 5000],
      );
      raw.execute(
        'INSERT INTO notes(id, kind, folder_id, body, pinned, created_at, updated_at) VALUES(?, ?, ?, ?, 0, ?, ?)',
        ['legacy-note', 'sticky', 'legacy-folder', '旧便签', 5000, 5000],
      );
      raw.execute('INSERT INTO settings(key, value) VALUES(?, ?)', ['font', '宋体']);
    } finally {
      raw.close();
    }

    final db = AppDatabase.open(dir.path);
    final repo = SqliteRepositories(db);
    try {
      expect(db.database.userVersion, kSchemaVersion);
      expect(db.database.userVersion, 4);
      expect(db.database.select("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'attachments'"), isNotEmpty);

      final bookColumns = db.database.select('PRAGMA table_info(books)').map((row) => row['name']).toSet();
      expect(bookColumns, contains('progress_chapter'));
      final folderColumns = db.database.select('PRAGMA table_info(folders)').map((row) => row['name']).toSet();
      expect(folderColumns, containsAll(['color', 'description']));
      final noteColumns = db.database.select('PRAGMA table_info(notes)').map((row) => row['name']).toSet();
      expect(noteColumns, containsAll(['title', 'marks']));

      // 旧行没有丢：书、进度、文件夹、便签、设置都读得出来。
      final legacyBook = await repo.book('legacy-book');
      expect(legacyBook, isNotNull);
      final oldBook = legacyBook!;
      expect(oldBook.title, '旧书');
      expect(oldBook.author, '旧作者');
      expect(oldBook.progressCfi, 'epubcfi(/6/2!/4/2)');
      expect(oldBook.progressFraction, closeTo(0.42, 1e-9));
      expect(oldBook.progressChapter, isNull); // 旧书没有章节名

      final legacyFolder = (await repo.folders()).firstWhere((folder) => folder.id == 'legacy-folder');
      expect(legacyFolder.name, '旧笔记库');
      expect(legacyFolder.color, FolderColor.gray); // 迁移默认值
      expect(legacyFolder.description, '');

      final legacyNotes = await repo.notes(const NoteQuery(folderId: 'legacy-folder'));
      expect(legacyNotes.single.note.body, '旧便签');
      expect(legacyNotes.single.note.title, ''); // 迁移默认值
      expect(legacyNotes.single.note.marks, isEmpty); // 迁移默认值
      expect(await repo.get('font'), '宋体');

      // 升级后的库可以正常写新列。
      await repo.saveProgress('legacy-book', 'epubcfi(/6/8!/4/2)', 0.5, chapter: '第三章');
      final updated = await repo.book('legacy-book');
      expect(updated, isNotNull);
      final updatedBook = updated!;
      expect(updatedBook.progressCfi, 'epubcfi(/6/8!/4/2)');
      expect(updatedBook.progressChapter, '第三章');
    } finally {
      await repo.close();
      db.close();
      dir.deleteSync(recursive: true);
    }
  });

  test('v2 库打开后逐级升到最新（v4）：加 title/marks 列，旧便签拿到空标题和空样式', () async {
    final dir = Directory.systemTemp.createTempSync('shujian_migrate_v2_test_');
    final raw = createV2Database(dir.path);
    try {
      raw.execute(
        'INSERT INTO notes(id, kind, folder_id, body, pinned, created_at, updated_at) VALUES(?, ?, ?, ?, 0, ?, ?)',
        ['legacy-note-v2', 'sticky', kDefaultFolderId, 'v2 的旧便签', 6000, 6000],
      );
    } finally {
      raw.close();
    }

    final db = AppDatabase.open(dir.path);
    final repo = SqliteRepositories(db);
    try {
      expect(db.database.userVersion, kSchemaVersion);
      expect(db.database.userVersion, 4);
      expect(db.database.select("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'attachments'"), isNotEmpty);

      final noteColumns = db.database.select('PRAGMA table_info(notes)').map((row) => row['name']).toSet();
      expect(noteColumns, containsAll(['title', 'marks']));

      final row = db.database
          .select('SELECT title, marks FROM notes WHERE id = ?', ['legacy-note-v2']).first;
      expect(row['title'], '');
      expect(row['marks'], '[]');

      final legacy = (await repo.note('legacy-note-v2'))!;
      expect(legacy.note.title, '');
      expect(legacy.note.marks, isEmpty);

      // 升级后的库可以正常写新列。
      await repo.updateNote('legacy-note-v2', title: '升级后写的标题');
      expect((await repo.note('legacy-note-v2'))!.note.title, '升级后写的标题');
    } finally {
      await repo.close();
      db.close();
      dir.deleteSync(recursive: true);
    }
  });

  test('新建库与 v2 升级库的 notes 表结构完全一致', () {
    final dir = Directory.systemTemp.createTempSync('shujian_migrate_schema_test_');
    final raw = createV2Database(dir.path);
    raw.close();
    final upgraded = AppDatabase.open(dir.path);
    try {
      List<String> columns(Database db) => db
          .select('PRAGMA table_info(notes)')
          .map((row) => '${row['cid']}:${row['name']}:${row['type']}:'
              '${row['notnull']}:${row['dflt_value']}:${row['pk']}')
          .toList(growable: false);
      expect(columns(upgraded.database), columns(t.database.database));
    } finally {
      upgraded.close();
      dir.deleteSync(recursive: true);
    }
  });
}
