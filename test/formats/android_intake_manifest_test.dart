import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 浏览器、微信、文件管理器里能不能选到书笺，只看清单里有没有声明那种文件类型。
/// 「打开方式」「分享」「分享多个」三个入口各写一份，漏掉一处就有一处找不到书笺；这里逐个核对。
void main() {
  // 左边是安卓 MimeTypeMap（或 Debian media-types）给这个后缀定的类型。Chrome 遇到服务器只报 octet-stream 时也按它换算。
  // azw3 / fb2 / cbz 安卓自己不认识，Chrome 会保持 octet-stream，所以 octet-stream 必须一直在。
  const types = {
    'application/epub+zip': 'epub',
    'application/x-mobipocket-ebook': 'mobi',
    'application/vnd.amazon.mobi8-ebook': 'azw3',
    'application/x-fictionbook+xml': 'fb2',
    'application/vnd.comicbook+zip': 'cbz',
    'application/pdf': 'pdf',
    'text/plain': 'txt',
    'application/octet-stream': '系统不认识的后缀',
  };
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
  final filters = RegExp(r'<intent-filter>[\s\S]*?</intent-filter>').allMatches(manifest).map((m) => m[0]!).toList();

  for (final action in ['VIEW', 'SEND', 'SEND_MULTIPLE']) {
    test('外部入口 $action 收得下每一种支持的格式', () {
      final filter = filters.singleWhere((f) => f.contains('"android.intent.action.$action"'));
      final missing = [
        for (final e in types.entries)
          if (!filter.contains('android:mimeType="${e.key}"')) '${e.value}（${e.key}）',
      ];
      expect(missing, isEmpty);
    });
  }
}
