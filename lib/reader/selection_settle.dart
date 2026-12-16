import 'package:flutter/services.dart';

/// 选区稳定信号（原生通道 shujian/selection）。
///
/// 安卓 WebView 的选区把手画在单独的弹出小窗里：拖把手时 Flutter 和网页都收不到触点，不知道何时松手。
/// Chromium 在选区稳定时（长按选中松手、拖把手结束）会新建一个浮动工具条，原生层（MainActivity 的
/// SilentActionMode）借这个时机发 `settled`；开始拖把手时 Chromium 会先把工具条藏起来，原生层借此发 `dragging`。阅读页收到后让引擎把越出当前页的选区夹回本页——
/// 拖动途中脚本改选区会让 Chromium 收掉把手、选区随后被清掉，所以只能等到这一刻（foliate P10）。
class SelectionSettle {
  static const _ch = MethodChannel('shujian/selection');

  static void attach({required void Function() onSettled, required void Function() onDragging}) {
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'settled':
          onSettled();
        case 'dragging':
          onDragging();
      }
    });
  }

  static void detach() => _ch.setMethodCallHandler(null);
}
