// 开发预览 / 界面测试用的附件仓库：记录放内存，文件放一个临时目录。
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../contracts/attachments.dart';

class FakeAttachmentStore implements AttachmentStore {
  FakeAttachmentStore([Directory? root]) : _rootOverride = root;
  final Directory? _rootOverride;
  Directory? _root;
  Directory get root => _root ??= _rootOverride ?? Directory.systemTemp.createTempSync('shujian_fake_attach_');

  final Map<String, NoteAttachment> items = {};
  int _seq = 0;
  int _clock = 1000;

  File _fileFor(String id, String name) {
    final ext = p.extension(name);
    return File(p.join(root.path, '$id${ext.isEmpty ? '.bin' : ext}'));
  }

  String _nextId() => 'att-${++_seq}';

  /// 先写好文件再调这个记账（和真仓库一样：记录出现时文件已经在了）。
  NoteAttachment _put(String id, String noteId, AttachmentKind kind,
      {required String name, required String mime, int size = 0, int? width, int? height, String data = '', bool hasFile = true}) {
    final now = ++_clock;
    final a = NoteAttachment(
      id: id,
      noteId: noteId,
      kind: kind,
      name: name,
      mime: mime,
      sizeBytes: size,
      width: width,
      height: height,
      data: data,
      hasFile: hasFile,
      createdAt: now,
      updatedAt: now,
    );
    items[id] = a;
    return a;
  }

  @override
  Future<NoteAttachment> importFile(String noteId, AttachmentKind kind, File source,
      {String? name, String? mime, int? width, int? height}) async {
    final n = name ?? p.basename(source.path);
    final id = _nextId();
    await source.copy(_fileFor(id, n).path);
    return _put(id, noteId, kind, name: n, mime: mime ?? '', width: width, height: height, size: await source.length());
  }

  @override
  Future<NoteAttachment> saveBytes(String noteId, AttachmentKind kind, Uint8List bytes,
      {required String name, required String mime, int? width, int? height, String data = ''}) async {
    final id = _nextId();
    await _fileFor(id, name).writeAsBytes(bytes, flush: true);
    return _put(id, noteId, kind, name: name, mime: mime, width: width, height: height, data: data, size: bytes.length);
  }

  @override
  Future<NoteAttachment> saveData(String noteId, AttachmentKind kind, String data, {required String name}) async =>
      _put(_nextId(), noteId, kind, name: name, mime: 'application/json', data: data, hasFile: false);

  @override
  Future<NoteAttachment> update(String id, {Uint8List? bytes, String? data, int? width, int? height}) async {
    final c = items[id];
    if (c == null) throw StateError('附件不存在：$id');
    if (bytes != null) await _fileFor(id, c.name).writeAsBytes(bytes, flush: true);
    final a = NoteAttachment(
      id: c.id,
      noteId: c.noteId,
      kind: c.kind,
      name: c.name,
      mime: c.mime,
      sizeBytes: bytes?.length ?? c.sizeBytes,
      width: width ?? c.width,
      height: height ?? c.height,
      data: data ?? c.data,
      hasFile: c.hasFile,
      createdAt: c.createdAt,
      updatedAt: ++_clock,
    );
    items[id] = a;
    return a;
  }

  @override
  Future<NoteAttachment?> byId(String id) async => items[id];

  @override
  Future<List<NoteAttachment>> forNote(String noteId) async =>
      [for (final a in items.values) if (a.noteId == noteId) a];

  @override
  File fileOf(NoteAttachment a) => _fileFor(a.id, a.name);

  void dispose() {
    final r = _root;
    if (r != null && _rootOverride == null && r.existsSync()) r.deleteSync(recursive: true);
  }
}
