import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/formats/file_name_parser.dart';

void main() {
  const parser = DefaultFileNameParser();

  // 任务书里作者手机里的真实文件名，原样使用。
  test('乡土中国（修订本） (费孝通  刘豪兴) (Z-Library).epub', () {
    final parsed = parser.parse('乡土中国（修订本） (费孝通  刘豪兴) (Z-Library).epub');
    expect(parsed.title, '乡土中国（修订本）');
    expect(parsed.author, '费孝通 刘豪兴');
  });

  test('史记 (司马迁) (Z-Library).epub', () {
    final parsed = parser.parse('史记 (司马迁) (Z-Library).epub');
    expect(parsed.title, '史记');
    expect(parsed.author, '司马迁');
  });

  test('人类简史从动物到上帝(完整版) (哈拉里·尤瓦尔·诺亚·哈拉里, 林俊宏) (Z-Library).epub', () {
    final parsed = parser.parse('人类简史从动物到上帝(完整版) (哈拉里·尤瓦尔·诺亚·哈拉里, 林俊宏) (Z-Library).epub');
    expect(parsed.title, '人类简史从动物到上帝(完整版)');
    expect(parsed.author, '哈拉里·尤瓦尔·诺亚·哈拉里, 林俊宏');
  });

  test('二次吸引 (“小鹿情感”专家组) (z-library.sk, 1lib.sk, z-lib.sk).epub', () {
    final parsed = parser.parse('二次吸引 (“小鹿情感”专家组) (z-library.sk, 1lib.sk, z-lib.sk).epub');
    expect(parsed.title, '二次吸引');
    expect(parsed.author, '“小鹿情感”专家组');
  });

  test('围棋入门必读 (《围棋入门必读》编写组；王建军责任编辑, 《围棋入门必读》编写组编 etc.) (z-library.sk, 1lib.sk, z-lib.sk).pdf', () {
    final parsed = parser.parse(
      '围棋入门必读 (《围棋入门必读》编写组；王建军责任编辑, 《围棋入门必读》编写组编 etc.) '
      '(z-library.sk, 1lib.sk, z-lib.sk).pdf',
    );
    expect(parsed.title, '围棋入门必读');
    expect(parsed.author, '《围棋入门必读》编写组');
  });

  test('小岛经济学.pdf 没有作者', () {
    final parsed = parser.parse('小岛经济学.pdf');
    expect(parsed.title, '小岛经济学');
    expect(parsed.author, '');
  });

  test('全球通史去掉英文副题和 (1)，作者取「著」之前', () {
    final parsed = parser.parse(
      '全球通史  从史前到21世纪 = A Global History From Prehistory to the 21st Century '
      '([美] 斯塔夫里阿诺斯 (L. S. Stavrianos) 著  吴象婴, 梁赤民 译) (Z-Library) (1).epub',
    );
    expect(parsed.title, '全球通史 从史前到21世纪');
    expect(parsed.author, '[美] 斯塔夫里阿诺斯 (L. S. Stavrianos)');
  });

  test('大写扩展名、无扩展名都不会把扩展名留在书名里', () {
    expect(parser.parse('史记 (司马迁) (Z-Library).EPUB').title, '史记');
    expect(parser.parse('小岛经济学').title, '小岛经济学');
  });

  test('没有作者的书名以括号结尾时按作者解析（已知取舍）', () {
    // 规则写死：行尾括号组不是序号/来源就当作者。报告里有说明。
    final parsed = parser.parse('某本书 (修订版).epub');
    expect(parsed.title, '某本书');
    expect(parsed.author, '修订版');
  });
}
