import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/contracts/note_text.dart';

const b = NoteMarkType.bold, u = NoteMarkType.underline;

void main() {
  group('toggle / covers', () {
    test('整段加粗，再点一次去掉', () {
      var m = NoteText.toggle(const [], b, 2, 6);
      expect(m, [const NoteMark(b, 2, 6)]);
      expect(NoteText.covers(m, b, 3, 5), isTrue);
      m = NoteText.toggle(m, b, 3, 5);
      expect(m, [const NoteMark(b, 2, 3), const NoteMark(b, 5, 6)]);
    });

    test('部分带样式时点按钮 = 整段补上，并合并成一段', () {
      final m = NoteText.toggle([const NoteMark(b, 0, 3)], b, 2, 8);
      expect(m, [const NoteMark(b, 0, 8)]);
    });

    test('不同样式互不影响', () {
      var m = NoteText.toggle(const [], b, 0, 4);
      m = NoteText.toggle(m, u, 2, 6);
      expect(m.where((x) => x.type == b), [const NoteMark(b, 0, 4)]);
      expect(m.where((x) => x.type == u), [const NoteMark(u, 2, 6)]);
    });

    test('空选区不改', () {
      expect(NoteText.toggle(const [], b, 3, 3), isEmpty);
    });
  });

  group('setInk', () {
    test('后上的颜色盖住先上的，恢复默认色挖掉区间', () {
      var m = NoteText.setInk(const [], 0, 10, NoteInk.red);
      m = NoteText.setInk(m, 3, 6, NoteInk.blue);
      expect(m, [
        const NoteMark(NoteMarkType.ink, 0, 3, ink: NoteInk.red),
        const NoteMark(NoteMarkType.ink, 3, 6, ink: NoteInk.blue),
        const NoteMark(NoteMarkType.ink, 6, 10, ink: NoteInk.red),
      ]);
      m = NoteText.setInk(m, 0, 10, null);
      expect(m, isEmpty);
    });
  });

  group('remap：编辑正文后样式跟着字走', () {
    test('在样式前面插字，整体后移', () {
      final m = NoteText.remap('abcdef', 'XXabcdef', [const NoteMark(b, 2, 4)]);
      expect(m, [const NoteMark(b, 4, 6)]);
    });

    test('在样式后面插字，不动', () {
      final m = NoteText.remap('abcdef', 'abcdefXX', [const NoteMark(b, 2, 4)]);
      expect(m, [const NoteMark(b, 2, 4)]);
    });

    test('在样式内部打字，新字继承样式', () {
      final m = NoteText.remap('abcdef', 'abcXXdef', [const NoteMark(b, 2, 5)]);
      expect(m, [const NoteMark(b, 2, 7)]);
    });

    test('删掉整段带样式的字，样式消失', () {
      final m = NoteText.remap('abcdef', 'af', [const NoteMark(b, 2, 4)]);
      expect(m, isEmpty);
    });

    test('删掉样式的一部分，剩下的收缩', () {
      final m = NoteText.remap('abcdef', 'abef', [const NoteMark(b, 1, 5)]);
      expect(m, [const NoteMark(b, 1, 3)]);
    });

    test('正文没变就原样返回', () {
      final marks = [const NoteMark(b, 0, 2)];
      expect(identical(NoteText.remap('ab', 'ab', marks), marks), isTrue);
    });
  });

  group('tidy：自动排版（作者 12-14 规则：数字开头加粗作小标题；正文缩进两字；段间空一行）', () {
    const ind = '\u3000\u3000';

    test('正文段缩进两个全角空格，段间恰好空一行，首尾空行去掉', () {
      final (t, _) = NoteText.tidy('\n\n第一段  \n\n\n\n  第二段\t\n第三段\n\n', const []);
      expect(t, '${ind}第一段\n\n${ind}第二段\n\n${ind}第三段');
    });

    test('数字开头的段是小标题：不缩进、整段加粗', () {
      final (t, m) = NoteText.tidy('1. 读书方法\n先读目录\n二、做笔记\n（3）复述', const []);
      expect(t, '1. 读书方法\n\n${ind}先读目录\n\n二、做笔记\n\n（3）复述');
      expect(m, [
        NoteMark(b, 0, '1. 读书方法'.length),
        NoteMark(b, t.indexOf('二、做笔记'), t.indexOf('二、做笔记') + 5),
        NoteMark(b, t.indexOf('（3）复述'), t.indexOf('（3）复述') + 5),
      ]);
    });

    test('中文后的半角标点换全角，英文数字里的不动', () {
      final (t, _) = NoteText.tidy('今天读书,很开心.版本 v1.2,好', const []);
      expect(t, '${ind}今天读书，很开心。版本 v1.2,好');
    });

    test('原有样式跟着字走，缩进和空行不带样式', () {
      const src = '甲段\n乙段重点';
      final at = src.indexOf('重点');
      final (t, m) = NoteText.tidy(src, [NoteMark(u, at, at + 2)]);
      expect(t, '${ind}甲段\n\n${ind}乙段重点');
      expect(m, [NoteMark(u, t.indexOf('重点'), t.indexOf('重点') + 2)]);
    });

    test('排两次和排一次结果一样', () {
      final (t1, m1) = NoteText.tidy('1、标题\n正文,第一段\n\n\n正文第二段', const []);
      final (t2, m2) = NoteText.tidy(t1, m1);
      expect(t2, t1);
      expect(m2, m1);
    });
  });

  group('存取', () {
    test('编码再解码一致；认不出的条目丢掉', () {
      final marks = [
        const NoteMark(b, 0, 2),
        const NoteMark(NoteMarkType.ink, 3, 5, ink: NoteInk.green),
      ];
      final json = jsonEncode(NoteText.encode(marks));
      expect(NoteText.decode(json, (s) => jsonDecode(s) as List), marks);
      final dirty = jsonEncode([
        ...NoteText.encode(marks),
        {'t': 'sparkle', 's': 0, 'e': 1},
        {'t': 'bold', 's': 5, 'e': 2},
      ]);
      expect(NoteText.decode(dirty, (s) => jsonDecode(s) as List), marks);
    });
  });

  group('embed：正文里的附件占位', () {
    const e = kEmbedChar;
    test('前面插字，附件跟着往后挪；占位字被删，附件区间跟着消失', () {
      final before = '图$e\n尾';
      final marks = [NoteMark.embed(1, 'a1')];
      final inserted = NoteText.remap(before, '加字图$e\n尾', marks);
      expect(inserted, [NoteMark.embed(3, 'a1')]);
      final deleted = NoteText.remap(before, '图\n尾', marks);
      expect(deleted.where((m) => m.type == NoteMarkType.embed), isEmpty);
    });

    test('存取带上附件 id；附件区间不会和别的区间合并', () {
      final marks = NoteText.normalize([
        NoteMark.embed(0, 'a1'),
        NoteMark.embed(2, 'a2'),
        const NoteMark(b, 0, 3),
      ]);
      expect(NoteText.embedRefs(marks), ['a1', 'a2']);
      final json = jsonEncode([for (final m in marks) m.toJson()]);
      expect(NoteText.decode(json, (s) => jsonDecode(s) as List), marks);
    });

    test('纯文字出口把附件换成说明，孤立的占位字直接去掉', () {
      final body = '前$e\n中$e后';
      final marks = [NoteMark.embed(1, 'a1')]; // 第二个占位字没有对应附件
      expect(NoteText.plain(body, marks, (ref) => '[$ref]'), '前[a1]\n中后');
    });
  });
}
