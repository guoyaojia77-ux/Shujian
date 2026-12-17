// 安卓实现：原生通道 shujian/vision（ML Kit 文档扫描 + 离线中文文字识别）。
import 'dart:io';

import 'package:flutter/services.dart';

import '../contracts/vision.dart';

class AndroidVision implements DocumentVision {
  static const _channel = MethodChannel('shujian/vision');
  const AndroidVision();

  @override
  Future<List<File>> scanDocument() async {
    final paths = await _channel.invokeListMethod<String>('scan') ?? const [];
    return [for (final p in paths) File(p)];
  }

  @override
  Future<String> recognizeText(File image) async =>
      await _channel.invokeMethod<String>('ocr', {'path': image.path}) ?? '';
}
