// 安卓分享：走原生通道 shujian/share，用系统分享面板（ACTION_SEND / ACTION_SEND_MULTIPLE）。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../contracts/share.dart';

class AndroidSharer implements Sharer {
  static const _channel = MethodChannel('shujian/share');
  const AndroidSharer();

  @override
  Future<Directory> shareDir() async => Directory(p.join((await getTemporaryDirectory()).path, 'shares'));

  @override
  Future<void> shareText(String text, {required String chooserTitle, String? subject}) =>
      _channel.invokeMethod<void>('text', {'text': text, 'chooser': chooserTitle, 'subject': subject});

  @override
  Future<void> shareFiles(List<File> files,
          {required String mime, required String chooserTitle, String? subject}) =>
      _channel.invokeMethod<void>('files', {
        'paths': [for (final f in files) f.path],
        'mime': mime,
        'chooser': chooserTitle,
        'subject': subject,
      });

  @override
  Future<String> saveImagesToGallery(List<File> files, {required String album}) async {
    final where = await _channel.invokeMethod<String>('saveImages', {
      'paths': [for (final f in files) f.path],
      'album': album,
    });
    if (where == null) throw StateError('saveImages 没有返回保存位置');
    return where;
  }

  @override
  Future<void> openFile(File file, {required String mime, required String chooserTitle}) =>
      _channel.invokeMethod<void>('view', {'path': file.path, 'mime': mime, 'chooser': chooserTitle});
}
