import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Color;
import 'package:webview_flutter/webview_flutter.dart';

import '../contracts/reader_bridge.dart';
import 'local_server.dart';

/// 一条来自引擎的事件。
class EngineMessage {
  final String type;
  final Map<String, dynamic> data;
  EngineMessage(this.type, this.data);
}

/// 引擎出错：原样保留 stage 和 message（D-026：不改写、不猜）。
class EngineError implements Exception {
  final String stage;
  final String message;

  /// 系统 WebView 内核（如 Chrome/114.0.5735.196）。引擎报错多和它有关，随报错原话一起记下。
  final String? webview;
  EngineError(this.stage, this.message, {this.webview});
  @override
  String toString() =>
      '阅读引擎[$stage]：$message${webview == null ? '' : ' · WebView $webview'}'; // l10n-ok: 报错原话，进日志和错误报告
}

/// 引擎能跑的最低系统 WebView（Chromium）大版本——唯一来源。
///
/// 卡在 89：引擎模块用了顶层 await，再老连脚本都解析不了。比 89 新的内置函数（Object.groupBy 等）
/// 由 assets/reader/compat.js 补、pdf.js 用官方 legacy 构建，所以不再要求更高版本。
/// test/reader/engine_baseline_test.dart 按这个数扫描引擎代码：用了比它新的函数却没补就失败。
const int kEngineMinChromium = 89;

/// 包一个 WebView + 本地服务 + JS 通道。阅读页和元数据探针共用。
class ReaderEngine {
  ReaderEngine._(this.controller, this.server);

  final WebViewController controller;
  final LocalServer server;
  final _events = StreamController<EngineMessage>.broadcast();
  final _ready = Completer<void>();

  Stream<EngineMessage> get events => _events.stream;
  Future<void> get ready => _ready.future;

  /// 为已下载的本地字体登记同源 @font-face 路由。
  String registerFont(String id, String path) => server.registerFont(id, path);

  static Future<ReaderEngine> create({String background = '#FBFAF7'}) async {
    final server = await LocalServer.instance();
    final controller = WebViewController();
    final engine = ReaderEngine._(controller, server);
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(_parse(background));
    await controller.addJavaScriptChannel('Shujian', onMessageReceived: engine._onMessage);
    await controller.setNavigationDelegate(NavigationDelegate(
      onNavigationRequest: (req) =>
          req.url.startsWith(server.origin) ? NavigationDecision.navigate : NavigationDecision.prevent,
      onWebResourceError: (err) {
        if (err.isForMainFrame ?? true) {
          engine._events.add(EngineMessage(ReaderEvent.error, {
            'stage': 'webview',
            'message': '${err.errorCode} ${err.description}',
          }));
        }
      },
    ));
    await controller.loadRequest(Uri.parse(server.readerUrl));
    return engine;
  }

  void _onMessage(JavaScriptMessage msg) {
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(msg.message) as Map<String, dynamic>;
    } catch (e) {
      _events.add(EngineMessage(ReaderEvent.error, {'stage': 'decode', 'message': '$e: ${msg.message}'}));
      return;
    }
    final type = data['type'] as String? ?? '';
    if (type == ReaderEvent.ready && !_ready.isCompleted) _ready.complete();
    if (kDebugMode && type == ReaderEvent.error) debugPrint('engine error: $data');
    _events.add(EngineMessage(type, data));
  }

  Future<void> send(String type, [Map<String, Object?> data = const {}]) async {
    await ready;
    final json = jsonEncode({'type': type, ...data});
    await controller.runJavaScript('bridge.handle($json)');
  }

  /// 等第一条满足条件的事件；遇到 error 事件就抛 EngineError。
  Future<EngineMessage> waitFor(String type, {Duration timeout = const Duration(seconds: 60)}) {
    return events
        .firstWhere((m) => m.type == type || m.type == ReaderEvent.error)
        .timeout(timeout, onTimeout: () => throw EngineError(type, '等待 $timeout 仍无响应'))
        .then((m) {
      if (m.type == ReaderEvent.error) {
        throw EngineError(
          m.data['stage']?.toString() ?? '?',
          m.data['message']?.toString() ?? '',
          webview: m.data['webview']?.toString(),
        );
      }
      return m;
    });
  }

  void dispose() => _events.close();

  static Color _parse(String hex) => Color(int.parse('FF${hex.substring(1)}', radix: 16));
}
