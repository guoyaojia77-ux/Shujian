import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/contracts/reader_bridge.dart';

void main() {
  test('选中即高亮：旧设置缺字段默认关，存取往返不丢', () {
    expect(ReaderStyle.fromJson(const {}).quickHighlight, isFalse);
    final on = const ReaderStyle().copyWith(quickHighlight: true);
    expect(ReaderStyle.fromJson(on.toJson()).quickHighlight, isTrue);
  });

  test('逐行导读压暗值只由 LineGuide 决定，随样式传给引擎', () {
    for (final g in LineGuide.values) {
      expect(const ReaderStyle().copyWith(lineGuide: g).toJson()['lineGuideDim'], g.dimOpacity);
    }
  });
}
