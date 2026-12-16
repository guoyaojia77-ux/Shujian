// 数据层测试公共脚手架：临时目录 + 真 SQLite + 真仓库。
//
// 所有测试都真的建库、真的执行 SQL，不用内存假仓库，这样路径、外键、事务
// 才测得到。`flutter test` 在宿主机上需要 sqlite3 原生库（sqlite3 3.x 用
// native assets 从源码构建，主控代跑时注意）。

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shujian/contracts/models.dart';
import 'package:shujian/data/database.dart';
import 'package:shujian/data/ids.dart';
import 'package:shujian/data/sqlite_repositories.dart';
import 'package:sqlite3/sqlite3.dart';

class TestDb {
  TestDb(this.dir, this.database, this.repo);

  final Directory dir;
  final AppDatabase database;
  final SqliteRepositories repo;

  void dispose() {
    database.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

TestDb createTestDb() {
  final dir = Directory.systemTemp.createTempSync('shujian_data_test_');
  final database = AppDatabase.open(dir.path);
  return TestDb(dir, database, SqliteRepositories(database));
}

/// 往真仓库里插一本测试书，并在 books/<id>/ 下放一个源文件，
/// 让路径换算和 purge 删文件都有真东西可操作。
Future<Book> insertTestBook(
  TestDb t, {
  String title = '测试书',
  String author = '测试作者',
  String? fileHash,
  String shelfId = kDefaultShelfId,
  int addedAt = 0,
  String? progressCfi,
  double progressFraction = 0,
  String? progressChapter,
}) async {
  final id = newId();
  final dir = Directory(p.join(t.database.dataDir, 'books', id))..createSync(recursive: true);
  final file = File(p.join(dir.path, 'source.epub'))..writeAsBytesSync(const [1, 2, 3]);
  final book = Book(
    id: id,
    title: title,
    author: author,
    format: BookFormat.epub,
    filePath: file.path,
    readerFilePath: file.path,
    fileHash: fileHash ?? 'hash-$id',
    sizeBytes: 3,
    coverPath: null,
    shelfId: shelfId,
    addedAt: addedAt == 0 ? DateTime.now().toUtc().millisecondsSinceEpoch : addedAt,
    progressCfi: progressCfi,
    progressFraction: progressFraction,
    progressChapter: progressChapter,
  );
  await t.repo.insertBook(book);
  return book;
}

/// 把某本书/高亮/便签的 deleted_at 改成 N 天前，用来测 7 天清理。
void backdateDeletedAt(TestDb t, String table, String id, {int daysAgo = 8}) {
  final stamp = DateTime.now().toUtc().millisecondsSinceEpoch - daysAgo * 24 * 3600 * 1000;
  t.database.database.execute('UPDATE $table SET deleted_at = ? WHERE id = ?', [stamp, id]);
}

/// 把某本书所有书签的 deleted_at 改成 N 天前。
void backdateBookmarkDeletedAt(TestDb t, String bookId, {int daysAgo = 8}) {
  final stamp = DateTime.now().toUtc().millisecondsSinceEpoch - daysAgo * 24 * 3600 * 1000;
  t.database.database.execute('UPDATE bookmarks SET deleted_at = ? WHERE book_id = ?', [stamp, bookId]);
}

/// 造一个真实的 v2 库文件：在 v1 结构上补 v2 的列（books.progress_chapter、
/// folders.color/description），并把 user_version 置成 2。**故意不含** v3 的
/// notes.title / notes.marks，用来测「v2 库打开后自动升到 v3」。
///
/// 调用方往返回的连接里插完旧数据后必须 `close()`，再把目录交给 `AppDatabase.open`。
Database createV2Database(String dataDir) {
  final db = createV1Database(dataDir);
  db.execute('ALTER TABLE books ADD COLUMN progress_chapter TEXT');
  db.execute("ALTER TABLE folders ADD COLUMN color TEXT NOT NULL DEFAULT 'gray'");
  db.execute("ALTER TABLE folders ADD COLUMN description TEXT NOT NULL DEFAULT ''");
  db.userVersion = 2;
  return db;
}

/// 造一个真实的 v1 库文件（表结构和索引照 `lib/data/database.dart` 的 `_createV1` 复制，
/// **故意不含** v2/v3 的 progress_chapter / color / description / title / marks 列），
/// 用来测「v1 库打开后逐级升级、旧数据还在」。
///
/// 调用方往返回的连接里插完旧数据后必须 `close()`，再把目录交给 `AppDatabase.open`。
/// 这里带上默认书架和默认文件夹，模拟旧 App 首次打开后的状态。
Database createV1Database(String dataDir) {
  final dir = Directory(dataDir)..createSync(recursive: true);
  final db = sqlite3.open(p.join(dir.path, 'shujian.db'));
  db.execute('PRAGMA foreign_keys = ON');
  db.execute('''
    CREATE TABLE shelves (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )
  ''');
  db.execute('''
    CREATE TABLE books (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      author TEXT NOT NULL DEFAULT '',
      format TEXT NOT NULL,
      file_path TEXT,
      reader_file_path TEXT,
      file_hash TEXT NOT NULL,
      size_bytes INTEGER NOT NULL DEFAULT 0,
      cover_path TEXT,
      shelf_id TEXT NOT NULL REFERENCES shelves(id),
      added_at INTEGER NOT NULL,
      last_opened_at INTEGER,
      progress_cfi TEXT,
      progress_fraction REAL NOT NULL DEFAULT 0,
      deleted_at INTEGER,
      purged INTEGER NOT NULL DEFAULT 0,
      generator_version TEXT
    )
  ''');
  db.execute('''
    CREATE TABLE bookmarks (
      id TEXT PRIMARY KEY,
      book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
      cfi TEXT NOT NULL,
      fraction REAL NOT NULL DEFAULT 0,
      label TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL,
      deleted_at INTEGER
    )
  ''');
  db.execute('''
    CREATE TABLE highlights (
      id TEXT PRIMARY KEY,
      book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
      cfi_range TEXT NOT NULL,
      text TEXT NOT NULL,
      color TEXT NOT NULL,
      style TEXT NOT NULL,
      chapter TEXT NOT NULL DEFAULT '',
      fraction REAL NOT NULL DEFAULT 0,
      hidden INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      deleted_at INTEGER
    )
  ''');
  db.execute('''
    CREATE TABLE folders (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )
  ''');
  db.execute('''
    CREATE TABLE notes (
      id TEXT PRIMARY KEY,
      kind TEXT NOT NULL,
      folder_id TEXT REFERENCES folders(id) ON DELETE SET NULL,
      book_id TEXT REFERENCES books(id) ON DELETE SET NULL,
      highlight_id TEXT REFERENCES highlights(id) ON DELETE SET NULL,
      body TEXT NOT NULL DEFAULT '',
      pinned INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      deleted_at INTEGER
    )
  ''');
  db.execute('''
    CREATE TABLE settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    )
  ''');
  db.execute('CREATE INDEX idx_books_hash ON books(file_hash)');
  db.execute('CREATE INDEX idx_books_shelf ON books(shelf_id, deleted_at)');
  db.execute('CREATE INDEX idx_bookmarks_book ON bookmarks(book_id, deleted_at)');
  db.execute('CREATE INDEX idx_highlights_book ON highlights(book_id, deleted_at)');
  db.execute('CREATE INDEX idx_notes_highlight ON notes(highlight_id)');
  db.execute('CREATE INDEX idx_notes_book ON notes(book_id, kind, deleted_at)');
  db.execute('CREATE INDEX idx_notes_folder ON notes(folder_id, deleted_at)');
  db.execute('CREATE INDEX idx_notes_updated ON notes(deleted_at, pinned, updated_at)');
  db.userVersion = 1;
  db.execute(
    'INSERT INTO shelves(id, name, sort_order, created_at) VALUES(?, ?, 0, ?)',
    [kDefaultShelfId, '默认', 1000],
  );
  db.execute(
    'INSERT INTO folders(id, name, sort_order, created_at) VALUES(?, ?, 0, ?)',
    [kDefaultFolderId, '默认', 1000],
  );
  return db;
}
