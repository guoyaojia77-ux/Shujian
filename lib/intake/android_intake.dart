// 书笺 · 外部导入（主控所有）：接收原生层 shujian/intake 通道交来的文件。
import 'dart:async';

import 'package:flutter/services.dart';

import '../contracts/diagnostics.dart';

class AndroidIntake implements ExternalIntake {
  static const _channel = MethodChannel('shujian/intake');
  final Diagnostics diagnostics;
  late final StreamController<IntakeBatch> _controller = StreamController<IntakeBatch>(onListen: _start);

  AndroidIntake(this.diagnostics);

  @override
  Stream<IntakeBatch> get incoming => _controller.stream;

  Future<void> _start() async {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'incoming':
          _emit(IntakeBatch((call.arguments as List).cast<String>(), const []));
        case 'failed':
          _emit(IntakeBatch(const [], [call.arguments as String]));
      }
    });
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('takePending');
      final paths = (m?['paths'] as List? ?? const []).cast<String>();
      final errors = (m?['errors'] as List? ?? const []).cast<String>();
      if (paths.isNotEmpty || errors.isNotEmpty) _emit(IntakeBatch(paths, errors));
    } catch (e, st) {
      // 原生层没接上（例如在测试里）：记下原话，不假装有文件
      diagnostics.record(DiagLevel.error, 'intake', '取外部文件失败', error: e, stack: st);
      _controller.addError(e, st);
    }
  }

  void _emit(IntakeBatch b) {
    for (final e in b.errors) {
      diagnostics.record(DiagLevel.error, 'intake', '外部文件没拷出来', error: e);
    }
    if (b.paths.isNotEmpty) diagnostics.record(DiagLevel.info, 'intake', '收到外部文件 ${b.paths.length} 个：${b.paths.join('，')}');
    _controller.add(b);
  }
}

/// 测试 / 开发页用：手动推一批。
class ManualIntake implements ExternalIntake {
  final _controller = StreamController<IntakeBatch>.broadcast();
  void push(IntakeBatch b) => _controller.add(b);
  @override
  Stream<IntakeBatch> get incoming => _controller.stream;
}
