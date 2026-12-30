// 书笺 · 格式适配器（P-15 / P-24）。
//
// 每种格式一个格式适配器：
// - prepare：交给阅读引擎打开的文件。原生格式直接返回源文件路径；
//   TXT 由 txt_adapter.dart 生成 EPUB。
// - sniff：只看文件前若干字节做嗅探。扩展名一律先转小写（P-24）。
// - detectDrm：识别到加密就返回「判断依据」（原样给界面看），没有返回 null。
//
// 注意：EPUB / FBZ / CBZ 都是 zip，`sniff` 只能判断「是 zip」；具体是哪一种
// 由扩展名优先决定（扩展名与文件头冲突时才退回嗅探结果）。

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../contracts/formats.dart';
import '../contracts/models.dart';
import 'text_decoder_port.dart';
import 'txt_adapter.dart';

/// 嗅探要读的文件头字节数。导入器只认这一个数，适配器的 sniff 不许看得比它更远。
///
/// 之前导入器自己写死 64，而 MOBI 的标记在 60–67，真书一律被判成「文件头不匹配」。
/// 取 4096：FB2 的根元素前面可能有很长的 XML 声明和注释。
const int kSniffHeadBytes = 4096;

/// zip 文件头（普通条目 / 空档案）。
bool _looksLikeZip(List<int> head) {
  if (head.length < 4) return false;
  if (head[0] != 0x50 || head[1] != 0x4b) return false;
  return (head[2] == 0x03 && head[3] == 0x04) || (head[2] == 0x05 && head[3] == 0x06);
}

bool _startsWithAscii(List<int> head, String ascii) {
  if (head.length < ascii.length) return false;
  for (var i = 0; i < ascii.length; i++) {
    if (head[i] != ascii.codeUnitAt(i)) return false;
  }
  return true;
}

/// 把文件头前几个字节打印成十六进制，用于失败原因（不改写原始信息）。
String headHex(List<int> head, {int limit = 8}) =>
    head.take(limit).map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');

abstract class _NativeFormatAdapter implements FormatAdapter {
  const _NativeFormatAdapter();

  @override
  Future<String> prepare(File source, Directory bookDir) async => p.normalize(p.absolute(source.path));

  @override
  Future<String?> detectDrm(File source) async => null;
}

class EpubAdapter extends _NativeFormatAdapter {
  const EpubAdapter();

  @override
  BookFormat get format => BookFormat.epub;

  @override
  Set<String> get extensions => const {'epub'};

  @override
  bool sniff(List<int> head) => _looksLikeZip(head);

  @override
  Future<String?> detectDrm(File source) async {
    final xml = await _readZipTextEntry(source, 'META-INF/encryption.xml');
    if (xml == null) return null;
    final algorithms = _encryptionAlgorithms(xml);
    final blocking = algorithms.where((a) => !_fontObfuscationAlgorithms.contains(a)).toList(growable: false);
    if (blocking.isEmpty) return null;
    return 'EPUB 的 META-INF/encryption.xml 声明了非字体混淆的加密：${blocking.join('、')}';
  }

  /// EPUB 允许的「字体混淆」算法：这不是版权加密，不拦。
  static const Set<String> _fontObfuscationAlgorithms = {
    'http://www.idpf.org/2008/embedding',
    'http://ns.adobe.com/pdf/enc#RC',
  };

  static final RegExp _encryptionMethod = RegExp(
    '''<(?:[A-Za-z_][\\w.-]*:)?EncryptionMethod\\b[^>]*?\\bAlgorithm\\s*=\\s*(?:"([^"]*)"|'([^']*)')''',
    dotAll: true,
  );

  static List<String> _encryptionAlgorithms(String xml) {
    final found = <String>[];
    for (final match in _encryptionMethod.allMatches(xml)) {
      final algorithm = (match.group(1) ?? match.group(2) ?? '').trim();
      if (algorithm.isNotEmpty) found.add(algorithm);
    }
    return found;
  }
}

/// 从 zip 里读一个文本条目；没有这个条目返回 null。
Future<String?> _readZipTextEntry(File source, String name) async {
  final stream = InputFileStream(source.path);
  try {
    final archive = ZipDecoder().decodeStream(stream);
    final entry = archive.find(name);
    if (entry == null) return null;
    final bytes = entry.readBytes();
    if (bytes == null) return null;
    return utf8.decode(bytes, allowMalformed: true);
  } finally {
    await stream.close();
  }
}

class PdfAdapter extends _NativeFormatAdapter {
  const PdfAdapter();

  @override
  BookFormat get format => BookFormat.pdf;

  @override
  Set<String> get extensions => const {'pdf'};

  @override
  bool sniff(List<int> head) => _startsWithAscii(head, '%PDF');

  @override
  Future<String?> detectDrm(File source) async {
    // 本轮契约只要求 EPUB / MOBI 的加密识别；PDF 的 /Encrypt 检测没有做，
    // 加密 PDF 会在阅读引擎打开时失败（报告里记为已知问题）。
    return null;
  }
}

/// MOBI / AZW3 共用一套文件头。`BOOKMOBI` 在偏移 60。
class MobiAdapter extends _NativeFormatAdapter {
  const MobiAdapter(this.format);

  @override
  final BookFormat format;

  @override
  Set<String> get extensions => format == BookFormat.azw3 ? const {'azw3'} : const {'mobi'};

  @override
  bool sniff(List<int> head) {
    if (head.length < 68) return false;
    return _startsWithAscii(head.sublist(60), 'BOOKMOBI');
  }

  @override
  Future<String?> detectDrm(File source) async {
    // 文件开头是 PDB 头（前 32 字节是书名），PalmDOC 头在第 0 条记录里：
    // 78 处是第 0 条记录的文件偏移（uint32 大端），该记录 offset 12 是 encryption type（uint16 大端）。
    final raf = await source.open();
    try {
      Future<int> readUint(int offset, int count, String what) async {
        await raf.setPosition(offset);
        final bytes = await raf.read(count);
        if (bytes.length < count) {
          throw FormatException('MOBI 文件不完整：在偏移 $offset 处读不到$what');
        }
        return bytes.fold<int>(0, (value, byte) => (value << 8) | byte);
      }

      final record0 = await readUint(78, 4, '第 0 条记录的位置');
      final encryptionType = await readUint(record0 + 12, 2, ' encryption type');
      if (encryptionType == 0) return null;
      return 'PalmDOC 头 encryption type = $encryptionType（非 0，文件已加密）';
    } finally {
      await raf.close();
    }
  }
}

class Fb2Adapter extends _NativeFormatAdapter {
  const Fb2Adapter();

  @override
  BookFormat get format => BookFormat.fb2;

  @override
  Set<String> get extensions => const {'fb2'};

  @override
  bool sniff(List<int> head) {
    // FB2 是 XML，根元素 <FictionBook>；文件头可能带 UTF-8/UTF-16 BOM。
    // 用 latin1 逐字节转字符，足够查找 ASCII 元素名。
    final text = latin1.decode(head, allowInvalid: true);
    return text.contains('<FictionBook');
  }
}

class FbzAdapter extends _NativeFormatAdapter {
  const FbzAdapter();

  @override
  BookFormat get format => BookFormat.fbz;

  @override
  Set<String> get extensions => const {'fbz'};

  @override
  bool sniff(List<int> head) => _looksLikeZip(head);
}

class CbzAdapter extends _NativeFormatAdapter {
  const CbzAdapter();

  @override
  BookFormat get format => BookFormat.cbz;

  @override
  Set<String> get extensions => const {'cbz'};

  @override
  bool sniff(List<int> head) => _looksLikeZip(head);
}

/// 扩展名 → 适配器，文件头嗅探做交叉验证（P-24）。
class FormatResolver {
  const FormatResolver(this.adapters);

  final List<FormatAdapter> adapters;

  /// 按扩展名（小写、不带点）找适配器。
  FormatAdapter? byExtension(String path) {
    final ext = p.extension(path).toLowerCase().replaceFirst('.', '');
    if (ext.isEmpty) return null;
    for (final adapter in adapters) {
      if (adapter.extensions.contains(ext)) return adapter;
    }
    return null;
  }

  /// 按文件头嗅探。TXT 没有文件头，永远不参与嗅探。
  FormatAdapter? bySniff(List<int> head) {
    for (final adapter in adapters) {
      if (adapter.format == BookFormat.txt) continue;
      if (adapter.sniff(head)) return adapter;
    }
    return null;
  }

  /// 解析结果：要么有适配器，要么有一句原始判断依据。
  FormatResolution resolve(String path, List<int> head) {
    final byExt = byExtension(path);
    final sniffed = bySniff(head);
    if (byExt != null) {
      if (byExt.format == BookFormat.txt || byExt.sniff(head)) {
        return FormatResolution.ok(byExt);
      }
      if (sniffed != null) {
        // 改过扩展名的文件：文件头更可信，照实按嗅探结果导入。
        return FormatResolution.ok(sniffed);
      }
      return FormatResolution.fail(
        '扩展名 .${p.extension(path).toLowerCase().replaceFirst('.', '')} 与文件头不匹配'
        '（文件开头：${headHex(head)}），也不是其他已支持格式',
      );
    }
    if (sniffed != null) return FormatResolution.ok(sniffed);
    final ext = p.extension(path).toLowerCase();
    return FormatResolution.fail(
      '不认识的格式：扩展名${ext.isEmpty ? '缺失' : ' $ext'}，文件头也不是 EPUB/PDF/MOBI/AZW3/FB2/FBZ/CBZ'
      '（文件开头：${headHex(head)}）',
    );
  }
}

class FormatResolution {
  const FormatResolution.ok(this.adapter) : reason = null;
  const FormatResolution.fail(String this.reason) : adapter = null;

  final FormatAdapter? adapter;
  final String? reason;

  bool get ok => adapter != null;
}

/// 全套默认适配器。TXT 需要一个 TextDecoderPort（Android 实现由主控注入）。
List<FormatAdapter> createDefaultAdapters(TextDecoderPort decoder) => [
      const EpubAdapter(),
      const PdfAdapter(),
      const MobiAdapter(BookFormat.mobi),
      const MobiAdapter(BookFormat.azw3),
      const Fb2Adapter(),
      const FbzAdapter(),
      const CbzAdapter(),
      TxtAdapter(decoder),
    ];
