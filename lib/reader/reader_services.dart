import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../contracts/formats.dart';
import '../contracts/reader_bridge.dart';
import '../contracts/services.dart';
import '../formats/text_decoder_port.dart';
import 'reader_engine.dart';
import 'reader_page.dart';

class ReaderLauncherImpl implements ReaderLauncher {
  @override
  Future<void> openBook(BuildContext context, String bookId, {String? cfi, String? highlightId}) {
    return Navigator.of(context).push(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => ReaderPage(bookId: bookId, initialCfi: cfi, highlightId: highlightId),
      transitionsBuilder: (_, a, _, child) {
        final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(curved), child: child),
        );
      },
    ));
  }
}

/// 用阅读引擎读书名、作者、封面。复用一个不显示的 WebView，导入多本书时排队执行。
class EngineMetadataProbe implements MetadataProbe {
  ReaderEngine? _engine;
  Future<void> _queue = Future.value();

  Future<ReaderEngine> _get() async => _engine ??= await ReaderEngine.create();

  @override
  Future<ProbedMetadata> probe(String readerFilePath) {
    final c = Completer<ProbedMetadata>();
    _queue = _queue.then((_) async {
      try {
        final e = await _get();
        await e.ready;
        final wait = e.waitFor(ReaderEvent.probed, timeout: const Duration(seconds: 90));
        await e.send(ReaderCommand.probe, {'url': e.server.registerFile(readerFilePath)});
        final m = await wait;
        final b64 = m.data['coverBase64'] as String?;
        c.complete(ProbedMetadata(
          title: (m.data['title'] as String?)?.trim(),
          author: (m.data['author'] as String?)?.trim(),
          coverBytes: b64 == null ? null : base64Decode(b64),
          coverMime: m.data['coverMime'] as String?,
        ));
      } catch (err, st) {
        c.completeError(err, st);
      }
    });
    return c.future;
  }
}

/// GB18030 等编码的解码：Dart 自带的只有 UTF-8 / Latin-1，交给 Android 的 java.nio.charset（P-20）。
class AndroidCharsetDecoder implements TextDecoderPort {
  static const _ch = MethodChannel('shujian/charset');
  @override
  Future<String> decode(List<int> bytes, String charset) async {
    if (!Platform.isAndroid) throw UnsupportedError('只在 Android 上实现了 $charset 解码');
    final r = await _ch.invokeMethod<String>('decode', {'bytes': Uint8List.fromList(bytes), 'charset': charset});
    if (r == null) throw const FormatException('原生解码返回空');
    return r;
  }
}
