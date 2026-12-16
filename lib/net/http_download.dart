// 书笺 · 通用 HTTP 下载：把一个 HTTPS 地址下载到文件，带进度和取消。
// 字体下载和软件更新共用这一份，失败一律按服务端原话抛出（状态码 + 原因短语），不猜成别的说法。

import 'dart:io';

/// 取消信号：调用方实现「是否已取消」和「取消时要做什么」，下载器据此中止。
abstract interface class DownloadCancel {
  bool get isCancelled;
  void onCancel(void Function() action);

  /// 已取消时抛出的异常（由调用方决定类型，方便各自识别）。
  Exception cancelledError();
}

/// 下载 [url] 到 [dest]。HTTP 非 200 抛 [HttpException]，消息是 `HTTP <码> <原因>`。
/// 中途失败会关闭文件但不删除，由调用方决定怎么处理半截文件。
Future<void> downloadToFile(
  Uri url,
  File dest, {
  required void Function(int received, int? total) onProgress,
  required DownloadCancel cancel,
  String userAgent = 'ShujianReader/1.0',
}) async {
  if (cancel.isCancelled) throw cancel.cancelledError();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  cancel.onCancel(() => client.close(force: true));
  IOSink? sink;
  try {
    final req = await client.getUrl(url);
    req.followRedirects = true;
    req.headers.set(HttpHeaders.userAgentHeader, userAgent);
    final res = await req.close();
    if (cancel.isCancelled) throw cancel.cancelledError();
    if (res.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${res.statusCode} ${res.reasonPhrase}', uri: url);
    }
    final total = res.contentLength > 0 ? res.contentLength : null;
    sink = dest.openWrite();
    var received = 0;
    await for (final chunk in res) {
      if (cancel.isCancelled) throw cancel.cancelledError();
      sink.add(chunk);
      received += chunk.length;
      onProgress(received, total);
    }
    await sink.flush();
    await sink.close();
    sink = null;
    if (cancel.isCancelled) throw cancel.cancelledError();
  } catch (e) {
    if (sink != null) {
      try {
        await sink.close();
      } catch (_) {
        // 关文件失败不覆盖真正的错误，下面照样把原错误抛出去
      }
    }
    if (cancel.isCancelled) throw cancel.cancelledError();
    rethrow;
  } finally {
    client.close(force: true);
  }
}
