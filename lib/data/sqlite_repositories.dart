// 书笺 · 数据层：契约实现。
//
// 一个类同时实现 LibraryRepository / AnnotationRepository / NotesRepository /
// SettingsStore / Maintenance，共用同一个数据库连接和同一个 changes 广播。
//
// 规矩（对应契约注释）：
// - 每个写操作一个事务，出错回滚并抛 DataException(op, 原始信息)。
// - 提交后往 changes 里发本次动过的表名。
// - 删除一律软删除（deletedAt = 本次操作的时间戳），UndoToken 按这个时间戳精确恢复；
//   时间戳在本进程内单调递增，避免同一毫秒的两次删除互相干扰。
// - 库里的路径是相对 dataDir 的 POSIX 风格路径（P-23），读出时拼绝对路径。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../contracts/models.dart';
import '../contracts/repositories.dart';
import '../formats/import_extras.dart';
import 'database.dart';
import 'ids.dart';

/// SQLite 仓库。线程模型：Dart 单 isolate + sqlite3 同步 API，所有写操作串行。
class SqliteRepositories
    implements LibraryRepository, AnnotationRepository, NotesRepository, SettingsStore, Maintenance, BookImportExtras {
  SqliteRepositories(this._db);

  final AppDatabase _db;
  final StreamController<Set<String>> _changes = StreamController<Set<String>>.broadcast();

  /// 本进程内单调递增的时间戳，用来给软删除打唯一标记。
  int _lastStamp = 0;

  Database get _raw => _db.database;
  String get dataDir => _db.dataDir;

  @override
  Stream<Set<String>> get changes => _changes.stream;

  /// 关闭 changes 广播（数据库连接由 AppDatabase 关闭）。
  Future<void> close() async {
    await _changes.close();
  }

  // ───────────────────────────── 基础设施 ─────────────────────────────

  int _touch() {
    var now = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (now <= _lastStamp) now = _lastStamp + 1;
    _lastStamp = now;
    return now;
  }

  void _emit(Set<String> tables) {
    if (!_changes.isClosed) _changes.add(Set<String>.unmodifiable(tables));
  }

  T _read<T>(String op, T Function() body) {
    try {
      return body();
    } on DataException {
      rethrow;
    } catch (e) {
      throw DataException(op, e.toString());
    }
  }

  T _write<T>(String op, Set<String> tables, T Function() body) {
    try {
      _raw.execute('BEGIN IMMEDIATE');
    } catch (e) {
      throw DataException(op, e.toString());
    }
    final T result;
    try {
      result = body();
      _raw.execute('COMMIT');
    } catch (e) {
      _rollbackQuietly();
      if (e is DataException) rethrow;
      throw DataException(op, e.toString());
    }
    _emit(tables);
    return result;
  }

  /// 不返回值的写事务。单独一份是为了避免 `T = void` 时把 void 结果当值用。
  void _writeVoid(String op, Set<String> tables, void Function() body) {
    try {
      _raw.execute('BEGIN IMMEDIATE');
    } catch (e) {
      throw DataException(op, e.toString());
    }
    try {
      body();
      _raw.execute('COMMIT');
    } catch (e) {
      _rollbackQuietly();
      if (e is DataException) rethrow;
      throw DataException(op, e.toString());
    }
    _emit(tables);
  }

  void _rollbackQuietly() {
    try {
      _raw.execute('ROLLBACK');
    } catch (_) {
      // 可能已被 SQLite 自动回滚；原始异常由调用方抛出，这里不覆盖。
    }
  }

  // ───────────────────────────── 路径（P-23） ─────────────────────────────

  /// 绝对路径 → 库里存的相对路径。不在 dataDir 下的路径原样保留（仍能读回），
  /// 但要清楚这不是契约预期的用法。
  String _relativePath(String absolute) {
    if (absolute.isEmpty) return '';
    final normalized = p.normalize(p.absolute(absolute));
    if (p.equals(normalized, dataDir)) return '';
    if (p.isWithin(dataDir, normalized)) {
      return p.split(p.relative(normalized, from: dataDir)).join('/');
    }
    return normalized;
  }

  String _absolutePath(String stored) {
    if (stored.isEmpty) return '';
    if (p.isAbsolute(stored)) return p.normalize(stored);
    return p.joinAll([dataDir, ...stored.split('/')]);
  }

  String? _relativePathOrNull(String? absolute) => absolute == null ? null : _relativePath(absolute);

  String? _absolutePathOrNull(Object? stored) {
    if (stored is! String || stored.isEmpty) return null;
    return _absolutePath(stored);
  }

  // ───────────────────────────── 行映射 ─────────────────────────────

  T _enumByName<T extends Enum>(List<T> values, String name, String op, String column) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    throw DataException(op, '列 $column 的值 "$name" 不是已知的 ${values.first.runtimeType}');
  }

  Shelf _shelfFromRow(Row row) => Shelf(
        id: row['id'] as String,
        name: row['name'] as String,
        sortOrder: row['sort_order'] as int,
        createdAt: row['created_at'] as int,
      );

  Folder _folderFromRow(Row row) => Folder(
        id: row['id'] as String,
        name: row['name'] as String,
        color: _enumByName(FolderColor.values, row['color'] as String, 'folders', 'color'),
        description: row['description'] as String,
        sortOrder: row['sort_order'] as int,
        createdAt: row['created_at'] as int,
      );

  Book _bookFromRow(Row row) => Book(
        id: row['id'] as String,
        title: row['title'] as String,
        author: row['author'] as String,
        format: _enumByName(BookFormat.values, row['format'] as String, 'books', 'format'),
        filePath: _absolutePath((row['file_path'] as String?) ?? ''),
        readerFilePath: _absolutePath((row['reader_file_path'] as String?) ?? ''),
        fileHash: row['file_hash'] as String,
        sizeBytes: row['size_bytes'] as int,
        coverPath: _absolutePathOrNull(row['cover_path']),
        shelfId: row['shelf_id'] as String,
        addedAt: row['added_at'] as int,
        lastOpenedAt: row['last_opened_at'] as int?,
        progressCfi: row['progress_cfi'] as String?,
        progressFraction: ((row['progress_fraction'] as num?) ?? 0).toDouble(),
        progressChapter: row['progress_chapter'] as String?,
        deletedAt: row['deleted_at'] as int?,
      );

  Bookmark _bookmarkFromRow(Row row) => Bookmark(
        id: row['id'] as String,
        bookId: row['book_id'] as String,
        cfi: row['cfi'] as String,
        fraction: ((row['fraction'] as num?) ?? 0).toDouble(),
        label: row['label'] as String,
        createdAt: row['created_at'] as int,
      );

  Highlight _highlightFromRow(Row row, String op) => Highlight(
        id: row['id'] as String,
        bookId: row['book_id'] as String,
        cfiRange: row['cfi_range'] as String,
        text: row['text'] as String,
        color: _enumByName(HighlightColor.values, row['color'] as String, op, 'color'),
        style: _enumByName(HighlightStyle.values, row['style'] as String, op, 'style'),
        chapter: row['chapter'] as String,
        fraction: ((row['fraction'] as num?) ?? 0).toDouble(),
        hidden: ((row['hidden'] as int?) ?? 0) != 0,
        createdAt: row['created_at'] as int,
        updatedAt: row['updated_at'] as int,
        deletedAt: row['deleted_at'] as int?,
      );

  Note _noteFromRow(Row row) => Note(
        id: row['id'] as String,
        kind: _enumByName(NoteKind.values, row['kind'] as String, 'notes', 'kind'),
        folderId: row['folder_id'] as String?,
        bookId: row['book_id'] as String?,
        highlightId: row['highlight_id'] as String?,
        body: row['body'] as String,
        title: row['title'] as String,
        marks: _decodeMarks(row['id'] as String, row['marks']),
        pinned: ((row['pinned'] as int?) ?? 0) != 0,
        createdAt: row['created_at'] as int,
        updatedAt: row['updated_at'] as int,
        deletedAt: row['deleted_at'] as int?,
      );

  /// 解 marks 列。看不懂的单条由 [NoteText.decode] 丢掉；
  /// JSON 整体坏了（解析/类型转换抛异常）不吞，包成带便签 id 的 DataException 抛出。
  static List<NoteMark> _decodeMarks(String noteId, Object? stored) {
    try {
      return NoteText.decode(stored as String?, (json) => jsonDecode(json) as List<dynamic>);
    } catch (e) {
      throw DataException('notes', '便签 $noteId 的 marks 解析失败：$e');
    }
  }

  static String _encodeMarks(List<NoteMark> marks) => jsonEncode(NoteText.encode(marks));

  // ───────────────────────────── 书架 ─────────────────────────────

  @override
  Future<List<Shelf>> shelves() async => _read('shelves', () {
        final rows = _raw.select(
          "SELECT * FROM shelves ORDER BY CASE WHEN id = '$kDefaultShelfId' THEN 0 ELSE 1 END, sort_order, created_at, name",
        );
        return rows.map(_shelfFromRow).toList(growable: false);
      });

  @override
  Future<Shelf> createShelf(String name) async => _write('createShelf', {Tables.shelves}, () {
        final trimmed = name.trim();
        if (trimmed.isEmpty) {
          throw DataException('createShelf', '书架名不能为空');
        }
        _ensureShelfNameFree('createShelf', trimmed, null);
        final now = _touch();
        final id = newId();
        final nextOrder = _nextShelfOrder();
        _raw.execute(
          'INSERT INTO shelves(id, name, sort_order, created_at) VALUES(?, ?, ?, ?)',
          [id, trimmed, nextOrder, now],
        );
        return Shelf(id: id, name: trimmed, sortOrder: nextOrder, createdAt: now);
      });

  @override
  Future<void> renameShelf(String id, String name) async => _writeVoid('renameShelf', {Tables.shelves}, () {
        if (id == kDefaultShelfId) {
          throw DataException('renameShelf', '默认书架不能改名');
        }
        final trimmed = name.trim();
        if (trimmed.isEmpty) {
          throw DataException('renameShelf', '书架名不能为空');
        }
        _requireShelf(id, 'renameShelf');
        _ensureShelfNameFree('renameShelf', trimmed, id);
        _raw.execute('UPDATE shelves SET name = ? WHERE id = ?', [trimmed, id]);
      });

  @override
  Future<void> deleteShelf(String id) async => _writeVoid('deleteShelf', {Tables.shelves, Tables.books}, () {
        if (id == kDefaultShelfId) {
          throw DataException('deleteShelf', '默认书架不能删除');
        }
        _requireShelf(id, 'deleteShelf');
        // 先移书（包括软删除的书）再删书架，外键才不会拦。
        _raw.execute('UPDATE books SET shelf_id = ? WHERE shelf_id = ?', [kDefaultShelfId, id]);
        _raw.execute('DELETE FROM shelves WHERE id = ?', [id]);
      });

  @override
  Future<void> reorderShelves(List<String> orderedIds) async => _writeVoid('reorderShelves', {Tables.shelves}, () {
        final ids = <String>[];
        for (final id in orderedIds) {
          if (id == kDefaultShelfId) continue; // 默认书架固定 0，不参与排序
          if (ids.contains(id)) {
            throw DataException('reorderShelves', '排序列表里有重复的书架 id：$id');
          }
          _requireShelf(id, 'reorderShelves');
          ids.add(id);
        }
        for (var i = 0; i < ids.length; i++) {
          _raw.execute('UPDATE shelves SET sort_order = ? WHERE id = ?', [i + 1, ids[i]]);
        }
        _raw.execute('UPDATE shelves SET sort_order = 0 WHERE id = ?', [kDefaultShelfId]);
      });

  int _nextShelfOrder() {
    final row = _raw.select('SELECT COALESCE(MAX(sort_order), 0) AS m FROM shelves').first;
    return (row['m'] as int) + 1;
  }

  void _requireShelf(String id, String op) {
    final rows = _raw.select('SELECT id FROM shelves WHERE id = ?', [id]);
    if (rows.isEmpty) throw DataException(op, '书架不存在：$id');
  }

  void _ensureShelfNameFree(String op, String name, String? exceptId) {
    final rows = exceptId == null
        ? _raw.select('SELECT id FROM shelves WHERE name = ? COLLATE NOCASE', [name])
        : _raw.select('SELECT id FROM shelves WHERE name = ? COLLATE NOCASE AND id <> ?', [name, exceptId]);
    if (rows.isNotEmpty) {
      throw DataException(op, '已经有同名书架「$name」');
    }
  }

  // ───────────────────────────── 书 ─────────────────────────────

  @override
  Future<List<Book>> books({String? shelfId}) async => _read('books', () {
        final where = StringBuffer('deleted_at IS NULL');
        final params = <Object?>[];
        if (shelfId != null) {
          where.write(' AND shelf_id = ?');
          params.add(shelfId);
        }
        final rows = _raw.select(
          'SELECT * FROM books WHERE $where '
          'ORDER BY (last_opened_at IS NULL), last_opened_at DESC, added_at DESC, title',
          params,
        );
        return rows.map(_bookFromRow).toList(growable: false);
      });

  @override
  Future<Book?> book(String id, {bool includeDeleted = false}) async => _read('book', () {
        final rows = _raw.select(
          includeDeleted ? 'SELECT * FROM books WHERE id = ?' : 'SELECT * FROM books WHERE id = ? AND deleted_at IS NULL',
          [id],
        );
        return rows.isEmpty ? null : _bookFromRow(rows.first);
      });

  @override
  Future<Book?> bookByHash(String fileHash) async => _read('bookByHash', () {
        final rows = _raw.select(
          'SELECT * FROM books WHERE file_hash = ? AND deleted_at IS NULL ORDER BY added_at LIMIT 1',
          [fileHash],
        );
        return rows.isEmpty ? null : _bookFromRow(rows.first);
      });

  @override
  Future<Book?> deletedBookByHash(String fileHash) async => _read('deletedBookByHash', () {
        final rows = _raw.select(
          'SELECT * FROM books WHERE file_hash = ? AND deleted_at IS NOT NULL ORDER BY deleted_at DESC LIMIT 1',
          [fileHash],
        );
        return rows.isEmpty ? null : _bookFromRow(rows.first);
      });

  @override
  Future<void> insertBook(Book book) async => _writeVoid('insertBook', {Tables.books}, () {
        _requireShelf(book.shelfId, 'insertBook');
        _raw.execute(
          'INSERT INTO books(id, title, author, format, file_path, reader_file_path, file_hash, size_bytes, '
          'cover_path, shelf_id, added_at, last_opened_at, progress_cfi, progress_fraction, progress_chapter, '
          'deleted_at, purged, generator_version) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, NULL)',
          [
            book.id,
            book.title,
            book.author,
            book.format.name,
            _relativePath(book.filePath),
            _relativePath(book.readerFilePath),
            book.fileHash,
            book.sizeBytes,
            _relativePathOrNull(book.coverPath),
            book.shelfId,
            book.addedAt,
            book.lastOpenedAt,
            book.progressCfi,
            book.progressFraction,
            book.progressChapter,
            book.deletedAt,
          ],
        );
      });

  @override
  Future<void> updateBookMetadata(String id, {String? title, String? author, String? coverPath}) async =>
      _writeVoid('updateBookMetadata', {Tables.books}, () {
        _requireLiveBook(id, 'updateBookMetadata');
        final sets = <String>[];
        final params = <Object?>[];
        if (title != null) {
          sets.add('title = ?');
          params.add(title);
        }
        if (author != null) {
          sets.add('author = ?');
          params.add(author);
        }
        if (coverPath != null) {
          sets.add('cover_path = ?');
          params.add(_relativePath(coverPath));
        }
        if (sets.isEmpty) return;
        params.add(id);
        _raw.execute('UPDATE books SET ${sets.join(', ')} WHERE id = ?', params);
      });

  @override
  Future<void> moveBooks(List<String> bookIds, String shelfId) async => _writeVoid('moveBooks', {Tables.books}, () {
        _requireShelf(shelfId, 'moveBooks');
        final ids = bookIds.toSet().toList(growable: false);
        if (ids.isEmpty) return;
        for (final id in ids) {
          _requireLiveBook(id, 'moveBooks');
        }
        // 先全部校验再统一改：任何一本不存在就一本都不动。
        for (final id in ids) {
          _raw.execute('UPDATE books SET shelf_id = ? WHERE id = ?', [shelfId, id]);
        }
      });

  @override
  Future<void> saveProgress(String bookId, String cfi, double fraction, {String? chapter}) async =>
      _writeVoid('saveProgress', {Tables.books}, () {
        if (fraction.isNaN || fraction < 0 || fraction > 1) {
          throw DataException('saveProgress', 'fraction 必须在 0.0–1.0 之间，收到 $fraction');
        }
        _requireLiveBook(bookId, 'saveProgress');
        final sets = <String>['progress_cfi = ?', 'progress_fraction = ?', 'last_opened_at = ?'];
        final params = <Object?>[cfi, fraction, _touch()];
        // 不传 chapter 就不碰原值（契约：只改传了的字段）。
        if (chapter != null) {
          sets.add('progress_chapter = ?');
          params.add(chapter);
        }
        params.add(bookId);
        _raw.execute('UPDATE books SET ${sets.join(', ')} WHERE id = ?', params);
      });

  @override
  Future<UndoToken> deleteBooks(List<String> bookIds) async {
    final stamp = _touch();
    final ids = bookIds.toSet().toList(growable: false);
    final deleted = <String>[];
    final result = _write('deleteBooks', {Tables.books, Tables.bookmarks}, () {
      for (final id in ids) {
        _raw.execute('UPDATE books SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL', [stamp, id]);
        if (_raw.updatedRows > 0) deleted.add(id);
        _raw.execute('UPDATE bookmarks SET deleted_at = ? WHERE book_id = ? AND deleted_at IS NULL', [stamp, id]);
      }
      return deleted.length;
    });
    return _SqlUndoToken(
      kind: UndoKind.deletedBooks,
      count: result,
      undo: () => _writeVoid('undoDeleteBooks', {Tables.books, Tables.bookmarks}, () {
        for (final id in deleted) {
          _raw.execute('UPDATE books SET deleted_at = NULL WHERE id = ? AND deleted_at = ?', [id, stamp]);
          _raw.execute('UPDATE bookmarks SET deleted_at = NULL WHERE book_id = ? AND deleted_at = ?', [id, stamp]);
        }
      }),
    );
  }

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
    Book? restored;
    _writeVoid('restoreBookByHash', {Tables.books, Tables.bookmarks}, () {
      final rows = _raw.select(
        'SELECT * FROM books WHERE file_hash = ? AND deleted_at IS NOT NULL ORDER BY deleted_at DESC LIMIT 1',
        [fileHash],
      );
      if (rows.isEmpty) return;
      final id = rows.first['id'] as String;
      _raw.execute(
        'UPDATE books SET file_path = ?, reader_file_path = ?, size_bytes = ?, cover_path = ?, purged = 0, '
        'deleted_at = NULL, generator_version = COALESCE(?, generator_version), '
        'title = COALESCE(?, title), author = COALESCE(?, author) WHERE id = ?',
        [
          _relativePath(filePath),
          _relativePath(readerFilePath),
          sizeBytes,
          _relativePathOrNull(coverPath),
          generatorVersion,
          title,
          author,
          id,
        ],
      );
      // P-26：连同这本书一起被软删除的书签一并恢复。
      _raw.execute('UPDATE bookmarks SET deleted_at = NULL WHERE book_id = ? AND deleted_at IS NOT NULL', [id]);
      restored = _bookFromRow(_raw.select('SELECT * FROM books WHERE id = ?', [id]).first);
    });
    return restored;
  }

  @override
  Future<void> setGeneratorVersion(String bookId, String? version) async =>
      _writeVoid('setGeneratorVersion', {Tables.books}, () {
        _requireLiveBook(bookId, 'setGeneratorVersion');
        _raw.execute('UPDATE books SET generator_version = ? WHERE id = ?', [version, bookId]);
      });

  void _requireLiveBook(String id, String op) {
    final rows = _raw.select('SELECT id FROM books WHERE id = ? AND deleted_at IS NULL', [id]);
    if (rows.isEmpty) throw DataException(op, '书不存在或已删除：$id');
  }

  // ───────────────────────────── 书签 ─────────────────────────────

  @override
  Future<List<Bookmark>> bookmarks(String bookId) async => _read('bookmarks', () {
        final rows = _raw.select(
          'SELECT * FROM bookmarks WHERE book_id = ? AND deleted_at IS NULL ORDER BY fraction, created_at',
          [bookId],
        );
        return rows.map(_bookmarkFromRow).toList(growable: false);
      });

  @override
  Future<Bookmark> addBookmark({
    required String bookId,
    required String cfi,
    required double fraction,
    required String label,
  }) async =>
      _write('addBookmark', {Tables.bookmarks}, () {
        _requireLiveBook(bookId, 'addBookmark');
        final bookmark = Bookmark(
          id: newId(),
          bookId: bookId,
          cfi: cfi,
          fraction: fraction,
          label: label,
          createdAt: _touch(),
        );
        _raw.execute(
          'INSERT INTO bookmarks(id, book_id, cfi, fraction, label, created_at) VALUES(?, ?, ?, ?, ?, ?)',
          [bookmark.id, bookmark.bookId, bookmark.cfi, bookmark.fraction, bookmark.label, bookmark.createdAt],
        );
        return bookmark;
      });

  @override
  Future<void> deleteBookmark(String id) async => _writeVoid('deleteBookmark', {Tables.bookmarks}, () {
        // 书签没有撤销，直接硬删。删一个不存在的 id 是幂等的。
        _raw.execute('DELETE FROM bookmarks WHERE id = ?', [id]);
      });

  // ───────────────────────────── 高亮 ─────────────────────────────

  @override
  Future<List<Highlight>> highlights(String bookId) async => _read('highlights', () {
        final rows = _raw.select(
          'SELECT * FROM highlights WHERE book_id = ? AND deleted_at IS NULL ORDER BY fraction, created_at',
          [bookId],
        );
        return rows.map((row) => _highlightFromRow(row, 'highlights')).toList(growable: false);
      });

  @override
  Future<Highlight?> highlight(String id, {bool includeDeleted = false}) async => _read('highlight', () {
        final rows = _raw.select(
          includeDeleted
              ? 'SELECT * FROM highlights WHERE id = ?'
              : 'SELECT * FROM highlights WHERE id = ? AND deleted_at IS NULL',
          [id],
        );
        return rows.isEmpty ? null : _highlightFromRow(rows.first, 'highlight');
      });

  @override
  Future<(Highlight, Note)> createHighlight({
    required String bookId,
    required String cfiRange,
    required String text,
    required HighlightColor color,
    required HighlightStyle style,
    required String chapter,
    required double fraction,
    String? firstThought,
  }) async =>
      _write('createHighlight', {Tables.highlights, Tables.notes}, () {
        _requireLiveBook(bookId, 'createHighlight');
        final now = _touch();
        final highlightId = newId();
        final noteId = newId();
        _raw.execute(
          'INSERT INTO highlights(id, book_id, cfi_range, text, color, style, chapter, fraction, hidden, '
          'created_at, updated_at) VALUES(?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)',
          [highlightId, bookId, cfiRange, text, color.name, style.name, chapter, fraction, now, now],
        );
        _raw.execute(
          'INSERT INTO notes(id, kind, folder_id, book_id, highlight_id, body, pinned, created_at, updated_at) '
          "VALUES(?, 'excerpt', NULL, ?, ?, ?, 0, ?, ?)",
          [noteId, bookId, highlightId, firstThought ?? '', now, now],
        );
        final highlight = _highlightFromRow(
          _raw.select('SELECT * FROM highlights WHERE id = ?', [highlightId]).first,
          'createHighlight',
        );
        final note = _noteFromRow(_raw.select('SELECT * FROM notes WHERE id = ?', [noteId]).first);
        return (highlight, note);
      });

  @override
  Future<void> updateHighlightStyle(String id, {HighlightColor? color, HighlightStyle? style}) async =>
      _writeVoid('updateHighlightStyle', {Tables.highlights}, () {
        final rows = _raw.select('SELECT * FROM highlights WHERE id = ? AND deleted_at IS NULL', [id]);
        if (rows.isEmpty) throw DataException('updateHighlightStyle', '划线不存在或已删除：$id');
        if (color == null && style == null) return;
        final sets = <String>[];
        final params = <Object?>[];
        if (color != null) {
          sets.add('color = ?');
          params.add(color.name);
        }
        if (style != null) {
          sets.add('style = ?');
          params.add(style.name);
        }
        sets.add('updated_at = ?');
        params.add(_touch());
        params.add(id);
        _raw.execute('UPDATE highlights SET ${sets.join(', ')} WHERE id = ?', params);
      });

  @override
  Future<void> hideHighlight(String id) async => _writeVoid('hideHighlight', {Tables.highlights}, () {
        final rows = _raw.select('SELECT id FROM highlights WHERE id = ? AND deleted_at IS NULL', [id]);
        if (rows.isEmpty) throw DataException('hideHighlight', '划线不存在或已删除：$id');
        _raw.execute('UPDATE highlights SET hidden = 1, updated_at = ? WHERE id = ?', [_touch(), id]);
      });

  @override
  Future<UndoToken> deleteHighlight(String id) async {
    final stamp = _touch();
    String? noteId;
    _writeVoid('deleteHighlight', {Tables.highlights, Tables.notes}, () {
      final rows = _raw.select('SELECT id FROM highlights WHERE id = ? AND deleted_at IS NULL', [id]);
      if (rows.isEmpty) throw DataException('deleteHighlight', '划线不存在或已删除：$id');
      _raw.execute('UPDATE highlights SET deleted_at = ?, updated_at = ? WHERE id = ?', [stamp, stamp, id]);
      final notes = _raw.select(
        "SELECT id FROM notes WHERE highlight_id = ? AND kind = 'excerpt' AND deleted_at IS NULL",
        [id],
      );
      if (notes.isNotEmpty) {
        noteId = notes.first['id'] as String;
        _raw.execute('UPDATE notes SET deleted_at = ?, updated_at = ? WHERE highlight_id = ? AND deleted_at IS NULL', [
          stamp,
          stamp,
          id,
        ]);
      }
    });
    return _SqlUndoToken(
      kind: UndoKind.deletedHighlight,
      count: 1,
      undo: () => _writeVoid('undoDeleteHighlight', {Tables.highlights, Tables.notes}, () {
        _raw.execute('UPDATE highlights SET deleted_at = NULL WHERE id = ? AND deleted_at = ?', [id, stamp]);
        if (noteId != null) {
          _raw.execute('UPDATE notes SET deleted_at = NULL WHERE id = ? AND deleted_at = ?', [noteId, stamp]);
        }
      }),
    );
  }

  @override
  Future<(Highlight, Note, UndoToken)> mergeHighlights({
    required String keepId,
    required List<String> absorbIds,
    required String cfiRange,
    required String text,
    required double fraction,
  }) async {
    final stamp = _touch();
    late final Map<String, Object?> before; // keep 原来的位置、原文、笔记（撤销用）
    late final String keepNoteId;
    final absorbedNoteIds = <String>[];
    final result = _write('mergeHighlights', {Tables.highlights, Tables.notes}, () {
      final ids = [keepId, ...absorbIds];
      if (ids.toSet().length != ids.length) throw DataException('mergeHighlights', '同一条划线出现了两次：$ids');
      String? bookId;
      for (final id in ids) {
        final rows = _raw.select('SELECT book_id FROM highlights WHERE id = ? AND deleted_at IS NULL', [id]);
        if (rows.isEmpty) throw DataException('mergeHighlights', '划线不存在或已删除：$id');
        final b = rows.first['book_id'] as String;
        if (bookId != null && b != bookId) throw DataException('mergeHighlights', '划线不在同一本书：$id');
        bookId = b;
      }
      Map<String, Object?> noteOf(String hid) {
        final rows = _raw.select(
          "SELECT * FROM notes WHERE highlight_id = ? AND kind = 'excerpt' AND deleted_at IS NULL LIMIT 1",
          [hid],
        );
        if (rows.isEmpty) throw DataException('mergeHighlights', '划线没有对应的书摘便签：$hid');
        return rows.first;
      }

      final keepRow = _raw.select('SELECT * FROM highlights WHERE id = ?', [keepId]).first;
      final keepNote = noteOf(keepId);
      keepNoteId = keepNote['id'] as String;
      before = {
        'cfi_range': keepRow['cfi_range'],
        'text': keepRow['text'],
        'fraction': keepRow['fraction'],
        'body': keepNote['body'],
        'marks': keepNote['marks'],
      };
      var body = keepNote['body'] as String;
      final marks = [..._decodeMarks(keepNoteId, keepNote['marks'])];
      for (final id in absorbIds) {
        final n = noteOf(id);
        absorbedNoteIds.add(n['id'] as String);
        final add = n['body'] as String;
        if (add.trim().isEmpty) continue;
        final sep = body.isEmpty ? '' : '\n';
        final offset = body.length + sep.length;
        body = '$body$sep$add';
        marks.addAll(_decodeMarks(n['id'] as String, n['marks']).map((m) => m.shifted(offset)));
      }
      _raw.execute(
        'UPDATE highlights SET cfi_range = ?, text = ?, fraction = ?, updated_at = ? WHERE id = ?',
        [cfiRange, text, fraction, stamp, keepId],
      );
      _raw.execute('UPDATE notes SET body = ?, marks = ?, updated_at = ? WHERE id = ?', [
        body,
        _encodeMarks(marks),
        stamp,
        keepNoteId,
      ]);
      for (final id in absorbIds) {
        _raw.execute('UPDATE highlights SET deleted_at = ?, updated_at = ? WHERE id = ?', [stamp, stamp, id]);
      }
      for (final nid in absorbedNoteIds) {
        _raw.execute('UPDATE notes SET deleted_at = ?, updated_at = ? WHERE id = ?', [stamp, stamp, nid]);
      }
      final h = _highlightFromRow(_raw.select('SELECT * FROM highlights WHERE id = ?', [keepId]).first, 'mergeHighlights');
      final note = _noteFromRow(_raw.select('SELECT * FROM notes WHERE id = ?', [keepNoteId]).first);
      return (h, note);
    });
    final token = _SqlUndoToken(
      kind: UndoKind.mergedHighlights,
      count: absorbIds.length + 1,
      undo: () => _writeVoid('undoMergeHighlights', {Tables.highlights, Tables.notes}, () {
        final now = _touch();
        _raw.execute(
          'UPDATE highlights SET cfi_range = ?, text = ?, fraction = ?, updated_at = ? WHERE id = ?',
          [before['cfi_range'], before['text'], before['fraction'], now, keepId],
        );
        _raw.execute('UPDATE notes SET body = ?, marks = ?, updated_at = ? WHERE id = ?', [
          before['body'],
          before['marks'],
          now,
          keepNoteId,
        ]);
        for (final id in absorbIds) {
          _raw.execute('UPDATE highlights SET deleted_at = NULL WHERE id = ? AND deleted_at = ?', [id, stamp]);
        }
        for (final nid in absorbedNoteIds) {
          _raw.execute('UPDATE notes SET deleted_at = NULL WHERE id = ? AND deleted_at = ?', [nid, stamp]);
        }
      }),
    );
    return (result.$1, result.$2, token);
  }

  @override
  Future<Note?> noteForHighlight(String highlightId) async => _read('noteForHighlight', () {
        final rows = _raw.select(
          "SELECT * FROM notes WHERE highlight_id = ? AND kind = 'excerpt' AND deleted_at IS NULL LIMIT 1",
          [highlightId],
        );
        return rows.isEmpty ? null : _noteFromRow(rows.first);
      });

  // ───────────────────────────── 文件夹 ─────────────────────────────

  @override
  Future<List<Folder>> folders() async => _read('folders', () {
        final rows = _raw.select(
          "SELECT * FROM folders ORDER BY CASE WHEN id = '$kDefaultFolderId' THEN 0 ELSE 1 END, sort_order, created_at, name",
        );
        return rows.map(_folderFromRow).toList(growable: false);
      });

  @override
  Future<Folder> createFolder(
    String name, {
    FolderColor color = FolderColor.gray,
    String description = '',
  }) async =>
      _write('createFolder', {Tables.folders}, () {
        final trimmed = name.trim();
        if (trimmed.isEmpty) throw DataException('createFolder', '文件夹名不能为空');
        _ensureFolderNameFree('createFolder', trimmed, null);
        final now = _touch();
        final row = _raw.select('SELECT COALESCE(MAX(sort_order), 0) AS m FROM folders').first;
        final order = (row['m'] as int) + 1;
        final folder = Folder(
          id: newId(),
          name: trimmed,
          color: color,
          description: description,
          sortOrder: order,
          createdAt: now,
        );
        _raw.execute(
          'INSERT INTO folders(id, name, color, description, sort_order, created_at) VALUES(?, ?, ?, ?, ?, ?)',
          [folder.id, folder.name, folder.color.name, folder.description, folder.sortOrder, folder.createdAt],
        );
        return folder;
      });

  /// 改名、改颜色、改描述：只改传了的字段。默认笔记库也允许改名（任务书 03 第 2 条）。
  @override
  Future<void> updateFolder(String id, {String? name, FolderColor? color, String? description}) async =>
      _writeVoid('updateFolder', {Tables.folders}, () {
        _requireFolder(id, 'updateFolder');
        final sets = <String>[];
        final params = <Object?>[];
        if (name != null) {
          final trimmed = name.trim();
          if (trimmed.isEmpty) throw DataException('updateFolder', '文件夹名不能为空');
          _ensureFolderNameFree('updateFolder', trimmed, id);
          sets.add('name = ?');
          params.add(trimmed);
        }
        if (color != null) {
          sets.add('color = ?');
          params.add(color.name);
        }
        if (description != null) {
          sets.add('description = ?');
          params.add(description);
        }
        if (sets.isEmpty) return;
        params.add(id);
        _raw.execute('UPDATE folders SET ${sets.join(', ')} WHERE id = ?', params);
      });

  @override
  Future<void> deleteFolder(String id) async => _writeVoid('deleteFolder', {Tables.folders, Tables.notes}, () {
        if (id == kDefaultFolderId) throw DataException('deleteFolder', '默认文件夹不能删除');
        _requireFolder(id, 'deleteFolder');
        _raw.execute('UPDATE notes SET folder_id = ? WHERE folder_id = ?', [kDefaultFolderId, id]);
        _raw.execute('DELETE FROM folders WHERE id = ?', [id]);
      });

  void _requireFolder(String id, String op) {
    final rows = _raw.select('SELECT id FROM folders WHERE id = ?', [id]);
    if (rows.isEmpty) throw DataException(op, '文件夹不存在：$id');
  }

  void _ensureFolderNameFree(String op, String name, String? exceptId) {
    final rows = exceptId == null
        ? _raw.select('SELECT id FROM folders WHERE name = ? COLLATE NOCASE', [name])
        : _raw.select('SELECT id FROM folders WHERE name = ? COLLATE NOCASE AND id <> ?', [name, exceptId]);
    if (rows.isNotEmpty) throw DataException(op, '已经有同名文件夹「$name」');
  }

  // ───────────────────────────── 便签 ─────────────────────────────

  /// 便签页的「笔记库」列表：先自建笔记库（默认第一个，其余按 sortOrder），
  /// 再每本有书摘的书（按最近一条书摘的 updatedAt 倒序）。
  ///
  /// 计数、有笔记数、最近时间全部交给 SQLite 聚合：
  /// - 自建笔记库一条 LEFT JOIN notes 的 GROUP BY，空库也会出现（count=0、latest=null）；
  /// - 书摘一条 JOIN books 的 GROUP BY，软删除的便签不计，软删除的书照样列出。
  /// 不会把便签行拉进 Dart 再数。
  @override
  Future<List<NotebookSummary>> notebooks() async => _read('notebooks', () {
        final result = <NotebookSummary>[];

        // folder：默认笔记库排第一；空库 LEFT JOIN 后 count=0、latest=NULL。
        // 只数以这个文件夹为家的普通便签；书摘便签 folder_id 为 NULL，不参与。
        final folderRows = _raw.select('''
          SELECT f.id AS id, f.name AS name, f.color AS color,
                 COUNT(n.id) AS c, MAX(n.updated_at) AS latest
          FROM folders f
          LEFT JOIN notes n
            ON n.folder_id = f.id AND n.kind = 'sticky' AND n.deleted_at IS NULL
          GROUP BY f.id
          ORDER BY CASE WHEN f.id = '$kDefaultFolderId' THEN 0 ELSE 1 END,
                   f.sort_order, f.created_at, f.name
        ''');
        for (final row in folderRows) {
          final count = row['c'] as int;
          result.add(NotebookSummary(
            kind: NotebookKind.folder,
            id: row['id'] as String,
            title: row['name'] as String,
            color: _enumByName(FolderColor.values, row['color'] as String, 'notebooks', 'folders.color'),
            count: count,
            // 契约：folder 的 withNoteCount 等于 count。
            withNoteCount: count,
            latestUpdatedAt: row['latest'] as int?,
          ));
        }

        // book：每本至少有一条未删除书摘的书。body 按「去掉首尾空白后非空」算写了笔记；
        // 书被软删（deleted_at 非空）或已 purge 仍列出，交给界面标「书已删除」。
        final bookRows = _raw.select('''
          SELECT b.id AS id, b.title AS title, b.cover_path AS cover_path,
                 b.deleted_at AS deleted_at, b.purged AS purged,
                 COUNT(n.id) AS c,
                 SUM(CASE WHEN LENGTH(TRIM(n.body, char(9) || char(10) || char(13) || ' ')) > 0
                          THEN 1 ELSE 0 END) AS with_notes,
                 MAX(n.updated_at) AS latest
          FROM notes n
          JOIN books b ON b.id = n.book_id
          WHERE n.kind = 'excerpt' AND n.deleted_at IS NULL AND n.book_id IS NOT NULL
          GROUP BY n.book_id
          ORDER BY latest DESC, b.id
        ''');
        for (final row in bookRows) {
          result.add(NotebookSummary(
            kind: NotebookKind.book,
            id: row['id'] as String,
            title: row['title'] as String,
            coverPath: _absolutePathOrNull(row['cover_path']),
            count: row['c'] as int,
            withNoteCount: (row['with_notes'] as int?) ?? 0,
            latestUpdatedAt: row['latest'] as int?,
            bookDeleted: row['deleted_at'] != null || ((row['purged'] as int?) ?? 0) != 0,
          ));
        }

        return result;
      });

  static const String _noteSelect = '''
    SELECT n.id, n.kind, n.folder_id, n.book_id, n.highlight_id, n.body, n.title, n.marks, n.pinned,
           n.created_at, n.updated_at, n.deleted_at,
           h.id AS h_id, h.book_id AS h_book_id, h.cfi_range AS h_cfi_range, h.text AS h_text,
           h.color AS h_color, h.style AS h_style, h.chapter AS h_chapter, h.fraction AS h_fraction,
           h.hidden AS h_hidden, h.created_at AS h_created_at, h.updated_at AS h_updated_at,
           b.title AS book_title, b.deleted_at AS book_deleted_at, b.purged AS book_purged
    FROM notes n
    LEFT JOIN highlights h ON h.id = n.highlight_id AND h.deleted_at IS NULL
    LEFT JOIN books b ON b.id = n.book_id
  ''';

  ({String where, List<Object?> params}) _noteFilter(NoteQuery query) {
    final where = <String>['n.deleted_at IS NULL'];
    final params = <Object?>[];
    if (query.folderId != null) {
      where.add('n.folder_id = ?');
      params.add(query.folderId);
    }
    if (query.bookId != null) {
      where.add('n.book_id = ?');
      params.add(query.bookId);
    }
    if (query.kind != null) {
      where.add('n.kind = ?');
      params.add(query.kind!.name);
    }
    final search = query.search?.trim();
    if (search != null && search.isNotEmpty) {
      final like = _likePattern(search);
      where.add(
        "(n.body LIKE ? ESCAPE '\\' OR n.title LIKE ? ESCAPE '\\' "
        "OR h.text LIKE ? ESCAPE '\\' OR b.title LIKE ? ESCAPE '\\')",
      );
      params.addAll([like, like, like, like]);
    }
    return (where: where.join(' AND '), params: params);
  }

  static String _likePattern(String search) {
    final escaped = search.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_');
    return '%$escaped%';
  }

  @override
  Future<List<NoteSummary>> notes(NoteQuery query) async => _read('notes', () {
        if (query.limit < 0 || query.offset < 0) {
          throw DataException('notes', 'limit/offset 不能为负数：limit=${query.limit}, offset=${query.offset}');
        }
        if (query.limit == 0) return const <NoteSummary>[];
        final filter = _noteFilter(query);
        final rows = _raw.select(
          '$_noteSelect WHERE ${filter.where} ORDER BY n.pinned DESC, n.updated_at DESC, n.id '
          'LIMIT ? OFFSET ?',
          [...filter.params, query.limit, query.offset],
        );
        return rows.map(_summaryFromRow).toList(growable: false);
      });

  @override
  Future<int> noteCount(NoteQuery query) async => _read('noteCount', () {
        final filter = _noteFilter(query);
        final rows = _raw.select(
          'SELECT COUNT(*) AS c FROM notes n '
          'LEFT JOIN highlights h ON h.id = n.highlight_id AND h.deleted_at IS NULL '
          'LEFT JOIN books b ON b.id = n.book_id '
          'WHERE ${filter.where}',
          filter.params,
        );
        return rows.first['c'] as int;
      });

  @override
  Future<NoteSummary?> note(String id) async => _read('note', () {
        final rows = _raw.select('$_noteSelect WHERE n.id = ? AND n.deleted_at IS NULL', [id]);
        return rows.isEmpty ? null : _summaryFromRow(rows.first);
      });

  NoteSummary _summaryFromRow(Row row) {
    final note = _noteFromRow(row);
    Highlight? highlight;
    final highlightId = row['h_id'] as String?;
    if (highlightId != null) {
      highlight = Highlight(
        id: highlightId,
        bookId: row['h_book_id'] as String,
        cfiRange: row['h_cfi_range'] as String,
        text: row['h_text'] as String,
        color: _enumByName(HighlightColor.values, row['h_color'] as String, 'notes', 'h.color'),
        style: _enumByName(HighlightStyle.values, row['h_style'] as String, 'notes', 'h.style'),
        chapter: row['h_chapter'] as String,
        fraction: ((row['h_fraction'] as num?) ?? 0).toDouble(),
        hidden: ((row['h_hidden'] as int?) ?? 0) != 0,
        createdAt: row['h_created_at'] as int,
        updatedAt: row['h_updated_at'] as int,
        deletedAt: null,
      );
    }
    final bookTitle = row['book_title'] as String?;
    final bookRowMissing = row['book_title'] == null && note.bookId != null;
    final bookDeleted =
        note.kind == NoteKind.excerpt && (bookRowMissing || row['book_deleted_at'] != null || ((row['book_purged'] as int?) ?? 0) != 0);
    return NoteSummary(
      note: note,
      preview: _previewOf(note),
      highlight: highlight,
      bookTitle: bookTitle,
      bookDeleted: bookDeleted,
    );
  }

  /// 普通便签：没有显式标题时，正文第一个非空行就是标题，预览从下一行开始；
  /// 有显式标题时，正文第一行也是内容，不从正文里扣。书摘：正文前 120 字。
  static String _previewOf(Note note) {
    var text = note.textBody;
    if (note.kind == NoteKind.sticky && note.title.trim().isEmpty) {
      final lines = text.split('\n');
      var index = 0;
      while (index < lines.length && lines[index].trim().isEmpty) {
        index++;
      }
      if (index < lines.length) {
        lines.removeRange(0, index + 1);
        text = lines.join('\n');
      }
    }
    return _takeChars(text.trim(), 120);
  }

  static String _takeChars(String value, int count) {
    final runes = value.runes;
    if (runes.length <= count) return value;
    return String.fromCharCodes(runes.take(count));
  }

  @override
  Future<Note> createSticky({String folderId = kDefaultFolderId, String body = '', String title = ''}) async =>
      _write('createSticky', {Tables.notes}, () {
        _requireFolder(folderId, 'createSticky');
        final now = _touch();
        final note = Note(
          id: newId(),
          kind: NoteKind.sticky,
          folderId: folderId,
          bookId: null,
          highlightId: null,
          body: body,
          title: title,
          pinned: false,
          createdAt: now,
          updatedAt: now,
        );
        _raw.execute(
          'INSERT INTO notes(id, kind, folder_id, book_id, highlight_id, body, title, marks, pinned, '
          "created_at, updated_at) VALUES(?, 'sticky', ?, NULL, NULL, ?, ?, ?, 0, ?, ?)",
          [
            note.id,
            note.folderId,
            note.body,
            note.title,
            _encodeMarks(note.marks),
            note.createdAt,
            note.updatedAt,
          ],
        );
        return note;
      });

  @override
  Future<void> updateBody(String noteId, String body) async => _writeVoid('updateBody', {Tables.notes}, () {
        final rows = _raw.select('SELECT body, marks FROM notes WHERE id = ? AND deleted_at IS NULL', [noteId]);
        if (rows.isEmpty) throw DataException('updateBody', '便签不存在或已删除：$noteId');
        // 正文变了，已存的样式区间要按新旧正文搬过去；否则区间会错位。
        final marks = NoteText.remap(
          rows.first['body'] as String,
          body,
          _decodeMarks(noteId, rows.first['marks']),
        );
        _raw.execute(
          'UPDATE notes SET body = ?, marks = ?, updated_at = ? WHERE id = ?',
          [body, _encodeMarks(marks), _touch(), noteId],
        );
      });

  @override
  Future<void> updateNote(String noteId, {String? title, String? body, List<NoteMark>? marks}) async =>
      _writeVoid('updateNote', {Tables.notes}, () {
        final rows = _raw.select(
          'SELECT body, marks FROM notes WHERE id = ? AND deleted_at IS NULL',
          [noteId],
        );
        if (rows.isEmpty) throw DataException('updateNote', '便签不存在或已删除：$noteId');
        final row = rows.first;
        final sets = <String>[];
        final params = <Object?>[];
        if (title != null) {
          sets.add('title = ?');
          params.add(title);
        }
        if (body != null) {
          sets.add('body = ?');
          params.add(body);
        }
        // 传了 marks 就原样存（调用方已和 body 对齐）；只改正文时把旧样式搬到新位置。
        final newMarks = marks ??
            (body == null
                ? null
                : NoteText.remap(row['body'] as String, body, _decodeMarks(noteId, row['marks'])));
        if (newMarks != null) {
          sets.add('marks = ?');
          params.add(_encodeMarks(newMarks));
        }
        sets.add('updated_at = ?');
        params.add(_touch());
        params.add(noteId);
        _raw.execute('UPDATE notes SET ${sets.join(', ')} WHERE id = ?', params);
      });

  @override
  Future<void> setPinned(List<String> noteIds, bool pinned) async => _writeVoid('setPinned', {Tables.notes}, () {
        for (final id in noteIds.toSet()) {
          final rows = _raw.select('SELECT id FROM notes WHERE id = ? AND deleted_at IS NULL', [id]);
          if (rows.isEmpty) throw DataException('setPinned', '便签不存在或已删除：$id');
          // 置顶不改 updated_at：否则取消置顶会把便签顶到列表最前。
          _raw.execute('UPDATE notes SET pinned = ? WHERE id = ?', [pinned ? 1 : 0, id]);
        }
      });

  @override
  Future<void> moveNotes(List<String> noteIds, String folderId) async => _writeVoid('moveNotes', {Tables.notes}, () {
        _requireFolder(folderId, 'moveNotes');
        final ids = noteIds.toSet().toList(growable: false);
        for (final id in ids) {
          final rows = _raw.select('SELECT kind FROM notes WHERE id = ? AND deleted_at IS NULL', [id]);
          if (rows.isEmpty) throw DataException('moveNotes', '便签不存在或已删除：$id');
          if (rows.first['kind'] == NoteKind.excerpt.name) {
            throw DataException('moveNotes', '书摘便签不能移动到文件夹：$id');
          }
        }
        for (final id in ids) {
          _raw.execute('UPDATE notes SET folder_id = ? WHERE id = ?', [folderId, id]);
        }
      });

  @override
  Future<UndoToken> deleteNotes(List<String> noteIds) async {
    final stamp = _touch();
    final noteIdsToDelete = <String>[];
    final highlightIds = <String>[];
    _writeVoid('deleteNotes', {Tables.notes, Tables.highlights}, () {
      for (final id in noteIds.toSet()) {
        final rows = _raw.select(
          'SELECT id, kind, highlight_id FROM notes WHERE id = ? AND deleted_at IS NULL',
          [id],
        );
        if (rows.isEmpty) {
          // 已经删掉的 id 忽略；这里不假装删了一条不存在的便签。
          continue;
        }
        final row = rows.first;
        noteIdsToDelete.add(id);
        _raw.execute('UPDATE notes SET deleted_at = ?, updated_at = ? WHERE id = ?', [stamp, stamp, id]);
        final highlightId = row['highlight_id'] as String?;
        if (row['kind'] == NoteKind.excerpt.name && highlightId != null) {
          final highlightRows = _raw.select('SELECT id FROM highlights WHERE id = ? AND deleted_at IS NULL', [
            highlightId,
          ]);
          if (highlightRows.isNotEmpty) {
            highlightIds.add(highlightId);
            _raw.execute('UPDATE highlights SET deleted_at = ?, updated_at = ? WHERE id = ?', [
              stamp,
              stamp,
              highlightId,
            ]);
          }
        }
      }
    });
    return _SqlUndoToken(
      kind: UndoKind.deletedNotes,
      count: noteIdsToDelete.length,
      undo: () => _writeVoid('undoDeleteNotes', {Tables.notes, Tables.highlights}, () {
        for (final id in noteIdsToDelete) {
          _raw.execute('UPDATE notes SET deleted_at = NULL WHERE id = ? AND deleted_at = ?', [id, stamp]);
        }
        for (final id in highlightIds) {
          _raw.execute('UPDATE highlights SET deleted_at = NULL WHERE id = ? AND deleted_at = ?', [id, stamp]);
        }
      }),
    );
  }

  // ───────────────────────────── 设置 ─────────────────────────────

  @override
  Future<String?> get(String key) async => _read('settings.get', () {
        final rows = _raw.select('SELECT value FROM settings WHERE key = ?', [key]);
        return rows.isEmpty ? null : rows.first['value'] as String;
      });

  @override
  Future<void> set(String key, String value) async => _writeVoid('settings.set', {'settings'}, () {
        _raw.execute(
          'INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value',
          [key, value],
        );
      });

  // ───────────────────────────── 清理（P-27） ─────────────────────────────

  /// 物理清理。
  ///
  /// - 软删除超过 [olderThan] 的书：删掉 `books/<id>/` 整个目录，books 行保留、
  ///   `purged = 1`，文件字段清空（书名、作者留着，书摘便签永远显示得出书名）。
  /// - 软删除超过 [olderThan] 的书签、高亮、便签：物理删除（先便签后高亮，避开外键）。
  ///
  /// 返回值：本次物理清掉的行数 + 标记 purged 的书数，仅供启动日志显示。
  @override
  Future<int> purgeDeleted({Duration olderThan = const Duration(days: 7)}) async {
    final cutoff = _touch() - olderThan.inMilliseconds;
    final purgedDirs = <String>[];
    final purgedAttachmentFiles = <String>[];
    final count = _write('purgeDeleted', {Tables.books, Tables.bookmarks, Tables.highlights, Tables.notes}, () {
      var cleaned = 0;
      final books = _raw.select(
        'SELECT id FROM books WHERE deleted_at IS NOT NULL AND deleted_at <= ? AND purged = 0',
        [cutoff],
      );
      for (final row in books) {
        final id = row['id'] as String;
        purgedDirs.add(id);
        final bookmarkCount =
            _raw.select('SELECT COUNT(*) AS c FROM bookmarks WHERE book_id = ?', [id]).first['c'] as int;
        _raw.execute(
          'UPDATE books SET purged = 1, file_path = NULL, reader_file_path = NULL, cover_path = NULL WHERE id = ?',
          [id],
        );
        _raw.execute('DELETE FROM bookmarks WHERE book_id = ?', [id]);
        cleaned += 1 + bookmarkCount;
      }

      final bookmarks = _raw.select(
        'SELECT COUNT(*) AS c FROM bookmarks WHERE deleted_at IS NOT NULL AND deleted_at <= ?',
        [cutoff],
      ).first['c'] as int;
      if (bookmarks > 0) {
        _raw.execute('DELETE FROM bookmarks WHERE deleted_at IS NOT NULL AND deleted_at <= ?', [cutoff]);
      }
      cleaned += bookmarks;

      // 附件：所属便签要被彻底删的，跟着删（不然外键拦住删便签）；
      // 正文里早已不再引用、撤回期也过了的，同样删。必须在删便签之前。
      final deadAttachments = _raw.select(
        'SELECT a.id AS id, a.file_path AS file_path FROM attachments a JOIN notes n ON n.id = a.note_id '
        'WHERE (n.deleted_at IS NOT NULL AND n.deleted_at <= ?) '
        "OR (a.updated_at <= ? AND instr(n.marks, '\"' || a.id || '\"') = 0)",
        [cutoff, cutoff],
      );
      for (final row in deadAttachments) {
        final rel = row['file_path'] as String?;
        if (rel != null) purgedAttachmentFiles.add(rel);
        _raw.execute('DELETE FROM attachments WHERE id = ?', [row['id']]);
      }
      cleaned += deadAttachments.length;

      final notes = _raw.select(
        'SELECT COUNT(*) AS c FROM notes WHERE deleted_at IS NOT NULL AND deleted_at <= ?',
        [cutoff],
      ).first['c'] as int;
      if (notes > 0) {
        _raw.execute('DELETE FROM notes WHERE deleted_at IS NOT NULL AND deleted_at <= ?', [cutoff]);
      }
      cleaned += notes;

      final highlights = _raw.select(
        'SELECT COUNT(*) AS c FROM highlights WHERE deleted_at IS NOT NULL AND deleted_at <= ?',
        [cutoff],
      ).first['c'] as int;
      if (highlights > 0) {
        _raw.execute('DELETE FROM highlights WHERE deleted_at IS NOT NULL AND deleted_at <= ?', [cutoff]);
      }
      cleaned += highlights;

      return cleaned;
    });

    // 文件删除不能进 SQL 事务；放在提交之后，失败如实抛出（行已经标记 purged，
    // 不会重复清理，只是磁盘上可能剩下一个孤儿目录）。
    for (final id in purgedDirs) {
      final dir = Directory(p.join(dataDir, 'books', id));
      if (dir.existsSync()) {
        try {
          dir.deleteSync(recursive: true);
        } catch (e) {
          throw DataException('purgeDeleted', '数据库已清理，但删除书文件 ${dir.path} 失败：$e');
        }
      }
    }
    for (final rel in purgedAttachmentFiles) {
      final file = File(p.joinAll([dataDir, ...p.posix.split(rel)]));
      try {
        if (file.existsSync()) file.deleteSync();
        final dir = file.parent;
        if (dir.existsSync() && dir.listSync().isEmpty) dir.deleteSync();
      } catch (e) {
        throw DataException('purgeDeleted', '数据库已清理，但删除附件文件 ${file.path} 失败：$e');
      }
    }
    return count;
  }
}

/// 契约 UndoToken 的实现：把恢复动作包在一个仓库事务里。
class _SqlUndoToken implements UndoToken {
  _SqlUndoToken({required this.kind, required this.count, required void Function() undo}) : _undo = undo;

  @override
  final UndoKind kind;
  @override
  final int count;
  final void Function() _undo;

  @override
  Future<void> undo() async {
    _undo();
  }
}
