import 'package:flutter/services.dart';

/// 音量键翻页（原生通道 shujian/volume_keys）。
///
/// 只有阅读页 [attach] 之后、并且开关打开时，原生层才拦截音量键：按一下下键 = 下一页，上键 = 上一页，
/// 长按的连发不算（一次按下只翻一页）。[detach] 之后音量键恢复调音量。
class VolumeKeys {
  static const _ch = MethodChannel('shujian/volume_keys');
  static void Function(int dir)? _onTurn;

  /// 开始拦截。[onTurn] 收到 1（下一页）或 -1（上一页）。失败照原样抛出，由调用方记诊断日志。
  static Future<void> attach(void Function(int dir) onTurn) async {
    _onTurn = onTurn;
    _ch.setMethodCallHandler((call) async {
      if (call.method != 'turn') return;
      _onTurn?.call((call.arguments as int?) ?? 1);
    });
    await _ch.invokeMethod<void>('setEnabled', true);
  }

  /// 停止拦截，音量键回到系统调音量。
  static Future<void> detach() async {
    _onTurn = null;
    _ch.setMethodCallHandler(null);
    await _ch.invokeMethod<void>('setEnabled', false);
  }
}
