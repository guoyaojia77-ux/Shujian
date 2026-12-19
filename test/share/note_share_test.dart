// 便签分享：文字版、Word 版的内容对不对；详情页分享入口；图片版真的生成了 PNG。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/attachments.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/note_text.dart';
import 'package:shujian/contracts/services.dart';
import 'package:shujian/contracts/share.dart';
import 'package:shujian/share/note_export.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/ui/notes/note_detail_page.dart';
import 'package:shujian/ui/theme/tokens.dart';
import 'package:shujian/ui/widgets/shujian_toast.dart';

class _FakeSharer implements Sharer {
  final Directory dir;
  _FakeSharer(this.dir);
  final texts = <String>[];
  final shared = <({List<File> files, String mime})>[];

  @override
  Future<Directory> shareDir() async => dir;
  @override
  Future<void> shareText(String text, {required String chooserTitle, String? subject}) async => texts.add(text);
  @override
  Future<void> shareFiles(List<File> files, {required String mime, required String chooserTitle, String? subject}) async =>
      shared.add((files: files, mime: mime));
  final opened = <File>[];
  @override
  Future<void> openFile(File file, {required String mime, required String chooserTitle}) async => opened.add(file);
  final saved = <({List<File> files, String album})>[];
  @override
  Future<String> saveImagesToGallery(List<File> files, {required String album}) async {
    saved.add((files: files, album: album));
    return 'Pictures/$album';
  }
}

AppServices _withSharer(FakeAppEnv env, Sharer s) => AppServices(
      library: env.services.library,
      annotations: env.services.annotations,
      notes: env.services.notes,
      importer: env.services.importer,
      reader: env.services.reader,
      noteLauncher: env.services.noteLauncher,
      settings: env.services.settings,
      diagnostics: env.services.diagnostics,
      intake: env.services.intake,
      attachments: env.services.attachments,
      sharer: s,
    );

String _docXml(List<int> docx) {
  final zip = ZipDecoder().decodeBytes(docx);
  expect(zip.findFile('[Content_Types].xml'), isNotNull);
  expect(zip.findFile('_rels/.rels'), isNotNull);
  return utf8.decode(zip.findFile('word/document.xml')!.content as List<int>);
}

void main() {
  const sticky = ShareableNote(
    title: '每日复述',
    meta: '2026/12/18 10:00',
    body: '先守住<边界>\n再投放善意',
    marks: [NoteMark(NoteMarkType.bold, 0, 3), NoteMark(NoteMarkType.ink, 11, 13, ink: NoteInk.red)],
  );

  test('文字版：标题、原文、出处、正文依次排，空的部分不留空行', () {
    expect(noteToPlainText(sticky), '每日复述\n\n先守住<边界>\n再投放善意');
    const excerpt = ShareableNote(title: '', quote: '原文一句', source: '《书》 · 第一章', meta: '', body: '');
    expect(noteToPlainText(excerpt), '原文一句\n\n—— 《书》 · 第一章');
  });

  test('Word 版：是合法的 docx 包；标题加粗、正文按行分段、尖括号转义、样式照搬', () {
    final xml = _docXml(noteToDocx(sticky));
    expect(xml, contains('<w:b/><w:sz w:val="36"/>'));
    expect(xml, contains('>每日复述</w:t>'));
    expect(xml, contains('<w:rPr><w:b/></w:rPr><w:t xml:space="preserve">先守住</w:t>'));
    expect(xml, contains('&lt;边界&gt;'));
    expect(xml, isNot(contains('<边界>')));
    expect(xml, contains('<w:color w:val="C23F2A"/></w:rPr><w:t xml:space="preserve">善意</w:t>'));
    // 「先守住<边界>」和「再投放善意」是两个段落
    final bodyParas = RegExp('<w:p>').allMatches(xml).length;
    expect(bodyParas, greaterThanOrEqualTo(2));
  });

  group('带附件的便签', () {
    const e = kEmbedChar;
    NoteAttachment att(String id, AttachmentKind kind, {String name = '', String mime = '', int? w, int? h}) =>
        NoteAttachment(
            id: id, noteId: 'n', kind: kind, name: name, mime: mime, sizeBytes: 1, width: w, height: h,
            hasFile: kind != AttachmentKind.table, createdAt: 0, updatedAt: 0);
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
    final note = ShareableNote(
      title: '有图有表',
      meta: '',
      body: '看图\n$e\n表格\n$e\n附件$e',
      marks: [NoteMark.embed(3, 'img'), NoteMark.embed(8, 'tbl'), NoteMark.embed(12, 'pdf')],
      embeds: {
        'img': ShareEmbed(
            attachment: att('img', AttachmentKind.image, mime: 'image/png', w: 2000, h: 1000),
            label: '[图片]',
            imageBytes: png),
        'tbl': ShareEmbed(
            attachment: att('tbl', AttachmentKind.table),
            label: '[表格]',
            table: const TableData([['名字', '数量'], ['苹果', '3']])),
        'pdf': ShareEmbed(attachment: att('pdf', AttachmentKind.file, name: '账单.pdf'), label: '[文件：账单.pdf]'),
      },
    );

    test('文字版：图片写成说明，表格整张写出来，文件写名字', () {
      expect(noteToPlainText(note), '有图有表\n\n看图\n[图片]\n表格\n名字 | 数量\n苹果 | 3\n附件[文件：账单.pdf]');
    });

    test('Word 版：图片真嵌进去（媒体文件 + 关系 + 缩到页宽），表格是真表格，文件写名字', () {
      final zip = ZipDecoder().decodeBytes(noteToDocx(note));
      expect(zip.findFile('word/media/image1.png')!.content, png);
      final rels = utf8.decode(zip.findFile('word/_rels/document.xml.rels')!.content as List<int>);
      expect(rels, contains('Id="rIdImg1"'));
      expect(rels, contains('Target="media/image1.png"'));
      final types = utf8.decode(zip.findFile('[Content_Types].xml')!.content as List<int>);
      expect(types, contains('Extension="png"'));
      final xml = utf8.decode(zip.findFile('word/document.xml')!.content as List<int>);
      expect(xml, contains('<a:blip r:embed="rIdImg1"/>'));
      // 2000px 宽超过页宽，按页宽等比缩
      expect(xml, contains('<wp:extent cx="5731510" cy="2865755"/>'));
      expect(xml, contains('<w:tbl>'));
      expect(xml, contains('>苹果</w:t>'));
      expect(xml, contains('[文件：账单.pdf]'));
      expect(xml, isNot(contains(e)));
    });

    test('缺了内容的附件按给的说明带过，不假装有图', () {
      final missing = ShareableNote(title: '', meta: '', body: e, marks: [NoteMark.embed(0, 'gone')]);
      expect(noteToPlainText(missing, missingLabel: '[附件]'), '[附件]');
      expect(_docXml(noteToDocx(missing, missingLabel: '[附件]')), contains('[附件]'));
    });
  });

  test('文件名：去掉文件名里不能用的字符，空标题用正文第一行', () {
    expect(shareFileStem(const ShareableNote(title: 'a/b:c?', meta: '', body: ''), fallback: 'x'), 'a b c');
    expect(shareFileStem(const ShareableNote(title: '', meta: '', body: '第一行\n第二行'), fallback: 'x'), '第一行');
    expect(shareFileStem(const ShareableNote(title: '', meta: '', body: ''), fallback: '新便签'), '新便签');
  });

  group('详情页分享', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('shujian_share_'));
    tearDown(() {
      ShujianToast.dismiss();
      tmp.deleteSync(recursive: true);
    });

    Future<_FakeSharer> open(WidgetTester tester, FakeAppEnv env, String noteId) async {
      final sharer = _FakeSharer(tmp);
      await tester.pumpWidget(AppScope(
        services: _withSharer(env, sharer),
        child: MaterialApp(theme: ShujianTheme.light, home: NoteDetailPage(noteId: noteId)),
      ));
      await tester.pumpAndSettle();
      return sharer;
    }

    testWidgets('没有分享服务时不显示分享按钮', (tester) async {
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);
      await tester.pumpWidget(AppScope(
        services: env.services,
        child: MaterialApp(theme: ShujianTheme.light, home: const NoteDetailPage(noteId: 'note-sticky-1')),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('note_detail_share_btn')), findsNothing);
    });

    testWidgets('以文字形式分享：交出去的是正文全文；链接分享灰着并写明原因', (tester) async {
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);
      final sharer = await open(tester, env, 'note-sticky-1');

      await tester.tap(find.byKey(const ValueKey('note_detail_share_btn')));
      await tester.pumpAndSettle();
      expect(find.text('以链接形式分享'), findsOneWidget);
      expect(find.textContaining('不上传任何内容'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('share_as_text')));
      await tester.pumpAndSettle();
      expect(sharer.texts.single, contains('我要向这个世界投放善意，但先守住自己的边界。'));
    });

    testWidgets('以 Word 文档分享：分享目录里只有这一份 .docx，内容含正文', (tester) async {
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);
      File('${tmp.path}/old.png').writeAsStringSync('old');
      final sharer = await open(tester, env, 'note-sticky-1');

      await tester.tap(find.byKey(const ValueKey('note_detail_share_btn')));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('share_as_word')));
        for (var i = 0; i < 50 && sharer.shared.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      final s = sharer.shared.single;
      expect(s.mime, contains('wordprocessingml'));
      expect(s.files.single.path, endsWith('.docx'));
      expect(tmp.listSync().map((e) => p(e.path)), [p(s.files.single.path)]);
      expect(_docXml(s.files.single.readAsBytesSync()), contains('先守住自己的边界'));
    });

    testWidgets('以图片形式分享：预览页生成 PNG 交给系统分享', (tester) async {
      final env = FakeAppEnv.populated();
      addTearDown(env.store.dispose);
      final sharer = await open(tester, env, 'note-xt-1');

      await tester.tap(find.byKey(const ValueKey('note_detail_share_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('share_as_image')));
      await tester.pumpAndSettle();
      expect(find.textContaining('我们的格局不是一捆一捆扎清楚的柴'), findsWidgets);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('share_image_confirm')));
        for (var i = 0; i < 100 && sharer.shared.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      final s = sharer.shared.single;
      expect(s.mime, 'image/png');
      final bytes = s.files.single.readAsBytesSync();
      expect(bytes.sublist(1, 4), 'PNG'.codeUnits);
      expect(bytes.length, greaterThan(1000));

      // 存到相册：同样截好的 PNG 交给相册，相册名固定「书笺」，存好提示位置
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('share_image_save')));
        for (var i = 0; i < 100 && sharer.saved.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      final saved = sharer.saved.single;
      expect(saved.album, '书笺');
      expect(saved.files.single.readAsBytesSync().sublist(1, 4), 'PNG'.codeUnits);
      await tester.pump();
      expect(find.text('已存到相册：Pictures/书笺'), findsOneWidget);
      ShujianToast.dismiss();
    });
  });
}

String p(String path) => path.replaceAll('\\', '/');
