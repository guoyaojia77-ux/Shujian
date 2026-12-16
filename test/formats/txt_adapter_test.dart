import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shujian/formats/text_decoder_port.dart';
import 'package:shujian/formats/txt_adapter.dart';

import 'fixtures.dart';

class FakeTextDecoder implements TextDecoderPort {
  final List<String> calls = <String>[];
  String result = '';
  Object? error;

  @override
  Future<String> decode(List<int> bytes, String charset) async {
    calls.add(charset);
    if (error != null) throw error!;
    return result;
  }
}

void main() {
  late Directory dir;
  late FakeTextDecoder decoder;
  late List<String> readOnlyCalls;
  late TxtAdapter adapter;

  setUp(() {
    dir = tempDir('shujian_txt_test_');
    decoder = FakeTextDecoder();
    readOnlyCalls = <String>[];
    adapter = TxtAdapter(decoder, markReadOnly: (path) async => readOnlyCalls.add(path));
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Directory bookDir() => Directory(p.join(dir.path, 'book'))..createSync(recursive: true);

  test('格式声明：txt 只认扩展名，不参与文件头嗅探', () {
    expect(adapter.extensions, {'txt'});
    expect(adapter.sniff(utf8.encode('任意文本')), isFalse);
    expect(adapter.format.name, 'txt');
  });

  test('UTF-8 无 BOM：不调解码端口，直接生成 EPUB', () async {
    final source = writeFile(dir, 'source.txt', utf8.encode('第一章 开始\n正文一\n第二章 继续\n正文二'));
    final epubPath = await adapter.prepare(source, bookDir(), title: '测试书', author: '作者');

    expect(decoder.calls, isEmpty);
    expect(epubPath, endsWith('book.epub'));
    expect(File(epubPath).existsSync(), isTrue);
  });

  test('UTF-8 BOM：去掉 BOM，不把 BOM 写进正文', () async {
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('第一章 开始\n正文')]);
    final source = writeFile(dir, 'source.txt', bytes);
    final epubPath = await adapter.prepare(source, bookDir(), title: '带 BOM');
    final archive = ZipDecoder().decodeBytes(File(epubPath).readAsBytesSync());
    final chapter = utf8.decode(archive.find('OEBPS/text/chapter_0001.xhtml')!.content);
    expect(chapter, contains('正文'));
    expect(chapter, isNot(contains('\uFEFF')));
    expect(decoder.calls, isEmpty);
  });

  test('UTF-16LE（带 BOM）走 UTF-16 路径，不调 GB18030 端口', () async {
    final source = writeFile(dir, 'source.txt', utf16Bytes('第一章 开始\n正文一', littleEndian: true));
    await adapter.prepare(source, bookDir(), title: 'UTF16LE');
    expect(decoder.calls, isEmpty);
  });

  test('UTF-16BE（带 BOM）走 UTF-16 路径，不调 GB18030 端口', () async {
    final source = writeFile(dir, 'source.txt', utf16Bytes('第一章 开始\n正文一', littleEndian: false));
    await adapter.prepare(source, bookDir(), title: 'UTF16BE');
    expect(decoder.calls, isEmpty);
  });

  test('无 BOM 的 UTF-16LE（ASCII 文本）按启发式识别', () async {
    final source = writeFile(
      dir,
      'source.txt',
      utf16Bytes('Chapter 1 Start\nHello', littleEndian: true, bom: false),
    );
    await adapter.prepare(source, bookDir(), title: '无 BOM');
    expect(decoder.calls, isEmpty);
  });

  test('不是 UTF-8/UTF-16 时调 GB18030 端口，charset 传对了', () async {
    decoder.result = '第一章 中文\n正文内容';
    final source = writeFile(dir, 'source.txt', const [0xD6, 0xD0, 0xCE, 0xC4]);
    final epubPath = await adapter.prepare(source, bookDir(), title: 'GB18030 书');

    expect(decoder.calls, ['GB18030']);
    final archive = ZipDecoder().decodeBytes(File(epubPath).readAsBytesSync());
    final nav = utf8.decode(archive.find('OEBPS/nav.xhtml')!.content);
    expect(nav, contains('第一章 中文'));
  });

  test('GB18030 端口抛错时保留原话，并抛 FormatException', () async {
    decoder.error = Exception('原生解码器说：编码不认');
    final source = writeFile(dir, 'source.txt', const [0xD6, 0xD0, 0xCE, 0xC4]);
    await expectLater(
      adapter.prepare(source, bookDir(), title: '坏编码'),
      throwsA(isA<FormatException>().having((e) => e.message.toString(), 'message', contains('编码不认'))),
    );
  });

  test('空文件报 FormatException', () async {
    final source = writeFile(dir, 'source.txt', const []);
    await expectLater(
      adapter.prepare(source, bookDir(), title: '空'),
      throwsA(isA<FormatException>().having((e) => e.message.toString(), 'message', contains('空'))),
    );
  });

  test('切章：中文数字/阿拉伯数字/卷/节/序/前言/后记/尾声/番外/Chapter N，行首尾空格', () {
    const text = '  前言  \n作者的话\n\n第一章 开始\n正文一\n'
        '第 2 章 继续\n正文二\n'
        '第三卷 风起\n正文三\n'
        '第4节 小节\n正文四\n'
        'Chapter 5 Rain\n正文五\n'
        '序\n序言正文\n'
        '番外 小记\n番外正文\n'
        '后记\n后记正文\n'
        '尾声\n尾声正文\n';

    final chapters = adapter.splitChapters(text);
    expect(chapters.map((c) => c.title).toList(), [
      '前言',
      '第一章 开始',
      '第 2 章 继续',
      '第三卷 风起',
      '第4节 小节',
      'Chapter 5 Rain',
      '序',
      '番外 小记',
      '后记',
      '尾声',
    ]);
    expect(chapters.first.text, '作者的话');
    expect(chapters[1].text, '正文一');
    expect(chapters.last.text, '尾声正文');
  });

  test('切章：正文里以「第三章讲的是」开头的长句不会被误切', () {
    final body = '第三章讲的是差序格局，这一段是正文。';
    final chapters = adapter.splitChapters('$body\n$body\n');
    expect(chapters.length, 1);
    expect(chapters.single.title, '正文');
  });

  test('没有章节标记：每 8000 字切一章，切在段落边界', () {
    final paragraphs = List<String>.generate(60, (i) => '第$i段' + '字' * 400);
    final text = paragraphs.join('\n');
    final chapters = adapter.splitChapters(text);

    expect(chapters.length, greaterThan(1));
    for (final chapter in chapters) {
      expect(chapter.text.length, lessThanOrEqualTo(8000));
      expect(chapter.text.endsWith('字'), isTrue, reason: '不能切在段落中间');
    }
    // 段落内容全部保留（顺序不变）。
    final rejoined = chapters.map((c) => c.text).join('\n');
    for (final paragraph in paragraphs) {
      expect(rejoined, contains(paragraph));
    }
  });

  test('单章超过 20000 字：按段落再切，后续章标题加「（续）」', () {
    final body = List<String>.generate(30, (i) => '长' * 1000).join('\n');
    final chapters = adapter.splitChapters('第一章 很长\n$body');
    expect(chapters.length, greaterThan(1));
    expect(chapters.first.title, '第一章 很长');
    expect(chapters[1].title, '第一章 很长（续）');
    for (final chapter in chapters) {
      expect(chapter.text.length, lessThanOrEqualTo(20000));
    }
  });

  test('生成的 EPUB：mimetype 不压缩排第一，opf/nav/章节数/转义都对', () async {
    final source = writeFile(
      dir,
      'source.txt',
      utf8.encode('第一章 开始\n正文 <危险> & "引号"\n第二章 继续\n正文二'),
    );
    final epubPath = await adapter.prepare(source, bookDir(), title: '测试<书>', author: '作者 & 人');

    final archive = ZipDecoder().decodeBytes(File(epubPath).readAsBytesSync());
    expect(archive.first.name, 'mimetype');
    expect(archive.first.compression, CompressionType.none);
    expect(utf8.decode(archive.first.content), 'application/epub+zip');
    expect(archive.find('META-INF/container.xml'), isNotNull);

    final opf = utf8.decode(archive.find('OEBPS/content.opf')!.content);
    expect(opf, contains('<dc:title>测试&lt;书&gt;</dc:title>'));
    expect(opf, contains('<dc:creator>作者 &amp; 人</dc:creator>'));
    expect(opf, contains('<dc:language>zh</dc:language>'));
    expect(opf, contains('<meta name="shujian:generator" content="txt-v1"/>'));
    expect(opf, contains('properties="nav"'));

    final nav = utf8.decode(archive.find('OEBPS/nav.xhtml')!.content);
    expect('href="text/'.allMatches(nav).length, 2);

    final chapterFiles = archive.files.where((f) => f.name.startsWith('OEBPS/text/')).toList();
    expect(chapterFiles.length, 2);
    final firstChapter = utf8.decode(archive.find('OEBPS/text/chapter_0001.xhtml')!.content);
    expect(firstChapter, contains('&lt;危险&gt; &amp; &quot;引号&quot;'));
    expect(firstChapter, isNot(contains('<危险>')));

    expect(readOnlyCalls, [epubPath]);
  });

  test('生成物已存在时拒绝覆盖（P-22）', () async {
    final book = bookDir();
    File(p.join(book.path, 'book.epub')).writeAsBytesSync(const [1, 2, 3]);
    final source = writeFile(dir, 'source.txt', utf8.encode('第一章 开始\n正文'));
    await expectLater(
      adapter.prepare(source, book, title: '不覆盖'),
      throwsA(isA<FormatException>().having((e) => e.message.toString(), 'message', contains('拒绝覆盖'))),
    );
    expect(File(p.join(book.path, 'book.epub')).readAsBytesSync(), const [1, 2, 3]);
  });
}
