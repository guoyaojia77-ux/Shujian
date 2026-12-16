// 书笺 · 便签富文本（主控所有）。
//
// 正文仍存纯文本（Note.body）：搜索、拷贝、书摘、导出都只认它，不受样式影响。
// 样式另存成「区间标记」（Note.marks）：第 start 到 end 个字（UTF-16 下标，左闭右开）加粗/下划线/换色。
// 每种样式各自一组互不重叠的区间，编辑正文时用 [NoteText.remap] 让区间跟着文字走。

/// 字色。界面按家族色板映射到具体颜色（深浅色各一套）。
enum NoteInk { red, orange, green, blue, purple }

enum NoteMarkType { bold, underline, ink }

class NoteMark {
  final NoteMarkType type;
  final int start;
  final int end;
  final NoteInk? ink; // 只有 type == ink 时有值
  const NoteMark(this.type, this.start, this.end, {this.ink})
      : assert(start < end),
        assert((type == NoteMarkType.ink) == (ink != null));

  NoteMark _span(int s, int e) => NoteMark(type, s, e, ink: ink);

  Map<String, Object> toJson() => {'t': type.name, 's': start, 'e': end, if (ink != null) 'c': ink!.name};

  static NoteMark? fromJson(Map<String, dynamic> m) {
    final type = NoteMarkType.values.asNameMap()[m['t']];
    final s = m['s'], e = m['e'];
    if (type == null || s is! int || e is! int || s >= e) return null;
    final ink = NoteInk.values.asNameMap()[m['c']];
    if ((type == NoteMarkType.ink) != (ink != null)) return null;
    return NoteMark(type, s, e, ink: ink);
  }

  @override
  bool operator ==(Object o) => o is NoteMark && o.type == type && o.start == start && o.end == end && o.ink == ink;
  @override
  int get hashCode => Object.hash(type, start, end, ink);
  @override
  String toString() => 'NoteMark(${type.name}${ink == null ? '' : ':${ink!.name}'} $start-$end)';
}

abstract final class NoteText {
  /// 存库用。认不出的条目丢掉（旧版本或手改的库），不让整条便签打不开。
  static List<NoteMark> decode(String? json, List<dynamic> Function(String) parse) {
    if (json == null || json.isEmpty) return const [];
    final raw = parse(json);
    return [
      for (final m in raw)
        if (m is Map<String, dynamic>) ?NoteMark.fromJson(m),
    ];
  }

  static List<Map<String, Object>> encode(List<NoteMark> marks) => [for (final m in marks) m.toJson()];

  /// 正文从 [before] 改成 [after] 后，把区间搬到新位置。
  /// 按「公共前缀 + 公共后缀」找出被改动的那一段：前面的区间不动，后面的整体平移，
  /// 被删掉的字上的样式跟着消失；在区间内部打字，新字继承这个区间的样式（和常见编辑器一致）。
  static List<NoteMark> remap(String before, String after, List<NoteMark> marks) {
    if (before == after || marks.isEmpty) return marks;
    var p = 0;
    final minLen = before.length < after.length ? before.length : after.length;
    while (p < minLen && before.codeUnitAt(p) == after.codeUnitAt(p)) {
      p++;
    }
    var s = 0;
    while (s < minLen - p &&
        before.codeUnitAt(before.length - 1 - s) == after.codeUnitAt(after.length - 1 - s)) {
      s++;
    }
    final delEnd = before.length - s; // 旧文本里被替换的是 [p, delEnd)
    final shift = after.length - before.length;
    int map(int i, {required bool isEnd}) {
      if (i < p) return i;
      if (i > delEnd) return i + shift;
      if (i == p && !isEnd) return p;
      // 落在被替换段里（或正好在边界）：起点贴到替换段开头，终点贴到新插入段末尾
      return isEnd ? p + (after.length - s - p) : p;
    }

    final out = <NoteMark>[];
    for (final m in marks) {
      var ns = map(m.start, isEnd: false);
      var ne = map(m.end, isEnd: true);
      // 区间完全在被删掉的范围里：样式随字一起没了
      if (m.start >= p && m.end <= delEnd && after.length - s - p == 0) continue;
      if (ne > after.length) ne = after.length;
      if (ns < ne) out.add(m._span(ns, ne));
    }
    return normalize(out);
  }

  /// 同类区间合并、去重叠、排序；字色不同的区间不合并，后来的覆盖先来的。
  static List<NoteMark> normalize(List<NoteMark> marks) {
    final out = <NoteMark>[];
    for (final type in NoteMarkType.values) {
      final same = marks.where((m) => m.type == type).toList();
      if (type == NoteMarkType.ink) {
        // 按出现顺序逐个「盖上去」
        var acc = <NoteMark>[];
        for (final m in same) {
          acc = [..._cut(acc, m.start, m.end), m];
        }
        acc.sort((a, b) => a.start.compareTo(b.start));
        // 相邻同色合并
        for (final m in acc) {
          if (out.isNotEmpty && out.last.type == type && out.last.ink == m.ink && out.last.end >= m.start) {
            final last = out.removeLast();
            out.add(last._span(last.start, m.end > last.end ? m.end : last.end));
          } else {
            out.add(m);
          }
        }
      } else {
        same.sort((a, b) => a.start.compareTo(b.start));
        for (final m in same) {
          if (out.isNotEmpty && out.last.type == type && out.last.end >= m.start) {
            final last = out.removeLast();
            out.add(last._span(last.start, m.end > last.end ? m.end : last.end));
          } else {
            out.add(m);
          }
        }
      }
    }
    return out;
  }

  /// 把 [start, end) 从这些区间里挖掉。
  static List<NoteMark> _cut(List<NoteMark> marks, int start, int end) => [
        for (final m in marks) ...[
          if (m.end <= start || m.start >= end) m,
          if (m.start < start && m.end > start) m._span(m.start, start),
          if (m.end > end && m.start < end) m._span(end, m.end),
        ],
      ];

  /// 选中范围是否整段都带着这种样式（工具栏按钮据此显示「按下」状态）。
  static bool covers(List<NoteMark> marks, NoteMarkType type, int start, int end, {NoteInk? ink}) {
    if (start >= end) return false;
    var pos = start;
    final same = marks.where((m) => m.type == type && (ink == null || m.ink == ink)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    for (final m in same) {
      if (m.start > pos) break;
      if (m.end > pos) pos = m.end;
      if (pos >= end) return true;
    }
    return false;
  }

  /// 加粗 / 下划线：整段已带 → 去掉；否则 → 整段加上。
  static List<NoteMark> toggle(List<NoteMark> marks, NoteMarkType type, int start, int end) {
    assert(type != NoteMarkType.ink, '字色用 setInk');
    if (start >= end) return marks;
    if (covers(marks, type, start, end)) {
      return normalize([
        ...marks.where((m) => m.type != type),
        ..._cut(marks.where((m) => m.type == type).toList(), start, end),
      ]);
    }
    return normalize([...marks, NoteMark(type, start, end)]);
  }

  /// 字色：[ink] 为 null 表示恢复默认色。
  static List<NoteMark> setInk(List<NoteMark> marks, int start, int end, NoteInk? ink) {
    if (start >= end) return marks;
    final others = marks.where((m) => m.type != NoteMarkType.ink).toList();
    final inks = _cut(marks.where((m) => m.type == NoteMarkType.ink).toList(), start, end);
    return normalize([...others, ...inks, if (ink != null) NoteMark(NoteMarkType.ink, start, end, ink: ink)]);
  }

  /// 自动排版（作者 12-14 定的规则）：
  /// 1. 每个非空行是一段；段首段尾空白（含全角空格）去掉；段与段之间恰好空一行；首尾空行去掉。
  /// 2. 以数字开头的段（如「1.」「2、」「一、」「（3）」）当作小标题：不缩进，整段加粗。
  /// 3. 其他正文段：段首缩进两个全角空格。
  /// 4. 中文字后面的半角标点换成全角（, . ; : ? ! → ，。；：？！），英文和数字里的不动。
  /// 样式区间跟着字搬；新插进去的缩进和空行不带样式。排两次和排一次结果一样。
  static (String, List<NoteMark>) tidy(String text, List<NoteMark> marks) {
    bool cjk(int? c) =>
        c != null &&
        ((c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF) || (c >= 0x3000 && c <= 0x303F) || (c >= 0xFF00 && c <= 0xFFEF));
    bool asciiWord(int? c) => c != null && ((c >= 0x30 && c <= 0x39) || ((c | 0x20) >= 0x61 && (c | 0x20) <= 0x7A));
    bool space(int c) => c == 0x20 || c == 0x09 || c == 0x3000 || c == 0xA0 || c == 0x0D;
    const full = {',': '，', '.': '。', ';': '；', ':': '：', '?': '？', '!': '！'};
    final heading = RegExp(r'^[（(]?(\d+|[一二三四五六七八九十百]+)[)）]?[.．、:：)）\s]');

    final buf = StringBuffer();
    // pos[i]：旧文第 i 个字落到新文的哪个位置（被删的字指向它后面那个字的落点）
    final pos = List<int>.filled(text.length + 1, 0);
    final headings = <(int, int)>[];
    var lineStart = 0;
    var first = true;
    while (lineStart <= text.length) {
      var lineEnd = text.indexOf('\n', lineStart);
      if (lineEnd < 0) lineEnd = text.length;
      var a = lineStart, b = lineEnd;
      while (a < b && space(text.codeUnitAt(a))) {
        a++;
      }
      while (b > a && space(text.codeUnitAt(b - 1))) {
        b--;
      }
      for (var i = lineStart; i < a; i++) {
        pos[i] = buf.length; // 先占位，下面写完段首再改
      }
      if (a < b) {
        if (!first) buf.write('\n\n');
        first = false;
        final body = text.substring(a, b);
        final isHeading = heading.hasMatch(body);
        if (!isHeading) buf.write('\u3000\u3000');
        for (var i = lineStart; i < a; i++) {
          pos[i] = buf.length;
        }
        final hs = buf.length;
        for (var i = a; i < b; i++) {
          pos[i] = buf.length;
          final ch = text[i];
          final rep = full[ch];
          final prev = i > a ? text.codeUnitAt(i - 1) : null;
          final next = i + 1 < b ? text.codeUnitAt(i + 1) : null;
          buf.write(rep != null && cjk(prev) && !asciiWord(next) ? rep : ch);
        }
        if (isHeading) headings.add((hs, buf.length));
      }
      for (var i = b; i <= lineEnd && i <= text.length; i++) {
        pos[i] = buf.length; // 段尾空白和换行符：落在段尾
      }
      lineStart = lineEnd + 1;
    }
    final out = buf.toString();
    final moved = <NoteMark>[];
    for (final m in marks) {
      final s = pos[m.start.clamp(0, text.length)];
      final e = pos[m.end.clamp(0, text.length)];
      if (s < e) moved.add(m._span(s, e));
    }
    for (final (s, e) in headings) {
      if (s < e) moved.add(NoteMark(NoteMarkType.bold, s, e));
    }
    return (out, normalize(moved));
  }
}
