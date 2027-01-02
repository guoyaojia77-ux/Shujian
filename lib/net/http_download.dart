// 书笺 · 通用 HTTP 下载：把一个 HTTPS 地址下载到文件，带进度和取消。
// 字体下载和软件更新共用这一份，失败一律按服务端原话抛出（状态码 + 原因短语），不猜成别的说法。

import 'dart:async';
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
///
/// [resume]：[dest] 已有半截时从断点接着下；服务端不支持就从头来。拼起来的内容对不对由调用方校验。
/// [idleTimeout]：这么久没收到任何数据就当断线抛 [TimeoutException]，不会无限期挂着。
Future<void> downloadToFile(
  Uri url,
  File dest, {
  required void Function(int received, int? total) onProgress,
  required DownloadCancel cancel,
  String userAgent = 'ShujianReader/1.0',
  bool resume = false,
  Duration idleTimeout = const Duration(seconds: 30),
}) async {
  if (cancel.isCancelled) throw cancel.cancelledError();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  cancel.onCancel(() => client.close(force: true));
  IOSink? sink;
  try {
    final offset = resume && await dest.exists() ? await dest.length() : 0;
    final req = await client.getUrl(url);
    req.followRedirects = true;
    req.headers.set(HttpHeaders.userAgentHeader, userAgent);
    if (offset > 0) {
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity'); // 压缩过的内容没法按字节接上
    }
    final res = await req.close().timeout(idleTimeout);
    if (cancel.isCancelled) throw cancel.cancelledError();
    final append = offset > 0 && res.statusCode == HttpStatus.partialContent;
    if (!append && res.statusCode != HttpStatus.ok) {
      // 416：手里的半截比服务端的文件还长，留着只会一直失败
      if (offset > 0 && res.statusCode == HttpStatus.requestedRangeNotSatisfiable) await dest.delete();
      throw HttpException('HTTP ${res.statusCode} ${res.reasonPhrase}', uri: url);
    }
    final range = res.headers.value(HttpHeaders.contentRangeHeader);
    if (append && !(range ?? '').startsWith('bytes $offset-')) {
      throw HttpException('续传位置对不上：要从 $offset 开始，服务端给的是 $range', uri: url);
    }
    var received = append ? offset : 0;
    final total = res.contentLength > 0 ? received + res.contentLength : null;
    sink = dest.openWrite(mode: append ? FileMode.append : FileMode.write);
    await for (final chunk in res.timeout(idleTimeout)) {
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
