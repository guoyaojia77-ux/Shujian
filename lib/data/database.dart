// 书笺 · SQLite 数据库（v4）。
//
// 设计要点：
// - 一个文件：<dataDir>/shujian.db；打开时开外键、开 WAL。
// - 迁移只看 PRAGMA user_version。v0 → v1 建全部表，v1 → v2 加
//   books.progress_chapter、folders.color/description，v2 → v3 加 notes.title/marks，
//   v3 → v4 加 attachments 表（便签附件）；
//   升级一律只 ALTER TABLE 加列，旧数据原样保留，不重建库；
//   比当前版本新的库直接报错，不猜、不降级，避免把新版数据写坏。
// - 首次建库插入默认书架 default「默认」和默认便签文件夹 default「默认」。
// - 表结构里的路径列（books.file_path / reader_file_path / cover_path）存的是
//   相对 dataDir 的 POSIX 风格路径（P-23），绝对路径由仓库层拼。

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../contracts/models.dart';
import '../contracts/repositories.dart';

/// 当前 schema 版本。
const int kSchemaVersion = 4;

/// 打开/持有 shujian.db 的连接。
class AppDatabase {
  AppDatabase._(this.database, this.dataDir);

  /// sqlite3 原生连接。仓库层和测试可以直接用它做查询/核对。
  final Database database;

  /// 数据根目录的绝对路径（已规范化）。
  final String dataDir;

  /// 数据库文件路径。
  String get path => p.join(dataDir, 'shujian.db');

  /// 打开（必要时创建）数据库。同步完成：sqlite3 的 Dart API 本身是同步的。
  static AppDatabase open(String dataDir) {
    final dir = p.normalize(p.absolute(dataDir));
    Directory(dir).createSync(recursive: true);
    final file = p.join(dir, 'shujian.db');
    final db = sqlite3.open(file);
    try {
      // 外键必须逐连接打开，且要在事务外设置。
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA journal_mode = WAL');

      final version = db.userVersion;
      if (version > kSchemaVersion) {
        throw DataException(
          'open',
          '数据库 $file 的 user_version=$version，高于当前支持的 $kSchemaVersion；'
          '这个库是更新版本的 App 写的，拒绝降级打开',
        );
      }
      if (version < kSchemaVersion) {
        _migrate(db, version);
      }
      _insertDefaults(db);
    } catch (_) {
      db.close();
      rethrow;
    }
    return AppDatabase._(db, dir);
  }

  static void _migrate(Database db, int from) {
    db.execute('BEGIN IMMEDIATE');
    try {
      if (from < 1) _createV1(db);
      if (from < 2) _upgradeV1ToV2(db);
      if (from < 3) _upgradeV2ToV3(db);
      if (from < 4) _upgradeV3ToV4(db);
      db.userVersion = kSchemaVersion;
      db.execute('COMMIT');
    } catch (e) {
      _rollbackQuietly(db);
      throw DataException('migrate', '从 v$from 迁移到 v$kSchemaVersion 失败：$e');
    }
  }

  /// v1 → v2：只加列，不重建表、不删数据。
  /// - books.progress_chapter：读到哪一章（旧书为 NULL，界面按「不知道章节」处理）；
  /// - folders.color：FolderColor 的 name，旧文件夹一律 gray（契约默认值）；
  /// - folders.description：一句话描述，旧文件夹为空串。
  static void _upgradeV1ToV2(Database db) {
    db.execute('ALTER TABLE books ADD COLUMN progress_chapter TEXT');
    db.execute("ALTER TABLE folders ADD COLUMN color TEXT NOT NULL DEFAULT 'gray'");
    db.execute("ALTER TABLE folders ADD COLUMN description TEXT NOT NULL DEFAULT ''");
  }

  /// v2 → v3：只加列，不重建表、不删数据。
  /// - notes.title：用户自己写的标题，旧便签为空串（界面退回用正文第一行）；
  /// - notes.marks：正文样式区间（NoteText 的 JSON 数组），旧便签为空数组 `[]`。
  static void _upgradeV2ToV3(Database db) {
    db.execute("ALTER TABLE notes ADD COLUMN title TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE notes ADD COLUMN marks TEXT NOT NULL DEFAULT '[]'");
  }

  /// v3 → v4：新建 attachments 表，不动旧表。
  /// file_path 是相对 dataDir 的 POSIX 路径（和书一样，P-23）；表格这类没有文件的附件为 NULL。
  static void _upgradeV3ToV4(Database db) {
    db.execute('''
      CREATE TABLE attachments (
        id TEXT PRIMARY KEY,
        note_id TEXT NOT NULL REFERENCES notes(id),
        kind TEXT NOT NULL,
        name TEXT NOT NULL DEFAULT '',
        mime TEXT NOT NULL DEFAULT '',
        file_path TEXT,
        size_bytes INTEGER NOT NULL DEFAULT 0,
        width INTEGER,
        height INTEGER,
        data TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    db.execute('CREATE INDEX idx_attachments_note ON attachments(note_id)');
  }

  /// v1 的完整表结构。新库也先走这一步，再由 [_upgradeV1ToV2]、[_upgradeV2ToV3]
  /// 逐级升到当前版本，保证「新建库」和「从旧版本升级」落到同一份 schema；
  /// 这里不要直接写 v2/v3 的列。
  static void _createV1(Database db) {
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

    // 常用查询的索引。列表默认都不返回软删除行，因此 deleted_at 一起进索引。
    db.execute('CREATE INDEX idx_books_hash ON books(file_hash)');
    db.execute('CREATE INDEX idx_books_shelf ON books(shelf_id, deleted_at)');
    db.execute('CREATE INDEX idx_bookmarks_book ON bookmarks(book_id, deleted_at)');
    db.execute('CREATE INDEX idx_highlights_book ON highlights(book_id, deleted_at)');
    db.execute('CREATE INDEX idx_notes_highlight ON notes(highlight_id)');
    db.execute('CREATE INDEX idx_notes_book ON notes(book_id, kind, deleted_at)');
    db.execute('CREATE INDEX idx_notes_folder ON notes(folder_id, deleted_at)');
    db.execute('CREATE INDEX idx_notes_updated ON notes(deleted_at, pinned, updated_at)');
  }

  /// 默认书架/文件夹固定存在。用 INSERT OR IGNORE 保证重复打开不会重复插入，
  /// 也保证老库补上默认行。
  static void _insertDefaults(Database db) {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    db.execute(
      'INSERT OR IGNORE INTO shelves(id, name, sort_order, created_at) VALUES(?, ?, 0, ?)',
      [kDefaultShelfId, kSeededDefaultName, now],
    );
    db.execute(
      'INSERT OR IGNORE INTO folders(id, name, sort_order, created_at) VALUES(?, ?, 0, ?)',
      [kDefaultFolderId, kSeededDefaultName, now],
    );
  }

  static void _rollbackQuietly(Database db) {
    try {
      db.execute('ROLLBACK');
    } catch (_) {
      // 事务可能已经被 SQLite 自动回滚（例如磁盘错误），这里只做兜底。
      // 原始异常会在调用方原样抛出。
    }
  }

  /// 关闭连接。测试和 App 退出时调用。
  void close() => database.close();
}
