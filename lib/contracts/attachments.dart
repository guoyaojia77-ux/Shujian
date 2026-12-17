// 书笺 · 便签附件契约（主控所有）。
// 便签里能放的东西：图片（相册、拍摄、扫描文档）、涂鸦、表格、任意文件。
// 正文里怎么摆由 note_text.dart 的 embed 区间决定；这里只管附件本身存哪、怎么取。
import 'dart:io';
import 'dart:typed_data';

enum AttachmentKind {
  image, // 相册、拍摄、扫描文档
  doodle, // 涂鸦：文件是导出的 PNG，data 存笔画（再次编辑用）
  table, // 表格：没有文件，data 存 JSON（TableData）
  file, // 任意文件：显示成一张文件卡片，点开交给系统
}

class NoteAttachment {
  final String id;
  final String noteId;
  final AttachmentKind kind;
  final String name; // 给人看的名字（文件名）
  final String mime;
  final int sizeBytes;
  final int? width; // 图片、涂鸦的像素尺寸，排版时先占好位置
  final int? height;
  final String data; // 表格 JSON / 涂鸦笔画；其他为空串
  final bool hasFile;
  final int createdAt;
  final int updatedAt;
  const NoteAttachment({
    required this.id,
    required this.noteId,
    required this.kind,
    required this.name,
    required this.mime,
    required this.sizeBytes,
    this.width,
    this.height,
    this.data = '',
    required this.hasFile,
    required this.createdAt,
    required this.updatedAt,
  });

  double? get aspect => (width != null && height != null && width! > 0 && height! > 0) ? width! / height! : null;
}

abstract interface class AttachmentStore {
  /// 把外部文件复制进书笺自己的目录，建一条附件。源文件不动。
  Future<NoteAttachment> importFile(String noteId, AttachmentKind kind, File source,
      {String? name, String? mime, int? width, int? height});

  /// 直接写入字节（涂鸦导出的 PNG 等）。
  Future<NoteAttachment> saveBytes(String noteId, AttachmentKind kind, Uint8List bytes,
      {required String name, required String mime, int? width, int? height, String data = ''});

  /// 只有数据、没有文件的附件（表格）。
  Future<NoteAttachment> saveData(String noteId, AttachmentKind kind, String data, {required String name});

  /// 改附件内容（再次编辑涂鸦、表格）。传了 [bytes] 就整个替换文件。
  Future<NoteAttachment> update(String id, {Uint8List? bytes, String? data, int? width, int? height});

  Future<NoteAttachment?> byId(String id);
  Future<List<NoteAttachment>> forNote(String noteId);

  /// 附件文件的绝对路径（[NoteAttachment.hasFile] 为 false 时抛 StateError）。
  File fileOf(NoteAttachment a);
}

/// 表格附件的内容（存成 JSON 放在 [NoteAttachment.data]）。第一行当表头显示。
class TableData {
  final List<List<String>> rows;
  const TableData(this.rows);

  /// 新表格：3 行 3 列，全空。
  factory TableData.blank({int rows = 3, int cols = 3}) =>
      TableData([for (var r = 0; r < rows; r++) List<String>.filled(cols, '')]);

  int get rowCount => rows.length;
  int get colCount => rows.isEmpty ? 0 : rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);

  /// 补齐成方方正正的表（每行一样多列）。
  TableData squared() {
    final c = colCount;
    return TableData([for (final r in rows) [...r, for (var i = r.length; i < c; i++) '']]);
  }

  Map<String, Object> toJson() => {'v': 1, 'rows': rows};

  static TableData fromJson(Object? json) {
    if (json is! Map || json['rows'] is! List) throw FormatException('表格数据格式不对：$json');
    return TableData([
      for (final r in json['rows'] as List)
        [for (final c in (r is List ? r : const [])) c?.toString() ?? ''],
    ]).squared();
  }

  /// 纯文字版：一行一行，格子之间用「 | 」隔开。
  String toPlainText() => rows.map((r) => r.join(' | ')).join('\n');
}
