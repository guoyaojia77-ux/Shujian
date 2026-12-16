import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/repositories.dart';

import 'test_db.dart';

void main() {
  late TestDb t;

  setUp(() {
    t = createTestDb();
  });

  tearDown(() async {
    await t.repo.close();
    t.dispose();
  });

  Future<(Highlight, Note)> addHighlight(String bookId, {String text = '书里的原文', String? thought}) {
    return t.repo.createHighlight(
      bookId: bookId,
      cfiRange: 'epubcfi(/6/4!/2/1:0,/1:6)',
      text: text,
      color: HighlightColor.green,
      style: HighlightStyle.highlight,
      chapter: '第一章',
      fraction: 0.3,
      firstThought: thought,
    );
  }

  test('notes 一次查询拿齐便签、高亮原文和书名，并生成预览', () async {
    final book = await insertTestBook(t, title: '乡土中国');
    final (_, excerpt) = await addHighlight(book.id, text: '差序格局', thought: '这一段讲的是关系网');
    final sticky = await t.repo.createSticky(body: '购物清单\n牛奶\n面包');

    final all = await t.repo.notes(const NoteQuery());
    expect(all.length, 2);

    final excerptRow = all.firstWhere((row) => row.note.id == excerpt.id);
    expect(excerptRow.bookTitle, '乡土中国');
    expect(excerptRow.bookDeleted, isFalse);
    expect(excerptRow.highlight!.text, '差序格局');
    expect(excerptRow.highlight!.color, HighlightColor.green);
    expect(excerptRow.preview, '这一段讲的是关系网');

    final stickyRow = all.firstWhere((row) => row.note.id == sticky.id);
    expect(stickyRow.preview, '牛奶\n面包');
    expect(stickyRow.bookTitle, isNull);
    expect(stickyRow.highlight, isNull);

    final single = await t.repo.note(excerpt.id);
    expect(single, isNotNull);
    expect(single!.bookTitle, '乡土中国');
    expect(await t.repo.note('missing'), isNull);
  });

  test('排序：置顶在前，组内按 updatedAt 降序', () async {
    final first = await t.repo.createSticky(body: '先建的');
    await Future<void>.delayed(const Duration(milliseconds: 2));
    final second = await t.repo.createSticky(body: '后建的');

    var list = await t.repo.notes(const NoteQuery());
    expect(list.map((r) => r.note.id), [second.id, first.id]);

    await t.repo.setPinned([first.id], true);
    list = await t.repo.notes(const NoteQuery());
    expect(list.first.note.id, first.id);
    expect(list.first.note.pinned, isTrue);

    await t.repo.setPinned([first.id], false);
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await t.repo.updateBody(first.id, '改过正文');
    list = await t.repo.notes(const NoteQuery());
    expect(list.first.note.id, first.id);

    await expectLater(t.repo.setPinned(['missing'], true), throwsA(isA<DataException>()));
  });

  test('search 覆盖便签正文、书摘原文和书名，支持中文子串', () async {
    final book = await insertTestBook(t, title: '乡土中国');
    await addHighlight(book.id, text: '差序格局是本书核心', thought: '关系网');
    await t.repo.createSticky(body: '量子力学的笔记');

    var result = await t.repo.notes(const NoteQuery(search: '差序'));
    expect(result.length, 1);
    expect(result.single.highlight!.text, contains('差序格局'));

    result = await t.repo.notes(const NoteQuery(search: '量子'));
    expect(result.length, 1);
    expect(result.single.note.kind, NoteKind.sticky);

    result = await t.repo.notes(const NoteQuery(search: '乡土中'));
    expect(result.length, 1);
    expect(result.single.bookTitle, '乡土中国');

    result = await t.repo.notes(const NoteQuery(search: '关系网'));
    expect(result.length, 1);
    expect(result.single.note.kind, NoteKind.excerpt);

    expect(await t.repo.notes(const NoteQuery(search: '不存在的词')), isEmpty);
    // 通配符按普通字符处理。
    expect(await t.repo.notes(const NoteQuery(search: '%')), isEmpty);
  });

  test('分页 limit/offset 与 noteCount', () async {
    for (var i = 0; i < 5; i++) {
      await t.repo.createSticky(body: '便签 $i');
    }
    final page1 = await t.repo.notes(const NoteQuery(limit: 2, offset: 0));
    final page2 = await t.repo.notes(const NoteQuery(limit: 2, offset: 2));
    expect(page1.length, 2);
    expect(page2.length, 2);
    expect(page1.map((r) => r.note.id).toSet().intersection(page2.map((r) => r.note.id).toSet()), isEmpty);
    expect(await t.repo.noteCount(const NoteQuery()), 5);
    expect(await t.repo.noteCount(const NoteQuery(limit: 1)), 5);
    expect(await t.repo.notes(const NoteQuery(limit: 0)), isEmpty);
    await expectLater(t.repo.notes(const NoteQuery(offset: -1)), throwsA(isA<DataException>()));
  });

  test('按文件夹和 kind 过滤', () async {
    final folder = await t.repo.createFolder('工作');
    final book = await insertTestBook(t);
    await addHighlight(book.id);
    await t.repo.createSticky(folderId: folder.id, body: '工作便签');
    await t.repo.createSticky(body: '默认便签');

    expect((await t.repo.notes(NoteQuery(folderId: folder.id))).single.note.body, '工作便签');
    expect((await t.repo.notes(const NoteQuery(kind: NoteKind.excerpt))).length, 1);
    expect((await t.repo.notes(const NoteQuery(kind: NoteKind.sticky))).length, 2);
    expect((await t.repo.notes(NoteQuery(bookId: book.id))).length, 1);
  });

  test('删书摘便签连带软删划线，undo 两边恢复', () async {
    final book = await insertTestBook(t);
    final (highlight, note) = await addHighlight(book.id);

    final token = await t.repo.deleteNotes([note.id]);
    expect(await t.repo.note(note.id), isNull);
    expect(await t.repo.highlight(highlight.id), isNull);

    await token.undo();
    expect(await t.repo.note(note.id), isNotNull);
    expect(await t.repo.highlight(highlight.id), isNotNull);
  });

  test('书摘便签不能移动到文件夹；普通便签可以', () async {
    final folder = await t.repo.createFolder('收集');
    final book = await insertTestBook(t);
    final (_, excerpt) = await addHighlight(book.id);
    final sticky = await t.repo.createSticky(body: '普通');

    await expectLater(t.repo.moveNotes([excerpt.id], folder.id), throwsA(isA<DataException>()));
    expect((await t.repo.note(excerpt.id))!.note.folderId, isNull);

    await t.repo.moveNotes([sticky.id], folder.id);
    expect((await t.repo.note(sticky.id))!.note.folderId, folder.id);

    await expectLater(t.repo.moveNotes([sticky.id], 'missing'), throwsA(isA<DataException>()));
  });

  test('笔记库：新建带颜色/描述；updateFolder 只改传了的字段，空名抛错', () async {
    final folder = await t.repo.createFolder('  草稿  ', color: FolderColor.blue, description: '还没整理的想法');
    expect(folder.name, '草稿');
    expect(folder.color, FolderColor.blue);
    expect(folder.description, '还没整理的想法');
    expect(folder.sortOrder, greaterThan(0));

    final noColor = await t.repo.createFolder('临时');
    expect(noColor.color, FolderColor.gray); // 契约默认值
    expect(noColor.description, '');

    await expectLater(t.repo.createFolder('草稿'), throwsA(isA<DataException>()));
    await expectLater(t.repo.createFolder('   '), throwsA(isA<DataException>()));

    // 只改名字，颜色和描述保持。
    await t.repo.updateFolder(folder.id, name: '  草稿箱  ');
    var read = (await t.repo.folders()).firstWhere((f) => f.id == folder.id);
    expect(read.name, '草稿箱');
    expect(read.color, FolderColor.blue);
    expect(read.description, '还没整理的想法');

    // 只改颜色，名字和描述保持。
    await t.repo.updateFolder(folder.id, color: FolderColor.purple);
    read = (await t.repo.folders()).firstWhere((f) => f.id == folder.id);
    expect(read.name, '草稿箱');
    expect(read.color, FolderColor.purple);
    expect(read.description, '还没整理的想法');

    // 只改描述（可以改成空串），名字和颜色保持。
    await t.repo.updateFolder(folder.id, description: '');
    read = (await t.repo.folders()).firstWhere((f) => f.id == folder.id);
    expect(read.name, '草稿箱');
    expect(read.color, FolderColor.purple);
    expect(read.description, '');

    await expectLater(t.repo.updateFolder(folder.id, name: '   '), throwsA(isA<DataException>()));
    await expectLater(t.repo.updateFolder(folder.id, name: '默认'), throwsA(isA<DataException>()));
    await expectLater(t.repo.updateFolder('missing', name: '新名'), throwsA(isA<DataException>()));
  });

  test('笔记库：默认库允许改名；删库后便签回默认', () async {
    await expectLater(t.repo.deleteFolder(kDefaultFolderId), throwsA(isA<DataException>()));

    // 任务书 03：默认笔记库的名字也允许改（id 不变，仍排第一）。
    await t.repo.updateFolder(kDefaultFolderId, name: '我的笔记');
    final folders = await t.repo.folders();
    expect(folders.first.id, kDefaultFolderId);
    expect(folders.first.name, '我的笔记');

    final folder = await t.repo.createFolder('待整理');
    final note = await t.repo.createSticky(folderId: folder.id, body: '在文件夹里');
    await t.repo.deleteFolder(folder.id);
    expect((await t.repo.note(note.id))!.note.folderId, kDefaultFolderId);
    expect((await t.repo.folders()).map((f) => f.id), isNot(contains(folder.id)));
  });

  test('notebooks：先列自建笔记库（含空的），再按最近书摘 updatedAt 列书', () async {
    final emptyFolder = await t.repo.createFolder('空库', color: FolderColor.orange, description: '还没有便签');
    final work = await t.repo.createFolder('工作', color: FolderColor.blue);
    await t.repo.createSticky(folderId: work.id, body: '工作便签一');
    await t.repo.createSticky(folderId: work.id, body: '   '); // 空白正文也算一条便签

    final bookA = await insertTestBook(t, title: '书 A');
    final a1 = (await addHighlight(bookA.id, text: 'A1')).$2; // 这条书摘还没写笔记
    await addHighlight(bookA.id, text: 'A2', thought: 'A2 笔记');
    final bookB = await insertTestBook(t, title: '书 B');
    await addHighlight(bookB.id, text: 'B1', thought: 'B1 笔记');

    // 书 A 的封面写成真实的封面文件，验证 book 的 coverPath 是绝对路径。
    final cover = File(p.join(t.database.dataDir, 'books', bookA.id, 'cover.jpg'))
      ..writeAsBytesSync(const [1, 2, 3]);
    await t.repo.updateBookMetadata(bookA.id, coverPath: cover.path);

    var notebooks = await t.repo.notebooks();
    expect(notebooks.take(3).map((n) => n.kind), everyElement(NotebookKind.folder));
    expect(notebooks.take(3).map((n) => n.id), [kDefaultFolderId, emptyFolder.id, work.id]);

    // 空的自建笔记库也要列出：count=0，latestUpdatedAt=null。
    final emptySummary = notebooks.firstWhere((n) => n.id == emptyFolder.id);
    expect(emptySummary.title, '空库');
    expect(emptySummary.color, FolderColor.orange);
    expect(emptySummary.coverPath, isNull);
    expect(emptySummary.count, 0);
    expect(emptySummary.withNoteCount, 0);
    expect(emptySummary.latestUpdatedAt, isNull);
    expect(emptySummary.bookDeleted, isFalse);

    final workSummary = notebooks.firstWhere((n) => n.id == work.id);
    expect(workSummary.color, FolderColor.blue);
    expect(workSummary.count, 2);
    expect(workSummary.withNoteCount, workSummary.count); // folder 的 withNoteCount = count
    expect(workSummary.latestUpdatedAt, isNotNull);

    // 书：B 的书摘最近，排在 A 前面。
    expect(notebooks.skip(3).map((n) => n.id), [bookB.id, bookA.id]);
    final aSummary = notebooks.firstWhere((n) => n.id == bookA.id);
    expect(aSummary.kind, NotebookKind.book);
    expect(aSummary.title, '书 A');
    expect(aSummary.color, isNull);
    expect(p.isAbsolute(aSummary.coverPath!), isTrue);
    expect(aSummary.coverPath, cover.path);
    expect(aSummary.count, 2);
    expect(aSummary.withNoteCount, 1); // 只有 A2 写了笔记
    expect(aSummary.latestUpdatedAt, isNotNull);
    expect(aSummary.bookDeleted, isFalse);

    // 给 A 的旧书摘补笔记：A 的最近更新时间变成最新，升到 B 前面，有笔记数也加一。
    await t.repo.updateBody(a1.id, '后来补的笔记');
    notebooks = await t.repo.notebooks();
    expect(notebooks.skip(3).map((n) => n.id), [bookA.id, bookB.id]);
    expect(notebooks.firstWhere((n) => n.id == bookA.id).withNoteCount, 2);
  });

  test('notebooks：软删除的便签不计；书被软删照样列出并标 bookDeleted', () async {
    final book = await insertTestBook(t, title: '会消失的书');
    final keep = (await addHighlight(book.id, text: '留下', thought: '笔记')).$2;
    final gone = (await addHighlight(book.id, text: '删掉', thought: '笔记 2')).$2;

    await t.repo.deleteNotes([gone.id]);
    var summary = (await t.repo.notebooks()).firstWhere((n) => n.id == book.id);
    expect(summary.count, 1);
    expect(summary.withNoteCount, 1);

    // 删书只软删书和书签，书摘便签保留 → 这本书仍出现在笔记库里。
    await t.repo.deleteBooks([book.id]);
    summary = (await t.repo.notebooks()).firstWhere((n) => n.id == book.id);
    expect(summary.title, '会消失的书');
    expect(summary.count, 1);
    expect(summary.bookDeleted, isTrue);

    // 最后一条书摘也删掉后，这本书不再出现在笔记库里。
    await t.repo.deleteNotes([keep.id]);
    expect((await t.repo.notebooks()).where((n) => n.id == book.id), isEmpty);
  });

  test('删书后书摘仍显示书名且 bookDeleted 为真；purge 之后依然如此', () async {
    final book = await insertTestBook(t, title: '会消失的书');
    final (highlight, note) = await addHighlight(book.id, text: '留下的原文');

    await t.repo.deleteBooks([book.id]);

    var summary = (await t.repo.note(note.id))!;
    expect(summary.bookTitle, '会消失的书');
    expect(summary.bookDeleted, isTrue);
    expect(summary.highlight!.id, highlight.id);
    expect(summary.preview, '');

    // 8 天后再清理：书文件删掉、行标记 purged，书摘还在、书名还在。
    backdateDeletedAt(t, 'books', book.id);
    await t.repo.purgeDeleted();

    summary = (await t.repo.note(note.id))!;
    expect(summary.bookTitle, '会消失的书');
    expect(summary.bookDeleted, isTrue);
    expect(summary.highlight!.text, '留下的原文');
    final purged = await t.repo.book(book.id, includeDeleted: true);
    expect(purged!.title, '会消失的书');
    expect(purged.filePath, '');
  });

  test('createSticky 存下标题和空的样式，读回一致', () async {
    final created = await t.repo.createSticky(title: '读书计划', body: '第一行正文\n第二行');
    expect(created.title, '读书计划');
    expect(created.marks, isEmpty);

    final stored = (await t.repo.note(created.id))!.note;
    expect(stored.title, '读书计划');
    expect(stored.body, '第一行正文\n第二行');
    expect(stored.marks, isEmpty);
    // 有显式标题时，正文第一行是内容，预览不能把它当标题扣掉。
    expect((await t.repo.note(created.id))!.preview, '第一行正文\n第二行');

    final raw = t.database.database.select('SELECT title, marks FROM notes WHERE id = ?', [created.id]).first;
    expect(raw['title'], '读书计划');
    expect(raw['marks'], '[]');
  });

  test('updateNote 只改标题：正文和样式原样保留，updatedAt 刷新', () async {
    final created = await t.repo.createSticky(title: '旧标题', body: 'abcdef');
    await t.repo.updateNote(created.id, marks: [const NoteMark(NoteMarkType.bold, 1, 4)]);
    final before = (await t.repo.note(created.id))!.note;

    await t.repo.updateNote(created.id, title: '新标题');
    final after = (await t.repo.note(created.id))!.note;
    expect(after.title, '新标题');
    expect(after.body, 'abcdef');
    expect(after.marks, [const NoteMark(NoteMarkType.bold, 1, 4)]);
    expect(after.updatedAt, greaterThan(before.updatedAt));
  });

  test('只改正文时样式区间跟着字走：updateNote 与 updateBody 都把区间后移', () async {
    final created = await t.repo.createSticky(body: 'abcdef');
    await t.repo.updateNote(created.id, marks: [const NoteMark(NoteMarkType.bold, 2, 4)]);

    // 在样式前面插两个字：「cd」的区间 2–4 → 4–6。
    await t.repo.updateNote(created.id, body: 'XXabcdef');
    var stored = (await t.repo.note(created.id))!.note;
    expect(stored.body, 'XXabcdef');
    expect(stored.marks, [const NoteMark(NoteMarkType.bold, 4, 6)]);

    // updateBody 走同一套搬移规则：再插两个字，区间 4–6 → 6–8。
    await t.repo.updateBody(created.id, 'XXXXabcdef');
    stored = (await t.repo.note(created.id))!.note;
    expect(stored.body, 'XXXXabcdef');
    expect(stored.marks, [const NoteMark(NoteMarkType.bold, 6, 8)]);
  });

  test('置顶、移动、删除再撤销都不丢标题和样式', () async {
    final folder = await t.repo.createFolder('目标');
    final created = await t.repo.createSticky(title: '带样式的便签', body: 'abcdef');
    const marks = [
      NoteMark(NoteMarkType.bold, 0, 2),
      NoteMark(NoteMarkType.ink, 2, 4, ink: NoteInk.red),
    ];
    await t.repo.updateNote(created.id, marks: marks);

    await t.repo.setPinned([created.id], true);
    await t.repo.moveNotes([created.id], folder.id);
    final token = await t.repo.deleteNotes([created.id]);
    expect(await t.repo.note(created.id), isNull);

    await token.undo();
    final stored = (await t.repo.note(created.id))!.note;
    expect(stored.title, '带样式的便签');
    expect(stored.body, 'abcdef');
    expect(stored.marks, marks);
    expect(stored.folderId, folder.id);
    expect(stored.pinned, isTrue);
  });

  test('marks 列被写坏时读取抛 DataException，消息里带便签 id', () async {
    final created = await t.repo.createSticky(title: '坏样式', body: '正文');
    t.database.database.execute('UPDATE notes SET marks = ? WHERE id = ?', ['{不是 JSON', created.id]);

    await expectLater(
      t.repo.note(created.id),
      throwsA(isA<DataException>().having((e) => e.message, 'message', contains(created.id))),
    );
    await expectLater(
      t.repo.notes(const NoteQuery()),
      throwsA(isA<DataException>().having((e) => e.message, 'message', contains(created.id))),
    );
  });

  test('marks 里认不出的条目被丢掉，整条便签仍能读', () async {
    final created = await t.repo.createSticky(title: '旧版本样式', body: 'abcdef');
    t.database.database.execute(
      'UPDATE notes SET marks = ? WHERE id = ?',
      [
        jsonEncode([
          {'t': 'bold', 's': 0, 'e': 2},
          {'t': 'sparkle', 's': 0, 'e': 1},
          {'t': 'bold', 's': 5, 'e': 2},
        ]),
        created.id,
      ],
    );

    final stored = (await t.repo.note(created.id))!.note;
    expect(stored.marks, [const NoteMark(NoteMarkType.bold, 0, 2)]);
  });

  test('搜索能按标题搜到普通便签，正文搜索不受影响', () async {
    final byTitle = await t.repo.createSticky(title: '财报要点', body: '第一行正文');
    final byBody = await t.repo.createSticky(title: '别的东西', body: '财报正文在这里');

    final titleHits = await t.repo.notes(const NoteQuery(search: '财报要点'));
    expect(titleHits.map((row) => row.note.id), [byTitle.id]);
    expect(await t.repo.noteCount(const NoteQuery(search: '财报要点')), 1);

    final bodyHits = await t.repo.notes(const NoteQuery(search: '财报正文'));
    expect(bodyHits.map((row) => row.note.id), [byBody.id]);
  });
}
