// 任务书 11（DeepSeek）：自定义本地字体导入/恢复/删除、孤儿清单清理与内置字体镜像回退。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shujian/reader/reader_fonts.dart';

class _FakeFontDownloader implements FontDownloader {
  final Future<void> Function(
    Uri url,
    File dest,
    void Function(int received, int? total) onProgress,
    FontCancelToken cancel,
  ) handler;

  _FakeFontDownloader(this.handler);

  @override
  Future<void> download(
    Uri url,
    File dest, {
    required void Function(int received, int? total) onProgress,
    required FontCancelToken cancel,
  }) =>
      handler(url, dest, onProgress, cancel);
}

const List<int> _ttfMagic = [0x00, 0x01, 0x00, 0x00];
const List<int> _otfMagic = [0x4F, 0x54, 0x54, 0x4F];
const List<int> _woff2Magic = [0x77, 0x4F, 0x46, 0x32];

void main() {
  group('自定义本地字体管理', () {
    late Directory tempRoot;
    late Directory fontsDir;
    late Directory sourceDir;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('shujian_custom_fonts_test_');
      fontsDir = Directory(p.join(tempRoot.path, 'fonts'));
      sourceDir = Directory(p.join(tempRoot.path, 'source'));
      await sourceDir.create(recursive: true);
    });

    tearDown(() async {
      if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
    });

    FontManager newManager({List<String>? loaded}) => FontManager(
          fontsDirProvider: () async => fontsDir,
          flutterFontLoader: (family, _) async {
            loaded?.add(family);
          },
          downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
            throw StateError('自定义字体测试不应触发下载：$url');
          }),
        );

    Future<File> writeFontSource(String name, List<int> magic) async {
      final file = File(p.join(sourceDir.path, name));
      await file.writeAsBytes([
        ...magic,
        ...List<int>.generate(64, (i) => (i * 7) % 256),
      ]);
      return file;
    }

    Future<List<String>> fontDirFileNames() async {
      if (!await fontsDir.exists()) return <String>[];
      return fontsDir.listSync().map((e) => p.basename(e.path)).toList()..sort();
    }

    test('导入合法 TTF / OTF / WOFF2：复制字节、校验清单、注册预览且无临时文件残留', () async {
      final loaded = <String>[];
      final mgr = newManager(loaded: loaded);

      final ttfSource = await writeFontSource('MyFont.ttf', _ttfMagic);
      final ttfSpec = await mgr.importCustomFont(ttfSource, displayName: '  我的字体  ');
      expect(ttfSpec.custom, isTrue);
      expect(ttfSpec.builtin, isFalse);
      expect(ttfSpec.id, startsWith('custom-'));
      expect(ttfSpec.name, '我的字体');
      expect(ttfSpec.fallbackFamily, 'serif');
      expect(ttfSpec.cssFamily, 'Shujian-Custom-${ttfSpec.id}');
      expect(ttfSpec.fileName, 'custom_${ttfSpec.id}.ttf');
      final ttfCopied = File(p.join(fontsDir.path, ttfSpec.fileName!));
      expect(await ttfCopied.exists(), isTrue);
      expect(await ttfCopied.readAsBytes(), await ttfSource.readAsBytes());

      final otfSource = await writeFontSource('NotoSerif.otf', _otfMagic);
      final otfSpec = await mgr.importCustomFont(otfSource);
      expect(otfSpec.name, 'NotoSerif');
      expect(otfSpec.fileName, 'custom_${otfSpec.id}.otf');
      final otfCopied = File(p.join(fontsDir.path, otfSpec.fileName!));
      expect(await otfCopied.readAsBytes(), await otfSource.readAsBytes());

      final woff2Source = await writeFontSource('SourceHan.woff2', _woff2Magic);
      final woff2Spec = await mgr.importCustomFont(woff2Source, displayName: '   ');
      expect(woff2Spec.name, 'SourceHan');
      expect(woff2Spec.fileName, 'custom_${woff2Spec.id}.woff2');
      final woff2Copied = File(p.join(fontsDir.path, woff2Spec.fileName!));
      expect(await woff2Copied.readAsBytes(), await woff2Source.readAsBytes());

      expect(ttfSpec.id, isNot(otfSpec.id));
      expect(otfSpec.id, isNot(woff2Spec.id));
      expect(loaded, [ttfSpec.cssFamily, otfSpec.cssFamily, woff2Spec.cssFamily]);

      final customs = await mgr.customFonts();
      expect(customs.map((s) => s.id).toList(), [ttfSpec.id, otfSpec.id, woff2Spec.id]);
      final all = await mgr.allFonts();
      expect(all.length, kReaderFonts.length + 3);
      expect(all.take(kReaderFonts.length).map((s) => s.id).toList(), kReaderFonts.map((s) => s.id).toList());
      expect(all.skip(kReaderFonts.length).every((s) => s.custom), isTrue);

      final names = await fontDirFileNames();
      final expectedNames = [
        'custom_fonts.json',
        ttfSpec.fileName!,
        otfSpec.fileName!,
        woff2Spec.fileName!,
      ]..sort();
      expect(names, expectedNames);
      expect(names.where((n) => n.endsWith('.part') || n.endsWith('.tmp')), isEmpty);
    });

    test('拒绝非法扩展名、假魔数、扩展名与魔数不匹配及过短文件，且不留脏文件', () async {
      final mgr = newManager();

      final woffSource = await writeFontSource('font.woff', _ttfMagic);
      await expectLater(
        mgr.importCustomFont(woffSource),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('.woff'))),
      );

      final fakeTtf = await writeFontSource('fake.ttf', [0x11, 0x22, 0x33, 0x44]);
      await expectLater(
        mgr.importCustomFont(fakeTtf),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('魔数'))),
      );

      final wrongMagic = await writeFontSource('mismatch.otf', _ttfMagic);
      await expectLater(
        mgr.importCustomFont(wrongMagic),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('魔数'))),
      );

      final shortFile = File(p.join(sourceDir.path, 'short.ttf'));
      await shortFile.writeAsBytes([0x00, 0x01, 0x00]);
      await expectLater(mgr.importCustomFont(shortFile), throwsA(isA<FormatException>()));

      expect(await File(p.join(fontsDir.path, 'custom_fonts.json')).exists(), isFalse);
      expect(await fontDirFileNames(), isEmpty);
    });

    test('新建 FontManager 从 custom_fonts.json 恢复：installedFile/installedIds/fontById/cachedCssFamily 正常', () async {
      final mgr1 = newManager(loaded: <String>[]);
      final source = await writeFontSource('Recovery.ttf', _ttfMagic);
      final imported = await mgr1.importCustomFont(source, displayName: '恢复字体');

      final loaded2 = <String>[];
      final mgr2 = newManager(loaded: loaded2);
      expect(mgr2.cachedCssFamily('serif'), 'serif');
      expect(mgr2.cachedCssFamily(imported.id), isNull);

      final restoredList = await mgr2.customFonts();
      expect(restoredList.length, 1);
      final restored = restoredList.single;
      expect(restored.id, imported.id);
      expect(restored.name, '恢复字体');
      expect(restored.cssFamily, imported.cssFamily);
      expect(restored.fileName, imported.fileName);
      expect(restored.custom, isTrue);
      expect(restored.fallbackFamily, 'serif');
      expect(mgr2.cachedCssFamily(imported.id), imported.cssFamily);

      final installedFile = await mgr2.installedFile(imported.id);
      expect(installedFile, isNotNull);
      expect(await installedFile!.readAsBytes(), await source.readAsBytes());

      final installedIds = await mgr2.installedIds();
      expect(installedIds, containsAll(<String>['serif', 'sans', imported.id]));

      final byId = await mgr2.fontById(imported.id);
      expect(byId, isNotNull);
      expect(byId!.name, '恢复字体');
      expect((await mgr2.fontById('serif'))!.builtin, isTrue);
      expect(await mgr2.fontById('no-such-font'), isNull);
      expect(await mgr2.installedFile('no-such-font'), isNull);

      expect(await mgr2.ensureFlutterLoaded(restored), isTrue);
      expect(loaded2, [imported.cssFamily]);
    });

    test('孤儿条目过滤：磁盘文件不存在时同步更新内存缓存与清单', () async {
      final mgr1 = newManager(loaded: <String>[]);
      final source = await writeFontSource('Orphan.ttf', _ttfMagic);
      final imported = await mgr1.importCustomFont(source);
      final copied = File(p.join(fontsDir.path, imported.fileName!));
      expect(await copied.exists(), isTrue);
      await copied.delete();

      final mgr2 = newManager(loaded: <String>[]);
      final customs = await mgr2.customFonts();
      expect(customs, isEmpty);
      expect(mgr2.cachedCssFamily(imported.id), isNull);
      expect(await mgr2.installedFile(imported.id), isNull);
      expect(await mgr2.fontById(imported.id), isNull);
      final ids = await mgr2.installedIds();
      expect(ids, isNot(contains(imported.id)));
      expect(ids, containsAll(<String>['serif', 'sans']));

      final manifest = File(p.join(fontsDir.path, 'custom_fonts.json'));
      final decoded = jsonDecode(await manifest.readAsString()) as List;
      expect(decoded, isEmpty);
    });

    test('custom_fonts.json 损坏：抛出 FormatException 且不改写原文件', () async {
      await fontsDir.create(recursive: true);
      final manifest = File(p.join(fontsDir.path, 'custom_fonts.json'));
      await manifest.writeAsString('{"broken": ');

      final mgr = newManager();
      await expectLater(mgr.customFonts(), throwsA(isA<FormatException>()));
      await expectLater(mgr.fontById('custom-any'), throwsA(isA<FormatException>()));
      await expectLater(mgr.installedIds(), throwsA(isA<FormatException>()));
      expect(await manifest.readAsString(), '{"broken": ');
    });

    test('删除自定义字体：清理磁盘文件、清单、缓存与已加载 family', () async {
      final mgr = newManager(loaded: <String>[]);
      final source = await writeFontSource('DeleteMe.ttf', _ttfMagic);
      final imported = await mgr.importCustomFont(source);
      final copied = File(p.join(fontsDir.path, imported.fileName!));
      expect(await copied.exists(), isTrue);
      expect(await mgr.ensureFlutterLoaded(imported), isTrue);

      await mgr.deleteCustomFont(imported.id);

      expect(await copied.exists(), isFalse);
      expect(mgr.cachedCssFamily(imported.id), isNull);
      expect(await mgr.customFonts(), isEmpty);
      expect(await mgr.installedFile(imported.id), isNull);
      expect(await mgr.fontById(imported.id), isNull);
      expect(await mgr.ensureFlutterLoaded(imported), isFalse);
      expect(await mgr.installedIds(), isNot(contains(imported.id)));

      final manifest = File(p.join(fontsDir.path, 'custom_fonts.json'));
      expect(jsonDecode(await manifest.readAsString()), isEmpty);
      final names = await fontDirFileNames();
      expect(names, ['custom_fonts.json']);

      await mgr.deleteCustomFont(imported.id); // 幂等
      await expectLater(mgr.deleteCustomFont('serif'), throwsA(isA<ArgumentError>()));
    });
  });

  group('内置字体下载镜像回退', () {
    late Directory fontsDir;

    setUp(() async {
      final tempRoot = await Directory.systemTemp.createTemp('shujian_font_mirror_test_');
      fontsDir = Directory(p.join(tempRoot.path, 'fonts'));
      addTearDown(() async {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      });
    });

    test('ReaderFontSpec 默认值兼容，4 款可下载字体均配置 2 个 GitHub Release 镜像', () {
      const spec = ReaderFontSpec(
        id: 'x',
        name: 'X',
        cssFamily: 'X',
        fallbackFamily: 'serif',
      );
      expect(spec.custom, isFalse);
      expect(spec.mirrorUrls, isEmpty);

      for (final font in kReaderFonts) {
        if (font.builtin) {
          expect(font.custom, isFalse);
          expect(font.mirrorUrls, isEmpty);
          continue;
        }
        expect(font.downloadUrl, isNotNull);
        expect(font.mirrorUrls.length, 2);
        expect(font.mirrorUrls[0], 'https://gh-proxy.com/${font.downloadUrl}');
        expect(font.mirrorUrls[1], 'https://ghfast.top/${font.downloadUrl}');
      }
      expect(kReaderFonts.where((f) => !f.builtin).length, 4);
    });

    ReaderFontSpec makeSpec({
      required String id,
      required String fileName,
      required String expectedHash,
      required List<String> mirrors,
      String? zipEntryName,
    }) =>
        ReaderFontSpec(
          id: id,
          name: '测试镜像字体',
          cssFamily: 'Shujian-Test-$id',
          fallbackFamily: 'serif',
          fileName: fileName,
          downloadUrl: 'https://primary.example/$id.ttf',
          mirrorUrls: mirrors,
          zipEntryName: zipEntryName,
          sha256: expectedHash,
          approxBytes: 1024,
        );

    Future<List<String>> dirFileNames() async {
      if (!await fontsDir.exists()) return <String>[];
      return fontsDir.listSync().map((e) => p.basename(e.path)).toList()..sort();
    }

    test('主源失败 → 镜像成功且通过 SHA-256 校验后原子落盘', () async {
      final payload = Uint8List.fromList('good-mirror-font-bytes'.codeUnits);
      final spec = makeSpec(
        id: 'mirror-success',
        fileName: 'MirrorSuccess.ttf',
        expectedHash: sha256.convert(payload).toString(),
        mirrors: [
          'https://mirror1.example/mirror-success.ttf',
          'https://mirror2.example/mirror-success.ttf',
        ],
      );
      final calls = <String>[];
      final loaded = <String>[];
      final mgr = FontManager(
        fontsDirProvider: () async => fontsDir,
        flutterFontLoader: (family, _) async => loaded.add(family),
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          calls.add(url.toString());
          if (url.host == 'primary.example') {
            throw const SocketException('primary connection timed out');
          }
          await dest.writeAsBytes(payload);
          onProgress(payload.length, payload.length);
        }),
      );

      final saved = await mgr.downloadFont(spec);
      expect(calls, [
        'https://primary.example/mirror-success.ttf',
        'https://mirror1.example/mirror-success.ttf',
      ]);
      expect(saved.path, p.join(fontsDir.path, 'MirrorSuccess.ttf'));
      expect(await saved.readAsBytes(), payload);
      expect(loaded, [spec.cssFamily]);
      expect(await dirFileNames(), ['MirrorSuccess.ttf']);
    });

    test('镜像 SHA-256 不匹配 → 拒绝并尝试下一个镜像', () async {
      final goodPayload = Uint8List.fromList('correct-payload-bytes'.codeUnits);
      final badPayload = Uint8List.fromList('tampered-payload-bytes'.codeUnits);
      final spec = makeSpec(
        id: 'mirror-sha',
        fileName: 'MirrorSha.ttf',
        expectedHash: sha256.convert(goodPayload).toString(),
        mirrors: [
          'https://mirror1.example/mirror-sha.ttf',
          'https://mirror2.example/mirror-sha.ttf',
        ],
      );
      final calls = <String>[];
      final mgr = FontManager(
        fontsDirProvider: () async => fontsDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          calls.add(url.toString());
          if (url.host == 'primary.example') {
            throw const SocketException('primary refused');
          }
          if (url.host == 'mirror1.example') {
            await dest.writeAsBytes(badPayload);
            onProgress(badPayload.length, badPayload.length);
            return;
          }
          await dest.writeAsBytes(goodPayload);
          onProgress(goodPayload.length, goodPayload.length);
        }),
      );

      final saved = await mgr.downloadFont(spec);
      expect(calls, [
        'https://primary.example/mirror-sha.ttf',
        'https://mirror1.example/mirror-sha.ttf',
        'https://mirror2.example/mirror-sha.ttf',
      ]);
      expect(await saved.readAsBytes(), goodPayload);
      expect(await dirFileNames(), ['MirrorSha.ttf']);
    });

    test('镜像回退同样走完整 zip 解压与 SHA-256 校验', () async {
      final ttfPayload = Uint8List.fromList('zip-mirror-ttf-bytes'.codeUnits);
      final archive = Archive()
        ..addFile(ArchiveFile('nested/MirrorZip.ttf', ttfPayload.length, ttfPayload));
      final zipBytes = ZipEncoder().encode(archive);
      final spec = makeSpec(
        id: 'mirror-zip',
        fileName: 'MirrorZip.ttf',
        expectedHash: sha256.convert(ttfPayload).toString(),
        mirrors: [
          'https://mirror1.example/mirror-zip.zip',
          'https://mirror2.example/mirror-zip.zip',
        ],
        zipEntryName: 'MirrorZip.ttf',
      );
      final calls = <String>[];
      final mgr = FontManager(
        fontsDirProvider: () async => fontsDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          calls.add(url.toString());
          if (url.host == 'primary.example') {
            await dest.writeAsBytes(Uint8List.fromList('not-a-zip'.codeUnits));
            return;
          }
          if (url.host == 'mirror1.example') {
            await dest.writeAsBytes(Uint8List.fromList('still-not-a-zip'.codeUnits));
            return;
          }
          await dest.writeAsBytes(zipBytes);
          onProgress(zipBytes.length, zipBytes.length);
        }),
      );

      final saved = await mgr.downloadFont(spec);
      expect(calls, [
        'https://primary.example/mirror-zip.ttf',
        'https://mirror1.example/mirror-zip.zip',
        'https://mirror2.example/mirror-zip.zip',
      ]);
      expect(await saved.readAsBytes(), ttfPayload);
      expect(await dirFileNames(), ['MirrorZip.ttf']);
    });

    test('全部地址失败：异常保留每个地址的原始报错信息且清理临时文件', () async {
      final payload = Uint8List.fromList('unused'.codeUnits);
      final spec = makeSpec(
        id: 'mirror-all-fail',
        fileName: 'AllFail.ttf',
        expectedHash: sha256.convert(payload).toString(),
        mirrors: [
          'https://mirror1.example/mirror-all-fail.ttf',
          'https://mirror2.example/mirror-all-fail.ttf',
        ],
      );
      final calls = <String>[];
      final mgr = FontManager(
        fontsDirProvider: () async => fontsDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          calls.add(url.toString());
          await dest.writeAsBytes([1, 2, 3]);
          if (url.host == 'primary.example') {
            throw const SocketException('primary raw boom');
          }
          if (url.host == 'mirror1.example') {
            throw const HttpException('mirror1 raw 502');
          }
          throw const SocketException('mirror2 raw reset');
        }),
      );

      await expectLater(
        mgr.downloadFont(spec),
        throwsA(
          predicate((e) {
            final text = e.toString();
            return text.contains('primary raw boom') &&
                text.contains('mirror1 raw 502') &&
                text.contains('mirror2 raw reset') &&
                text.contains('https://primary.example/mirror-all-fail.ttf') &&
                text.contains('https://mirror1.example/mirror-all-fail.ttf') &&
                text.contains('https://mirror2.example/mirror-all-fail.ttf');
          }),
        ),
      );
      expect(calls.length, 3);
      expect(await dirFileNames(), isEmpty);
    });

    test('取消下载：立刻抛 FontCancelledException，不再尝试后续镜像', () async {
      final payload = Uint8List.fromList('cancel-payload'.codeUnits);
      final spec = makeSpec(
        id: 'mirror-cancel',
        fileName: 'Cancel.ttf',
        expectedHash: sha256.convert(payload).toString(),
        mirrors: [
          'https://mirror1.example/mirror-cancel.ttf',
          'https://mirror2.example/mirror-cancel.ttf',
        ],
      );
      final token = FontCancelToken();
      final calls = <String>[];
      final mgr = FontManager(
        fontsDirProvider: () async => fontsDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          calls.add(url.toString());
          await dest.writeAsBytes([1, 2, 3]);
          cancel.cancel();
          throw const SocketException('aborted by cancellation');
        }),
      );

      await expectLater(
        mgr.downloadFont(spec, cancel: token),
        throwsA(isA<FontCancelledException>()),
      );
      expect(token.isCancelled, isTrue);
      expect(calls, ['https://primary.example/mirror-cancel.ttf']);
      expect(await dirFileNames(), isEmpty);
    });

    test('开始前已取消：不发起任何下载尝试', () async {
      final payload = Uint8List.fromList('pre-cancel-payload'.codeUnits);
      final spec = makeSpec(
        id: 'mirror-precancel',
        fileName: 'PreCancel.ttf',
        expectedHash: sha256.convert(payload).toString(),
        mirrors: ['https://mirror1.example/mirror-precancel.ttf'],
      );
      final token = FontCancelToken()..cancel();
      final calls = <String>[];
      final mgr = FontManager(
        fontsDirProvider: () async => fontsDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          calls.add(url.toString());
        }),
      );

      await expectLater(
        mgr.downloadFont(spec, cancel: token),
        throwsA(isA<FontCancelledException>()),
      );
      expect(calls, isEmpty);
      expect(await dirFileNames(), isEmpty);
    });
  });
}
