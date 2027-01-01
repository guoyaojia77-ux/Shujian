import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/reader/reader_engine.dart' show kEngineMinChromium;

/// 阅读引擎能跑在多老的系统 WebView 上（12-19：华为手机 WebView 较旧，开书报「Object.groupBy is not a function」）。
///
/// 基线：Chrome 89（引擎模块里用了顶层 await，再老的 WebView 连脚本都解析不了，补函数也没用）。
/// 引擎代码（bridge.js + foliate/*.js）用到的、比基线新的内置函数，必须由 assets/reader/compat.js 按规范补上；
/// pdf.js 必须是官方 legacy 构建（自带 core-js，主线程和 worker 都补齐）。
/// 以后升级 foliate / pdf.js 或新写引擎代码，只要用上了基线之后的新函数又没补，这里就失败——不用等用户在老手机上撞到。
void main() {
  // 和阅读页「WebView 过旧」提示用同一个数（12-20：提示里写死 117，0.2.1 补齐后没跟着降，Chrome 114 照样弹假警告）
  const baseline = kEngineMinChromium;
  // (检测用的写法, 规范名, 最低 Chrome 版本)。只列「是内置函数、能按规范补」的；语法层面的新东西补不了，靠基线本身挡。
  final apis = <(RegExp, String, int)>[
    (RegExp(r'Object\.groupBy\('), 'Object.groupBy', 117),
    (RegExp(r'Map\.groupBy\('), 'Map.groupBy', 117),
    (RegExp(r'\.at\(-?[\w.]'), 'at', 92),
    (RegExp(r'\.findLast\('), 'findLast', 97),
    (RegExp(r'\.findLastIndex\('), 'findLastIndex', 97),
    (RegExp(r'Object\.hasOwn\('), 'Object.hasOwn', 93),
    (RegExp(r'\.toSorted\('), 'toSorted', 110),
    (RegExp(r'\.toReversed\('), 'toReversed', 110),
    (RegExp(r'\.toSpliced\('), 'toSpliced', 110),
    (RegExp(r'Promise\.withResolvers\('), 'Promise.withResolvers', 119),
    (RegExp(r'Array\.fromAsync\('), 'Array.fromAsync', 121),
    (RegExp(r'URL\.parse\('), 'URL.parse', 126),
    (RegExp(r'URL\.canParse\('), 'URL.canParse', 120),
    (RegExp(r'AbortSignal\.any\('), 'AbortSignal.any', 116),
    (RegExp(r'\.isWellFormed\('), 'isWellFormed', 111),
    (RegExp(r'\.(union|intersection|symmetricDifference|isSubsetOf|isSupersetOf|isDisjointFrom)\(new Set'), 'Set 方法', 122),
    (RegExp(r'Iterator\.from\('), 'Iterator.from', 122),
    (RegExp(r'Uint8Array\.fromBase64\(|\.toBase64\(|\.toHex\('), 'Uint8Array base64/hex', 140),
    (RegExp(r'structuredClone\('), 'structuredClone', 98),
  ];

  final compat = File('assets/reader/compat.js').readAsStringSync();
  bool compatProvides(String name) {
    final short = name.split('.').last;
    return RegExp("define\\([^,]+, '${RegExp.escape(short)}'").hasMatch(compat);
  }

  // 在引擎里出现、但运行时先检查过「有没有」的用法（不会在老 WebView 上抛错）
  final guarded = <String, Set<String>>{
    'foliate/vendor/zip.js': {'structuredClone'}, // typeof structuredClone == "function" && …
  };

  test('引擎用到的新内置函数都在基线内，或由 compat.js 补上', () {
    final files = [
      File('assets/reader/bridge.js'),
      ...Directory('assets/reader/foliate')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.js') && !f.path.replaceAll(r'\', '/').contains('/vendor/pdfjs/')),
    ];
    final missing = <String>[];
    for (final f in files) {
      final rel = f.path.replaceAll(r'\', '/').split('assets/reader/').last;
      final text = f.readAsStringSync();
      for (final (re, name, chrome) in apis) {
        if (chrome <= baseline || !re.hasMatch(text)) continue;
        if (compatProvides(name) || (guarded[rel]?.contains(name) ?? false)) continue;
        missing.add('$rel 用了 $name（Chrome $chrome+），compat.js 没补');
      }
    }
    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('兼容层在引擎之前加载', () {
    final html = File('assets/reader/index.html').readAsStringSync();
    final c = html.indexOf('<script src="compat.js"></script>');
    final b = html.indexOf('src="bridge.js"');
    expect(c, greaterThan(-1));
    expect(c, lessThan(b));
  });

  // P15（2027-01-01）：XML 注释里有 `--` 时 DOMParser 判整份文件无效，《聊斋志异》因此打不开、FB2 会悄悄丢掉后半本。
  // 按 XML 解析的入口必须都走 foliate/xml.js；升级 foliate 时漏重放补丁，这里就失败。真引擎行为由 tools/engine-xml-check.mjs 检查。
  test('按 XML 解析的入口都走 xml.js（注释不合规不影响开书）', () {
    final direct = <String>[];
    for (final f in Directory('assets/reader/foliate').listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (!name.endsWith('.js') || name == 'xml.js') continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (RegExp(r'parseFromString\([^)]*(MIME\.XML|application/xml)').hasMatch(lines[i])) direct.add('$name:${i + 1} ${lines[i].trim()}');
      }
    }
    expect(direct, isEmpty, reason: direct.join('\n'));
  });

  test('pdf.js 用的是 legacy 构建（自带 core-js 补齐主线程和 worker）', () {
    for (final name in ['pdf.mjs', 'pdf.worker.mjs']) {
      final text = File('assets/reader/foliate/vendor/pdfjs/$name').readAsStringSync();
      expect(text.contains('core-js'), isTrue, reason: '$name 不是 legacy 构建');
    }
  });
}
