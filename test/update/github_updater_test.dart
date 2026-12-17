// 软件内更新的逻辑：版本比较、解析 GitHub 发布、自动检查节流、下载校验、安装结果。全程不联网。
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/contracts/diagnostics.dart';
import 'package:shujian/contracts/update.dart';
import 'package:shujian/diagnostics/file_diagnostics.dart';
import 'package:shujian/net/http_download.dart';
import 'package:shujian/ui/dev/fake_services.dart';
import 'package:shujian/update/github_updater.dart';

class _FakePlatform implements UpdatePlatform {
  String version;
  final Directory dir;
  String installResult = 'started';
  final List<String> installed = [];
  _FakePlatform(this.version, this.dir);
  @override
  Future<String> currentVersion() async => version;
  @override
  Future<Directory> downloadDir() async => dir;
  @override
  Future<String> install(String apkPath) async {
    installed.add(apkPath);
    return installResult;
  }

  List<String> abis = const ['arm64-v8a', 'armeabi-v7a', 'armeabi'];
  @override
  Future<List<String>> supportedAbis() async => abis;
}

Map<String, dynamic> _release(String tag, {List<int>? apkBytes, bool withDigest = true, bool withApk = true}) {
  final bytes = apkBytes ?? utf8.encode('fake apk $tag');
  return {
    'tag_name': tag,
    'body': '更新说明 $tag',
    'html_url': 'https://github.com/x/y/releases/tag/$tag',
    'assets': [
      {'name': 'notes.txt', 'size': 3, 'browser_download_url': 'https://example.invalid/notes.txt'},
      if (withApk)
        {
          'name': 'Shujian-$tag.apk',
          'size': bytes.length,
          'browser_download_url': 'https://example.invalid/Shujian-$tag.apk',
          if (withDigest) 'digest': 'sha256:${sha256.convert(bytes)}',
        },
    ],
  };
}

void main() {
  late Directory tmp;
  late FakeDataStore settings;
  late MemoryDiagnostics diag;
  late _FakePlatform platform;
  var fetches = 0;
  Map<String, dynamic> latest = {};
  Object? fetchError;
  List<int> served = [];
  var now = DateTime.utc(2026, 12, 16, 10);

  GitHubUpdater make() => GitHubUpdater(
        repo: 'x/y',
        settings: settings,
        diagnostics: diag,
        platform: platform,
        now: () => now,
        fetchLatest: (repo) async {
          fetches++;
          if (fetchError != null) throw fetchError!;
          return latest;
        },
        downloader: (url, dest, {required onProgress, required DownloadCancel cancel}) async {
          if (cancel.isCancelled) throw cancel.cancelledError();
          await dest.writeAsBytes(served);
          onProgress(served.length, served.length);
        },
      );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('shujian_update_');
    settings = FakeDataStore();
    diag = MemoryDiagnostics();
    platform = _FakePlatform('0.1.0', tmp);
    fetches = 0;
    fetchError = null;
    now = DateTime.utc(2026, 12, 16, 10);
  });
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  group('版本号', () {
    test('按数字逐段比较，不按字符串', () {
      expect(compareVersions('0.1.10', '0.1.9'), greaterThan(0));
      expect(compareVersions('0.2.0', '0.10.0'), lessThan(0));
      expect(compareVersions('1.0', '1.0.0'), 0);
      expect(compareVersions('0.1.1+5', '0.1.1+1'), 0); // 构建号不参与
    });
    test('看不懂的版本号直接报错，不当成 0', () {
      expect(() => parseVersion('v-beta'), throwsFormatException);
    });
  });

  group('解析 GitHub 发布', () {
    test('去掉 tag 的 v，挑出 .apk 附件，读出 sha256', () {
      final r = parseRelease(_release('v0.1.1', apkBytes: [1, 2, 3]));
      expect(r.version, '0.1.1');
      expect(r.apkUrl.path, endsWith('.apk'));
      expect(r.apkSize, 3);
      expect(r.sha256, sha256.convert([1, 2, 3]).toString());
      expect(r.notes, '更新说明 v0.1.1');
    });
    test('没有摘要时 sha256 为 null（界面会如实说明只核对大小）', () {
      expect(parseRelease(_release('v0.1.1', withDigest: false)).sha256, isNull);
    });
    test('发布里没有 apk 就报错，不假装没有更新', () {
      expect(() => parseRelease(_release('v0.1.1', withApk: false)), throwsStateError);
    });

    Map<String, dynamic> split(List<String> names) => {
          'tag_name': 'v0.2.0',
          'html_url': 'https://github.com/x/y/releases/tag/v0.2.0',
          'assets': [
            for (final n in names) {'name': n, 'size': 1, 'browser_download_url': 'https://example.invalid/$n'},
          ],
        };
    const all = [
      'shujian-0.2.0-all.apk',
      'shujian-0.2.0-arm64-v8a.apk',
      'shujian-0.2.0-armeabi-v7a.apk',
      'shujian-0.2.0-x86_64.apk',
    ];

    test('按机型分包：按手机最合适的架构挑；没有对应的包就退回通用包', () {
      expect(parseRelease(split(all), abis: ['arm64-v8a', 'armeabi-v7a']).apkUrl.path,
          endsWith('-arm64-v8a.apk'));
      expect(parseRelease(split(all), abis: ['armeabi-v7a']).apkUrl.path, endsWith('-armeabi-v7a.apk'));
      expect(parseRelease(split(all), abis: ['x86_64', 'x86']).apkUrl.path, endsWith('-x86_64.apk'));
      expect(parseRelease(split(all), abis: ['riscv64']).apkUrl.path, endsWith('shujian-0.2.0-all.apk'));
      expect(parseRelease(split(all)).apkUrl.path, endsWith('shujian-0.2.0-all.apk'));
    });

    test('老版本只认第一个 .apk：按 GitHub 的文件名排序，通用包（-all）排在最前', () {
      final sorted = [...all]..sort();
      expect(sorted.first, 'shujian-0.2.0-all.apk');
    });

    test('没有对应架构也没有通用包时报错，并列出有哪些包', () {
      expect(
        () => parseRelease(split(['shujian-0.2.0-x86_64.apk']), abis: ['arm64-v8a']),
        throwsA(isA<StateError>().having((e) => e.message, 'message', allOf(contains('arm64-v8a'), contains('x86_64')))),
      );
    });

  });

  group('检查更新', () {
    test('有更新的版本才返回；同版本返回 null；记下检查时间', () async {
      latest = _release('v0.1.1');
      expect((await make().checkLatest())?.version, '0.1.1');
      latest = _release('v0.1.0');
      expect(await make().checkLatest(), isNull);
      expect(await settings.get(kUpdateLastCheckKey), '${now.millisecondsSinceEpoch}');
    });
    test('联网失败按原话抛给界面', () async {
      fetchError = const HttpException('HTTP 403 Forbidden：API rate limit exceeded');
      await expectLater(make().checkLatest(), throwsA(isA<HttpException>().having((e) => e.message, 'message', contains('rate limit'))));
    });
  });

  group('自动检查', () {
    test('开关关掉就不联网', () async {
      latest = _release('v0.1.1');
      final u = make();
      await u.setAutoCheckEnabled(false);
      expect(await u.autoCheck(), isNull);
      expect(fetches, 0);
    });
    test('默认开；24 小时内只查一次', () async {
      latest = _release('v0.1.1');
      final u = make();
      expect(await u.autoCheckEnabled(), isTrue);
      expect((await u.autoCheck())?.version, '0.1.1');
      now = now.add(const Duration(hours: 23));
      expect(await u.autoCheck(), isNull);
      expect(fetches, 1);
      now = now.add(const Duration(hours: 2));
      expect((await u.autoCheck())?.version, '0.1.1');
      expect(fetches, 2);
    });
    test('出错不打扰用户，但原话记进诊断', () async {
      fetchError = const SocketException('Failed host lookup');
      expect(await make().autoCheck(), isNull);
      final e = diag.entries.last;
      expect(e.level, DiagLevel.warning);
      expect(e.source, 'update');
      expect('${e.message} ${e.detail}', contains('Failed host lookup'));
    });
  });

  group('下载与安装', () {
    test('大小与 sha256 都对上才交出文件', () async {
      served = utf8.encode('real apk bytes');
      final r = parseRelease(_release('v0.1.1', apkBytes: served));
      final u = make();
      final f = await u.download(r, onProgress: (_, _) {}, cancel: u.newCancelToken());
      expect(await f.readAsBytes(), served);
      expect(await u.install(f), InstallOutcome.started);
      expect(platform.installed, [f.path]);
    });
    test('sha256 对不上：报错并删掉文件，绝不交给安装器', () async {
      final r = parseRelease(_release('v0.1.1', apkBytes: utf8.encode('expected')));
      // 和 expected 一样长（8 字节），才能越过大小检查、走到摘要校验
      served = utf8.encode('tampere!');
      final u = make();
      await expectLater(u.download(r, onProgress: (_, _) {}, cancel: u.newCancelToken()),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('sha256'))));
      expect(tmp.listSync(), isEmpty);
      expect(platform.installed, isEmpty);
    });
    test('大小对不上：报错并删掉文件', () async {
      final r = parseRelease(_release('v0.1.1', apkBytes: utf8.encode('expected'), withDigest: false));
      served = utf8.encode('short');
      final u = make();
      await expectLater(u.download(r, onProgress: (_, _) {}, cancel: u.newCancelToken()),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('大小'))));
      expect(tmp.listSync(), isEmpty);
    });
    test('取消下载抛 UpdateCancelledException', () async {
      final r = parseRelease(_release('v0.1.1'));
      final u = make();
      final token = u.newCancelToken()..cancel();
      await expectLater(u.download(r, onProgress: (_, _) {}, cancel: token), throwsA(isA<UpdateCancelledException>()));
    });
    test('系统还没允许安装应用时如实返回 needsPermission', () async {
      platform.installResult = 'needs_permission';
      final f = File('${tmp.path}/a.apk')..writeAsBytesSync([1]);
      expect(await make().install(f), InstallOutcome.needsPermission);
    });
    test('安装器返回没见过的结果就报错，不当成成功', () async {
      platform.installResult = 'weird';
      final f = File('${tmp.path}/a.apk')..writeAsBytesSync([1]);
      await expectLater(make().install(f), throwsStateError);
    });
  });
}
