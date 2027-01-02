// 更新包的后台下载：续传用真的本地 HTTP 服务器测；任务状态、流量限制、重开接着下用假平台测。全程不连外网。
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/contracts/update.dart';
import 'package:shujian/diagnostics/file_diagnostics.dart';
import 'package:shujian/net/http_download.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/update/background_download.dart';
import 'package:shujian/update/github_updater.dart';

class _Platform implements UpdatePlatform {
  final Directory dir;
  String version = '0.1.0';
  NetworkKind kind = NetworkKind.unmetered;
  Object? networkError;
  _Platform(this.dir);
  @override
  Future<String> currentVersion() async => version;
  @override
  Future<Directory> downloadDir() async => dir;
  @override
  Future<String> install(String apkPath) async => 'started';
  @override
  Future<List<String>> supportedAbis() async => const ['arm64-v8a'];
  @override
  Future<NetworkKind> network() async => networkError == null ? kind : throw networkError!;
}

class _Cancel implements DownloadCancel {
  @override
  bool get isCancelled => false;
  @override
  void onCancel(void Function() action) {}
  @override
  Exception cancelledError() => UpdateCancelledException();
}

final _bytes = Uint8List.fromList(List.generate(300000, (i) => (i * 31 + i ~/ 251) & 0xff));

AppRelease _release(String version, Uri url, {List<int>? bytes, bool digest = true}) => AppRelease(
      version: version,
      notes: '说明',
      apkUrl: url,
      apkSize: (bytes ?? _bytes).length,
      sha256: digest ? sha256.convert(bytes ?? _bytes).toString() : null,
      pageUrl: url,
    );

void main() {
  late Directory tmp;
  late FakeDataStore settings;
  late MemoryDiagnostics diag;
  late _Platform platform;
  late HttpServer server;
  late Uri url;
  final ranges = <String?>[];
  int? dropAfter; // 发这么多字节就掐断连接
  var supportsRange = true;
  var stall = false;
  var content = _bytes;
  Completer<void>? gate; // 设了就先发一半，等放行再发剩下的

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('shujian_bg_update_');
    settings = FakeDataStore();
    diag = MemoryDiagnostics();
    platform = _Platform(tmp);
    ranges.clear();
    dropAfter = null;
    supportsRange = true;
    stall = false;
    content = _bytes;
    gate = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = Uri.parse('http://127.0.0.1:${server.port}/a.apk');
    server.listen((req) async {
      final range = req.headers.value('range');
      ranges.add(range);
      final start = supportsRange && range != null ? int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!) : 0;
      final res = req.response;
      try {
        if (start > 0 && start >= content.length) {
          res.statusCode = 416;
          await res.close();
          return;
        }
        final body = content.sublist(start);
        if (start > 0) {
          res.statusCode = 206;
          res.headers.set('content-range', 'bytes $start-${content.length - 1}/${content.length}');
        }
        res.contentLength = body.length;
        if (dropAfter != null || stall) {
          final socket = await res.detachSocket();
          socket.add(body.sublist(0, dropAfter ?? 1000));
          await socket.flush();
          if (!stall) await socket.close();
          return;
        }
        if (gate != null) {
          res.add(body.sublist(0, body.length ~/ 2));
          await res.flush();
          await gate!.future;
          res.add(body.sublist(body.length ~/ 2));
        } else {
          res.add(body);
        }
        await res.close();
      } catch (_) {
        // 客户端取消时写不进去，正常
      }
    });
  });
  tearDown(() async {
    if (gate != null && !gate!.isCompleted) gate!.complete();
    await server.close(force: true);
    await tmp.delete(recursive: true);
  });

  GitHubUpdater make() => GitHubUpdater(repo: 'x/y', settings: settings, diagnostics: diag, platform: platform);
  List<String> files() => tmp.listSync().map((f) => f.uri.pathSegments.last).toList()..sort();
  Future<void> until(bool Function() ok) async {
    final end = DateTime.now().add(const Duration(seconds: 10));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('等了 10 秒条件仍不成立');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  group('断点续传（真 HTTP）', () {
    test('断线后再下：只要剩下的部分，拼起来和原文件一致，进度从断点接着算', () async {
      final f = File('${tmp.path}/x');
      dropAfter = 100000;
      await expectLater(
          downloadToFile(url, f, resume: true, onProgress: (_, _) {}, cancel: _Cancel()), throwsA(isA<HttpException>()));
      final had = await f.length();
      expect(had, greaterThan(0));
      dropAfter = null;
      final seen = <int>[];
      int? total;
      await downloadToFile(url, f, resume: true, cancel: _Cancel(), onProgress: (r, t) {
        seen.add(r);
        total = t;
      });
      expect(ranges, [null, 'bytes=$had-']);
      expect(seen.first, greaterThan(had));
      expect(seen.last, _bytes.length);
      expect(total, _bytes.length);
      expect(await f.readAsBytes(), _bytes);
    });

    test('服务端不支持续传（回 200 整份）：从头写，不会接出一个坏文件', () async {
      final f = File('${tmp.path}/x')..writeAsBytesSync(List.filled(5000, 7));
      supportsRange = false;
      await downloadToFile(url, f, resume: true, onProgress: (_, _) {}, cancel: _Cancel());
      expect(await f.readAsBytes(), _bytes);
    });

    test('没开续传（字体下载）：已有文件照旧整份重下', () async {
      final f = File('${tmp.path}/x')..writeAsBytesSync(List.filled(5000, 7));
      await downloadToFile(url, f, onProgress: (_, _) {}, cancel: _Cancel());
      expect(ranges, [null]);
      expect(await f.readAsBytes(), _bytes);
    });

    test('连着但一直不来数据：超时报错，不会无限期挂着', () async {
      stall = true;
      await expectLater(
          downloadToFile(url, File('${tmp.path}/x'),
              onProgress: (_, _) {}, cancel: _Cancel(), idleTimeout: const Duration(milliseconds: 200)),
          throwsA(isA<TimeoutException>()));
    });
  });

  group('后台任务', () {
    test('手动下载：进度到位，校验通过后变成可安装；旧版本的安装包顺手清掉', () async {
      File('${tmp.path}/shujian-0.0.9.apk').writeAsBytesSync([1]);
      File('${tmp.path}/别人的文件.txt').writeAsBytesSync([1]);
      final u = make();
      await u.startDownload(_release('0.2.0', url));
      final t = u.task.value!;
      expect(t.phase, UpdatePhase.ready);
      expect(t.received, _bytes.length);
      expect(await t.apk!.readAsBytes(), _bytes);
      expect(files(), ['shujian-0.2.0.apk', '别人的文件.txt']);
    });

    test('断线：停在半路、原话进诊断；回到书笺时从断点接着下完', () async {
      final u = make();
      dropAfter = 120000;
      await u.startDownload(_release('0.2.0', url));
      expect(u.task.value!.phase, UpdatePhase.paused);
      expect(u.task.value!.error, isA<HttpException>());
      expect(diag.entries.single.message, contains('0.2.0'));
      expect(files(), ['shujian-0.2.0.apk.part']);
      dropAfter = null;
      await u.resumeDownload();
      await until(() => u.task.value!.phase == UpdatePhase.ready);
      expect(ranges.last, startsWith('bytes='));
      expect(await u.task.value!.apk!.readAsBytes(), _bytes);
    });

    test('书笺被系统杀掉后重开：记得那个版本，从断点接着下', () async {
      dropAfter = 120000;
      await make().startDownload(_release('0.2.0', url));
      dropAfter = null;
      final reopened = make();
      expect(reopened.task.value, isNull);
      await reopened.resumeDownload();
      await until(() => reopened.task.value?.phase == UpdatePhase.ready);
      expect(ranges.last, startsWith('bytes='));
      expect(reopened.task.value!.release.notes, '说明');
    });

    test('已下好后重开：直接可安装，不再联网', () async {
      await make().startDownload(_release('0.2.0', url));
      ranges.clear();
      final reopened = make();
      await reopened.resumeDownload();
      expect(reopened.task.value!.phase, UpdatePhase.ready);
      expect(ranges, isEmpty);
    });

    test('已经装上那个版本：重开时清掉安装包和记录', () async {
      await make().startDownload(_release('0.2.0', url));
      platform.version = '0.2.0';
      final reopened = make();
      await reopened.resumeDownload();
      expect(reopened.task.value, isNull);
      expect(files(), isEmpty);
      expect(await settings.get(kUpdatePendingKey), isEmpty);
    });

    test('下好的文件后来坏了：不交给安装器，重新下载', () async {
      await make().startDownload(_release('0.2.0', url));
      File('${tmp.path}/shujian-0.2.0.apk').writeAsBytesSync(List.filled(_bytes.length, 0));
      final reopened = make();
      await reopened.resumeDownload();
      await until(() => reopened.task.value?.phase == UpdatePhase.ready);
      expect(await reopened.task.value!.apk!.readAsBytes(), _bytes);
    });

    test('半截文件是坏的：接着下完对不上，就从头重下一次', () async {
      File('${tmp.path}/shujian-0.2.0.apk.part').writeAsBytesSync(List.filled(5000, 0));
      final u = make();
      await u.startDownload(_release('0.2.0', url));
      expect(ranges, ['bytes=5000-', null]);
      expect(await u.task.value!.apk!.readAsBytes(), _bytes);
    });

    test('下载源给的包是坏的：绝不变成可安装，也不自动反复重下', () async {
      content = Uint8List.fromList(List.filled(_bytes.length, 9));
      final u = make();
      await u.startDownload(_release('0.2.0', url));
      expect(u.task.value!.phase, UpdatePhase.paused);
      expect(u.task.value!.error, isA<UpdateVerifyError>());
      expect(files(), isEmpty);
      ranges.clear();
      await u.resumeDownload();
      await make().resumeDownload();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(ranges, isEmpty);
    });

    test('没有摘要的发布：不续传，每次从头下', () async {
      File('${tmp.path}/shujian-0.2.0.apk.part').writeAsBytesSync(List.filled(5000, 0));
      final u = make();
      await u.startDownload(_release('0.2.0', url, digest: false));
      expect(ranges, [null]);
      expect(u.task.value!.phase, UpdatePhase.ready);
    });

    test('取消：停下并删掉已下的部分，这个版本不再自动下，手动仍可以', () async {
      gate = Completer<void>();
      final u = make();
      final r = _release('0.2.0', url);
      unawaited(u.startDownload(r));
      await until(() => (u.task.value?.received ?? 0) > 0);
      await u.cancelDownload();
      expect(u.task.value, isNull);
      expect(files(), isEmpty);
      gate!.complete();
      gate = null;
      expect(await u.startSilentDownload(r), isFalse);
      await u.startDownload(r);
      expect(u.task.value!.phase, UpdatePhase.ready);
    });

    test('下到一半又出了更新的版本：改下新的，旧的半截清掉', () async {
      gate = Completer<void>();
      final u = make();
      unawaited(u.startDownload(_release('0.2.0', url)));
      await until(() => (u.task.value?.received ?? 0) > 0);
      final second = u.startDownload(_release('0.3.0', url));
      gate!.complete();
      await second;
      expect(u.task.value!.release.version, '0.3.0');
      expect(u.task.value!.phase, UpdatePhase.ready);
      expect(files(), ['shujian-0.3.0.apk']);
    });

    test('安装前发现文件被系统清掉：报原因，并退回可以重新下载', () async {
      final u = make();
      await u.startDownload(_release('0.2.0', url));
      final apk = u.task.value!.apk!..deleteSync();
      await expectLater(u.install(apk), throwsStateError);
      expect(u.task.value!.phase, UpdatePhase.paused);
      await u.startDownload(u.task.value!.release);
      expect(u.task.value!.phase, UpdatePhase.ready);
    });
  });

  group('静默下载的条件', () {
    test('Wi-Fi 下静默开始；用流量时不下，一个字节也不请求', () async {
      final u = make();
      platform.kind = NetworkKind.metered;
      expect(await u.startSilentDownload(_release('0.2.0', url)), isFalse);
      expect(u.task.value, isNull);
      expect(ranges, isEmpty);
      platform.kind = NetworkKind.unmetered;
      expect(await u.startSilentDownload(_release('0.2.0', url)), isTrue);
      await until(() => u.task.value?.phase == UpdatePhase.ready);
    });

    test('默认仅 Wi-Fi；0.2.6 存的开关值含义不变；存下的选择读得回来', () async {
      final u = make();
      expect(await u.autoDownloadMode(), AutoDownloadMode.wifi);
      await settings.set(kUpdateAutoDownloadKey, '0');
      expect(await u.autoDownloadMode(), AutoDownloadMode.off);
      await settings.set(kUpdateAutoDownloadKey, '1');
      expect(await u.autoDownloadMode(), AutoDownloadMode.wifi);
      for (final m in AutoDownloadMode.values) {
        await u.setAutoDownloadMode(m);
        expect(await make().autoDownloadMode(), m);
      }
    });

    for (final (mode, kind, allowed) in [
      (AutoDownloadMode.off, NetworkKind.unmetered, false),
      (AutoDownloadMode.off, NetworkKind.metered, false),
      (AutoDownloadMode.wifi, NetworkKind.unmetered, true),
      (AutoDownloadMode.wifi, NetworkKind.metered, false),
      (AutoDownloadMode.wifi, NetworkKind.none, false),
      (AutoDownloadMode.always, NetworkKind.unmetered, true),
      (AutoDownloadMode.always, NetworkKind.metered, true),
      (AutoDownloadMode.always, NetworkKind.none, false),
    ]) {
      test('${mode.name} + ${kind.name}：${allowed ? '自动下' : '不下，一个字节也不请求'}', () async {
        platform.kind = kind;
        final u = make();
        await u.setAutoDownloadMode(mode);
        expect(await u.startSilentDownload(_release('0.2.0', url)), allowed);
        if (allowed) {
          await until(() => u.task.value?.phase == UpdatePhase.ready);
        } else {
          expect(u.task.value, isNull);
          expect(ranges, isEmpty);
        }
      });
    }

    test('读不到网络状态：选了任何网络也不自动下，原因进诊断', () async {
      platform.networkError = StateError('network_failed');
      final u = make();
      await u.setAutoDownloadMode(AutoDownloadMode.always);
      expect(await u.startSilentDownload(_release('0.2.0', url)), isFalse);
      expect(diag.entries.single.message, contains('网络'));
    });

    test('用流量静默下到一半改回仅 Wi-Fi：马上停、留着半截；再改成任何网络就从断点接着下完', () async {
      platform.kind = NetworkKind.metered;
      gate = Completer<void>();
      final u = make();
      await u.setAutoDownloadMode(AutoDownloadMode.always);
      expect(await u.startSilentDownload(_release('0.2.0', url)), isTrue);
      await until(() => (u.task.value?.received ?? 0) > 0);
      await u.setAutoDownloadMode(AutoDownloadMode.wifi);
      await until(() => u.task.value!.phase == UpdatePhase.paused);
      expect(u.task.value!.error, isNull);
      expect(files(), ['shujian-0.2.0.apk.part']);
      gate!.complete();
      gate = null;
      ranges.clear();
      await u.setAutoDownloadMode(AutoDownloadMode.always);
      await until(() => u.task.value!.phase == UpdatePhase.ready);
      expect(ranges.single, startsWith('bytes='));
      expect(await u.task.value!.apk!.readAsBytes(), _bytes);
    });

    test('用户亲自点的下载，改设置不会打断', () async {
      platform.kind = NetworkKind.metered;
      gate = Completer<void>();
      final u = make();
      final done = u.startDownload(_release('0.2.0', url));
      await until(() => (u.task.value?.received ?? 0) > 0);
      await u.setAutoDownloadMode(AutoDownloadMode.off);
      expect(u.task.value!.phase, UpdatePhase.downloading);
      gate!.complete();
      await done;
      expect(u.task.value!.phase, UpdatePhase.ready);
    });

    test('没下完就换成流量：重开后停着等，回到 Wi-Fi 再接着下', () async {
      dropAfter = 120000;
      await make().startDownload(_release('0.2.0', url));
      dropAfter = null;
      ranges.clear();
      platform.kind = NetworkKind.metered;
      final u = make();
      await u.resumeDownload();
      expect(u.task.value!.phase, UpdatePhase.paused);
      expect(u.task.value!.received, greaterThan(0));
      expect(ranges, isEmpty);
      platform.kind = NetworkKind.unmetered;
      await u.resumeDownload();
      await until(() => u.task.value!.phase == UpdatePhase.ready);
    });

    for (final manual in [false, true]) {
      test(manual ? '用户亲自点过的：途中变成流量也接着换源下完' : '静默下到一半 Wi-Fi 断了变成流量：停下留着半截，不换镜像继续跑流量', () async {
        final tried = <String>[];
        final u = GitHubUpdater(
          repo: 'x/y',
          settings: settings,
          diagnostics: diag,
          platform: platform,
          downloader: (url, dest, {required onProgress, required cancel}) async {
            tried.add(url.host);
            if (tried.length == 1) {
              await dest.writeAsBytes(_bytes.sublist(0, 1000));
              platform.kind = NetworkKind.metered;
              throw const SocketException('Software caused connection abort');
            }
            await dest.writeAsBytes(_bytes);
          },
        );
        final r = _release('0.2.0', Uri.parse('https://github.com/x/y/releases/download/v0.2.0/a.apk'));
        if (manual) {
          await u.startDownload(r);
          expect(u.task.value!.phase, UpdatePhase.ready);
          expect(tried, ['github.com', 'gh-proxy.com']);
        } else {
          expect(await u.startSilentDownload(r), isTrue);
          await until(() => u.task.value!.phase != UpdatePhase.downloading);
          expect(u.task.value!.phase, UpdatePhase.paused);
          expect(tried, ['github.com']);
          expect(files(), ['shujian-0.2.0.apk.part']);
        }
      });
    }

    test('用户亲自点的下载不受流量限制', () async {
      platform.kind = NetworkKind.metered;
      final u = make();
      await u.startDownload(_release('0.2.0', url));
      expect(u.task.value!.phase, UpdatePhase.ready);
    });

    test('「已下载好」同一版本一天只提示一次', () async {
      final u = make();
      expect(await u.takeReadyNotice(), isFalse);
      await u.startDownload(_release('0.2.0', url));
      expect(await u.takeReadyNotice(), isTrue);
      expect(await u.takeReadyNotice(), isFalse);
      expect(await make().takeReadyNotice(), isFalse);
    });
  });
}
