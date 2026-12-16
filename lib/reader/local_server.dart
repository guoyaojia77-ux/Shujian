import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';

/// 只监听 127.0.0.1 的小服务：给 WebView 提供阅读引擎文件和书文件。
/// - WebView 要用 ES 模块和 Web Crypto，file:// 下不行，必须走 http 的安全上下文（localhost 算安全上下文）。
/// - 所有路径带随机密钥前缀，本机其他 App 猜不到；书文件只能按登记过的 token 取，不能任意读盘。
class LocalServer {
  LocalServer._(this._server, this._secret);

  static LocalServer? _instance;
  static Future<LocalServer> instance() async {
    final existing = _instance;
    if (existing != null && existing._alive) return existing;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final rnd = Random.secure();
    final secret = List.generate(16, (_) => rnd.nextInt(16).toRadixString(16)).join();
    final s = LocalServer._(server, secret);
    s._listen();
    return _instance = s;
  }

  final HttpServer _server;
  final String _secret;
  final Map<String, String> _files = {}; // token -> 绝对路径
  final Map<String, String> _fonts = {}; // fontId -> 绝对路径
  bool _alive = true;

  String get origin => 'http://127.0.0.1:${_server.port}';
  String get readerUrl => '$origin/$_secret/reader/index.html';

  /// 登记一个书文件，返回 WebView 可以 fetch 的地址。文件名保留扩展名（引擎靠它识别 fb2/cbz）。
  String registerFile(String path) {
    final token = path.hashCode.toUnsigned(32).toRadixString(16) + _files.length.toString();
    _files[token] = path;
    final name = Uri.encodeComponent(path.split(RegExp(r'[\\/]')).last);
    return '$origin/$_secret/file/$token/$name';
  }

  /// 登记一个已下载字体文件，返回 WebView @font-face 可加载的同源地址。
  String registerFont(String id, String path) {
    _fonts[id] = path;
    final name = Uri.encodeComponent(path.split(RegExp(r'[\\/]')).last);
    return '$origin/$_secret/font/$id/$name';
  }

  void _listen() {
    _server.listen(_handle, onDone: () => _alive = false, onError: (_) => _alive = false);
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final segs = req.uri.pathSegments;
      if (segs.length < 2 || segs.first != _secret) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      res.headers.set('Cache-Control', 'no-store');
      if (segs[1] == 'reader') {
        final rel = segs.skip(2).join('/');
        final ByteData data;
        try {
          data = await rootBundle.load('assets/reader/$rel');
        } catch (_) {
          res.statusCode = HttpStatus.notFound;
          return;
        }
        res.headers.contentType = _type(rel);
        res.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        return;
      }
      if (segs[1] == 'file' && segs.length >= 3) {
        final path = _files[segs[2]];
        final file = path == null ? null : File(path);
        if (file == null || !await file.exists()) {
          res.statusCode = HttpStatus.notFound;
          return;
        }
        final total = await file.length();
        res.headers.contentType = ContentType.binary;
        res.headers.set('Accept-Ranges', 'bytes');
        // 支持 Range：大 PDF 按需取片段，不必整本读进 WebView 内存（DeepSeek 盲审第 9 条）
        final m = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(req.headers.value('range') ?? '');
        if (m != null) {
          final start = int.parse(m.group(1)!);
          final end = m.group(2)!.isEmpty ? total - 1 : min(int.parse(m.group(2)!), total - 1);
          if (start > end || start >= total) {
            res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
            res.headers.set('Content-Range', 'bytes */$total');
            return;
          }
          res.statusCode = HttpStatus.partialContent;
          res.headers.set('Content-Range', 'bytes $start-$end/$total');
          res.headers.contentLength = end - start + 1;
          await res.addStream(file.openRead(start, end + 1));
          return;
        }
        res.headers.contentLength = total;
        await res.addStream(file.openRead());
        return;
      }
      if (segs[1] == 'font' && segs.length >= 3) {
        final path = _fonts[segs[2]];
        if (path == null) {
          res.statusCode = HttpStatus.notFound;
          return;
        }
        final file = File(path);
        if (!await file.exists()) {
          res.statusCode = HttpStatus.notFound;
          return;
        }
        final total = await file.length();
        res.headers.contentType = _type(path);
        res.headers.set('Access-Control-Allow-Origin', '*');
        res.headers.contentLength = total;
        await res.addStream(file.openRead());
        return;
      }
      res.statusCode = HttpStatus.notFound;
    } catch (e) {
      res.statusCode = HttpStatus.internalServerError;
      res.write('$e');
    } finally {
      await res.close();
    }
  }

  static ContentType _type(String path) {
    final ext = path.split('.').last.toLowerCase();
    return switch (ext) {
      'html' => ContentType.html,
      'js' || 'mjs' => ContentType('text', 'javascript', charset: 'utf-8'),
      'css' => ContentType('text', 'css', charset: 'utf-8'),
      'json' => ContentType.json,
      'ttf' => ContentType('font', 'ttf'),
      'otf' => ContentType('font', 'otf'),
      'woff2' => ContentType('font', 'woff2'),
      _ => ContentType.binary,
    };
  }
}
