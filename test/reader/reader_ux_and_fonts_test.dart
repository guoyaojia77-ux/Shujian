// 任务书 10（反重力）：字号滑杆、目录行进度填充、逐行导读、淡入淡出契约、柔和字体下载与校验、阅读面板跟随纸色明暗。
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/models.dart';
import 'package:shujian/contracts/reader_bridge.dart';
import 'package:shujian/design/fx.dart';
import 'package:shujian/reader/local_server.dart';
import 'package:shujian/reader/reader_chrome.dart';
import 'package:shujian/reader/reader_fonts.dart';
import 'package:shujian/reader/reader_page.dart' show TocItem;
import 'package:shujian/l10n/l10n.dart';
import 'package:shujian/reader/reader_l10n.dart';
import 'package:shujian/reader/reader_sheets.dart';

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

Book _sampleBook() => const Book(
      id: 'b1',
      title: '测试书目',
      author: '作者',
      format: BookFormat.epub,
      filePath: '/tmp/a.epub',
      readerFilePath: '/tmp/a.epub',
      fileHash: 'abc',
      sizeBytes: 1024,
      coverPath: null,
      shelfId: kDefaultShelfId,
      addedAt: 1,
    );

void main() {
  group('契约兼容与往返（PageTurn.fade / LineGuide / fontFamily）', () {
    test('PageTurn.byName(fade) 往返与默认值', () {
      expect(PageTurn.byName('fade'), PageTurn.fade);
      expect(PageTurn.fade.scrolled, isFalse);
      expect(const L10nZh().pageTurnLabel(PageTurn.fade), '淡入淡出');
      expect(PageTurn.byName('unknown_mode'), PageTurn.slide);

      final s = const ReaderStyle().copyWith(
        pageTurn: PageTurn.fade,
        lineGuide: LineGuide.high,
        fontFamily: 'lxgw-wenkai',
      );
      final back = ReaderStyle.fromJson(s.toJson());
      expect(back.pageTurn, PageTurn.fade);
      expect(back.lineGuide, LineGuide.high);
      expect(back.fontFamily, 'lxgw-wenkai');
    });

    test('旧数据无 lineGuide / fontFamily 新值时取默认', () {
      final legacy = ReaderStyle.fromJson({
        'fontSize': 21,
        'lineHeight': 1.8,
        'scrolled': false,
      });
      expect(legacy.lineGuide, LineGuide.off);
      expect(legacy.fontFamily, 'serif');
      expect(legacy.pageTurn, PageTurn.slide);

      final emptyFamily = ReaderStyle.fromJson({'fontFamily': '', 'lineGuide': 'bogus'});
      expect(emptyFamily.fontFamily, 'serif');
      expect(emptyFamily.lineGuide, LineGuide.off);
    });
  });

  group('1. 字号滑杆（节流预览、松手落盘一次、两端 A ±1 与边界）', () {
    testWidgets('拖动时 preview 每帧最多回调一次，松手 commit 落盘一次', (t) async {
      final previews = <double>[];
      final commits = <double>[];

      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: FontSizeSlider(
                value: 19,
                onPreview: previews.add,
                onCommit: commits.add,
              ),
            ),
          ),
        ),
      ));

      final slider = find.byKey(const ValueKey('font_size_slider'));
      final box = t.getRect(slider);
      final g = await t.startGesture(Offset(box.left + box.width * 0.25, box.center.dy));
      // 同一帧内连续多次移动，帧回调合并为最多一次 preview
      await g.moveTo(Offset(box.left + box.width * 0.40, box.center.dy));
      await g.moveTo(Offset(box.left + box.width * 0.55, box.center.dy));
      await g.moveTo(Offset(box.left + box.width * 0.70, box.center.dy));
      expect(previews, isEmpty); // 帧尚未泵出
      await t.pump();
      expect(previews.length, 1); // 同帧多次拖动被节流合并为 1 次
      expect(commits, isEmpty); // 还没松手不落盘

      // 下一帧再拖一点
      await g.moveTo(Offset(box.left + box.width * 0.85, box.center.dy));
      await t.pump();
      expect(previews.length, 2);
      expect(commits, isEmpty);

      // 松手：落盘一次
      await g.up();
      await t.pump();
      expect(commits.length, 1);
      expect(commits.single, greaterThan(19));
      expect(commits.single, lessThanOrEqualTo(40));
    });

    testWidgets('两端 A 点按 ±1 且严格限制在 12–40 边界', (t) async {
      final commits = <double>[];
      double size = 13;

      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => Center(
              child: SizedBox(
                width: 340,
                child: FontSizeSlider(
                  value: size,
                  onPreview: (_) {},
                  onCommit: (v) {
                    commits.add(v);
                    setState(() => size = v);
                  },
                ),
              ),
            ),
          ),
        ),
      ));

      // 13 -> 12
      await t.tap(find.byKey(const ValueKey('font_size_dec')));
      await t.pumpAndSettle();
      expect(size, 12);
      // 已到下界 12，再点不触发
      await t.tap(find.byKey(const ValueKey('font_size_dec')));
      await t.pumpAndSettle();
      expect(size, 12);
      expect(commits, [12]);

      // 点大 A：12 -> 13
      await t.tap(find.byKey(const ValueKey('font_size_inc')));
      await t.pumpAndSettle();
      expect(size, 13);
      expect(commits, [12, 13]);

      // 测试上界 40
      commits.clear();
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => Center(
              child: SizedBox(
                width: 340,
                child: FontSizeSlider(
                  value: 39,
                  onPreview: (_) {},
                  onCommit: (v) => commits.add(v),
                ),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.byKey(const ValueKey('font_size_inc')));
      await t.pumpAndSettle();
      expect(commits, [40]);
      await t.tap(find.byKey(const ValueKey('font_size_inc')));
      await t.pumpAndSettle();
      expect(commits, [40]); // 40 上界不越界
    });
  });

  group('2 & 3. 菜单目录行进度填充 + 逐行导读入口与弹出菜单', () {
    testWidgets('ReaderMenu 目录行填充宽度等于阅读进度，底排含逐行导读方钮', (t) async {
      var lineGuideTapped = false;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ReaderMenu(
            dark: false,
            fraction: 0.40,
            annotationCount: 3,
            bookmarked: false,
            pageTurn: PageTurn.fade,
            lineGuide: LineGuide.off,
            onContents: () {},
            onAnnotations: () {},
            onSearch: () {},
            onStyle: () {},
            onToggleFlow: () {},
            onLineGuide: () => lineGuideTapped = true,
            onBookmark: () {},
            onDismiss: () {},
          ),
        ),
      ));

      await t.pumpAndSettle();
      final rowSize = t.getSize(find.byKey(const ValueKey('menu_toc_row')));
      final fillSize = t.getSize(find.byKey(const ValueKey('menu_toc_progress_fill')));
      expect(fillSize.width / rowSize.width, closeTo(0.40, 0.01));
      expect(find.text('目录 · 40%'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('menu_line_guide')));
      await t.pumpAndSettle();
      expect(lineGuideTapped, isTrue);
    });

    testWidgets('LineGuideMenu 列出背景调暗 高/中/低/无 与 关闭逐行导读', (t) async {
      LineGuide? chosen;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LineGuideMenu(
            dark: true,
            current: LineGuide.mid,
            onSelect: (g) => chosen = g,
            onDismiss: () {},
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('背景调暗'), findsOneWidget);
      for (final label in ['高', '中', '低', '无', '关闭逐行导读']) {
        expect(find.text(label), findsOneWidget);
      }
      await t.tap(find.byKey(const ValueKey('line_guide_opt_high')));
      await t.pumpAndSettle();
      expect(chosen, LineGuide.high);

      await t.tap(find.byKey(const ValueKey('line_guide_opt_off')));
      await t.pumpAndSettle();
      expect(chosen, LineGuide.off);
    });
  });

  group('5. 柔和免费字体按需下载（成功校验 sha256 / 失败原话报错 / 取消删半截文件 / 本地服务路由）', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('shujian_fonts_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('下载成功：校验 sha256 通过后落盘，不留 .part 临时文件', () async {
      final bytes = Uint8List.fromList('fake-ttf-font-payload-lxgw'.codeUnits);
      final expectedHash = sha256.convert(bytes).toString();
      final spec = ReaderFontSpec(
        id: 'test-wenkai',
        name: '测试文楷',
        subtitle: '柔和',
        cssFamily: 'Shujian-TestWenkai',
        fallbackFamily: 'serif',
        fileName: 'TestWenkai.ttf',
        downloadUrl: 'https://github.com/example/releases/download/v1/TestWenkai.ttf',
        sha256: expectedHash,
        approxBytes: bytes.length,
      );
      final progressLog = <double?>[];
      final loaded = <String>[];
      final mgr = FontManager(
        fontsDirProvider: () async => tempDir,
        flutterFontLoader: (family, _) async => loaded.add(family),
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          await dest.writeAsBytes(bytes.sublist(0, 10));
          onProgress(10, bytes.length);
          await dest.writeAsBytes(bytes);
          onProgress(bytes.length, bytes.length);
        }),
      );

      final saved = await mgr.downloadFont(spec, onProgress: (f, _, _) => progressLog.add(f));
      expect(await saved.exists(), isTrue);
      expect(await saved.readAsBytes(), bytes);
      expect(progressLog.last, 1.0);
      expect(loaded, ['Shujian-TestWenkai']);
      // 目录里不应残留 .part 文件
      final files = tempDir.listSync().map((e) => e.uri.pathSegments.last).toList();
      expect(files, ['TestWenkai.ttf']);
    });

    test('zip 发布包（朱雀仿宋形式）：解压目标 ttf 并核对 sha256', () async {
      final ttfBytes = Uint8List.fromList('fake-zhuque-ttf-content'.codeUnits);
      final expectedHash = sha256.convert(ttfBytes).toString();
      final archive = Archive()..addFile(ArchiveFile('nested/ZhuqueFangsong-Regular.ttf', ttfBytes.length, ttfBytes));
      final zipBytes = ZipEncoder().encode(archive);

      final spec = ReaderFontSpec(
        id: 'test-zhuque',
        name: '测试朱雀',
        subtitle: '仿宋',
        cssFamily: 'Shujian-TestZhuque',
        fallbackFamily: 'serif',
        fileName: 'ZhuqueFangsong-Regular.ttf',
        downloadUrl: 'https://github.com/TrionesType/zhuque/releases/download/v0.212/ZhuqueFangsong-v0.212.zip',
        zipEntryName: 'ZhuqueFangsong-Regular.ttf',
        sha256: expectedHash,
        approxBytes: zipBytes.length,
      );
      final mgr = FontManager(
        fontsDirProvider: () async => tempDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          await dest.writeAsBytes(zipBytes);
          onProgress(zipBytes.length, zipBytes.length);
        }),
      );

      final saved = await mgr.downloadFont(spec);
      expect(await saved.readAsBytes(), ttfBytes);
      expect(tempDir.listSync().length, 1);
    });

    test('下载失败（网络/原话错误与 sha256 不匹配）：原话抛出并清理半截文件', () async {
      const spec = ReaderFontSpec(
        id: 'test-fail',
        name: '测试失败字体',
        subtitle: '柔和',
        cssFamily: 'Shujian-TestFail',
        fallbackFamily: 'serif',
        fileName: 'Fail.ttf',
        downloadUrl: 'https://github.com/example/Fail.ttf',
        sha256: '0000000000000000000000000000000000000000000000000000000000000000',
      );

      // 1) 网络失败保留原话
      final netMgr = FontManager(
        fontsDirProvider: () async => tempDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          await dest.writeAsBytes([1, 2, 3]);
          throw const SocketException('Connection reset by peer (raw test message)');
        }),
      );
      await expectLater(
        () => netMgr.downloadFont(spec),
        throwsA(predicate((e) => e.toString().contains('Connection reset by peer (raw test message)'))),
      );
      expect(tempDir.listSync(), isEmpty);

      // 2) SHA-256 校验失败并删文件
      final hashMgr = FontManager(
        fontsDirProvider: () async => tempDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          await dest.writeAsBytes([9, 8, 7, 6]);
          onProgress(4, 4);
        }),
      );
      await expectLater(
        () => hashMgr.downloadFont(spec),
        throwsA(predicate((e) => e.toString().contains('SHA-256 不匹配'))),
      );
      expect(tempDir.listSync(), isEmpty);
    });

    test('下载取消：抛出 FontCancelledException 并彻底删除半截临时文件', () async {
      const spec = ReaderFontSpec(
        id: 'test-cancel',
        name: '测试取消字体',
        subtitle: '柔和',
        cssFamily: 'Shujian-TestCancel',
        fallbackFamily: 'serif',
        fileName: 'Cancel.ttf',
        downloadUrl: 'https://github.com/example/Cancel.ttf',
        sha256: 'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff',
      );
      final started = Completer<void>();
      final token = FontCancelToken();
      final mgr = FontManager(
        fontsDirProvider: () async => tempDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          await dest.writeAsBytes(List.filled(64, 42));
          onProgress(64, 1024);
          started.complete();
          final gate = Completer<void>();
          cancel.onCancel(() {
            if (!gate.isCompleted) gate.complete();
          });
          await gate.future;
          throw FontCancelledException();
        }),
      );

      final future = mgr.downloadFont(spec, cancel: token);
      await started.future;
      expect(tempDir.listSync().isNotEmpty, isTrue); // 半截文件确实在写
      token.cancel();

      await expectLater(future, throwsA(isA<FontCancelledException>()));
      expect(tempDir.listSync(), isEmpty); // 取消后半截文件被删干净
    });

    test('LocalServer /font/ 路由能以 font/ttf 与 CORS 头提供已下载字体', () async {
      final fontFile = File('${tempDir.path}/sample.ttf');
      final content = Uint8List.fromList([0, 1, 0, 0, 10, 20, 30]);
      await fontFile.writeAsBytes(content);

      final server = await LocalServer.instance();
      final url = server.registerFont('sample', fontFile.path);
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final client = HttpClient();
      try {
        final req = await client.getUrl(Uri.parse(url));
        final res = await req.close();
        expect(res.statusCode, HttpStatus.ok);
        expect(res.headers.contentType?.mimeType, 'font/ttf');
        expect(res.headers.value('access-control-allow-origin'), '*');
        final body = await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
        expect(body, content);
      } finally {
        client.close(force: true);
        HttpOverrides.global = prevOverrides;
      }
    });

    testWidgets('FontPickerSection UI：未下载标未下载，失败原样展示服务端/网络错误', (t) async {
      final failMgr = FontManager(
        fontsDirProvider: () async => tempDir,
        flutterFontLoader: (_, _) async {},
        downloader: _FakeFontDownloader((url, dest, onProgress, cancel) async {
          throw const HttpException('HTTP 503 Service Unavailable (GitHub blocked)');
        }),
      );

      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FontPickerSection(
              selectedId: 'serif',
              manager: failMgr,
              onSelected: (_) {},
            ),
          ),
        ),
      ));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pumpAndSettle();

      expect(find.text('霞鹜文楷'), findsOneWidget);
      expect(find.text('未下载'), findsNWidgets(4));

      await t.tap(find.byKey(const ValueKey('font_download_lxgw-wenkai')));
      for (var i = 0; i < 10 && find.byKey(const ValueKey('font_download_error')).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump();
      }
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('font_download_error')), findsOneWidget);
      expect(find.textContaining('HTTP 503 Service Unavailable (GitHub blocked)'), findsOneWidget);
    });
  });

  group('6. 阅读页浮层明暗跟随阅读纸色（不跟应用主题走）', () {
    testWidgets('应用为浅色、纸色为夜间时，打开目录面板应为深色主题与深色玻璃', (t) async {
      Brightness? observedBrightness;
      await t.pumpWidget(MaterialApp(
        theme: ThemeData.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  final dark = isReaderPaperDark('#121314'); // 夜间纸色
                  showTocSheet(
                    context,
                    book: _sampleBook(),
                    toc: const [TocItem('第一章 开端', 'ch1.xhtml', 0)],
                    current: '第一章 开端',
                    dark: dark,
                  );
                },
                child: const Text('打开目录'),
              ),
            ),
          ),
        ),
      ));

      await t.tap(find.text('打开目录'));
      await t.pumpAndSettle();

      final tocItemFinder = find.text('第一章 开端');
      expect(tocItemFinder, findsOneWidget);
      observedBrightness = Theme.of(t.element(tocItemFinder)).brightness;
      expect(observedBrightness, Brightness.dark);

      final glass = t.widget<Glass>(find.byKey(const ValueKey('reader_panel_glass')));
      expect(glass.tint, const Color(0xD91A1B1E));
    });
  });
}
