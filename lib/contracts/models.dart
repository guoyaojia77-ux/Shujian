// 书笺 · 数据契约（主控所有，下手不得修改；要改先在交付报告里提）
//
// 约定：
// - 所有 id 是字符串（UUID v4 或固定常量），时间一律 UTC 毫秒（int）。
// - 「软删除」= deletedAt 非空；列表默认不返回软删除的行，撤销时清空 deletedAt。
// - 位置一律用 EPUB CFI 字符串（foliate-js 生成），百分比 fraction 取 0.0–1.0。
import 'note_text.dart';
export 'note_text.dart';

/// 默认书架：固定存在，不能删、不能改名。新导入的书都进这里。
const String kDefaultShelfId = 'default';

/// 默认便签文件夹：固定存在，不能删。新建普通便签默认进这里。
const String kDefaultFolderId = 'default';

/// 建库时给默认书架、默认文件夹种下的名字。界面显示时，名字还是它就按界面语言显示「默认」（L10nNames）。
const String kSeededDefaultName = '默认';

/// 支持的格式。txt 在导入时会被格式适配器转成 EPUB（readerFilePath 指向生成的 .epub）。
enum BookFormat { epub, pdf, mobi, azw3, fb2, fbz, cbz, txt }

class Shelf {
  final String id;
  final String name;
  final int sortOrder; // 越小越靠前；默认书架固定 0
  final int createdAt;
  const Shelf({required this.id, required this.name, required this.sortOrder, required this.createdAt});
  bool get isDefault => id == kDefaultShelfId;
}

class Book {
  final String id;
  final String title;
  final String author; // 不知道就是空串，界面显示「佚名」
  final BookFormat format;

  /// 原文件复制进 App 私有目录后的绝对路径（库里存相对路径 `books/<id>/source.<ext>`，见 P-23）。
  final String filePath;

  /// 交给阅读引擎打开的文件。多数格式 == filePath；txt 是生成的 `books/<id>/book.epub`。
  final String readerFilePath;

  /// 原文件内容 sha256（十六进制小写），用于导入去重。
  final String fileHash;
  final int sizeBytes;

  /// 封面图片绝对路径（`books/<id>/cover.jpg|png`）；没有封面为 null，界面画书名占位封面。
  final String? coverPath;
  final String shelfId;
  final int addedAt;
  final int? lastOpenedAt;
  final String? progressCfi;
  final double progressFraction; // 0.0–1.0
  final String? progressChapter; // 读到的章节名（继续阅读卡片显示；反重力交付报告建议 1）
  final int? deletedAt;

  const Book({
    required this.id,
    required this.title,
    required this.author,
    required this.format,
    required this.filePath,
    required this.readerFilePath,
    required this.fileHash,
    required this.sizeBytes,
    required this.coverPath,
    required this.shelfId,
    required this.addedAt,
    this.lastOpenedAt,
    this.progressCfi,
    this.progressFraction = 0,
    this.progressChapter,
    this.deletedAt,
  });

  Book copyWith({
    String? title,
    String? author,
    String? coverPath,
    String? shelfId,
    int? lastOpenedAt,
    String? progressCfi,
    double? progressFraction,
    String? progressChapter,
    bool clearCover = false,
  }) =>
      Book(
        id: id,
        title: title ?? this.title,
        author: author ?? this.author,
        format: format,
        filePath: filePath,
        readerFilePath: readerFilePath,
        fileHash: fileHash,
        sizeBytes: sizeBytes,
        coverPath: clearCover ? null : (coverPath ?? this.coverPath),
        shelfId: shelfId ?? this.shelfId,
        addedAt: addedAt,
        lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
        progressCfi: progressCfi ?? this.progressCfi,
        progressFraction: progressFraction ?? this.progressFraction,
        progressChapter: progressChapter ?? this.progressChapter,
        deletedAt: deletedAt,
      );
}

class Bookmark {
  final String id;
  final String bookId;
  final String cfi;
  final double fraction;
  final String label; // 章节名；拿不到就空串
  final int createdAt;
  const Bookmark({required this.id, required this.bookId, required this.cfi, required this.fraction, required this.label, required this.createdAt});
}

/// 五色。界面色值由主题决定（浅/深色各一套），存库只存名字。
enum HighlightColor { yellow, green, blue, pink, purple }

enum HighlightStyle { highlight, underline }

class Highlight {
  final String id;
  final String bookId;

  /// foliate-js 生成的区间 CFI，形如 epubcfi(/6/14!/4/2,/1:0,/1:12)
  final String cfiRange;

  /// 被划中的原文（选区纯文本，保留原样，不截断）
  final String text;
  final HighlightColor color;
  final HighlightStyle style;
  final String chapter; // 所在章节名，拿不到为空串
  final double fraction; // 在全书中的位置 0–1，便签里显示「42%」

  /// 只从书里去掉了划线、但笔记保留在便签里（阅读页删有笔记的划线时可选）。
  /// hidden 的高亮不画在书上；书摘便签照常显示原文，「回到原文」仍可跳到这个位置。
  final bool hidden;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  const Highlight({
    required this.id,
    required this.bookId,
    required this.cfiRange,
    required this.text,
    required this.color,
    required this.style,
    required this.chapter,
    required this.fraction,
    this.hidden = false,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });
}

/// sticky = 普通便签；excerpt = 书摘便签（每条高亮恰好对应一条，双向绑定）。
enum NoteKind { sticky, excerpt }

/// 笔记库颜色（照 ColorOS 笔记「新建笔记库」的七个色点；作者 12-14 定参考它）。
enum FolderColor { orange, red, yellow, green, blue, purple, gray }

/// 自建笔记库（普通便签的文件夹）。界面上叫「笔记库」。
class Folder {
  final String id;
  final String name;
  final FolderColor color; // 默认 gray
  final String description; // 一句话描述，可空串
  final int sortOrder;
  final int createdAt;
  const Folder({
    required this.id,
    required this.name,
    this.color = FolderColor.gray,
    this.description = '',
    required this.sortOrder,
    required this.createdAt,
  });
  bool get isDefault => id == kDefaultFolderId;
}

/// 笔记库的两种来源：自建的，和「每本书自动就是一个笔记库」（作者 12-14：每本书单独有自己的笔记库）。
enum NotebookKind { folder, book }

/// 便签页「笔记库」网格和手风琴用的汇总（一次查询聚合好，不在界面里拉全部便签再数）。
class NotebookSummary {
  final NotebookKind kind;
  final String id; // folder → Folder.id；book → Book.id
  final String title; // 笔记库名 / 书名
  final FolderColor? color; // 只有 folder 有
  final String? coverPath; // 只有 book 有（绝对路径，可能为空）
  final int count; // 便签数（book：书摘条数）
  final int withNoteCount; // book：写了笔记的书摘条数；folder 等于 count
  final int? latestUpdatedAt; // 最近一条的 updatedAt；空库为 null
  final bool bookDeleted; // book 已被软删除（仍显示，标「书已删除」）
  const NotebookSummary({
    required this.kind,
    required this.id,
    required this.title,
    this.color,
    this.coverPath,
    required this.count,
    required this.withNoteCount,
    this.latestUpdatedAt,
    this.bookDeleted = false,
  });
}

class Note {
  final String id;
  final NoteKind kind;

  /// 普通便签所在文件夹。书摘便签不属于任何自建文件夹（为 null），按 bookId 归到「书」分类下。
  final String? folderId;
  final String? bookId; // excerpt 必填
  final String? highlightId; // excerpt 必填，一一对应

  /// 笔记正文（纯文本，可多行）。
  /// - 普通便签：整篇便签；标题 = 正文第一个非空行（界面推导，不单独存）。
  /// - 书摘便签：原文下面那一整块笔记（作者 12-14 定：上原文、下一整块笔记，不做时间线）；没写就是空串。
  final String body;

  /// 标题（作者 12-14 定：用户自己点 ＋ 建的便签要有标题）。空串 = 没写，界面退回用正文第一行。
  /// 书摘便签不用标题（它的「标题」就是原文）。
  final String title;

  /// 正文上的样式区间（加粗/下划线/字色），见 note_text.dart。正文本身仍是纯文本。
  final List<NoteMark> marks;
  final bool pinned;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  const Note({
    required this.id,
    required this.kind,
    required this.folderId,
    required this.bookId,
    required this.highlightId,
    required this.body,
    this.title = '',
    this.marks = const [],
    required this.pinned,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  static const _keep = Object();

  /// 改几个字段、其余原样保留（含标题、样式）。可空字段要清空时显式传 null。
  Note copyWith({
    Object? folderId = _keep,
    String? body,
    String? title,
    List<NoteMark>? marks,
    bool? pinned,
    int? updatedAt,
    Object? deletedAt = _keep,
  }) =>
      Note(
        id: id,
        kind: kind,
        folderId: identical(folderId, _keep) ? this.folderId : folderId as String?,
        bookId: bookId,
        highlightId: highlightId,
        body: body ?? this.body,
        title: title ?? this.title,
        marks: marks ?? this.marks,
        pinned: pinned ?? this.pinned,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: identical(deletedAt, _keep) ? this.deletedAt : deletedAt as int?,
      );

  /// 正文去掉附件占位字后的纯文字（预览、标题、搜索用）。附件本身在 marks 的 embed 区间里。
  String get textBody => body.contains(kEmbedChar) ? body.replaceAll(kEmbedChar, '') : body;

  /// 普通便签的标题：写了标题就用标题；否则用正文第一个非空行；全空时用 [untitled]
  /// （界面传当前语言的「新便签」）。
  String stickyTitle(String untitled) {
    if (title.trim().isNotEmpty) return title.trim();
    for (final line in textBody.split('\n')) {
      final t = line.trim();
      if (t.isNotEmpty) return t;
    }
    return untitled;
  }
}

/// 列表页用的一行：便签 + 预览所需的关联信息（一次查询拿齐，避免 N+1）。
class NoteSummary {
  final Note note;

  /// 普通便签：去掉标题行后正文的前 120 字；书摘：笔记正文前 120 字（没写为空串）。
  final String preview;
  final Highlight? highlight; // excerpt 才有（含原文、颜色）
  final String? bookTitle; // excerpt 才有；书被删也保留书名
  final bool bookDeleted; // 书已删除 → 「回到原文」置灰
  const NoteSummary({
    required this.note,
    required this.preview,
    required this.highlight,
    required this.bookTitle,
    required this.bookDeleted,
  });
}
