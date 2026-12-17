// 附件仓库：真 SQLite + 真文件。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/contracts/attachments.dart';
import 'package:shujian/contracts/note_text.dart';
import 'package:shujian/contracts/repositories.dart';
import 'package:shujian/data/attachment_store.dart';

import 'test_db.dart';

void main() {
  late TestDb t;
  late SqliteAttachmentStore store;

  setUp(() {
    t = createTestDb();
    store = SqliteAttachmentStore(t.database);
  });

  tearDown(() async {
    await t.repo.close();
    t.dispose();
  });

  test('存字节、复制文件、只存数据，三种都能按便签读回来', () async {
    final note = await t.repo.createSticky(title: '带附件');
    final png = await store.saveBytes(note.id, AttachmentKind.doodle, Uint8List.fromList([1, 2, 3]),
        name: 'doodle.png', mime: 'image/png', width: 30, height: 20, data: '{"s":[]}');
    final src = File('${t.dir.path}/外面的文件.pdf')..writeAsBytesSync(List.filled(10, 7));
    final pdf = await store.importFile(note.id, AttachmentKind.file, src, mime: 'application/pdf');
    final table = await store.saveData(note.id, AttachmentKind.table, jsonEncode(TableData.blank().toJson()), name: 'table');

    expect(store.fileOf(png).readAsBytesSync(), [1, 2, 3]);
    expect(png.aspect, 1.5);
    expect(pdf.name, '外面的文件.pdf');
    expect(pdf.sizeBytes, 10);
    expect(store.fileOf(pdf).readAsBytesSync(), List.filled(10, 7));
    expect(src.existsSync(), isTrue, reason: '源文件不动');
    expect(table.hasFile, isFalse);
    expect((await store.forNote(note.id)).map((a) => a.id), [png.id, pdf.id, table.id]);
    // 文件放在数据目录里该放的地方
    expect(store.fileOf(png).path, contains('attachments'));
  });

  test('改附件：整个换文件、换数据', () async {
    final note = await t.repo.createSticky();
    final a = await store.saveBytes(note.id, AttachmentKind.doodle, Uint8List.fromList([1]),
        name: 'd.png', mime: 'image/png', width: 1, height: 1);
    final b = await store.update(a.id, bytes: Uint8List.fromList([9, 9]), data: 'x', width: 2, height: 4);
    expect(store.fileOf(b).readAsBytesSync(), [9, 9]);
    expect(b.data, 'x');
    expect(b.sizeBytes, 2);
    expect(b.aspect, 0.5);
  });

  test('便签不存在时如实报错，不留下半截文件', () async {
    await expectLater(
      store.saveBytes('no-such-note', AttachmentKind.image, Uint8List(1), name: 'a.jpg', mime: 'image/jpeg'),
      throwsA(isA<DataException>()),
    );
    expect(Directory('${t.dir.path}/attachments').existsSync() &&
        Directory('${t.dir.path}/attachments').listSync(recursive: true).whereType<File>().isNotEmpty, isFalse);
  });

  test('清回收站：便签被彻底删时附件和文件一起删（外键不再拦住）；正文还在用的附件不动', () async {
    final gone = await t.repo.createSticky(title: '要删的');
    final ga = await store.saveBytes(gone.id, AttachmentKind.image, Uint8List(4), name: 'a.jpg', mime: 'image/jpeg');
    await t.repo.updateNote(gone.id, body: kEmbedChar, marks: [NoteMark.embed(0, ga.id)]);
    final gaFile = store.fileOf(ga);
    await t.repo.deleteNotes([gone.id]);
    backdateDeletedAt(t, 'notes', gone.id);

    final kept = await t.repo.createSticky(title: '留着的');
    final ka = await store.saveBytes(kept.id, AttachmentKind.image, Uint8List(4), name: 'b.jpg', mime: 'image/jpeg');
    await t.repo.updateNote(kept.id, body: kEmbedChar, marks: [NoteMark.embed(0, ka.id)]);
    t.database.database.execute('UPDATE attachments SET updated_at = 0 WHERE id = ?', [ka.id]);

    await t.repo.purgeDeleted();

    expect(await t.repo.note(gone.id), isNull);
    expect(await store.byId(ga.id), isNull);
    expect(gaFile.existsSync(), isFalse);
    expect(await store.byId(ka.id), isNotNull);
    expect(store.fileOf(ka).existsSync(), isTrue);
  });

  test('清回收站：正文早已不用、撤回期已过的附件删掉；刚移除的留着（还能撤回）', () async {
    final note = await t.repo.createSticky(title: '移除过附件');
    final old = await store.saveBytes(note.id, AttachmentKind.image, Uint8List(4), name: 'o.jpg', mime: 'image/jpeg');
    final fresh = await store.saveBytes(note.id, AttachmentKind.image, Uint8List(4), name: 'f.jpg', mime: 'image/jpeg');
    // 正文里两个都不引用了；一个是很久以前的
    t.database.database.execute('UPDATE attachments SET updated_at = 0 WHERE id = ?', [old.id]);
    final oldFile = store.fileOf(old);

    await t.repo.purgeDeleted();

    expect(await store.byId(old.id), isNull);
    expect(oldFile.existsSync(), isFalse);
    expect(await store.byId(fresh.id), isNotNull);
  });
}
