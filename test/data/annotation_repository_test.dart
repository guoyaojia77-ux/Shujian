import 'package:flutter_test/flutter_test.dart';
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

  Future<(Highlight, Note)> addHighlight(
    String bookId, {
    String text = '被划中的原文',
    String chapter = '第一章',
    String? firstThought,
  }) {
    return t.repo.createHighlight(
      bookId: bookId,
      cfiRange: 'epubcfi(/6/4!/2/1:0,/1:6)',
      text: text,
      color: HighlightColor.yellow,
      style: HighlightStyle.highlight,
      chapter: chapter,
      fraction: 0.25,
      firstThought: firstThought,
    );
  }

  test('划线在同一事务里建 highlight 和 excerpt 便签，初始笔记原文进 body', () async {
    final book = await insertTestBook(t);
    final (highlight, note) = await addHighlight(book.id, firstThought: '我的第一想法');

    expect(highlight.bookId, book.id);
    expect(highlight.text, '被划中的原文');
    expect(highlight.color, HighlightColor.yellow);
    expect(highlight.hidden, isFalse);
    expect(note.kind, NoteKind.excerpt);
    expect(note.highlightId, highlight.id);
    expect(note.bookId, book.id);
    expect(note.folderId, isNull);
    expect(note.body, '我的第一想法');

    final stored = await t.repo.highlight(highlight.id);
    expect(stored, isNotNull);
    expect((await t.repo.highlights(book.id)).length, 1);
    expect((await t.repo.noteForHighlight(highlight.id))!.id, note.id);
  });

  test('createHighlight 中间失败会整体回滚：不会只剩高亮没有便签', () async {
    final book = await insertTestBook(t);
    t.database.database.execute(
      "CREATE TRIGGER fail_note_insert BEFORE INSERT ON notes "
      "BEGIN SELECT RAISE(ABORT, '便签插入被测试触发器拦下'); END",
    );
    addTearDown(() => t.database.database.execute('DROP TRIGGER IF EXISTS fail_note_insert'));

    await expectLater(
      addHighlight(book.id),
      throwsA(isA<DataException>().having((e) => e.message, 'message', contains('便签插入被测试触发器拦下'))),
    );
    expect(await t.repo.highlights(book.id), isEmpty);
    expect(t.database.database.select('SELECT COUNT(*) AS c FROM notes').first['c'], 0);
  });

  test('删除划线连书摘便签一起软删，undo 两边都回来', () async {
    final book = await insertTestBook(t);
    final (highlight, note) = await addHighlight(book.id);

    final token = await t.repo.deleteHighlight(highlight.id);
    expect(await t.repo.highlight(highlight.id), isNull);
    expect(await t.repo.noteForHighlight(highlight.id), isNull);
    expect((await t.repo.highlight(highlight.id, includeDeleted: true))!.deletedAt, isNotNull);

    await token.undo();
    expect((await t.repo.highlight(highlight.id))!.deletedAt, isNull);
    expect((await t.repo.noteForHighlight(highlight.id))!.id, note.id);
  });

  test('hideHighlight：书里的划线 hidden 为真，但便签还在', () async {
    final book = await insertTestBook(t);
    final (highlight, note) = await addHighlight(book.id);

    await t.repo.hideHighlight(highlight.id);

    final inBook = await t.repo.highlights(book.id);
    expect(inBook.length, 1);
    expect(inBook.single.hidden, isTrue);
    final noteStillThere = await t.repo.noteForHighlight(highlight.id);
    expect(noteStillThere, isNotNull);
    expect(noteStillThere!.id, note.id);
    expect(noteStillThere.deletedAt, isNull);
  });

  test('更新高亮颜色和样式', () async {
    final book = await insertTestBook(t);
    final (highlight, _) = await addHighlight(book.id);

    await t.repo.updateHighlightStyle(highlight.id, color: HighlightColor.purple, style: HighlightStyle.underline);
    final updated = (await t.repo.highlight(highlight.id))!;
    expect(updated.color, HighlightColor.purple);
    expect(updated.style, HighlightStyle.underline);
    expect(updated.updatedAt, greaterThanOrEqualTo(highlight.updatedAt));

    await expectLater(
      t.repo.updateHighlightStyle('missing', color: HighlightColor.blue),
      throwsA(isA<DataException>()),
    );
  });

  test('书签：添加、按位置排序、硬删', () async {
    final book = await insertTestBook(t);
    final second = await t.repo.addBookmark(bookId: book.id, cfi: 'cfi-2', fraction: 0.8, label: '第八章');
    final first = await t.repo.addBookmark(bookId: book.id, cfi: 'cfi-1', fraction: 0.2, label: '第二章');

    final bookmarks = await t.repo.bookmarks(book.id);
    expect(bookmarks.map((b) => b.id), [first.id, second.id]);

    await t.repo.deleteBookmark(first.id);
    expect((await t.repo.bookmarks(book.id)).map((b) => b.id), [second.id]);
    final raw = t.database.database.select('SELECT COUNT(*) AS c FROM bookmarks WHERE id = ?', [first.id]).first['c'];
    expect(raw, 0);

    await expectLater(
      t.repo.addBookmark(bookId: 'missing', cfi: 'x', fraction: 0, label: ''),
      throwsA(isA<DataException>()),
    );
  });

  test('划线/便签的 changes 广播包含受影响的表', () async {
    final book = await insertTestBook(t);
    final events = <Set<String>>[];
    final sub = t.repo.changes.listen(events.add);
    addTearDown(sub.cancel);

    final (highlight, _) = await addHighlight(book.id);
    await t.repo.hideHighlight(highlight.id);
    await t.repo.deleteHighlight(highlight.id);
    await Future<void>.delayed(Duration.zero);

    expect(events, isNotEmpty);
    expect(events.first, containsAll([Tables.highlights, Tables.notes]));
    expect(events.any((e) => e.contains(Tables.highlights)), isTrue);
  });

  group('合并划线（学 Apple 图书：重叠就并成一条）', () {
    test('留下的那条换成并集位置和原文，被并掉的软删，笔记按顺序接上且格式跟着挪', () async {
      final book = await insertTestBook(t);
      final (a, _) = await addHighlight(book.id, text: '前半句', firstThought: '甲');
      final (b, nb) = await addHighlight(book.id, text: '后半句', firstThought: '乙乙');
      await t.repo.updateNote(nb.id, marks: [const NoteMark(NoteMarkType.bold, 0, 2)]);

      final (h, note, token) = await t.repo.mergeHighlights(
        keepId: a.id,
        absorbIds: [b.id],
        cfiRange: 'epubcfi(/6/4!/2,/1:0,/3:4)',
        text: '前半句后半句',
        fraction: 0.2,
      );
      expect(h.id, a.id);
      expect(h.cfiRange, 'epubcfi(/6/4!/2,/1:0,/3:4)');
      expect(h.text, '前半句后半句');
      expect(h.color, a.color);
      expect(note.body, '甲\n乙乙');
      expect(note.marks.single.start, 2);
      expect(note.marks.single.end, 4);
      expect(await t.repo.highlight(b.id), isNull);
      expect(await t.repo.noteForHighlight(b.id), isNull);
      expect(token.kind, UndoKind.mergedHighlights);
      expect(token.count, 2);

      await token.undo();
      final back = (await t.repo.highlight(a.id))!;
      expect(back.text, '前半句');
      expect(back.cfiRange, a.cfiRange);
      expect((await t.repo.noteForHighlight(a.id))!.body, '甲');
      expect((await t.repo.highlight(b.id))!.text, '后半句');
      expect((await t.repo.noteForHighlight(b.id))!.body, '乙乙');
    });

    test('空笔记不留多余换行', () async {
      final book = await insertTestBook(t);
      final (a, _) = await addHighlight(book.id);
      final (b, _) = await addHighlight(book.id, firstThought: '想法');
      final (_, note, _) = await t.repo.mergeHighlights(
        keepId: a.id,
        absorbIds: [b.id],
        cfiRange: 'x',
        text: 'y',
        fraction: 0.1,
      );
      expect(note.body, '想法');
    });

    test('有一条不存在就什么都不改', () async {
      final book = await insertTestBook(t);
      final (a, _) = await addHighlight(book.id, text: '原文');
      await expectLater(
        t.repo.mergeHighlights(keepId: a.id, absorbIds: ['nope'], cfiRange: 'x', text: 'y', fraction: 0.1),
        throwsA(isA<DataException>()),
      );
      expect((await t.repo.highlight(a.id))!.text, '原文');
    });
  });
}
