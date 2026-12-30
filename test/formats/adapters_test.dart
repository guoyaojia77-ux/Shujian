import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shujian/contracts/models.dart';
import 'package:shujian/formats/adapters.dart';
import 'package:shujian/formats/text_decoder_port.dart';

import 'fixtures.dart';

class _NoopDecoder implements TextDecoderPort {
  @override
  Future<String> decode(List<int> bytes, String charset) async => '';
}

void main() {
  late Directory dir;
  late FormatResolver resolver;

  setUp(() {
    dir = tempDir('shujian_adapters_test_');
    resolver = FormatResolver(createDefaultAdapters(_NoopDecoder()));
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('各格式的文件头嗅探', () {
    expect(const EpubAdapter().sniff(const [0x50, 0x4b, 0x03, 0x04]), isTrue);
    expect(const EpubAdapter().sniff(const [0x50, 0x4b, 0x05, 0x06]), isTrue);
    expect(const EpubAdapter().sniff(utf8.encode('PK?')), isFalse);

    expect(const PdfAdapter().sniff(utf8.encode('%PDF-1.7')), isTrue);
    expect(const PdfAdapter().sniff(utf8.encode(' PFD')), isFalse);

    expect(const MobiAdapter(BookFormat.mobi).sniff(mobiBytes()), isTrue);
    expect(const MobiAdapter(BookFormat.azw3).sniff(mobiBytes(withBookMobi: false)), isFalse);

    final fb2 = utf8.encode('<?xml version="1.0"?><FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">');
    expect(const Fb2Adapter().sniff(fb2), isTrue);
    expect(const Fb2Adapter().sniff(utf8.encode('<html>')), isFalse);

    expect(const CbzAdapter().sniff(const [0x50, 0x4b, 0x03, 0x04]), isTrue);
    expect(const FbzAdapter().sniff(const [0x50, 0x4b, 0x03, 0x04]), isTrue);
  });

  test('扩展名统一转小写；扩展名和文件头冲突时文件头优先', () {
    final epub = resolver.resolve('BOOK.EPUB', const [0x50, 0x4b, 0x03, 0x04]);
    expect(epub.ok, isTrue);
    expect(epub.adapter!.format, BookFormat.epub);

    final renamed = resolver.resolve('book.epub', utf8.encode('%PDF-1.7'));
    expect(renamed.ok, isTrue);
    expect(renamed.adapter!.format, BookFormat.pdf);

    final cbz = resolver.resolve('漫画.CBZ', const [0x50, 0x4b, 0x03, 0x04]);
    expect(cbz.adapter!.format, BookFormat.cbz);
  });

  test('认不出的格式给出原始判断依据；.txt 只认扩展名', () {
    final unknown = resolver.resolve('book.xyz', utf8.encode('hello world'));
    expect(unknown.ok, isFalse);
    expect(unknown.reason, contains('不认识的格式'));

    final mismatch = resolver.resolve('book.pdf', utf8.encode('not a pdf at all'));
    expect(mismatch.ok, isFalse);
    expect(mismatch.reason, contains('与文件头不匹配'));

    final txt = resolver.resolve('book.TXT', utf8.encode('任意文本'));
    expect(txt.ok, isTrue);
    expect(txt.adapter!.format, BookFormat.txt);
  });

  test('EPUB DRM：字体混淆放行，真加密拦下，没有 encryption.xml 放行', () async {
    const adapter = EpubAdapter();

    final clean = writeFile(dir, 'clean.epub', minimalEpubBytes());
    expect(await adapter.detectDrm(clean), isNull);

    final fontOnly = writeFile(dir, 'font.epub', minimalEpubBytes(encryptionXml: fontObfuscationXml));
    expect(await adapter.detectDrm(fontOnly), isNull);

    final aes = writeFile(dir, 'aes.epub', minimalEpubBytes(encryptionXml: aesEncryptionXml));
    final detail = await adapter.detectDrm(aes);
    expect(detail, isNotNull);
    expect(detail, contains('aes128-cbc'));
    expect(detail, contains('非字体混淆'));
  });

  test('MOBI/AZW3 DRM：第 0 条记录里的 encryption type 非 0 即加密，长书名不误判', () async {
    const mobi = MobiAdapter(BookFormat.mobi);
    final clean = writeFile(dir, 'clean.mobi', mobiBytes(encryptionType: 0));
    expect(await mobi.detectDrm(clean), isNull);

    final encrypted = writeFile(dir, 'drm.mobi', mobiBytes(encryptionType: 2));
    final detail = await mobi.detectDrm(encrypted);
    expect(detail, isNotNull);
    expect(detail, contains('encryption type = 2'));

    final cut = writeFile(dir, 'cut.mobi', mobiBytes().sublist(0, 100));
    await expectLater(mobi.detectDrm(cut), throwsFormatException);
  });

  test('安卓「打开方式 / 分享」三个入口都登记了每种书的 MIME', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final action in ['VIEW', 'SEND', 'SEND_MULTIPLE']) {
      final filter = RegExp(r'<intent-filter>[\s\S]*?</intent-filter>')
          .allMatches(manifest)
          .map((m) => m[0]!)
          .singleWhere((f) => f.contains('"android.intent.action.$action"'));
      for (final mime in [
        'application/epub+zip',
        'application/pdf',
        'text/plain',
        'application/x-mobipocket-ebook',
        'application/vnd.amazon.mobi8-ebook',
        'application/x-fictionbook+xml',
        'application/vnd.comicbook+zip',
      ]) {
        expect(filter, contains('"$mime"'), reason: '$action 缺 $mime');
      }
    }
  });

  test('原生格式的 prepare 直接返回源文件绝对路径', () async {
    final source = writeFile(dir, 'a.pdf', utf8.encode('%PDF-1.4'));
    final bookDir = Directory(p.join(dir.path, 'book'))..createSync();
    final prepared = await (const PdfAdapter()).prepare(source, bookDir);
    expect(p.isAbsolute(prepared), isTrue);
    expect(p.equals(prepared, p.normalize(p.absolute(source.path))), isTrue);
    expect(await (const PdfAdapter()).detectDrm(source), isNull);
  });
}
