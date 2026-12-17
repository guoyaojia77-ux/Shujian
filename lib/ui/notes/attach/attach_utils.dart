// 附件的小工具：按扩展名猜 MIME，读图片宽高。
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;

const _mimes = <String, String>{
  '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.png': 'image/png', '.gif': 'image/gif',
  '.webp': 'image/webp', '.heic': 'image/heic', '.heif': 'image/heif', '.bmp': 'image/bmp',
  '.pdf': 'application/pdf', '.txt': 'text/plain', '.md': 'text/markdown', '.csv': 'text/csv',
  '.doc': 'application/msword',
  '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  '.xls': 'application/vnd.ms-excel',
  '.xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  '.ppt': 'application/vnd.ms-powerpoint',
  '.pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  '.epub': 'application/epub+zip', '.zip': 'application/zip',
  '.mp3': 'audio/mpeg', '.m4a': 'audio/mp4', '.wav': 'audio/wav', '.aac': 'audio/aac', '.flac': 'audio/flac',
  '.mp4': 'video/mp4', '.mov': 'video/quicktime', '.mkv': 'video/x-matroska',
};

/// 按扩展名猜 MIME；认不出给 [fallback]（默认 application/octet-stream，交给系统时让用户自己挑 App）。
String guessMime(String name, {String fallback = 'application/octet-stream'}) =>
    _mimes[p.extension(name).toLowerCase()] ?? fallback;

/// 读图片的像素宽高（按显示方向，已考虑 EXIF 旋转）。只解一张小缩略图，不把大图整个解进内存。
Future<(int, int)> readImageSize(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buffer);
  final rawW = desc.width, rawH = desc.height;
  desc.dispose();
  buffer.dispose();
  // 描述符给的是文件里存的方向；解一张小图看显示方向，横竖反了就对调
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 64);
  try {
    final frame = await codec.getNextFrame();
    final img = frame.image;
    final portrait = img.height > img.width;
    img.dispose();
    final rawPortrait = rawH > rawW;
    return portrait == rawPortrait ? (rawW, rawH) : (rawH, rawW);
  } finally {
    codec.dispose();
  }
}
