// 书笺 · TXT 适配器（P-20 / P-21 / P-22）。
//
// 流程：识别编码 → 切章节 → 生成一本最小 EPUB 3 → 写成只读。
//
// 编码（按顺序）：
// 1. BOM：UTF-8 / UTF-16 LE / UTF-16 BE；UTF-32 BOM 明确报不支持。
// 2. UTF-8 严格校验（allowMalformed: false）。
// 3. UTF-16 启发：前 4KB 里大量 0 字节且单侧占优时判 LE/BE（中文 UTF-16 无 BOM
//    时 0 字节可能不够多，会落到 GB18030，这是已知限制）。
// 4. 其余一律当 GB18030，交给注入的 TextDecoderPort（Android 由主控用
//    java.nio.charset 实现）；解码失败的原话保留在 FormatException 里。
//
// 切章（见 [TxtAdapter.splitChapters]）：
// - 行首行尾允许空格；识别「第X章/回/节/卷/篇/部/集」（中文数字和阿拉伯数字）、
//   「序 / 前言 / 后记 / 尾声 / 番外 / 序章」（独占一行或跟 `:`/空格加标题）、
//   「Chapter N」（不区分大小写）。
// - 没有章节标记：每 8000 字切一章，切在段落边界。
// - 单章超过 20000 字：按段落再切，后续部分标题加「（续）」。
//
// 生成物：bookDir/book.epub，mimetype 不压缩且排第一；写完调 [_markReadOnly]
// 设只读（P-22；默认在 Android/Linux 用 chmod 444、Windows 用 attrib +R）。
// generator 版本号是 [TxtAdapter.generatorVersion]，由导入器写进 books.generator_version。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../contracts/formats.dart';
import '../contracts/models.dart';
import '../data/ids.dart';
import 'text_decoder_port.dart';

class TxtChapter {
  final String title;
  final String text;
  const TxtChapter({required this.title, required this.text});

  @override
  String toString() => 'TxtChapter($title, ${text.length} chars)';
}

class TxtAdapter implements FormatAdapter {
  TxtAdapter(this.decoder, {Future<void> Function(String path)? markReadOnly})
      : _markReadOnly = markReadOnly ?? _defaultMarkReadOnly;

  /// 切章规则/生成器的版本。改了切章规则要升版本，只对新导入生效（P-22）。
  static const String generatorVersion = 'txt-v1';

  /// 没有章节标记时的切章长度（字）。
  static const int chunkSize = 8000;

  /// 单章上限（字），超过按段落再切。
  static const int maxChapterSize = 20000;

  final TextDecoderPort decoder;
  final Future<void> Function(String path) _markReadOnly;

  @override
  BookFormat get format => BookFormat.txt;

  @override
  Set<String> get extensions => const {'txt'};

  /// TXT 没有文件头。为了不把任意无扩展名的文件都当文本，这里不参与嗅探，
  /// 只认扩展名 `.txt`（见 FormatResolver.resolve 的说明）。
  @override
  bool sniff(List<int> head) => false;

  @override
  Future<String?> detectDrm(File source) async => null;

  /// 生成 book.epub，返回它的绝对路径。
  ///
  /// [title]/[author] 是文件名解析或探针给的元数据，写进 dc:title / dc:creator；
  /// 契约的 [FormatAdapter.prepare] 没有这两个参数，导入器对 TXT 走这个方法。
  @override
  Future<String> prepare(File source, Directory bookDir, {String? title, String? author}) async {
    final bytes = await source.readAsBytes();
    if (bytes.isEmpty) {
      throw const FormatException('TXT 文件是空的');
    }
    final decoded = await _decode(bytes);
    final chapters = splitChapters(_normalizeNewlines(decoded.text));
    if (chapters.isEmpty) {
      throw const FormatException('TXT 里没有可导入的正文');
    }

    await bookDir.create(recursive: true);
    final target = File(p.join(bookDir.path, 'book.epub'));
    if (target.existsSync()) {
      // P-22：生成物不可变。已经生成过就绝不覆盖，避免历史高亮/CFI 全废。
      throw FormatException('生成物已存在，拒绝覆盖：${target.path}');
    }

    final epubBytes = _buildEpub(
      chapters: chapters,
      title: (title == null || title.trim().isEmpty) ? p.basenameWithoutExtension(source.path) : title.trim(),
      author: (author ?? '').trim(),
    );
    await target.writeAsBytes(epubBytes, flush: true);
    await _markReadOnly(target.path);
    return p.normalize(p.absolute(target.path));
  }

  // ───────────────────────────── 编码 ─────────────────────────────

  Future<({String text, String charset})> _decode(List<int> bytes) async {
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      try {
        return (text: utf8.decode(bytes.sublist(3)), charset: 'utf-8');
      } on FormatException catch (e) {
        throw FormatException('文件带 UTF-8 BOM，但 BOM 之后不是合法 UTF-8：$e');
      }
    }
    if (_hasPrefix(bytes, const [0xFF, 0xFE, 0x00, 0x00])) {
      throw const FormatException('检测到 UTF-32LE BOM：暂不支持 UTF-32 编码的 TXT');
    }
    if (_hasPrefix(bytes, const [0x00, 0x00, 0xFE, 0xFF])) {
      throw const FormatException('检测到 UTF-32BE BOM：暂不支持 UTF-32 编码的 TXT');
    }
    if (_hasPrefix(bytes, const [0xFF, 0xFE])) {
      return (text: _decodeUtf16(bytes.sublist(2), littleEndian: true), charset: 'utf-16le');
    }
    if (_hasPrefix(bytes, const [0xFE, 0xFF])) {
      return (text: _decodeUtf16(bytes.sublist(2), littleEndian: false), charset: 'utf-16be');
    }

    try {
      return (text: utf8.decode(bytes), charset: 'utf-8');
    } on FormatException {
      // 不是合法 UTF-8，继续往下判断。
    }

    final guessed = _guessUtf16(bytes);
    if (guessed != null) return guessed;

    try {
      final text = await decoder.decode(bytes, 'GB18030');
      return (text: text, charset: 'gb18030');
    } catch (e) {
      throw FormatException('不是 UTF-8/UTF-16，按 GB18030 解码也失败：$e');
    }
  }

  static bool _hasPrefix(List<int> bytes, List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix[i]) return false;
    }
    return true;
  }

  static String _decodeUtf16(List<int> bytes, {required bool littleEndian}) {
    if (bytes.length.isOdd) {
      throw FormatException('UTF-16 正文字节数是奇数（${bytes.length}），文件可能损坏');
    }
    final units = Uint16List(bytes.length ~/ 2);
    for (var i = 0; i < units.length; i++) {
      final a = bytes[i * 2];
      final b = bytes[i * 2 + 1];
      units[i] = littleEndian ? (a | (b << 8)) : ((a << 8) | b);
    }
    return String.fromCharCodes(units);
  }

  /// UTF-16 启发：看前 4KB。全 0 或单侧 0 占绝对多数才判，否则返回 null。
  static ({String text, String charset})? _guessUtf16(List<int> bytes) {
    if (bytes.length < 8 || bytes.length.isOdd) return null;
    final limit = bytes.length < 4096 ? bytes.length : 4096;
    var evenZeros = 0;
    var oddZeros = 0;
    for (var i = 0; i < limit; i++) {
      if (bytes[i] != 0) continue;
      if (i.isEven) {
        evenZeros++;
      } else {
        oddZeros++;
      }
    }
    final pairs = limit ~/ 2;
    if ((evenZeros + oddZeros) * 4 < pairs) return null;
    if (oddZeros > evenZeros * 3) {
      return (text: _decodeUtf16(bytes, littleEndian: true), charset: 'utf-16le');
    }
    if (evenZeros > oddZeros * 3) {
      return (text: _decodeUtf16(bytes, littleEndian: false), charset: 'utf-16be');
    }
    return null;
  }

  // ───────────────────────────── 切章 ─────────────────────────────

  static final RegExp _chapterNumber = RegExp(r'^第\s*[0-9零〇一二三四五六七八九十百千万两]+\s*[章回节卷篇部集]');
  static final RegExp _specialHeading = RegExp(r'^(序|前言|后记|尾声|番外|序章)(?:[\s\u3000:：].*)?$');
  static final RegExp _chapterEnglish = RegExp(r'^chapter\s+[0-9]+\b', caseSensitive: false);

  static String _normalizeNewlines(String text) => text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  /// 判断一行是不是章节标题。返回标题原文（已去首尾空格），不是则 null。
  ///
  /// 保守规则：一行超过 80 字、或以句末标点结尾，都不当标题，避免把
  /// 「第三章讲的是……」这类正文误切成章。
  static String? detectHeading(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.length > 80) return null;
    if (RegExp(r'[。！？，；]$').hasMatch(trimmed)) return null;
    if (_specialHeading.hasMatch(trimmed)) return trimmed;
    if (_chapterNumber.hasMatch(trimmed)) return trimmed;
    if (_chapterEnglish.hasMatch(trimmed)) return trimmed;
    return null;
  }

  /// 切章。所有规则都写在这里，测试直接调用它（不必解压 EPUB）。
  List<TxtChapter> splitChapters(String text) {
    final normalized = _normalizeNewlines(text);
    final lines = normalized.split('\n');
    final raw = <({String title, String body})>[];
    String? currentTitle;
    final buffer = <String>[];

    void flush() {
      if (currentTitle == null && buffer.every((line) => line.trim().isEmpty)) {
        buffer.clear();
        return;
      }
      raw.add((title: currentTitle ?? '开头', body: buffer.join('\n')));
      buffer.clear();
    }

    for (final line in lines) {
      final heading = detectHeading(line);
      if (heading != null) {
        flush();
        currentTitle = heading;
      } else {
        buffer.add(line);
      }
    }
    flush();

    if (raw.isEmpty) return const <TxtChapter>[];

    final hasHeading = raw.any((chapter) => chapter.title != '开头');
    final List<TxtChapter> chapters;
    if (!hasHeading) {
      chapters = _chunkByLength(normalized, chunkSize);
    } else {
      chapters = [for (final chapter in raw) TxtChapter(title: chapter.title, text: chapter.body.trim())];
    }
    return _expandOversize(chapters);
  }

  /// 没有章节标记：按段落累计到 [limit] 字切一章。单个段落本身超长则硬切。
  static List<TxtChapter> _chunkByLength(String text, int limit) {
    final pieces = _paragraphChunks(text, limit);
    return [
      for (var i = 0; i < pieces.length; i++)
        TxtChapter(title: i == 0 ? '正文' : '正文（${i + 1}）', text: pieces[i]),
    ];
  }

  /// 超过 [maxChapterSize] 的章按段落再切，后续标题加「（续）」。
  static List<TxtChapter> _expandOversize(List<TxtChapter> chapters) {
    final result = <TxtChapter>[];
    for (final chapter in chapters) {
      if (chapter.text.runes.length <= maxChapterSize) {
        result.add(chapter);
        continue;
      }
      final pieces = _paragraphChunks(chapter.text, maxChapterSize);
      for (var i = 0; i < pieces.length; i++) {
        result.add(TxtChapter(
          title: i == 0 ? chapter.title : '${chapter.title}（续）',
          text: pieces[i],
        ));
      }
    }
    return result;
  }

  /// 按行累计，每块不超过 [limit]（按 UTF-16 单元计；中文即字数）。
  static List<String> _paragraphChunks(String text, int limit) {
    final lines = text.split('\n');
    final chunks = <String>[];
    final current = <String>[];
    var length = 0;

    void flush() {
      if (current.isEmpty) return;
      final joined = current.join('\n').trim();
      if (joined.isNotEmpty) chunks.add(joined);
      current.clear();
      length = 0;
    }

    for (final line in lines) {
      if (line.length > limit) {
        flush();
        chunks.addAll(_hardSplit(line, limit));
        continue;
      }
      if (current.isNotEmpty && length + line.length + 1 > limit) flush();
      final added = current.isEmpty ? line.length : line.length + 1;
      current.add(line);
      length += added;
    }
    flush();
    return chunks;
  }

  static List<String> _hardSplit(String line, int limit) {
    final pieces = <String>[];
    var start = 0;
    while (start < line.length) {
      var end = start + limit;
      if (end >= line.length) {
        pieces.add(line.substring(start));
        break;
      }
      // 不要把代理对拆成两半。
      final unit = line.codeUnitAt(end - 1);
      if (unit >= 0xD800 && unit <= 0xDBFF && end < line.length) end++;
      pieces.add(line.substring(start, end));
      start = end;
    }
    return pieces;
  }

  // ───────────────────────────── 生成 EPUB ─────────────────────────────

  List<int> _buildEpub({required List<TxtChapter> chapters, required String title, required String author}) {
    final uuid = newId();
    final modified = _w3cDate(DateTime.now().toUtc());
    final archive = Archive();

    // EPUB 要求 mimetype 是第一个条目且不压缩。
    final mimetype = utf8.encode('application/epub+zip');
    archive.add(ArchiveFile.noCompress('mimetype', mimetype.length, mimetype));

    archive.add(ArchiveFile.string('META-INF/container.xml', _containerXml));
    archive.add(ArchiveFile.string('OEBPS/style.css', _styleCss));
    archive.add(ArchiveFile.string('OEBPS/nav.xhtml', _navXhtml(chapters, title)));
    archive.add(ArchiveFile.string(
      'OEBPS/content.opf',
      _contentOpf(chapters: chapters, title: title, author: author, uuid: uuid, modified: modified),
    ));
    for (var i = 0; i < chapters.length; i++) {
      archive.add(ArchiveFile.string(
        'OEBPS/text/${_chapterFileName(i)}',
        _chapterXhtml(chapters[i]),
      ));
    }

    return ZipEncoder().encodeBytes(archive);
  }

  static String _chapterFileName(int index) => 'chapter_${(index + 1).toString().padLeft(4, '0')}.xhtml';

  static String _contentOpf({
    required List<TxtChapter> chapters,
    required String title,
    required String author,
    required String uuid,
    required String modified,
  }) {
    final manifest = StringBuffer()
      ..writeln('    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>')
      ..writeln('    <item id="style" href="style.css" media-type="text/css"/>');
    final spine = StringBuffer();
    for (var i = 0; i < chapters.length; i++) {
      final id = 'chapter_${i + 1}';
      manifest.writeln('    <item id="$id" href="text/${_chapterFileName(i)}" media-type="application/xhtml+xml"/>');
      spine.writeln('    <itemref idref="$id"/>');
    }
    return '''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid" xml:lang="zh">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="bookid">urn:uuid:$uuid</dc:identifier>
    <dc:title>${_escapeXml(title)}</dc:title>
    <dc:creator>${_escapeXml(author)}</dc:creator>
    <dc:language>zh</dc:language>
    <meta property="dcterms:modified">$modified</meta>
    <meta name="shujian:generator" content="$generatorVersion"/>
  </metadata>
  <manifest>
$manifest  </manifest>
  <spine>
$spine  </spine>
</package>
''';
  }

  static String _navXhtml(List<TxtChapter> chapters, String title) {
    final items = StringBuffer();
    for (var i = 0; i < chapters.length; i++) {
      items.writeln(
        '      <li><a href="text/${_chapterFileName(i)}">${_escapeXml(chapters[i].title)}</a></li>',
      );
    }
    return '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh" lang="zh">
<head>
  <meta charset="utf-8"/>
  <title>${_escapeXml(title)} · 目录</title>
</head>
<body>
  <nav epub:type="toc" id="toc">
    <h1>目录</h1>
    <ol>
$items    </ol>
  </nav>
</body>
</html>
''';
  }

  static String _chapterXhtml(TxtChapter chapter) {
    final paragraphs = StringBuffer();
    final lines = chapter.text.split('\n');
    var wrote = false;
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      paragraphs.writeln('    <p>${_escapeXml(trimmed)}</p>');
      wrote = true;
    }
    if (!wrote) paragraphs.writeln('    <p>&#160;</p>');
    return '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh" lang="zh">
<head>
  <meta charset="utf-8"/>
  <title>${_escapeXml(chapter.title)}</title>
  <link rel="stylesheet" type="text/css" href="../style.css"/>
</head>
<body>
  <section>
    <h1>${_escapeXml(chapter.title)}</h1>
$paragraphs  </section>
</body>
</html>
''';
  }

  static const String _containerXml = '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
''';

  static const String _styleCss = '''body { font-family: serif; line-height: 1.7; margin: 1em; }
h1 { font-size: 1.35em; font-weight: 600; margin: 1.2em 0 0.8em; }
p { margin: 0 0 0.6em; text-indent: 2em; }
''';

  static String _w3cDate(DateTime utc) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-${two(utc.day)}'
        'T${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}Z';
  }

  static String _escapeXml(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  // ───────────────────────────── 只读 ─────────────────────────────

  static Future<void> _defaultMarkReadOnly(String path) async {
    final ProcessResult result;
    try {
      if (Platform.isWindows) {
        result = await Process.run('attrib', ['+R', path]);
      } else {
        result = await Process.run('chmod', ['444', path]);
      }
    } on ProcessException catch (e) {
      throw FormatException('调用系统命令把生成物设为只读失败：$e');
    }
    if (result.exitCode != 0) {
      throw FormatException(
        '把生成物设为只读失败（退出码 ${result.exitCode}）：${result.stderr}'.trim(),
      );
    }
  }
}
