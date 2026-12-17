// 便签附件的 SQLite + 文件实现。文件放在 <dataDir>/attachments/<noteId>/<附件id>.<扩展名>。
//
// 附件行和文件都不随便签正文里占位字的删除而立刻删掉：删了还能撤回。
// 便签被彻底清除时再一起清（目前便签只有软删除，附件跟着留着）。
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../contracts/attachments.dart';
import '../contracts/repositories.dart' show DataException;
import 'database.dart';
import 'ids.dart';

class SqliteAttachmentStore implements AttachmentStore {
  SqliteAttachmentStore(this._db);
  final AppDatabase _db;

  Database get _raw => _db.database;

  int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;

  String _ext(String name, String mime) {
    final e = p.extension(name).toLowerCase();
    if (e.isNotEmpty && e.length <= 8) return e;
    return switch (mime) {
      'image/png' => '.png',
      'image/jpeg' => '.jpg',
      'image/webp' => '.webp',
      _ => '',
    };
  }

  String _relPath(String noteId, String id, String ext) => p.posix.join('attachments', noteId, '$id$ext');

  @override
  File fileOf(NoteAttachment a) {
    if (!a.hasFile) throw StateError('附件 ${a.id}（${a.kind.name}）没有文件');
    final rows = _raw.select('SELECT file_path FROM attachments WHERE id = ?', [a.id]);
    final rel = rows.isEmpty ? null : rows.first['file_path'] as String?;
    if (rel == null) throw StateError('附件 ${a.id} 的文件路径为空');
    return File(p.joinAll([_db.dataDir, ...p.posix.split(rel)]));
  }

  NoteAttachment _fromRow(Row r) => NoteAttachment(
        id: r['id'] as String,
        noteId: r['note_id'] as String,
        kind: AttachmentKind.values.asNameMap()[r['kind'] as String] ??
            (throw DataException('attachment', '附件 ${r['id']} 的类型认不出：${r['kind']}')),
        name: r['name'] as String,
        mime: r['mime'] as String,
        sizeBytes: r['size_bytes'] as int,
        width: r['width'] as int?,
        height: r['height'] as int?,
        data: r['data'] as String,
        hasFile: r['file_path'] != null,
        createdAt: r['created_at'] as int,
        updatedAt: r['updated_at'] as int,
      );

  void _requireNote(String noteId, String op) {
    if (_raw.select('SELECT 1 FROM notes WHERE id = ?', [noteId]).isEmpty) {
      throw DataException(op, '便签不存在：$noteId');
    }
  }

  Future<NoteAttachment> _insert(String op, String noteId, AttachmentKind kind,
      {required String name,
      required String mime,
      Future<int> Function(File target)? writeFile,
      int? width,
      int? height,
      String data = ''}) async {
    _requireNote(noteId, op);
    final id = newId();
    String? rel;
    var size = 0;
    File? written;
    if (writeFile != null) {
      rel = _relPath(noteId, id, _ext(name, mime));
      written = File(p.joinAll([_db.dataDir, ...p.posix.split(rel)]));
      await written.parent.create(recursive: true);
      try {
        size = await writeFile(written);
      } catch (e) {
        if (await written.exists()) await written.delete();
        throw DataException(op, '写附件文件失败：$e');
      }
    }
    final now = _now();
    try {
      _raw.execute(
        'INSERT INTO attachments(id, note_id, kind, name, mime, file_path, size_bytes, width, height, data, '
        'created_at, updated_at) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [id, noteId, kind.name, name, mime, rel, size, width, height, data, now, now],
      );
    } catch (e) {
      if (written != null && await written.exists()) await written.delete();
      throw DataException(op, e.toString());
    }
    return (await byId(id))!;
  }

  @override
  Future<NoteAttachment> importFile(String noteId, AttachmentKind kind, File source,
          {String? name, String? mime, int? width, int? height}) =>
      _insert('importAttachment', noteId, kind,
          name: name ?? p.basename(source.path),
          mime: mime ?? '',
          width: width,
          height: height, writeFile: (target) async {
        await source.copy(target.path);
        return target.length();
      });

  @override
  Future<NoteAttachment> saveBytes(String noteId, AttachmentKind kind, Uint8List bytes,
          {required String name, required String mime, int? width, int? height, String data = ''}) =>
      _insert('saveAttachment', noteId, kind,
          name: name, mime: mime, width: width, height: height, data: data, writeFile: (target) async {
        await target.writeAsBytes(bytes, flush: true);
        return bytes.length;
      });

  @override
  Future<NoteAttachment> saveData(String noteId, AttachmentKind kind, String data, {required String name}) =>
      _insert('saveAttachmentData', noteId, kind, name: name, mime: 'application/json', data: data);

  @override
  Future<NoteAttachment> update(String id, {Uint8List? bytes, String? data, int? width, int? height}) async {
    final current = await byId(id);
    if (current == null) throw DataException('updateAttachment', '附件不存在：$id');
    var size = current.sizeBytes;
    if (bytes != null) {
      final f = fileOf(current);
      // 先写临时文件再换名，写一半出错不会把原图弄坏
      final tmp = File('${f.path}.part');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(f.path);
      size = bytes.length;
    }
    _raw.execute(
      'UPDATE attachments SET data = ?, size_bytes = ?, width = ?, height = ?, updated_at = ? WHERE id = ?',
      [data ?? current.data, size, width ?? current.width, height ?? current.height, _now(), id],
    );
    return (await byId(id))!;
  }

  @override
  Future<NoteAttachment?> byId(String id) async {
    final rows = _raw.select('SELECT * FROM attachments WHERE id = ?', [id]);
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  @override
  Future<List<NoteAttachment>> forNote(String noteId) async =>
      [for (final r in _raw.select('SELECT * FROM attachments WHERE note_id = ? ORDER BY created_at', [noteId])) _fromRow(r)];
}
