// 书笺 · 数据层：id 生成。
//
// 契约要求所有 id 是字符串（UUID v4 或固定常量）。这里自己生成 UUID v4，
// 不引新包：Random.secure() 取 16 字节，按 RFC 4122 打上版本位和变体位。

import 'dart:math';

final Random _secureRandom = Random.secure();

/// 返回一个 RFC 4122 UUID v4 小写字符串。
String newId() {
  final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256), growable: false);
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10xx
  final hex = StringBuffer();
  for (var i = 0; i < bytes.length; i++) {
    if (i == 4 || i == 6 || i == 8 || i == 10) hex.write('-');
    hex.write(bytes[i].toRadixString(16).padLeft(2, '0'));
  }
  return hex.toString();
}
