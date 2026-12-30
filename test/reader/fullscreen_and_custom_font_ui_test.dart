import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shujian/contracts/reader_bridge.dart';
import 'package:shujian/reader/reader_chrome.dart';
import 'package:shujian/reader/reader_fonts.dart';
import 'package:shujian/reader/reader_sheets.dart';

// 只验证界面与管理器之间的调用，文件头和磁盘清单由 custom_fonts_test.dart 验证。
class _Fonts extends FontManager {
  static const local = ReaderFontSpec(
    id: 'custom-test',
    name: '本地宋体',
    cssFamily: 'TestLocal',
    fallbackFamily: 'serif',
    custom: true,
  );
  final imported = <String>[];
  final deleted = <String>[];
  bool present = false;

  @override
  Future<List<ReaderFontSpec>> allFonts() async => [...kReaderFonts, if (present) local];

  @override
  Future<Set<String>> installedIds() async => {'serif', 'sans', if (present) local.id};

  @override
  Future<bool> ensureFlutterLoaded(ReaderFontSpec spec) async => present && spec.id == local.id;

  @override
  Future<File?> installedFile(String fontId) async => null;

  @override
  Future<ReaderFontSpec> importCustomFont(File sourceFile, {String? displayName}) async {
    imported.add(sourceFile.path);
    if (sourceFile.path.endsWith('.txt')) throw const FormatException('扩展名无效 · bad.txt [E42]');
    present = true;
    return local;
  }

  @override
  Future<void> deleteCustomFont(String id) async {
    deleted.add(id);
    present = false;
  }

  @override
  Future<File> downloadFont(
    ReaderFontSpec spec, {
    void Function(double?, int, int?)? onProgress,
    FontCancelToken? cancel,
  }) async => throw const HttpException('HTTP 503 [mirror-2]');
}

Finder _key(String name) => find.byKey(ValueKey(name));

Future<void> _tap(WidgetTester t, String name) async {
  await t.ensureVisible(_key(name));
  await t.pumpAndSettle();
  await t.tap(_key(name));
  await t.pumpAndSettle();
}

Widget _picker(_Fonts fonts, List<String> selections, {String? path}) {
  var selected = fonts.present ? _Fonts.local.id : 'serif';
  return MaterialApp(home: Scaffold(body: SingleChildScrollView(
    child: StatefulBuilder(builder: (_, update) => FontPickerSection(
      selectedId: selected,
      manager: fonts,
      onPickFontFile: () async => path == null ? null : File(path),
      onSelected: (id) {
        selections.add(id);
        update(() => selected = id);
      },
    )),
  )));
}

Widget _ambient({bool fullscreen = true, bool chromeVisible = false, int? level = 48, String time = '09:41'}) =>
    MaterialApp(home: Scaffold(body: ReaderAmbient(
      top: '章名',
      bottom: '37%',
      color: Colors.grey,
      fullscreen: fullscreen,
      chromeVisible: chromeVisible,
      timeText: time,
      batteryLevel: level,
      batteryCharging: true,
    )));

void main() {
  testWidgets('全屏显示时间、居中进度、充电电量及顶部留白', (t) async {
    await t.pumpWidget(_ambient());
    expect(_key('ambient_time'), findsOneWidget);
    expect(find.text('09:41'), findsOneWidget);
    expect(_key('ambient_battery'), findsOneWidget);
    expect(find.text('48%'), findsOneWidget);
    expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);
    expect(t.getCenter(find.text('37%')).dx, closeTo(t.getCenter(find.byType(ReaderAmbient)).dx, .1));
    expect(t.getTopLeft(find.text('章名')).dy, 10);
  });

  testWidgets('未知电量和空时间隐藏，零电量保留', (t) async {
    await t.pumpWidget(_ambient(level: null, time: ''));
    expect(_key('ambient_time'), findsNothing);
    expect(_key('ambient_battery'), findsNothing);
    expect(find.byIcon(Icons.bolt_rounded), findsNothing);
    expect(find.text('37%'), findsOneWidget);
    await t.pumpWidget(_ambient(level: 0));
    expect(find.text('0%'), findsOneWidget);
  });

  testWidgets('非全屏只显示章名和进度', (t) async {
    await t.pumpWidget(_ambient(fullscreen: false));
    expect(find.text('章名'), findsOneWidget);
    expect(find.text('37%'), findsOneWidget);
    expect(_key('ambient_time'), findsNothing);
    expect(_key('ambient_battery'), findsNothing);
  });

  testWidgets('呼出操作层时电池平滑左移避让右下菜单钮，不重叠', (t) async {
    await t.pumpWidget(_ambient(chromeVisible: false));
    final quietRight = t.getTopRight(_key('ambient_battery')).dx;
    await t.pumpWidget(_ambient(chromeVisible: true));
    await t.pumpAndSettle();
    final chromeRight = t.getTopRight(_key('ambient_battery')).dx;
    expect(chromeRight, lessThan(quietRight - 30));
  });

  testWidgets('设置面板去掉全屏开关，字体区默认手风琴收起并可展开', (t) async {
    final changes = <ReaderStyle>[];
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('打开'))));
    final sheet = showStyleSheet(t.element(find.text('打开')), const ReaderStyle(quickHighlight: true),
        changes.add, fontManager: _Fonts());
    await t.pumpAndSettle();
    expect(_key('reader_fullscreen'), findsNothing);
    expect(_key('font_accordion_header'), findsOneWidget);
    expect(_key('font_import_custom'), findsNothing);
    await _tap(t, 'font_accordion_header');
    expect(_key('font_import_custom'), findsOneWidget);
    Navigator.of(t.element(_key('font_accordion_header'))).pop();
    await t.pumpAndSettle();
    await sheet;
  });

  testWidgets('导入本地字体后刷新并选中', (t) async {
    final fonts = _Fonts();
    final selections = <String>[];
    await t.pumpWidget(_picker(fonts, selections, path: 'test/fixtures/sample.otf'));
    await _tap(t, 'font_import_custom');
    expect(fonts.imported, ['test/fixtures/sample.otf']);
    expect(selections, [_Fonts.local.id]);
    expect(find.text('本地字体'), findsOneWidget);
    expect(find.descendant(of: _key('font_card_custom-test'), matching: find.byIcon(Icons.check_circle_rounded)),
        findsOneWidget);
  });

  testWidgets('非法文件保留导入错误原话', (t) async {
    final selections = <String>[];
    await t.pumpWidget(_picker(_Fonts(), selections, path: 'test/fixtures/bad.txt'));
    await _tap(t, 'font_import_custom');
    expect(find.textContaining('导入字体失败：FormatException: 扩展名无效 · bad.txt [E42]'), findsOneWidget);
    expect(_key('font_error_import_local'), findsNothing);
    expect(selections, isEmpty);
  });

  testWidgets('删除确认四秒复原，再次两步删除回落 serif', (t) async {
    final fonts = _Fonts()..present = true;
    final selections = <String>[];
    await t.pumpWidget(_picker(fonts, selections));
    await t.pumpAndSettle();
    const button = 'font_delete_custom-test';
    await _tap(t, button);
    expect(find.text('确认删除'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('确认删除'), findsNothing);
    await _tap(t, button);
    expect(fonts.deleted, isEmpty);
    expect(selections, isEmpty);
    await _tap(t, button);
    expect(fonts.deleted, [_Fonts.local.id]);
    expect(selections, ['serif']);
    expect(_key('font_card_custom-test'), findsNothing);
  });

  testWidgets('下载报错后可直接改用本地字体', (t) async {
    final selections = <String>[];
    await t.pumpWidget(_picker(_Fonts(), selections, path: 'test/fixtures/sample.woff2'));
    await _tap(t, 'font_download_lxgw-wenkai');
    expect(find.textContaining('HTTP 503 [mirror-2]'), findsOneWidget);
    await _tap(t, 'font_error_import_local');
    expect(selections, [_Fonts.local.id]);
    expect(_key('font_download_error'), findsNothing);
  });
}
