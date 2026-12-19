// 仅开发预览，正式入口不得引用（D-015）。
//
// 本文件仅用于 UI 预览与 test/ui/ 单元测试，任何 lib/ui/ 正式界面文件均不得 import 本文件。

import 'fake_attachments.dart';
import 'dart:async';

import '../../diagnostics/file_diagnostics.dart';
import '../../intake/android_intake.dart';

import 'package:flutter/widgets.dart';

import '../../contracts/formats.dart';
import '../../contracts/models.dart';
import '../../contracts/repositories.dart';
import '../../contracts/services.dart';
import '../notes/note_launcher_impl.dart';

class MoveBooksCall {
  final List<String> bookIds;
  final String shelfId;
  const MoveBooksCall(this.bookIds, this.shelfId);
}

class OpenBookCall {
  final String bookId;
  final String? cfi;
  final String? highlightId;
  const OpenBookCall(this.bookId, {this.cfi, this.highlightId});
}

class UpdateNoteCall {
  final String noteId;
  final String? title;
  final String? body;
  final List<NoteMark>? marks;
  const UpdateNoteCall(this.noteId, {this.title, this.body, this.marks});
}

class _FakeUndoToken implements UndoToken {
  @override
  final UndoKind kind;
  @override
  final int count;
  final Future<void> Function() _onUndo;
  _FakeUndoToken(this.kind, this.count, this._onUndo);

  @override
  Future<void> undo() => _onUndo();
}

/// 内存假数据仓储：同时实现 LibraryRepository / AnnotationRepository / NotesRepository / SettingsStore。
class FakeDataStore implements LibraryRepository, AnnotationRepository, NotesRepository, SettingsStore {
  final _changes = StreamController<Set<String>>.broadcast();
  int _idCounter = 1000;
  int _clockMs;

  final List<Shelf> _shelves = [];
  final List<Book> _books = [];
  final List<Bookmark> _bookmarks = [];
  final List<Highlight> _highlights = [];
  final List<Folder> _folders = [];
  final List<Note> _notes = [];
  final Map<String, String> _settings = {};

  /// 便于单元测试断言的调用日志。
  final List<MoveBooksCall> moveCalls = [];
  final List<(String noteId, String body)> updateBodyCalls = [];
  final List<UpdateNoteCall> updateNoteCalls = [];
  final List<List<String>> deleteBookCalls = [];

  FakeDataStore({int? initialClockMs}) : _clockMs = initialClockMs ?? DateTime.utc(2026, 12, 14, 12).millisecondsSinceEpoch {
    _shelves.add(Shelf(id: kDefaultShelfId, name: kSeededDefaultName, sortOrder: 0, createdAt: _clockMs));
    _folders.add(Folder(id: kDefaultFolderId, name: kSeededDefaultName, sortOrder: 0, createdAt: _clockMs));
  }

  void dispose() {
    _changes.close();
  }

  String _nextId(String prefix) => '$prefix-${++_idCounter}';
  int _now() => ++_clockMs;

  void _emit(Set<String> tables) {
    if (!_changes.isClosed) {
      _changes.add(tables);
    }
  }

  @override
  Stream<Set<String>> get changes => _changes.stream;

  // ---- 预填充辅助 ----
  void seedShelf(Shelf shelf) {
    _shelves.removeWhere((s) => s.id == shelf.id);
    _shelves.add(shelf);
  }

  void seedBook(Book book) {
    _books.removeWhere((b) => b.id == book.id);
    _books.add(book);
  }

  void seedFolder(Folder folder) {
    _folders.removeWhere((f) => f.id == folder.id);
    _folders.add(folder);
  }

  void seedHighlight(Highlight highlight) {
    _highlights.removeWhere((h) => h.id == highlight.id);
    _highlights.add(highlight);
  }

  void seedNote(Note note) {
    _notes.removeWhere((n) => n.id == note.id);
    _notes.add(note);
  }

  // ---- LibraryRepository ----
  @override
  Future<List<Shelf>> shelves() async {
    final copy = List<Shelf>.from(_shelves)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return copy;
  }

  @override
  Future<Shelf> createShelf(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw DataException('createShelf', '书架名称不能为空');
    }
    if (_shelves.any((s) => s.name == trimmed)) {
      throw DataException('createShelf', '书架「$trimmed」已存在');
    }
    final maxOrder = _shelves.fold<int>(0, (prev, s) => s.sortOrder > prev ? s.sortOrder : prev);
    final shelf = Shelf(
      id: _nextId('shelf'),
      name: trimmed,
      sortOrder: maxOrder + 1,
      createdAt: _now(),
    );
    _shelves.add(shelf);
    _emit({Tables.shelves});
    return shelf;
  }

  @override
  Future<void> renameShelf(String id, String name) async {
    if (id == kDefaultShelfId) {
      throw DataException('renameShelf', '默认书架不能改名');
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw DataException('renameShelf', '书架名称不能为空');
    }
    if (_shelves.any((s) => s.id != id && s.name == trimmed)) {
      throw DataException('renameShelf', '书架「$trimmed」已存在');
    }
    final index = _shelves.indexWhere((s) => s.id == id);
    if (index < 0) {
      throw DataException('renameShelf', '书架不存在: $id');
    }
    final old = _shelves[index];
    _shelves[index] = Shelf(
      id: old.id,
      name: trimmed,
      sortOrder: old.sortOrder,
      createdAt: old.createdAt,
    );
    _emit({Tables.shelves});
  }

  @override
  Future<void> deleteShelf(String id) async {
    if (id == kDefaultShelfId) {
      throw DataException('deleteShelf', '默认书架不能删除');
    }
    final exists = _shelves.any((s) => s.id == id);
    if (!exists) {
      throw DataException('deleteShelf', '书架不存在: $id');
    }
    _shelves.removeWhere((s) => s.id == id);
    for (var i = 0; i < _books.length; i++) {
      if (_books[i].shelfId == id) {
        _books[i] = _books[i].copyWith(shelfId: kDefaultShelfId);
      }
    }
    _emit({Tables.shelves, Tables.books});
  }

  @override
  Future<void> reorderShelves(List<String> orderedIds) async {
    var order = 1;
    for (final id in orderedIds) {
      if (id == kDefaultShelfId) continue;
      final index = _shelves.indexWhere((s) => s.id == id);
      if (index >= 0) {
        final s = _shelves[index];
        _shelves[index] = Shelf(
          id: s.id,
          name: s.name,
          sortOrder: order++,
          createdAt: s.createdAt,
        );
      }
    }
    _emit({Tables.shelves});
  }

  @override
  Future<List<Book>> books({String? shelfId}) async {
    final result = _books.where((b) {
      if (b.deletedAt != null) return false;
      if (shelfId != null && b.shelfId != shelfId) return false;
      return true;
    }).toList();

    result.sort((a, b) {
      final ao = a.lastOpenedAt;
      final bo = b.lastOpenedAt;
      if (ao != null && bo != null) return bo.compareTo(ao);
      if (ao != null) return -1;
      if (bo != null) return 1;
      return b.addedAt.compareTo(a.addedAt);
    });
    return result;
  }

  @override
  Future<Book?> book(String id, {bool includeDeleted = false}) async {
    for (final b in _books) {
      if (b.id == id && (includeDeleted || b.deletedAt == null)) {
        return b;
      }
    }
    return null;
  }

  @override
  Future<Book?> bookByHash(String fileHash) async {
    for (final b in _books) {
      if (b.fileHash == fileHash && b.deletedAt == null) {
        return b;
      }
    }
    return null;
  }

  @override
  Future<void> insertBook(Book book) async {
    _books.add(book);
    _emit({Tables.books});
  }

  @override
  Future<void> updateBookMetadata(String id, {String? title, String? author, String? coverPath}) async {
    final index = _books.indexWhere((b) => b.id == id);
    if (index < 0) throw DataException('updateBookMetadata', '找不到书籍: $id');
    _books[index] = _books[index].copyWith(title: title, author: author, coverPath: coverPath);
    _emit({Tables.books});
  }

  @override
  Future<void> moveBooks(List<String> bookIds, String shelfId) async {
    if (!_shelves.any((s) => s.id == shelfId)) {
      throw DataException('moveBooks', '目标书架不存在: $shelfId');
    }
    moveCalls.add(MoveBooksCall(List<String>.from(bookIds), shelfId));
    final idSet = bookIds.toSet();
    for (var i = 0; i < _books.length; i++) {
      if (idSet.contains(_books[i].id) && _books[i].deletedAt == null) {
        _books[i] = _books[i].copyWith(shelfId: shelfId);
      }
    }
    _emit({Tables.books});
  }

  @override
  Future<void> saveProgress(String bookId, String cfi, double fraction, {String? chapter}) async {
    final index = _books.indexWhere((b) => b.id == bookId);
    if (index < 0) throw DataException('saveProgress', '找不到书籍: $bookId');
    _books[index] = _books[index].copyWith(
      progressCfi: cfi,
      progressFraction: fraction,
      progressChapter: chapter,
      lastOpenedAt: _now(),
    );
    _emit({Tables.books});
  }

  @override
  Future<UndoToken> deleteBooks(List<String> bookIds) async {
    final idSet = bookIds.toSet();
    deleteBookCalls.add(List<String>.from(bookIds));
    final now = _now();
    final affected = <String>[];
    for (var i = 0; i < _books.length; i++) {
      final b = _books[i];
      if (idSet.contains(b.id) && b.deletedAt == null) {
        affected.add(b.id);
        _books[i] = Book(
          id: b.id,
          title: b.title,
          author: b.author,
          format: b.format,
          filePath: b.filePath,
          readerFilePath: b.readerFilePath,
          fileHash: b.fileHash,
          sizeBytes: b.sizeBytes,
          coverPath: b.coverPath,
          shelfId: b.shelfId,
          addedAt: b.addedAt,
          lastOpenedAt: b.lastOpenedAt,
          progressCfi: b.progressCfi,
          progressFraction: b.progressFraction,
          progressChapter: b.progressChapter,
          deletedAt: now,
        );
      }
    }
    _emit({Tables.books, Tables.notes});
    return _FakeUndoToken(UndoKind.deletedBooks, affected.length, () async {
      final restoreSet = affected.toSet();
      for (var i = 0; i < _books.length; i++) {
        final b = _books[i];
        if (restoreSet.contains(b.id)) {
          _books[i] = Book(
            id: b.id,
            title: b.title,
            author: b.author,
            format: b.format,
            filePath: b.filePath,
            readerFilePath: b.readerFilePath,
            fileHash: b.fileHash,
            sizeBytes: b.sizeBytes,
            coverPath: b.coverPath,
            shelfId: b.shelfId,
            addedAt: b.addedAt,
            lastOpenedAt: b.lastOpenedAt,
            progressCfi: b.progressCfi,
            progressFraction: b.progressFraction,
            progressChapter: b.progressChapter,
          );
        }
      }
      _emit({Tables.books, Tables.notes});
    });
  }

  // ---- AnnotationRepository ----
  @override
  Future<List<Bookmark>> bookmarks(String bookId) async {
    return _bookmarks.where((b) => b.bookId == bookId).toList();
  }

  @override
  Future<Bookmark> addBookmark({
    required String bookId,
    required String cfi,
    required double fraction,
    required String label,
  }) async {
    final bm = Bookmark(
      id: _nextId('bm'),
      bookId: bookId,
      cfi: cfi,
      fraction: fraction,
      label: label,
      createdAt: _now(),
    );
    _bookmarks.add(bm);
    _emit({Tables.bookmarks});
    return bm;
  }

  @override
  Future<void> deleteBookmark(String id) async {
    _bookmarks.removeWhere((b) => b.id == id);
    _emit({Tables.bookmarks});
  }

  @override
  Future<List<Highlight>> highlights(String bookId) async {
    return _highlights.where((h) => h.bookId == bookId && h.deletedAt == null).toList();
  }

  @override
  Future<Highlight?> highlight(String id, {bool includeDeleted = false}) async {
    for (final h in _highlights) {
      if (h.id == id && (includeDeleted || h.deletedAt == null)) return h;
    }
    return null;
  }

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
  }) async {
    final now = _now();
    final hl = Highlight(
      id: _nextId('hl'),
      bookId: bookId,
      cfiRange: cfiRange,
      text: text,
      color: color,
      style: style,
      chapter: chapter,
      fraction: fraction,
      createdAt: now,
      updatedAt: now,
    );
    final note = Note(
      id: _nextId('note'),
      kind: NoteKind.excerpt,
      folderId: null,
      bookId: bookId,
      highlightId: hl.id,
      body: firstThought ?? '',
      pinned: false,
      createdAt: now,
      updatedAt: now,
    );
    _highlights.add(hl);
    _notes.add(note);
    _emit({Tables.highlights, Tables.notes});
    return (hl, note);
  }

  @override
  Future<void> updateHighlightStyle(String id, {HighlightColor? color, HighlightStyle? style}) async {
    final index = _highlights.indexWhere((h) => h.id == id);
    if (index < 0) throw DataException('updateHighlightStyle', '找不到高亮: $id');
    final h = _highlights[index];
    _highlights[index] = Highlight(
      id: h.id,
      bookId: h.bookId,
      cfiRange: h.cfiRange,
      text: h.text,
      color: color ?? h.color,
      style: style ?? h.style,
      chapter: h.chapter,
      fraction: h.fraction,
      hidden: h.hidden,
      createdAt: h.createdAt,
      updatedAt: _now(),
      deletedAt: h.deletedAt,
    );
    _emit({Tables.highlights, Tables.notes});
  }

  @override
  Future<void> hideHighlight(String id) async {
    final index = _highlights.indexWhere((h) => h.id == id);
    if (index < 0) throw DataException('hideHighlight', '找不到高亮: $id');
    final h = _highlights[index];
    _highlights[index] = Highlight(
      id: h.id,
      bookId: h.bookId,
      cfiRange: h.cfiRange,
      text: h.text,
      color: h.color,
      style: h.style,
      chapter: h.chapter,
      fraction: h.fraction,
      hidden: true,
      createdAt: h.createdAt,
      updatedAt: _now(),
      deletedAt: h.deletedAt,
    );
    _emit({Tables.highlights});
  }

  @override
  Future<UndoToken> deleteHighlight(String id) async {
    final noteIds = _notes.where((n) => n.highlightId == id && n.deletedAt == null).map((n) => n.id).toList();
    return deleteNotes(noteIds);
  }

  @override
  Future<(Highlight, Note, UndoToken)> mergeHighlights({
    required String keepId,
    required List<String> absorbIds,
    required String cfiRange,
    required String text,
    required double fraction,
  }) async {
    final ids = [keepId, ...absorbIds];
    final hs = [for (final id in ids) _highlights.where((h) => h.id == id && h.deletedAt == null).firstOrNull];
    if (hs.any((h) => h == null)) throw DataException('mergeHighlights', '划线不存在或已删除：$ids');
    if (hs.map((h) => h!.bookId).toSet().length != 1) throw DataException('mergeHighlights', '划线不在同一本书：$ids');
    final keep = hs.first!;
    final keepNote = (await noteForHighlight(keepId))!;
    var body = keepNote.body;
    final marks = [...keepNote.marks];
    for (final id in absorbIds) {
      final n = await noteForHighlight(id);
      if (n == null || n.body.trim().isEmpty) continue;
      final sep = body.isEmpty ? '' : '\n';
      final offset = body.length + sep.length;
      body = '$body$sep${n.body}';
      marks.addAll(n.marks.map((m) => m.shifted(offset)));
    }
    Highlight withRange(Highlight h, String c, String t, double f) => Highlight(
          id: h.id,
          bookId: h.bookId,
          cfiRange: c,
          text: t,
          color: h.color,
          style: h.style,
          chapter: h.chapter,
          fraction: f,
          hidden: h.hidden,
          createdAt: h.createdAt,
          updatedAt: _now(),
        );
    final hi = _highlights.indexWhere((h) => h.id == keepId);
    _highlights[hi] = withRange(keep, cfiRange, text, fraction);
    final ni = _notes.indexWhere((n) => n.id == keepNote.id);
    _notes[ni] = keepNote.copyWith(body: body, marks: marks, updatedAt: _now());
    final absorbedNoteIds = [for (final n in _notes) if (absorbIds.contains(n.highlightId) && n.deletedAt == null) n.id];
    final del = await deleteNotes(absorbedNoteIds);
    _emit({Tables.highlights, Tables.notes});
    return (
      _highlights[hi],
      _notes[ni],
      _FakeUndoToken(UndoKind.mergedHighlights, ids.length, () async {
        await del.undo();
        _highlights[_highlights.indexWhere((h) => h.id == keepId)] = keep;
        _notes[_notes.indexWhere((n) => n.id == keepNote.id)] = keepNote;
        _emit({Tables.highlights, Tables.notes});
      }),
    );
  }

  @override
  Future<Note?> noteForHighlight(String highlightId) async {
    for (final n in _notes) {
      if (n.highlightId == highlightId && n.deletedAt == null) return n;
    }
    return null;
  }

  // ---- NotesRepository ----
  @override
  Future<List<Folder>> folders() async {
    final copy = List<Folder>.from(_folders)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return copy;
  }

  @override
  Future<Folder> createFolder(
    String name, {
    FolderColor color = FolderColor.gray,
    String description = '',
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw DataException('createFolder', '笔记库名称不能为空');
    }
    if (_folders.any((f) => f.name == trimmed)) {
      throw DataException('createFolder', '笔记库「$trimmed」已存在');
    }
    final maxOrder = _folders.fold<int>(0, (prev, f) => f.sortOrder > prev ? f.sortOrder : prev);
    final folder = Folder(
      id: _nextId('folder'),
      name: trimmed,
      color: color,
      description: description.trim(),
      sortOrder: maxOrder + 1,
      createdAt: _now(),
    );
    _folders.add(folder);
    _emit({Tables.folders});
    return folder;
  }

  @override
  Future<void> updateFolder(
    String id, {
    String? name,
    FolderColor? color,
    String? description,
  }) async {
    final index = _folders.indexWhere((f) => f.id == id);
    if (index < 0) throw DataException('updateFolder', '笔记库不存在: $id');
    final f = _folders[index];
    var nextName = f.name;
    if (name != null) {
      final trimmed = name.trim();
      if (trimmed.isEmpty) {
        throw DataException('updateFolder', '笔记库名称不能为空');
      }
      if (_folders.any((other) => other.id != id && other.name == trimmed)) {
        throw DataException('updateFolder', '笔记库「$trimmed」已存在');
      }
      nextName = trimmed;
    }
    _folders[index] = Folder(
      id: f.id,
      name: nextName,
      color: color ?? f.color,
      description: description != null ? description.trim() : f.description,
      sortOrder: f.sortOrder,
      createdAt: f.createdAt,
    );
    _emit({Tables.folders});
  }

  @override
  Future<void> deleteFolder(String id) async {
    if (id == kDefaultFolderId) {
      throw DataException('deleteFolder', '默认笔记库不能删除');
    }
    _folders.removeWhere((f) => f.id == id);
    for (var i = 0; i < _notes.length; i++) {
      final n = _notes[i];
      if (n.folderId == id) {
        _notes[i] = n.copyWith(folderId: kDefaultFolderId);
      }
    }
    _emit({Tables.folders, Tables.notes});
  }

  @override
  Future<List<NotebookSummary>> notebooks() async {
    final sortedFolders = List<Folder>.from(_folders)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final result = <NotebookSummary>[];

    // 1. 自建笔记库（按 sortOrder 升序，包含空库）
    for (final folder in sortedFolders) {
      var count = 0;
      int? latest;
      for (final n in _notes) {
        if (n.deletedAt != null || n.kind != NoteKind.sticky) continue;
        if (n.folderId != folder.id) continue;
        count++;
        if (latest == null || n.updatedAt > latest) latest = n.updatedAt;
      }
      result.add(
        NotebookSummary(
          kind: NotebookKind.folder,
          id: folder.id,
          title: folder.name,
          color: folder.color,
          count: count,
          withNoteCount: count,
          latestUpdatedAt: latest,
        ),
      );
    }

    // 2. 每本有书摘的书自动成一个笔记库（按最近更新倒序；书已软删除的仍列出）
    final bookCounts = <String, int>{};
    final bookWithNotes = <String, int>{};
    final bookLatest = <String, int>{};
    for (final n in _notes) {
      if (n.deletedAt != null || n.kind != NoteKind.excerpt || n.bookId == null) continue;
      final bid = n.bookId!;
      bookCounts[bid] = (bookCounts[bid] ?? 0) + 1;
      if (n.body.trim().isNotEmpty) {
        bookWithNotes[bid] = (bookWithNotes[bid] ?? 0) + 1;
      }
      final prev = bookLatest[bid];
      if (prev == null || n.updatedAt > prev) {
        bookLatest[bid] = n.updatedAt;
      }
    }

    final bookIds = bookCounts.keys.toList()
      ..sort((a, b) => (bookLatest[b] ?? 0).compareTo(bookLatest[a] ?? 0));

    for (final bid in bookIds) {
      Book? bookObj;
      for (final b in _books) {
        if (b.id == bid) {
          bookObj = b;
          break;
        }
      }
      result.add(
        NotebookSummary(
          kind: NotebookKind.book,
          id: bid,
          title: bookObj?.title ?? '未知书籍',
          coverPath: bookObj?.coverPath,
          count: bookCounts[bid]!,
          withNoteCount: bookWithNotes[bid] ?? 0,
          latestUpdatedAt: bookLatest[bid],
          bookDeleted: bookObj == null || bookObj.deletedAt != null,
        ),
      );
    }

    return result;
  }

  String? _bookTitle(String? bookId) {
    if (bookId == null) return null;
    for (final b in _books) {
      if (b.id == bookId) return b.title;
    }
    return null;
  }

  bool _isBookDeleted(String? bookId) {
    if (bookId == null) return true;
    for (final b in _books) {
      if (b.id == bookId) return b.deletedAt != null;
    }
    return true;
  }

  Highlight? _findHighlight(String? highlightId) {
    if (highlightId == null) return null;
    for (final h in _highlights) {
      if (h.id == highlightId) return h;
    }
    return null;
  }

  String _makePreview(Note note) {
    if (note.kind == NoteKind.excerpt) {
      final t = note.textBody.trim();
      return t.length > 120 ? t.substring(0, 120) : t;
    }
    final lines = note.textBody.split('\n');
    var skippedTitle = note.title.trim().isNotEmpty; // 有显式标题时正文第一行不是标题，不扣（与数据层一致）
    final rest = <String>[];
    for (final line in lines) {
      final t = line.trim();
      if (!skippedTitle && t.isNotEmpty) {
        skippedTitle = true;
        continue;
      }
      if (skippedTitle && t.isNotEmpty) {
        rest.add(t);
      }
    }
    final joined = rest.join(' ');
    return joined.length > 120 ? joined.substring(0, 120) : joined;
  }

  NoteSummary _toSummary(Note note) {
    final hl = note.kind == NoteKind.excerpt ? _findHighlight(note.highlightId) : null;
    return NoteSummary(
      note: note,
      preview: _makePreview(note),
      highlight: hl,
      bookTitle: note.kind == NoteKind.excerpt ? _bookTitle(note.bookId) : null,
      bookDeleted: note.kind == NoteKind.excerpt ? _isBookDeleted(note.bookId) : false,
    );
  }

  List<NoteSummary> _filterNotes(NoteQuery query) {
    final q = query.search?.trim().toLowerCase();
    final matched = <NoteSummary>[];
    for (final n in _notes) {
      if (n.deletedAt != null) continue;
      if (query.kind != null && n.kind != query.kind) continue;
      if (query.folderId != null && n.folderId != query.folderId) continue;
      if (query.bookId != null && n.bookId != query.bookId) continue;
      final summary = _toSummary(n);
      if (q != null && q.isNotEmpty) {
        final inBody = n.body.toLowerCase().contains(q) || n.title.toLowerCase().contains(q);
        final inQuote = summary.highlight?.text.toLowerCase().contains(q) ?? false;
        final inBook = summary.bookTitle?.toLowerCase().contains(q) ?? false;
        if (!inBody && !inQuote && !inBook) continue;
      }
      matched.add(summary);
    }
    matched.sort((a, b) {
      if (a.note.pinned != b.note.pinned) return a.note.pinned ? -1 : 1;
      return b.note.updatedAt.compareTo(a.note.updatedAt);
    });
    return matched;
  }

  @override
  Future<List<NoteSummary>> notes(NoteQuery query) async {
    final all = _filterNotes(query);
    if (query.offset >= all.length) return const [];
    final end = (query.offset + query.limit).clamp(0, all.length);
    return all.sublist(query.offset, end);
  }

  @override
  Future<int> noteCount(NoteQuery query) async => _filterNotes(query).length;

  @override
  Future<NoteSummary?> note(String id) async {
    for (final n in _notes) {
      if (n.id == id && n.deletedAt == null) return _toSummary(n);
    }
    return null;
  }

  @override
  Future<Note> createSticky({String folderId = kDefaultFolderId, String body = '', String title = ''}) async {
    final now = _now();
    final note = Note(
      id: _nextId('note'),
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
    _notes.add(note);
    _emit({Tables.notes});
    return note;
  }

  @override
  Future<void> updateBody(String noteId, String body) async {
    final index = _notes.indexWhere((n) => n.id == noteId && n.deletedAt == null);
    if (index < 0) throw DataException('updateBody', '便签不存在: $noteId');
    updateBodyCalls.add((noteId, body));
    final n = _notes[index];
    _notes[index] = n.copyWith(body: body, marks: NoteText.remap(n.body, body, n.marks), updatedAt: _now());
    _emit({Tables.notes});
  }

  @override
  Future<void> updateNote(String noteId, {String? title, String? body, List<NoteMark>? marks}) async {
    final index = _notes.indexWhere((n) => n.id == noteId && n.deletedAt == null);
    if (index < 0) throw DataException('updateNote', '便签不存在: $noteId');
    updateNoteCalls.add(
      UpdateNoteCall(
        noteId,
        title: title,
        body: body,
        marks: marks == null ? null : List<NoteMark>.from(marks),
      ),
    );
    final n = _notes[index];
    final newMarks = marks ?? (body == null ? n.marks : NoteText.remap(n.body, body, n.marks));
    _notes[index] = n.copyWith(title: title, body: body, marks: newMarks, updatedAt: _now());
    _emit({Tables.notes});
  }

  @override
  Future<void> setPinned(List<String> noteIds, bool pinned) async {
    final idSet = noteIds.toSet();
    for (var i = 0; i < _notes.length; i++) {
      final n = _notes[i];
      if (idSet.contains(n.id) && n.deletedAt == null) {
        _notes[i] = n.copyWith(pinned: pinned);
      }
    }
    _emit({Tables.notes});
  }

  @override
  Future<void> moveNotes(List<String> noteIds, String folderId) async {
    if (!_folders.any((f) => f.id == folderId)) {
      throw DataException('moveNotes', '文件夹不存在: $folderId');
    }
    final idSet = noteIds.toSet();
    for (final n in _notes) {
      if (idSet.contains(n.id) && n.kind == NoteKind.excerpt) {
        throw DataException('moveNotes', '书摘便签不能移动到普通文件夹');
      }
    }
    for (var i = 0; i < _notes.length; i++) {
      final n = _notes[i];
      if (idSet.contains(n.id) && n.deletedAt == null) {
        _notes[i] = n.copyWith(folderId: folderId);
      }
    }
    _emit({Tables.notes});
  }

  @override
  Future<UndoToken> deleteNotes(List<String> noteIds) async {
    final idSet = noteIds.toSet();
    final now = _now();
    final deletedNoteIds = <String>[];
    final deletedHlIds = <String>[];

    for (var i = 0; i < _notes.length; i++) {
      final n = _notes[i];
      if (idSet.contains(n.id) && n.deletedAt == null) {
        deletedNoteIds.add(n.id);
        _notes[i] = n.copyWith(deletedAt: now);
        if (n.highlightId != null) {
          final hIdx = _highlights.indexWhere((h) => h.id == n.highlightId && h.deletedAt == null);
          if (hIdx >= 0) {
            final h = _highlights[hIdx];
            deletedHlIds.add(h.id);
            _highlights[hIdx] = Highlight(
              id: h.id,
              bookId: h.bookId,
              cfiRange: h.cfiRange,
              text: h.text,
              color: h.color,
              style: h.style,
              chapter: h.chapter,
              fraction: h.fraction,
              hidden: h.hidden,
              createdAt: h.createdAt,
              updatedAt: h.updatedAt,
              deletedAt: now,
            );
          }
        }
      }
    }
    _emit({Tables.notes, if (deletedHlIds.isNotEmpty) Tables.highlights});
    return _FakeUndoToken(UndoKind.deletedNotes, deletedNoteIds.length, () async {
      final nSet = deletedNoteIds.toSet();
      final hSet = deletedHlIds.toSet();
      for (var i = 0; i < _notes.length; i++) {
        final n = _notes[i];
        if (nSet.contains(n.id)) {
          _notes[i] = n.copyWith(deletedAt: null); // 撤销删除
        }
      }
      for (var i = 0; i < _highlights.length; i++) {
        final h = _highlights[i];
        if (hSet.contains(h.id)) {
          _highlights[i] = Highlight(
            id: h.id,
            bookId: h.bookId,
            cfiRange: h.cfiRange,
            text: h.text,
            color: h.color,
            style: h.style,
            chapter: h.chapter,
            fraction: h.fraction,
            hidden: h.hidden,
            createdAt: h.createdAt,
            updatedAt: h.updatedAt,
          );
        }
      }
      _emit({Tables.notes, if (deletedHlIds.isNotEmpty) Tables.highlights});
    });
  }

  // ---- SettingsStore ----
  @override
  Future<String?> get(String key) async => _settings[key];

  @override
  Future<void> set(String key, String value) async {
    _settings[key] = value;
  }
}

class FakeReaderLauncher implements ReaderLauncher {
  final List<OpenBookCall> openCalls = [];

  @override
  Future<void> openBook(BuildContext context, String bookId, {String? cfi, String? highlightId}) async {
    openCalls.add(OpenBookCall(bookId, cfi: cfi, highlightId: highlightId));
  }
}

class FakeBookImporter implements BookImporter {
  final FakeDataStore store;
  final List<ImportResult> Function(List<String> paths)? customHandler;
  final List<List<String>> importCalls = [];

  FakeBookImporter(this.store, {this.customHandler});

  @override
  Future<List<ImportResult>> importFiles(
    List<String> paths, {
    void Function(int done, int total)? onProgress,
  }) async {
    importCalls.add(List<String>.from(paths));
    if (customHandler != null) {
      final results = customHandler!(paths);
      onProgress?.call(paths.length, paths.length);
      return results;
    }
    final results = <ImportResult>[];
    for (var i = 0; i < paths.length; i++) {
      final path = paths[i];
      final name = path.split(RegExp(r'[/\\]')).last;
      final book = Book(
        id: 'imported-${DateTime.now().microsecondsSinceEpoch}-$i',
        title: name.replaceAll(RegExp(r'\.[^.]+$'), ''),
        author: '',
        format: name.toLowerCase().endsWith('.pdf') ? BookFormat.pdf : BookFormat.epub,
        filePath: path,
        readerFilePath: path,
        fileHash: 'hash-$name-$i',
        sizeBytes: 1024 * 1024,
        coverPath: null,
        shelfId: kDefaultShelfId,
        addedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
      );
      await store.insertBook(book);
      results.add(ImportResult.ok(book));
      onProgress?.call(i + 1, paths.length);
    }
    return results;
  }
}

/// 生成一套带作者真实书名样本的开发预览 / 测试 AppServices。
class FakeAppEnv {
  final FakeDataStore store;
  final FakeReaderLauncher reader;
  final FakeBookImporter importer;
  final NoteLauncher noteLauncher;
  final MemoryDiagnostics diagnostics = MemoryDiagnostics();
  final ManualIntake intake = ManualIntake();
  final FakeAttachmentStore attachments = FakeAttachmentStore();
  late final AppServices services;

  FakeAppEnv._({
    required this.store,
    required this.reader,
    required this.importer,
    required this.noteLauncher,
  }) {
    services = AppServices(
      library: store,
      annotations: store,
      notes: store,
      importer: importer,
      reader: reader,
      noteLauncher: noteLauncher,
      settings: store,
      diagnostics: diagnostics,
      intake: intake,
      attachments: attachments,
    );
  }

  /// 空环境（无书、无便签，仅默认书架和默认文件夹）。
  factory FakeAppEnv.empty() {
    final store = FakeDataStore();
    return FakeAppEnv._(
      store: store,
      reader: FakeReaderLauncher(),
      importer: FakeBookImporter(store),
      noteLauncher: const NoteLauncherImpl(),
    );
  }

  /// 预填充作者真实书名样本与书摘/便签数据。
  factory FakeAppEnv.populated() {
    final t0 = DateTime.utc(2026, 12, 10, 8).millisecondsSinceEpoch;
    final store = FakeDataStore(initialClockMs: t0);

    // 书架
    store.seedShelf(Shelf(id: 'shelf-history', name: '社科历史', sortOrder: 1, createdAt: t0 + 1));
    store.seedShelf(Shelf(id: 'shelf-go', name: '围棋', sortOrder: 2, createdAt: t0 + 2));

    // 作者真实样本书
    store.seedBook(Book(
      id: 'book-xiangtu',
      title: '乡土中国（修订本）',
      author: '费孝通 刘豪兴',
      format: BookFormat.epub,
      filePath: '/books/book-xiangtu/source.epub',
      readerFilePath: '/books/book-xiangtu/source.epub',
      fileHash: 'hash-xiangtu',
      sizeBytes: 2100000,
      coverPath: null,
      shelfId: 'shelf-history',
      addedAt: t0 + 10,
      lastOpenedAt: t0 + 900,
      progressCfi: 'epubcfi(/6/8!/4/2/1:0)',
      progressFraction: 0.42,
      progressChapter: '第四章 差序格局',
    ));
    store.seedBook(Book(
      id: 'book-shiji',
      title: '史记',
      author: '司马迁',
      format: BookFormat.epub,
      filePath: '/books/book-shiji/source.epub',
      readerFilePath: '/books/book-shiji/source.epub',
      fileHash: 'hash-shiji',
      sizeBytes: 6800000,
      coverPath: null,
      shelfId: 'shelf-history',
      addedAt: t0 + 20,
      lastOpenedAt: t0 + 800,
      progressCfi: 'epubcfi(/6/12!/4/6/1:0)',
      progressFraction: 0.18,
    ));
    store.seedBook(Book(
      id: 'book-sapiens',
      title: '人类简史从动物到上帝(完整版)',
      author: '哈拉里·尤瓦尔·诺亚·哈拉里, 林俊宏',
      format: BookFormat.epub,
      filePath: '/books/book-sapiens/source.epub',
      readerFilePath: '/books/book-sapiens/source.epub',
      fileHash: 'hash-sapiens',
      sizeBytes: 4200000,
      coverPath: null,
      shelfId: kDefaultShelfId,
      addedAt: t0 + 30,
      lastOpenedAt: t0 + 700,
      progressCfi: 'epubcfi(/6/4!/4/2/1:0)',
      progressFraction: 0.65,
    ));
    store.seedBook(Book(
      id: 'book-go',
      title: '围棋入门必读',
      author: '《围棋入门必读》编写组',
      format: BookFormat.pdf,
      filePath: '/books/book-go/source.pdf',
      readerFilePath: '/books/book-go/source.pdf',
      fileHash: 'hash-go',
      sizeBytes: 34000000,
      coverPath: null,
      shelfId: 'shelf-go',
      addedAt: t0 + 40,
      lastOpenedAt: t0 + 600,
      progressFraction: 0.12,
    ));
    store.seedBook(Book(
      id: 'book-island',
      title: '小岛经济学',
      author: '',
      format: BookFormat.pdf,
      filePath: '/books/book-island/source.pdf',
      readerFilePath: '/books/book-island/source.pdf',
      fileHash: 'hash-island',
      sizeBytes: 97000000,
      coverPath: null,
      shelfId: kDefaultShelfId,
      addedAt: t0 + 50,
    ));
    store.seedBook(Book(
      id: 'book-global',
      title: '全球通史 从史前到21世纪',
      author: '[美] 斯塔夫里阿诺斯 (L. S. Stavrianos) 著 吴象婴, 梁赤民 译',
      format: BookFormat.epub,
      filePath: '/books/book-global/source.epub',
      readerFilePath: '/books/book-global/source.epub',
      fileHash: 'hash-global',
      sizeBytes: 12000000,
      coverPath: null,
      shelfId: kDefaultShelfId,
      addedAt: t0 + 60,
    ));
    // 一本已软删除的书（用于测试书摘在原书删除后仍显示书名且回到原文置灰）
    store.seedBook(Book(
      id: 'book-deleted',
      title: '二次吸引',
      author: '“小鹿情感”专家组',
      format: BookFormat.epub,
      filePath: '/books/book-deleted/source.epub',
      readerFilePath: '/books/book-deleted/source.epub',
      fileHash: 'hash-deleted',
      sizeBytes: 1500000,
      coverPath: null,
      shelfId: kDefaultShelfId,
      addedAt: t0 + 5,
      deletedAt: t0 + 200,
    ));

    // 便签笔记库
    store.seedFolder(
      Folder(
        id: 'folder-daily',
        name: '日常记录',
        color: FolderColor.blue,
        description: '生活中的小趣味与随手想法',
        sortOrder: 1,
        createdAt: t0 + 10,
      ),
    );

    // 普通便签
    store.seedNote(Note(
      id: 'note-sticky-1',
      kind: NoteKind.sticky,
      folderId: 'folder-daily',
      bookId: null,
      highlightId: null,
      body: '每日复述\n我要向这个世界投放善意，但先守住自己的边界。',
      pinned: true,
      createdAt: t0 + 100,
      updatedAt: t0 + 950,
    ));
    store.seedNote(Note(
      id: 'note-sticky-2',
      kind: NoteKind.sticky,
      folderId: kDefaultFolderId,
      bookId: null,
      highlightId: null,
      body: '本周阅读计划\n把乡土中国的差序格局一章读完，并整理三段书摘。',
      pinned: false,
      createdAt: t0 + 110,
      updatedAt: t0 + 650,
    ));

    // 《乡土中国（修订本）》3 条书摘，其中 2 条有笔记
    store.seedHighlight(Highlight(
      id: 'hl-xt-1',
      bookId: 'book-xiangtu',
      cfiRange: 'epubcfi(/6/8!/4/2,/1:0,/1:42)',
      text: '我们的格局不是一捆一捆扎清楚的柴，而是好像把一块石头丢在水面上所发生的一圈圈推出去的波纹。',
      color: HighlightColor.yellow,
      style: HighlightStyle.highlight,
      chapter: '第四章 差序格局',
      fraction: 0.42,
      createdAt: t0 + 300,
      updatedAt: t0 + 880,
    ));
    store.seedNote(Note(
      id: 'note-xt-1',
      kind: NoteKind.excerpt,
      folderId: null,
      bookId: 'book-xiangtu',
      highlightId: 'hl-xt-1',
      body: '以「己」为中心的同心圆结构，和现代契约社会的团体格局正好相反。',
      pinned: false,
      createdAt: t0 + 300,
      updatedAt: t0 + 880,
    ));

    store.seedHighlight(Highlight(
      id: 'hl-xt-2',
      bookId: 'book-xiangtu',
      cfiRange: 'epubcfi(/6/6!/4/4,/1:0,/1:36)',
      text: '从基层上看去，中国社会是乡土性的。',
      color: HighlightColor.green,
      style: HighlightStyle.highlight,
      chapter: '第一章 乡土本色',
      fraction: 0.08,
      createdAt: t0 + 250,
      updatedAt: t0 + 750,
    ));
    store.seedNote(Note(
      id: 'note-xt-2',
      kind: NoteKind.excerpt,
      folderId: null,
      bookId: 'book-xiangtu',
      highlightId: 'hl-xt-2',
      body: '全书总纲，理解熟人社会的起点。',
      pinned: false,
      createdAt: t0 + 250,
      updatedAt: t0 + 750,
    ));

    store.seedHighlight(Highlight(
      id: 'hl-xt-3',
      bookId: 'book-xiangtu',
      cfiRange: 'epubcfi(/6/10!/4/2,/1:0,/1:28)',
      text: '熟人社会里不需要文字，面面对面的接触就够了。',
      color: HighlightColor.blue,
      style: HighlightStyle.underline,
      chapter: '第二章 文字下乡',
      fraction: 0.16,
      createdAt: t0 + 260,
      updatedAt: t0 + 700,
    ));
    store.seedNote(Note(
      id: 'note-xt-3',
      kind: NoteKind.excerpt,
      folderId: null,
      bookId: 'book-xiangtu',
      highlightId: 'hl-xt-3',
      body: '',
      pinned: false,
      createdAt: t0 + 260,
      updatedAt: t0 + 700,
    ));

    // 已删除书的书摘
    store.seedHighlight(Highlight(
      id: 'hl-del-1',
      bookId: 'book-deleted',
      cfiRange: 'epubcfi(/6/4!/4/2,/1:0,/1:20)',
      text: '情绪价值来自于真实而克制的共情。',
      color: HighlightColor.pink,
      style: HighlightStyle.highlight,
      chapter: '第一章',
      fraction: 0.25,
      createdAt: t0 + 180,
      updatedAt: t0 + 180,
    ));
    store.seedNote(Note(
      id: 'note-del-1',
      kind: NoteKind.excerpt,
      folderId: null,
      bookId: 'book-deleted',
      highlightId: 'hl-del-1',
      body: '原书删掉以后，这条笔记仍然完整保留。',
      pinned: false,
      createdAt: t0 + 180,
      updatedAt: t0 + 180,
    ));

    return FakeAppEnv._(
      store: store,
      reader: FakeReaderLauncher(),
      importer: FakeBookImporter(store),
      noteLauncher: const NoteLauncherImpl(),
    );
  }
}
