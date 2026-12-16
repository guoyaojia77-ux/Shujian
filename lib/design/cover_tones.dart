// 从封面取色：给流动背景、继续阅读卡、笔记库卡片上色，让页面颜色跟着书走。
// 不加新依赖：把封面解码成 24×24 的小图，按「饱和度 × 出现次数」挑主色。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

class CoverTones {
  final Color main; // 最有代表性的颜色
  final Color second; // 次色（色相与主色拉开）
  const CoverTones(this.main, this.second);

  /// 没有封面或取色失败时用的中性暖色。
  static const fallback = CoverTones(Color(0xFFB9A58A), Color(0xFF8A9BB0));

  static final _cache = <String, Future<CoverTones>>{};

  /// 同一路径只算一次。读不到文件、解码失败时返回 [fallback] —— 取色只影响氛围色，
  /// 不影响功能；失败原因写进日志，不吞。
  static Future<CoverTones> of(String? path) {
    if (path == null || path.isEmpty) return Future.value(fallback);
    return _cache.putIfAbsent(path, () => _compute(path));
  }

  static Future<CoverTones> _compute(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 24, targetHeight: 24);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      if (data == null) throw StateError('封面像素读不出来');
      return _pick(data);
    } catch (e) {
      debugPrint('[cover_tones] 取色失败，用默认色：$path\n$e');
      return fallback;
    }
  }

  static CoverTones _pick(ByteData data) {
    // 按 30° 一档的色相桶累计「饱和度权重」，太白太黑的像素不算
    final weight = List<double>.filled(12, 0);
    final sum = List<HSLColor?>.filled(12, null);
    for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
      final c = Color.fromARGB(255, data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
      final hsl = HSLColor.fromColor(c);
      if (hsl.lightness < .12 || hsl.lightness > .92) continue;
      final b = (hsl.hue / 30).floor() % 12;
      final w = .15 + hsl.saturation;
      weight[b] += w;
      sum[b] ??= hsl;
    }
    final order = List.generate(12, (i) => i)..sort((a, b) => weight[b].compareTo(weight[a]));
    if (weight[order.first] == 0) return fallback;
    HSLColor tame(HSLColor h) =>
        h.withSaturation(h.saturation.clamp(.25, .65)).withLightness(h.lightness.clamp(.45, .7));
    final main = tame(sum[order.first]!);
    // 次色：找色相距离主色至少 2 档的；没有就把主色旋转 40°
    final far = order.skip(1).firstWhere(
          (i) => weight[i] > 0 && ((i - order.first).abs() % 12) >= 2,
          orElse: () => -1,
        );
    final second = far >= 0 ? tame(sum[far]!) : main.withHue((main.hue + 40) % 360);
    return CoverTones(main.toColor(), second.toColor());
  }
}
