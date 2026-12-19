// 书笺 · 仓库契约（主控所有）。实现在 lib/data/（DeepSeek），界面只依赖这里的接口。
//
// 规则：
// - 所有写操作在一个 SQLite 事务里完成，失败抛 DataException，不吞错、不返回假成功。
// - 写完后在 changes 流里发出受影响的表名，界面据此重新查询。
// - 删除一律软删除并返回可撤销的句柄；真正清理由 purgeDeleted() 做（启动时清理 7 天前的）。
// - 路径（P-23）：库里只存相对 App 数据目录的路径（books/<id>/source.epub）；
//   仓库构造时拿到数据目录，读出时拼成绝对路径放进 Book，写入时再转回相对路径。界面和引擎只见绝对路径。

import 'models.dart';

class DataException implements Exception {
  final String op; // 哪个操作，如 'moveBooks'
  final String message; // 原始错误信息，原样保留
  DataException(this.op, this.message);
  @override
  String toString() => 'DataException($op): $message';
}

/// 表名常量，changes 流里发的就是这些。
abstract final class Tables {
  static const shelves = 'shelves';
  static const books = 'books';
  static const bookmarks = 'bookmarks';
  static const highlights = 'highlights';
  static const folders = 'folders';
  static const notes = 'notes';
}

abstract interface class ChangeSource {
  /// 每次提交事务后发一次，内容是本次改动过的表名集合。广播流。
  Stream<Set<String>> get changes;
}

abstract interface class LibraryRepository implements ChangeSource {
  // ---- 书架 ----
  /// 按 sortOrder 升序；默认书架永远在第一个。
  Future<List<Shelf>> shelves();
  Future<Shelf> createShelf(String name); // 名字去首尾空格；空名或与现有重名抛 DataException
  Future<void> renameShelf(String id, String name); // 默认书架抛 DataException
  /// 删除书架：其中的书全部移回默认书架（不删书）。默认书架抛 DataException。
  Future<void> deleteShelf(String id);
  Future<void> reorderShelves(List<String> orderedIds); // 默认书架不参与排序，始终 0

  // ---- 书 ----
  /// shelfId 为 null 表示全部书。排序：lastOpenedAt 降序（没读过的按 addedAt 降序排在后面）。
  Future<List<Book>> books({String? shelfId});
  Future<Book?> book(String id, {bool includeDeleted = false});
  Future<Book?> bookByHash(String fileHash); // 去重用（不含软删除的）
  Future<void> insertBook(Book book);
  Future<void> updateBookMetadata(String id, {String? title, String? author, String? coverPath});
  /// 批量移动（作者要的「批量选择，移动到相关书架」）。目标书架不存在抛 DataException。
  Future<void> moveBooks(List<String> bookIds, String shelfId);
  Future<void> saveProgress(String bookId, String cfi, double fraction, {String? chapter}); // 同时刷新 lastOpenedAt；chapter 存进 Book.progressChapter
  /// 软删除书。书签一起软删；高亮和书摘便签**保留**（便签里显示「书已删除」）。
  Future<UndoToken> deleteBooks(List<String> bookIds);
}

abstract interface class AnnotationRepository implements ChangeSource {
  Future<List<Bookmark>> bookmarks(String bookId);
  Future<Bookmark> addBookmark({required String bookId, required String cfi, required double fraction, required String label});
  Future<void> deleteBookmark(String id); // 书签删除不需要撤销，直接硬删

  Future<List<Highlight>> highlights(String bookId);
  Future<Highlight?> highlight(String id, {bool includeDeleted = false});

  /// 划线：**同一个事务里**建 Highlight + 对应的书摘便签（kind=excerpt，body = firstThought ?? ''）。返回两者。
  Future<(Highlight, Note)> createHighlight({
    required String bookId,
    required String cfiRange,
    required String text,
    required HighlightColor color,
    required HighlightStyle style,
    required String chapter,
    required double fraction,
    String? firstThought,
  });
  Future<void> updateHighlightStyle(String id, {HighlightColor? color, HighlightStyle? style});

  /// 从书里去掉划线但保留便签（hidden=true）。用于「这条划线有笔记」时的第二个选项。
  Future<void> hideHighlight(String id);

  /// 删高亮 = 连同书摘便签一起软删（它们是同一条东西的两面）。返回撤销句柄。
  Future<UndoToken> deleteHighlight(String id);

  /// 合并划线（学 Apple 图书：新划的和书上已有的划线重叠，就并成一条）。**同一个事务**里：
  /// - [keepId] 那条改成并集的位置 [cfiRange]、原文 [text]、位置比例 [fraction]，颜色样式不变；
  /// - [absorbIds] 里的划线连同书摘便签软删，它们写过的笔记按顺序接到 keepId 的笔记后面（空的跳过，格式跟着挪）。
  /// 返回合并后的划线、书摘便签和撤销句柄（撤销 = keepId 还原成原来的位置、原文、笔记，被并掉的恢复）。
  /// keepId / absorbIds 任何一条不存在或已删除、或不在同一本书，抛 DataException，什么都不改。
  Future<(Highlight, Note, UndoToken)> mergeHighlights({
    required String keepId,
    required List<String> absorbIds,
    required String cfiRange,
    required String text,
    required double fraction,
  });

  /// 按 id 批量取（阅读页「本书笔记」面板、便签详情用），含 hidden，不含软删除。
  Future<Note?> noteForHighlight(String highlightId);
}

/// 便签列表查询条件。
class NoteQuery {
  final String? folderId; // 普通便签的文件夹；null 不限
  final String? bookId; // 只看某本书的书摘；null 不限
  final NoteKind? kind; // null 不限
  final String? search; // 在正文、书摘原文、书名里搜（不区分大小写，子串匹配）
  final int limit; // 分页
  final int offset;
  const NoteQuery({this.folderId, this.bookId, this.kind, this.search, this.limit = 200, this.offset = 0});
}

abstract interface class NotesRepository implements ChangeSource {
  // ---- 文件夹 ----
  Future<List<Folder>> folders(); // sortOrder 升序，默认文件夹在第一个
  Future<Folder> createFolder(String name, {FolderColor color = FolderColor.gray, String description = ''});
  /// 改名、改颜色、改描述（照 ColorOS「新建笔记库」弹窗；只改传了的字段）。
  Future<void> updateFolder(String id, {String? name, FolderColor? color, String? description});
  Future<void> deleteFolder(String id); // 其中便签移回默认文件夹

  /// 便签页的全部笔记库：先自建笔记库（sortOrder 升序，默认在第一个），再「每本书一个」的书摘笔记库
  /// （按最近更新倒序；书已软删除的仍列出，bookDeleted=true）。计数和最近时间在 SQL 里聚合。
  /// 取代原来的 excerptBooks()（反重力交付报告建议 2：界面不再拉 1000 条在内存里数）。
  Future<List<NotebookSummary>> notebooks();

  // ---- 便签 ----
  /// 排序：置顶在前，组内按 updatedAt 降序。
  Future<List<NoteSummary>> notes(NoteQuery query);
  Future<int> noteCount(NoteQuery query);
  Future<NoteSummary?> note(String id);

  Future<Note> createSticky({String folderId = kDefaultFolderId, String body = '', String title = ''});
  /// 改正文（普通便签和书摘便签都用这个），刷新 updatedAt。正文变了而样式没跟着传时，
  /// 实现方用 NoteText.remap 把已存的样式区间搬到新位置，不让样式错位。
  Future<void> updateBody(String noteId, String body);

  /// 一次改标题 / 正文 / 样式（只改传了的字段），刷新 updatedAt。编辑页用这个。
  /// 传了 marks 就原样存（调用方已和 body 对齐）；只传 body 不传 marks 时同 updateBody 的搬移规则。
  Future<void> updateNote(String noteId, {String? title, String? body, List<NoteMark>? marks});

  Future<void> setPinned(List<String> noteIds, bool pinned);
  Future<void> moveNotes(List<String> noteIds, String folderId); // 书摘便签不能移，抛 DataException
  /// 删便签。书摘便签会连带软删它的高亮（书里的划线也消失）。
  Future<UndoToken> deleteNotes(List<String> noteIds);
}

/// 撤销句柄删掉的是什么。提示语由界面按语言拼（L10n.undoMessage），数据层不写文字。
enum UndoKind { deletedBooks, deletedHighlight, deletedNotes, mergedHighlights }

/// 撤销句柄：调用 undo() 恢复本次软删除的全部行（同一事务）。
abstract interface class UndoToken {
  UndoKind get kind;
  int get count; // 这次删了几项（deletedHighlight 恒为 1；mergedHighlights = 并成一条的划线共几条）
  Future<void> undo();
}

/// 键值设置（阅读排版、书库视图等），存在同一个 SQLite 里，随数据一起备份（P-36）。
abstract interface class SettingsStore {
  Future<String?> get(String key);
  Future<void> set(String key, String value);
}

/// 启动时调用：真正删除 7 天前软删除的行与书文件。
abstract interface class Maintenance {
  /// P-27：删书只清理书文件并把 books 行标记为 purged，行本身保留，书摘便签永远能显示书名。
  Future<int> purgeDeleted({Duration olderThan = const Duration(days: 7)});
}
