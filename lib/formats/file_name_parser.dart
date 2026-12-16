// 书笺 · 从文件名猜书名和作者。
//
// 作者手机里 Z-Library 的命名基本是：`书名 (作者) (来源).扩展名`，
// 偶尔带 Z-Library 的去重序号 `(1)`，书名本身也可能带括号（如「（修订本）」
// 或「(完整版)」）。规则如下（按顺序）：
//
// 1. 去掉扩展名（最后一段 `.` + 1–8 位字母数字）。
// 2. 从右往左逐段剥「行尾的括号组」：
//    - 纯数字（`(1)`）视为重复下载序号，丢掉；
//    - 含 z-library / z-lib / 1lib / libgen 的来源标记，丢掉；
//    - 第一个既不是序号也不是来源的括号组，视为作者组，取走；
//    - 取到作者组就停，左边的括号（如「(完整版)」）留在书名里。
// 3. 作者组清洗：
//    - 空白折叠成一个空格；
//    - 含 `；` / `;` 时取第一段（样本：`《围棋入门必读》编写组；王建军责任编辑, …`）；
//    - 含「著」时取「著」之前（样本：`[美] 斯塔夫里阿诺斯 (L. S. Stavrianos) 著  吴象婴, 梁赤民 译`
//      → `[美] 斯塔夫里阿诺斯 (L. S. Stavrianos)`）；
//    - 去掉首尾的空格与残留在末尾的 `,，、;；`。
// 4. 书名清洗：
//    - 截掉第一个 `=` / `＝` 及其后的英文副题
//      （样本：`全球通史  从史前到21世纪 = A Global History …`）；
//    - 空白折叠成一个空格。
//
// 已知取舍（写进交付报告）：
// - 只有「行尾括号组」才当作者；没有作者的书名不会误伤。
// - 反过来，如果一本书的书名以括号说明结尾、又没有作者组（如「某书 (修订版)」），
//   会被当成作者。Z-Library 的样本里没有这种，故不硬凑。
// - 书名里的 `=` 一律截断，也会误伤合法含 `=` 的书名；同样以样本为准。

import 'package:path/path.dart' as p;

import '../contracts/formats.dart';

class DefaultFileNameParser implements FileNameParser {
  const DefaultFileNameParser();

  @override
  ({String title, String author}) parse(String fileName) {
    final withoutExt = _stripExtension(p.basename(fileName)).trim();
    if (withoutExt.isEmpty) {
      return (title: fileName.trim(), author: '');
    }

    var rest = withoutExt;
    String? author;
    while (author == null) {
      final group = _trailingParenthesized(rest);
      if (group == null) break;
      final content = group.content.trim();
      if (_isDuplicateMarker(content) || _isSourceMarker(content)) {
        rest = rest.substring(0, group.start).trimRight();
        if (rest.isEmpty) break;
        continue;
      }
      rest = rest.substring(0, group.start).trimRight();
      author = _cleanAuthor(content);
      break;
    }

    var title = _cleanTitle(rest);
    if (title.isEmpty) title = _cleanTitle(withoutExt);
    if (title.isEmpty) title = fileName.trim();
    return (title: title, author: author ?? '');
  }

  static String _stripExtension(String name) {
    final match = RegExp(r'\.[A-Za-z0-9]{1,8}$').firstMatch(name);
    if (match == null) return name;
    return name.substring(0, match.start);
  }

  /// 找行尾的括号组，返回 `(起始下标, 括号内文本)`；行尾不是括号组时返回 null。
  /// 支持半角 `()`、全角 `（）`，并按同种括号配对（作者里嵌套 `(L. S. Stavrianos)` 也能对上）。
  static ({int start, String content})? _trailingParenthesized(String value) {
    final end = value.length;
    var i = end - 1;
    while (i >= 0 && _isSpace(value[i])) {
      i--;
    }
    if (i < 0) return null;
    final close = value[i];
    final String open;
    if (close == ')') {
      open = '(';
    } else if (close == '）') {
      open = '（';
    } else {
      return null;
    }
    var depth = 0;
    for (var j = i; j >= 0; j--) {
      final ch = value[j];
      if (ch == close) {
        depth++;
      } else if (ch == open) {
        depth--;
        if (depth == 0) {
          return (start: j, content: value.substring(j + 1, i));
        }
      }
    }
    return null;
  }

  static bool _isSpace(String ch) => ch == ' ' || ch == '\t' || ch == '\u3000' || ch == '\n' || ch == '\r';

  static bool _isDuplicateMarker(String content) => RegExp(r'^\d{1,3}$').hasMatch(content);

  static bool _isSourceMarker(String content) {
    final lower = content.toLowerCase();
    return lower.contains('z-library') ||
        lower.contains('z-lib') ||
        lower.contains('1lib') ||
        lower.contains('libgen') ||
        lower.contains('annas-archive');
  }

  static String _cleanAuthor(String raw) {
    var author = _collapseSpaces(raw);
    if (author.contains('；')) {
      author = author.split('；').first;
    } else if (author.contains(';')) {
      author = author.split(';').first;
    }
    if (author.contains('著')) {
      author = author.split('著').first;
    }
    author = author.trim();
    author = author.replaceFirst(RegExp(r'[,，、;；\s]+$'), '');
    return author.trim();
  }

  static String _cleanTitle(String raw) {
    var title = raw;
    final equals = RegExp(r'\s*[=＝]\s*').firstMatch(title);
    if (equals != null) {
      title = title.substring(0, equals.start);
    }
    title = _collapseSpaces(title);
    return title.trim();
  }

  static String _collapseSpaces(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();
}
