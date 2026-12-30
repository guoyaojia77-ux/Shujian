// 格式测试用的小文件，全部在测试里自己构造，不碰作者的真书（AGENTS.md）。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

/// 用 archive 包拼一个 zip。[stored] 里的条目按「不压缩」写入（EPUB 的 mimetype 需要）。
Uint8List buildZip(Map<String, List<int>> entries, {Set<String> stored = const {}}) {
  final archive = Archive();
  entries.forEach((name, bytes) {
    if (stored.contains(name)) {
      archive.add(ArchiveFile.noCompress(name, bytes.length, bytes));
    } else {
      archive.add(ArchiveFile.bytes(name, bytes));
    }
  });
  return ZipEncoder().encodeBytes(archive);
}

const String fontObfuscationXml = '''<?xml version="1.0" encoding="UTF-8"?>
<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"
            xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
  <enc:EncryptedData>
    <enc:EncryptionMethod Algorithm="http://www.idpf.org/2008/embedding"/>
    <enc:CipherData><enc:CipherReference URI="OEBPS/fonts/serif.otf"/></enc:CipherData>
  </enc:EncryptedData>
</encryption>
''';

const String aesEncryptionXml = '''<?xml version="1.0" encoding="UTF-8"?>
<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"
            xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
  <enc:EncryptedData>
    <enc:EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes128-cbc"/>
    <enc:CipherData><enc:CipherReference URI="OEBPS/text/chapter1.xhtml"/></enc:CipherData>
  </enc:EncryptedData>
</encryption>
''';

/// 一个能通过 zip 解码的「EPUB」（只含 mimetype 和 container，够 DRM 检测用）。
Uint8List minimalEpubBytes({String? encryptionXml}) {
  final entries = <String, List<int>>{
    'mimetype': utf8.encode('application/epub+zip'),
    'META-INF/container.xml': utf8.encode(
      '<?xml version="1.0"?><container version="1.0" '
      'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
      '<rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>'
      '</rootfiles></container>',
    ),
    'OEBPS/content.opf': utf8.encode('<?xml version="1.0"?><package/>'),
  };
  if (encryptionXml != null) {
    entries['META-INF/encryption.xml'] = utf8.encode(encryptionXml);
  }
  return buildZip(entries, stored: {'mimetype'});
}

/// 按真书的结构造 MOBI：0–31 PDB 书名，60 `BOOKMOBI`，76 记录数，78 第 0 条记录的偏移（大端）；
/// PalmDOC 头在第 0 条记录里，其 offset 12 是 encryption type（大端）。
Uint8List mobiBytes({int encryptionType = 0, bool withBookMobi = true, String pdbName = 'A_Long_Book_Title'}) {
  const record0 = 120;
  final bytes = Uint8List(256);
  if (withBookMobi) {
    const marker = 'BOOKMOBI';
    for (var i = 0; i < marker.length; i++) {
      bytes[60 + i] = marker.codeUnitAt(i);
    }
  }
  bytes.setAll(0, pdbName.codeUnits);
  ByteData.sublistView(bytes)
    ..setUint16(76, 1)
    ..setUint32(78, record0)
    ..setUint16(record0 + 12, encryptionType);
  return bytes;
}

File writeFile(Directory dir, String name, List<int> bytes) {
  final file = File(p.join(dir.path, name));
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes, flush: true);
  return file;
}

Directory tempDir(String prefix) => Directory.systemTemp.createTempSync(prefix);

/// UTF-16 编码（测试用，带 BOM 的情况由调用方自己加）。
Uint8List utf16Bytes(String text, {required bool littleEndian, bool bom = true}) {
  final units = text.codeUnits;
  final offset = bom ? 2 : 0;
  final bytes = Uint8List(offset + units.length * 2);
  if (bom) {
    if (littleEndian) {
      bytes[0] = 0xFF;
      bytes[1] = 0xFE;
    } else {
      bytes[0] = 0xFE;
      bytes[1] = 0xFF;
    }
  }
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (littleEndian) {
      bytes[offset + i * 2] = unit & 0xff;
      bytes[offset + i * 2 + 1] = (unit >> 8) & 0xff;
    } else {
      bytes[offset + i * 2] = (unit >> 8) & 0xff;
      bytes[offset + i * 2 + 1] = unit & 0xff;
    }
  }
  return bytes;
}
