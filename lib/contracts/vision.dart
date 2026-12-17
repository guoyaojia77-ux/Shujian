// 书笺 · 图像能力契约（主控所有）：扫描文档、识别图里的文字。
import 'dart:io';

abstract interface class DocumentVision {
  /// 打开系统的文档扫描界面，返回扫好的每一页（JPEG，在缓存目录里）。用户取消返回空列表。
  /// 手机缺 Google Play 服务等情况按原话抛出。
  Future<List<File>> scanDocument();

  /// 离线识别图片里的文字（中文和英文）。没有文字返回空串。
  Future<String> recognizeText(File image);
}
