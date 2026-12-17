// 界面代码里不许再写死中文：界面文字一律放 lib/l10n/strings.jsonl（中英日三种），用 context.l.xxx 取。
// 不算违规的：注释、报错原话与日志（throw / Exception / assert / debugPrint / 诊断记录 / _log，D-026 要原样）、正则、
// 以及行尾标了 `// l10n-ok: 原因` 的行（比如语言名「中文」「日本語」就该用它自己的文字写）。
// 开发预览的假数据（lib/ui/dev/）不在检查范围。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _cjkLiteral = RegExp(r"""(['"])(?:(?!\1).)*[　-〿一-鿿＀-￯](?:(?!\1).)*\1""");
final _exempt = RegExp(r'throw |Exception\(|Error\(|assert\(|debugPrint|\.record\(|_log\(|RegExp\(|l10n-ok:');

List<String> findHardcoded() {
  final hits = <String>[];
  final roots = ['lib/ui', 'lib/reader', 'lib/design', 'lib/main.dart'];
  for (final root in roots) {
    final files = FileSystemEntity.isFileSync(root)
        ? [File(root)]
        : Directory(root).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      final path = f.path.replaceAll('\\', '/');
      if (path.contains('/ui/dev/')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final code = line.trimLeft();
        if (code.startsWith('//') || code.startsWith('*') || code.startsWith('/*')) continue;
        final beforeComment = line.split(RegExp(r'\s//\s')).first;
        if (!_cjkLiteral.hasMatch(beforeComment)) continue;
        if (_exempt.hasMatch(line)) continue;
        // 多行 throw / 报错原话：往上看 3 行有没有 throw / Exception(
        final ctx = lines.sublist(i - 3 < 0 ? 0 : i - 3, i).join(' ');
        if (RegExp(r'throw |Exception\(|Error\(|\.record\(|_log\(').hasMatch(ctx) && !ctx.contains(';')) continue;
        hits.add('$path:${i + 1}: ${code.length > 100 ? code.substring(0, 100) : code}');
      }
    }
  }
  return hits;
}

void main() {
  test('界面代码里没有写死的中文（都在 strings.jsonl 里三语齐全）', () {
    final hits = findHardcoded();
    expect(hits, isEmpty, reason: '还有 ${hits.length} 处写死的中文：\n${hits.join('\n')}');
  });
}
