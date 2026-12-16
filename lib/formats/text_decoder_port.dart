// 书笺 · TXT 解码端口（P-20）。
//
// Dart 没有 GBK/GB18030 解码器，Android 侧由主控用 MethodChannel
// `shujian/charset` 调 java.nio.charset 实现。TXT 适配器只依赖这个接口，
// 测试里注入假实现。

abstract interface class TextDecoderPort {
  /// 按 [charset] 解码 [bytes]。解码失败时抛异常，原始信息由调用方保留。
  Future<String> decode(List<int> bytes, String charset);
}
