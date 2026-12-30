import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../contracts/models.dart';
import '../design/fx.dart';
import '../contracts/reader_bridge.dart';
import '../contracts/repositories.dart';
import '../contracts/services.dart';
import 'reader_chrome.dart';
import 'page_curl.dart';
import 'reader_engine.dart';
import 'reader_fonts.dart';
import 'reader_sheets.dart';
import 'selection_settle.dart';
import 'volume_keys.dart';
import '../ui/widgets/shujian_toast.dart';
import '../l10n/l10n.dart';
import 'reader_l10n.dart';

/// 阅读页（主控）。照 Apple Books 实测（docs/design/阅读页-照苹果图书.md）：
/// 安静时只有一行小字和百分比；轻点中间呼出右上 ✕ 和右下菜单钮；左右点击或横滑翻页；
/// 选字先出文字菜单，点「高亮标记」用上次的颜色画上并换成色点菜单。
class ReaderPage extends StatefulWidget {
  final String bookId;
  final String? initialCfi; // 「回到原文」用
  final String? highlightId; // 跳过去后闪烁这条
  const ReaderPage({super.key, required this.bookId, this.initialCfi, this.highlightId});

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

const kReaderStyleKey = 'reader.style';
const kLastColorKey = 'reader.lastColor';

enum _MenuMode { highlight, palette }

class _ReaderPageState extends State<ReaderPage> {
  late AppServices s;
  ReaderEngine? engine;
  Book? book;
  ReaderStyle style = const ReaderStyle();
  HighlightColor lastColor = HighlightColor.yellow;
  final highlights = <String, Highlight>{}; // cfiRange -> Highlight（含 hidden）
  List<Bookmark> bookmarks = [];
  List<TocItem> toc = [];
  bool fixedLayout = false;
  final _curl = GlobalKey<PageCurlLayerState>();
  final _finger = _FingerTrack();
  bool opened = false;

  String cfi = '';
  double fraction = 0;
  String tocLabel = '';
  int? chapterPagesLeft;

  bool chrome = false;
  bool menuOpen = false;
  bool lineGuideMenuOpen = false;
  LineGuide _lastLineGuide = LineGuide.mid;
  bool _fontPreviewDirty = false;
  SelectionInfo? selection;
  ({Highlight h, Rect rect, bool hasNote, _MenuMode mode})? tapped;
  String? error; // 原样显示引擎/数据层错误
  bool _fontSizeIgnoredShown = false;
  String? hint;
  double _guideDim = 0; // 导读遮罩此刻在书页上压暗多少（引擎报来）；状态栏那条照同一值压暗
  Timer? _saveTimer;
  Timer? _hintTimer;
  Timer? _statusTimer;
  Timer? _chromeIdleTimer;
  String? _timeText;
  int? _batteryLevel;
  bool _batteryCharging = false;
  bool _immersiveActive = false;
  bool _sheetOpen = false;
  StreamSubscription<EngineMessage>? _sub;
  bool _started = false;

  static const _deviceChannel = MethodChannel('shujian/device');
  static const _chromeIdleDuration = Duration(seconds: 10);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    s = AppScope.of(context);
    _start();
  }

  Future<void> _start() async {
    try {
      final b = await s.library.book(widget.bookId);
      if (b == null) throw DataException('openBook', '找不到这本书（id=${widget.bookId}），可能已被删除');
      final raw = await s.settings.get(kReaderStyleKey);
      if (raw != null) style = ReaderStyle.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (style.lineGuide.enabled) _lastLineGuide = style.lineGuide;
      final lc = await s.settings.get(kLastColorKey);
      if (lc != null) lastColor = HighlightColor.values.firstWhere((c) => c.name == lc, orElse: () => lastColor);
      final hs = await s.annotations.highlights(b.id);
      final bms = await s.annotations.bookmarks(b.id);
      final e = await ReaderEngine.create(background: style.background);
      if (!mounted) return e.dispose();
      setState(() {
        book = b;
        engine = e;
        bookmarks = bms;
        for (final h in hs) {
          highlights[h.cfiRange] = h;
        }
      });
      await _checkWebView(e);
      _sub = e.events.listen(_onEvent);
      await e.ready;
      final styleJson = await _stylePayload(style, engineOverride: e);
      await e.send(ReaderCommand.open, {
        'url': e.server.registerFile(b.readerFilePath),
        'lastCfi': widget.initialCfi ?? b.progressCfi,
        'annotations': [for (final h in hs) if (!h.hidden) _annotationJson(h)],
        'style': styleJson,
        // 封面陈列用书库里的书名/作者（用户看到、能改的那个），不靠文件元数据
        'title': b.title,
        'author': b.author,
      });
      await _syncVolumeKeys();
      await _startAmbientAndImmersive();
      SelectionSettle.attach(onSettled: _onSelectionSettled, onDragging: _onHandleDragging);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> _checkWebView(ReaderEngine e) async {
    final ua = await e.controller.getUserAgent() ?? '';
    final m = RegExp(r'Chrome/(\d+)').firstMatch(ua);
    final v = m == null ? null : int.tryParse(m.group(1)!);
    if (v != null && v < kEngineMinChromium) {
      setState(() => error = context.l.webViewTooOld(v, kEngineMinChromium));
    }
  }

  Map<String, Object> _annotationJson(Highlight h) =>
      {'value': h.cfiRange, 'color': h.color.name, 'style': h.style.name};

  void _onEvent(EngineMessage m) {
    if (kDebugMode && m.type != ReaderEvent.relocate) debugPrint('READER ${m.type} ${m.data}');
    final d = m.data;
    switch (m.type) {
      case ReaderEvent.opened:
        setState(() {
          opened = true;
          fixedLayout = d['fixedLayout'] == true;
          toc = TocItem.parseList(d['toc']);
        });
        final target = widget.initialCfi;
        if (target != null) {
          final hid = widget.highlightId;
          Future.delayed(const Duration(milliseconds: 450), () {
            final value = hid == null ? target : (_byId(hid)?.cfiRange ?? target);
            engine?.send(ReaderCommand.flash, {'value': value});
          });
        }
      case ReaderEvent.relocate:
        final next = d['cfi'] as String? ?? '';
        final pageChanged = cfi.isNotEmpty && next != cfi;
        setState(() {
          // 引擎在原地也会发 relocate（点按、重排后）；只有位置真的变了才算翻页、收起划线菜单
          if (next != cfi) tapped = null;
          cfi = next;
          fraction = (d['fraction'] as num?)?.toDouble() ?? 0;
          tocLabel = d['tocLabel'] as String? ?? '';
          chapterPagesLeft = (d['chapterPagesLeft'] as num?)?.toInt();
        });
        // 翻页（含横滑、仿真翻页）后立刻收起操作层并重新隐藏顶部状态栏
        if (pageChanged && chrome) _setChrome(false);
        _saveTimer?.cancel();
        _saveTimer = Timer(const Duration(milliseconds: 800), _saveProgress);
      case ReaderEvent.selection:
        setState(() {
          tapped = null;
          chrome = false;
          menuOpen = false;
          lineGuideMenuOpen = false;
          selection = SelectionInfo(
            d['cfiRange'] as String,
            d['text'] as String,
            _rect(d['rect'] as Map?),
            merge: HighlightMergePlan.fromJson(d['merge']),
          );
        });
        _syncImmersiveForChrome();
        _armQuickHighlight();
      case ReaderEvent.selectionEdgeHold:
        HapticFeedback.selectionClick();
        _showHint(context.l.readerSelEdgeHint);
      case ReaderEvent.selectionCrossedPage:
        if (hint == context.l.readerSelEdgeHint) setState(() => hint = null);
      case ReaderEvent.selectionCleared:
        _quickTimer?.cancel();
        _handleDragging = false; // 选区没了，拖把手必然结束（防止没等到 settled 时标记卡住）
        setState(() => selection = null);
      case ReaderEvent.annotationTap:
        final h = highlights[d['cfiRange']];
        if (h != null) _showHighlightMenu(h, _rect(d['rect'] as Map?));
      case ReaderEvent.lineGuideDim:
        final o = (d['opacity'] as num?)?.toDouble() ?? 0;
        if (o != _guideDim) setState(() => _guideDim = o);
      case ReaderEvent.lineGuideTurn:
        _turnPage((d['dir'] as num?)?.toInt() ?? 1);
      case ReaderEvent.tap:
        if (selection != null || tapped != null || menuOpen || lineGuideMenuOpen) {
          _dismissMenus();
          return;
        }
        // 逐行导读开启时：点按下半移行向下、上半移行向上（中间窄带仍可呼出上下栏）；
        // 仿真模式下同样如此（横向滑动依然走卷页，点按则专心移行）。
        if (style.lineGuide.enabled) {
          final y = (d['y'] as num?)?.toDouble() ?? .5;
          if (d['zone'] == 'center' && y >= .43 && y <= .57) {
            _setChrome(!chrome);
          } else {
            if (chrome) _setChrome(false);
            engine?.send(ReaderCommand.lineGuideStep, {'delta': y > .5 ? 1 : -1});
          }
          return;
        }
        // 点击上下：上 38% 回上一屏，下 38% 到下一屏，中间呼出菜单
        if (style.pageTurn == PageTurn.tapScroll) {
          final y = (d['y'] as num?)?.toDouble() ?? .5;
          if (y < .38) {
            if (chrome) _setChrome(false);
            engine?.send(ReaderCommand.prev);
          } else if (y > .62) {
            if (chrome) _setChrome(false);
            engine?.send(ReaderCommand.next);
          } else {
            _setChrome(!chrome);
          }
          return;
        }
        switch (d['zone']) {
          case 'left':
            _turnPage(-1);
          case 'right':
            _turnPage(1);
          default:
            _setChrome(!chrome);
        }
      case ReaderEvent.curl:
        final c = _curl.currentState;
        if (c == null) return;
        final x = (d['x'] as num).toDouble();
        switch (d['phase']) {
          case 'start':
            if (selection != null || tapped != null || menuOpen || lineGuideMenuOpen) _dismissMenus();
            // 从手指按下的位置算（不是从判定成横滑的那一刻），书页一开始就跟手，不会先歪一下
            c.begin((d['dir'] as num).toInt(), x: ((d['x0'] ?? x) as num).toDouble(), y0: (d['y0'] as num).toDouble());
            // start 是从网页异步传过来的：快速一甩时手指可能已经抬起，Listener 的松手早就过去了。
            // 这时立刻按最后的位置和速度收尾，不然书页会停在半路等一个永远不来的松手
            if (!_finger.down) c.end(_finger.x, _finger.vx);
        }
      case ReaderEvent.pageText:
        if (d['hasText'] == false) _showHint(context.l.pageIsImage);
      case ReaderEvent.fontSizeIgnored:
        final rules = [for (final r in (d['rules'] as List? ?? const [])) '$r'];
        s.diagnostics.record(DiagLevel.warning, 'reader', '字号设置未生效：设为 ${d['fontSize']}px，${d['ratio']}% 的正文没变（章节 ${d['section']}）；书里写死字号的样式：${rules.isEmpty ? '没找到' : rules.join('；')}');
        // 每次开书只报一次：用户关掉后再拖滑杆不反复弹
        if (_fontSizeIgnoredShown) return;
        _fontSizeIgnoredShown = true;
        setState(() => error = rules.isEmpty ? context.l.fontSizeIgnoredUnknown : context.l.fontSizeIgnoredRule(rules.first));
      case ReaderEvent.warn:
        s.diagnostics.record(DiagLevel.warning, 'reader', '[${d['stage']}] ${d['message']}');
      case ReaderEvent.error:
        final stage = d['stage'], msg = d['message'];
        // 诊断里附上系统 WebView 内核版本：老 WebView 缺新函数是这类报错的常见根因（12-19 华为）
        final webview = d['webview'] == null ? '' : ' · WebView ${d['webview']}';
        s.diagnostics.record(DiagLevel.error, 'reader', '${context.l.engineError(stage, msg)}$webview', stack: d['stack'] == null ? null : StackTrace.fromString('${d['stack']}'));
        // 回原文闪烁只是点缀，失败不影响读书：原话进诊断日志（设置里能看到），不在读书页上弹一大段英文
        if (stage == 'flash') return;
        setState(() => error = context.l.engineError(stage, msg));
    }
  }

  Highlight? _byId(String id) {
    for (final h in highlights.values) {
      if (h.id == id) return h;
    }
    return null;
  }

  Rect _rect(Map? r) {
    if (r == null) return Rect.zero;
    final top = MediaQuery.viewPaddingOf(context).top;
    double n(String k) => (r[k] as num?)?.toDouble() ?? 0;
    return Rect.fromLTWH(n('x'), n('y') + top, n('w'), n('h'));
  }

  void _showHint(String text) {
    if (hint == text) return;
    setState(() => hint = text);
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => hint = null);
    });
  }

  Future<void> _saveProgress() async {
    final b = book;
    if (b == null || cfi.isEmpty) return;
    try {
      await s.library.saveProgress(b.id, cfi, fraction, chapter: tocLabel.isEmpty ? null : tocLabel);
    } catch (e) {
      if (mounted) setState(() => error = context.l.saveProgressFailed(e));
    }
  }

  // ---------- 选中即高亮 ----------
  // 什么时候算「选完了」：手指全抬起、且选区停稳一会儿。网页的选区事件在选区停 350ms 后就发，
  // 手指可能还按着在拖（停顿一下再拖），所以只认「松手之后」；再按下就取消，松手重新计时。
  Timer? _quickTimer;
  bool _quickBusy = false;

  // 拖选区把手：把手是独立弹窗，Flutter 收不到它的触点（_finger 不知道），只能靠原生的工具条信号
  bool _handleDragging = false;
  void _onHandleDragging() {
    _handleDragging = true;
    _quickTimer?.cancel();
  }

  void _onSelectionSettled() {
    _handleDragging = false;
    engine?.send(ReaderCommand.settleSelection);
    _armQuickHighlight();
  }

  void _armQuickHighlight() {
    _quickTimer?.cancel();
    if (!style.quickHighlight || selection == null || _finger.down || _handleDragging || _quickBusy) return;
    _quickTimer = Timer(const Duration(milliseconds: 450), _quickHighlight);
  }

  Future<void> _quickHighlight() async {
    final sel = selection;
    if (sel == null || _finger.down || _handleDragging || _quickBusy || !mounted) return;
    _quickBusy = true;
    try {
      final r = await _createHighlight();
      // 紧接着弹出这条划线的菜单：换色、写笔记、拷贝都在，划错了点「删除」（书摘一起删，可撤销）
      if (r != null) await _showHighlightMenu(r.$1, sel.rect);
    } finally {
      _quickBusy = false;
    }
  }

  /// 翻一页：点两侧和音量键共用。翻页立刻收起操作层并重新隐藏顶部状态栏。
  void _turnPage(int dir) {
    if (chrome) _setChrome(false);
    if (style.pageTurn == PageTurn.curl) {
      _curl.currentState?.auto(dir);
    } else {
      engine?.send(dir > 0 ? ReaderCommand.next : ReaderCommand.prev);
    }
  }

  void _onVolumeKey(int dir) {
    // 阅读页上面压着别的页面（如从这里打开的笔记）时不翻
    if (!mounted || engine == null || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (selection != null || tapped != null || menuOpen || lineGuideMenuOpen) {
      _dismissMenus();
      return;
    }
    // 逐行导读开着时，音量键跟轻点一样一行一行走（走出页末由引擎发 lineGuideTurn 翻页）
    if (style.lineGuide.enabled) {
      engine?.send(ReaderCommand.lineGuideStep, {'delta': dir});
      return;
    }
    _turnPage(dir);
  }

  bool _volumeAttached = false;
  Future<void> _syncVolumeKeys() async {
    final want = style.volumeKeys;
    if (want == _volumeAttached) return;
    _volumeAttached = want;
    try {
      want ? await VolumeKeys.attach(_onVolumeKey) : await VolumeKeys.detach();
    } catch (err, st) {
      s.diagnostics.record(DiagLevel.error, 'volume_keys', want ? '打开音量键翻页失败' : '关闭音量键翻页失败', error: err, stack: st);
    }
  }

  void _dismissMenus() {
    setState(() {
      selection = null;
      tapped = null;
      menuOpen = false;
      lineGuideMenuOpen = false;
    });
    _scheduleChromeIdle();
    engine?.send(ReaderCommand.clearSelection);
  }

  bool get _isDark => isReaderPaperDark(style.background);

  Future<Map<String, Object?>> _stylePayload(ReaderStyle ns, {ReaderEngine? engineOverride}) async {
    final json = Map<String, Object?>.of(ns.toJson());
    // 字体三项每次都要带上（不用下载字体时明确为 null）：引擎按 {...旧, ...新} 合并样式，
    // 省略这几个键，切回系统字体后旧字体地址还留在合并结果里，书页一直是旧字体（主控 12-14 真机）
    json['fontUrl'] = null;
    json['fontCssFamily'] = null;
    json['fontFallback'] = null;
    final spec = await FontManager.instance.fontById(ns.fontFamily);
    final eng = engineOverride ?? engine;
    if (spec != null && !spec.builtin && eng != null) {
      final file = await FontManager.instance.installedFile(spec.id);
      if (file != null) {
        json['fontUrl'] = eng.registerFont(spec.id, file.path);
        json['fontCssFamily'] = spec.cssFamily;
        json['fontFallback'] = spec.fallbackFamily;
      }
    }
    return json;
  }

  Future<void> _showHighlightMenu(Highlight h, Rect rect, {_MenuMode mode = _MenuMode.highlight}) async {
    bool hasNote = false;
    try {
      hasNote = (await s.annotations.noteForHighlight(h.id))?.body.trim().isNotEmpty ?? false;
    } catch (e) {
      // 读不到笔记不影响划线菜单本身；把原因亮出来，不吞
      if (mounted) setState(() => error = context.l.loadNotesFailedWith(e));
    }
    if (!mounted) return;
    setState(() {
      chrome = false;
      menuOpen = false;
      tapped = (h: h, rect: rect, hasNote: hasNote, mode: mode);
    });
    _syncImmersiveForChrome();
  }

  // ---------- 划线 ----------
  Future<(Highlight, Note)?> _createHighlight() async {
    final sel = selection;
    final b = book;
    if (sel == null || b == null) return null;
    final plan = sel.merge;
    final absorbed = [for (final c in plan?.absorbed ?? const <String>[]) ?highlights[c]];
    if (plan != null && absorbed.isNotEmpty) return _mergeInto(plan, absorbed);
    try {
      final r = await s.annotations.createHighlight(
        bookId: b.id,
        cfiRange: sel.cfiRange,
        text: sel.text,
        color: lastColor,
        style: HighlightStyle.highlight,
        chapter: tocLabel,
        fraction: fraction,
      );
      highlights[r.$1.cfiRange] = r.$1;
      await engine?.send(ReaderCommand.addAnnotation, _annotationJson(r.$1));
      setState(() => selection = null);
      await engine?.send(ReaderCommand.clearSelection);
      return r;
    } catch (e) {
      setState(() => error = context.l.highlightFailed(e));
      return null;
    }
  }

  /// 新选区和已有划线重叠：不另建，把它们并成一条（留最早划的那条：颜色、笔记都跟它走，其余的笔记接在后面）。
  Future<(Highlight, Note)?> _mergeInto(HighlightMergePlan plan, List<Highlight> absorbed) async {
    absorbed.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final keep = absorbed.first;
    try {
      final (h, note, token) = await s.annotations.mergeHighlights(
        keepId: keep.id,
        absorbIds: [for (final a in absorbed.skip(1)) a.id],
        cfiRange: plan.cfiRange,
        text: plan.text,
        fraction: keep.fraction < fraction ? keep.fraction : fraction,
      );
      for (final a in absorbed) {
        highlights.remove(a.cfiRange);
        await engine?.send(ReaderCommand.removeAnnotation, {'value': a.cfiRange});
      }
      highlights[h.cfiRange] = h;
      await engine?.send(ReaderCommand.addAnnotation, _annotationJson(h));
      if (mounted) setState(() => selection = null);
      await engine?.send(ReaderCommand.clearSelection);
      if (mounted) {
        ShujianToast.show(context, message: context.l.undoMessage(token), actionLabel: context.l.undo, onAction: () async {
          await token.undo();
          highlights.remove(h.cfiRange);
          await engine?.send(ReaderCommand.removeAnnotation, {'value': h.cfiRange});
          for (final a in absorbed) {
            final back = await s.annotations.highlight(a.id);
            if (back == null || back.hidden) continue;
            highlights[back.cfiRange] = back;
            await engine?.send(ReaderCommand.addAnnotation, _annotationJson(back));
          }
        });
      }
      return (h, note);
    } catch (e) {
      if (mounted) setState(() => error = context.l.highlightFailed(e));
      return null;
    }
  }

  Future<void> _restyle(Highlight h, {HighlightColor? color, HighlightStyle? hs}) async {
    try {
      await s.annotations.updateHighlightStyle(h.id, color: color, style: hs);
      final nh = (await s.annotations.highlight(h.id))!;
      highlights[nh.cfiRange] = nh;
      await engine?.send(ReaderCommand.addAnnotation, _annotationJson(nh));
      if (color != null) {
        lastColor = color;
        await s.settings.set(kLastColorKey, color.name);
      }
      final t = tapped;
      if (t != null && mounted) setState(() => tapped = (h: nh, rect: t.rect, hasNote: t.hasNote, mode: t.mode));
    } catch (e) {
      setState(() => error = context.l.recolorFailed(e));
    }
  }

  Future<void> _openNoteSheet(Highlight h, [Note? note]) async {
    try {
      note ??= await s.annotations.noteForHighlight(h.id);
      if (note == null) throw DataException('noteForHighlight', '这条划线没有对应的书摘便签');
      if (!mounted) return;
      setState(() => tapped = null);
      await showExcerptNoteSheet(context, s, h, note, book?.title ?? '', dark: _isDark);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  /// 删划线（P-30）：有笔记时让人选「一起删」或「只去掉书里的划线」；都能撤销。
  Future<void> _delete(Highlight h, {required bool keepNote}) async {
    setState(() => tapped = null);
    try {
      await engine?.send(ReaderCommand.removeAnnotation, {'value': h.cfiRange});
      if (keepNote) {
        await s.annotations.hideHighlight(h.id);
        highlights[h.cfiRange] = (await s.annotations.highlight(h.id))!;
        // 提示条用全家共用的 ShujianToast：阅读页原来单写了一个 SnackBar 版，新版 Flutter 带按钮的 SnackBar 默认常驻，
        // 「已删除 · 撤销」一直挂着盖住菜单（主控 12-14 真机）。两套实现就会有两种行为，合成一套。
        if (mounted) ShujianToast.show(context, message: context.l.highlightRemovedNoteKept);
        return;
      }
      final token = await s.annotations.deleteHighlight(h.id);
      highlights.remove(h.cfiRange);
      if (!mounted) return;
      ShujianToast.show(context, message: context.l.undoMessage(token), actionLabel: context.l.undo, onAction: () async {
        await token.undo();
        final back = await s.annotations.highlight(h.id);
        if (back == null) return;
        highlights[back.cfiRange] = back;
        await engine?.send(ReaderCommand.addAnnotation, _annotationJson(back));
      });
    } catch (e) {
      if (mounted) setState(() => error = context.l.deleteFailed(e));
    }
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    _dismissMenus();
    _showHint(context.l.copied);
  }

  // ---------- 书签 ----------
  Bookmark? get _currentBookmark {
    for (final b in bookmarks) {
      if (b.cfi == cfi) return b;
    }
    return null;
  }

  Future<void> _toggleBookmark() async {
    final b = book;
    if (b == null || cfi.isEmpty) return;
    try {
      final cur = _currentBookmark;
      if (cur != null) {
        await s.annotations.deleteBookmark(cur.id);
      } else {
        await s.annotations.addBookmark(bookId: b.id, cfi: cfi, fraction: fraction, label: tocLabel);
      }
      final list = await s.annotations.bookmarks(b.id);
      setState(() => bookmarks = list);
      _showHint(cur != null ? context.l.bookmarkRemoved : context.l.bookmarkAdded);
    } catch (e) {
      setState(() => error = context.l.bookmarkFailed(e));
    }
  }

  // ---------- 面板 ----------
  Future<void> _go(String? target) async {
    if (target == null) return;
    _setChrome(false);
    await engine?.send(ReaderCommand.goTo, {'target': target});
  }

  Future<void> _openToc() async {
    final b = book;
    if (b == null) return;
    setState(() => menuOpen = false);
    _sheetOpen = true;
    _chromeIdleTimer?.cancel();
    final target = await showTocSheet(context, book: b, toc: toc, current: tocLabel, dark: _isDark);
    _sheetOpen = false;
    await _go(target);
    _scheduleChromeIdle();
  }

  Future<void> _openAnnotations() async {
    final b = book;
    if (b == null) return;
    setState(() => menuOpen = false);
    _sheetOpen = true;
    _chromeIdleTimer?.cancel();
    final target = await showAnnotationsSheet(
      context,
      s,
      book: b,
      bookmarks: bookmarks,
      highlights: highlights.values.toList(),
      dark: _isDark,
    );
    _sheetOpen = false;
    final list = await s.annotations.bookmarks(b.id);
    if (mounted) setState(() => bookmarks = list);
    await _go(target);
    _scheduleChromeIdle();
  }

  void _previewFontSize(double size) {
    _fontPreviewDirty = true;
    setState(() => style = style.copyWith(fontSize: size));
    engine?.send(ReaderCommand.previewFontSize, {'fontSize': size});
  }

  /// 默认沉浸全屏：进入阅读页隐藏顶部状态栏并启动页脚时间/电量刷新；
  /// 呼出操作层（chrome=true）时恢复顶部状态栏，10 秒无交互或翻页即自动渐隐。
  Future<void> _startAmbientAndImmersive() async {
    await _syncImmersiveForChrome();
    _statusTimer?.cancel();
    unawaited(_refreshAmbientStatus());
    _statusTimer = Timer.periodic(const Duration(seconds: 30), (_) => _refreshAmbientStatus());
  }

  void _setChrome(bool next) {
    if (chrome == next) {
      if (next) _scheduleChromeIdle();
      return;
    }
    setState(() => chrome = next);
    unawaited(_syncImmersiveForChrome());
  }

  Future<void> _syncImmersiveForChrome() async {
    final wantImmersive = !chrome;
    if (wantImmersive != _immersiveActive) {
      _immersiveActive = wantImmersive;
      try {
        await SystemChrome.setEnabledSystemUIMode(
          wantImmersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        );
      } catch (_) {}
    }
    _scheduleChromeIdle();
  }

  void _scheduleChromeIdle() {
    _chromeIdleTimer?.cancel();
    _chromeIdleTimer = null;
    if (!chrome || menuOpen || lineGuideMenuOpen || _sheetOpen || selection != null || tapped != null) return;
    _chromeIdleTimer = Timer(_chromeIdleDuration, () {
      if (mounted && chrome && !menuOpen && !lineGuideMenuOpen && !_sheetOpen) {
        _setChrome(false);
      }
    });
  }

  Future<void> _refreshAmbientStatus() async {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    int? level;
    bool charging = false;
    try {
      final map = await _deviceChannel.invokeMapMethod<String, dynamic>('battery');
      final raw = map?['level'];
      if (raw is int && raw >= 0 && raw <= 100) level = raw;
      charging = map?['charging'] == true;
    } catch (_) {
      level = null;
    }
    if (!mounted) return;
    setState(() {
      _timeText = '$hh:$mm';
      _batteryLevel = level;
      _batteryCharging = charging;
    });
  }

  Future<void> _setStyle(ReaderStyle ns) async {
    _fontPreviewDirty = false;
    if (ns.lineGuide.enabled) _lastLineGuide = ns.lineGuide;
    setState(() => style = ns);
    unawaited(_syncVolumeKeys());
    final payload = await _stylePayload(ns);
    await engine?.send(ReaderCommand.setStyle, payload);
    try {
      await s.settings.set(kReaderStyleKey, jsonEncode(ns.toJson()));
    } catch (e) {
      if (mounted) setState(() => error = context.l.saveStyleFailed(e));
    }
  }

  void _toggleLineGuide() {
    final next = style.lineGuide.enabled ? LineGuide.off : _lastLineGuide;
    setState(() {
      menuOpen = false;
      lineGuideMenuOpen = false;
      if (next.enabled) chrome = false;
    });
    unawaited(_syncImmersiveForChrome());
    _setStyle(style.copyWith(lineGuide: next));
  }

  void _selectLineGuide(LineGuide next) {
    setState(() => lineGuideMenuOpen = false);
    _scheduleChromeIdle();
    _setStyle(style.copyWith(lineGuide: next));
  }

  Future<void> _openStyle() async {
    setState(() => menuOpen = false);
    _sheetOpen = true;
    _chromeIdleTimer?.cancel();
    await showStyleSheet(context, style, _setStyle, onPreviewFontSize: _previewFontSize);
    _sheetOpen = false;
    if (_fontPreviewDirty && mounted) {
      await _setStyle(style);
    }
    _scheduleChromeIdle();
  }

  Future<void> _openSearch([String? initial]) async {
    final e = engine;
    if (e == null) return;
    setState(() => menuOpen = false);
    if (fixedLayout) {
      _showHint(context.l.searchUnsupportedFixed);
      return;
    }
    _dismissMenus();
    _sheetOpen = true;
    _chromeIdleTimer?.cancel();
    final target = await showSearchSheet(context, e, initial: initial, dark: _isDark);
    _sheetOpen = false;
    if (target != null) {
      await _go(target);
    } else {
      await e.send(ReaderCommand.clearSearch);
      _scheduleChromeIdle();
    }
  }

  @override
  void dispose() {
    _quickTimer?.cancel();
    _statusTimer?.cancel();
    _chromeIdleTimer?.cancel();
    if (_immersiveActive) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge).catchError((_) {});
    }
    SelectionSettle.detach();
    if (_volumeAttached) {
      VolumeKeys.detach().catchError((Object err, StackTrace st) {
        s.diagnostics.record(DiagLevel.error, 'volume_keys', '关闭音量键翻页失败', error: err, stack: st);
      });
    }
    _saveTimer?.cancel();
    _hintTimer?.cancel();
    _saveProgress();
    _sub?.cancel();
    engine?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = engine;
    final bg = parseHex(style.background);
    final fg = parseHex(style.foreground);
    final dark = _isDark;
    // 用 viewPadding 固定顶部安全距：顶部状态栏显隐时不改变 WebView 高度，书页零跳动、零重排
    final top = MediaQuery.viewPaddingOf(context).top;
    final pct = '${(fraction * 100).floor()}%';
    final quietTop = book?.title ?? '';
    final left = chapterPagesLeft;
    final chromeTop = left == null
        ? tocLabel
        : left == 0
            ? context.l.lastPageOfChapter
            : context.l.pagesLeftInChapter(left);
    final t = tapped;
    return Theme(
      // 单色系：滑块、开关、进度条都是黑/白灰，不用 Material 默认紫（家族风格）；明暗只跟阅读纸色走
      data: readerThemeData(dark: dark),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: bg,
          body: Stack(children: [
            Positioned.fill(
              top: top,
              // 仿真翻页的移动 / 松手 / 取消由 Flutter 直接收（先于 WebView 拿到原始触点），不靠网页里的 touchend：
              // 翻到新章时旧 iframe 被换掉，网页那边的松手事件会丢，书页就卡在半路（作者 12-14：翻页卡在一半）
              child: e == null
                  ? const SizedBox()
                  : Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (ev) {
                        _finger.onDown(ev);
                        _quickTimer?.cancel();
                      },
                      onPointerMove: (ev) {
                        if (!_finger.onMove(ev)) return;
                        _curl.currentState?.drag(ev.localPosition.dx, ev.localPosition.dy);
                      },
                      onPointerUp: (ev) {
                        if (!_finger.onUp(ev)) return;
                        _curl.currentState?.end(_finger.x, _finger.vx);
                        _armQuickHighlight();
                      },
                      // 系统把触点收走（来电、手势导航等）：照松手处理，让书页按位置翻完或弹回，不冻住
                      onPointerCancel: (ev) {
                        if (!_finger.onUp(ev)) return;
                        _curl.currentState?.end(_finger.x, _finger.vx);
                      },
                      child: WebViewWidget(controller: e.controller),
                    ),
            ),
            // 逐行导读压暗时，书页外的状态栏那条一起压暗（网页里的遮罩盖不到这里）
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top,
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: Fx.quick,
                  color: Colors.black.withValues(alpha: _guideDim),
                ),
              ),
            ),
            // 仿真翻页的卷页层：紧贴在书页上面、在顶部小字和菜单下面
            if (e != null)
              Positioned.fill(
                top: top,
                child: PageCurlLayer(
                  key: _curl,
                  paper: bg,
                  capture: captureReaderPage,
                  turn: (dir) => e.send(dir > 0 ? ReaderCommand.next : ReaderCommand.prev),
                  onError: (err, st) => s.diagnostics.record(DiagLevel.warning, 'reader', '仿真翻页快照失败，改为直接翻页', error: err, stack: st),
                ),
              ),
            if (!opened && error == null) const Center(child: CircularProgressIndicator(strokeWidth: 2)),
            if (opened)
              ReaderAmbient(
                top: chrome ? chromeTop : quietTop,
                bottom: pct,
                color: fg.withValues(alpha: .45),
                fullscreen: true,
                chromeVisible: chrome,
                timeText: _timeText,
                batteryLevel: _batteryLevel,
                batteryCharging: _batteryCharging,
              ),
            ReaderChrome(
              visible: chrome,
              paper: bg,
              ink: fg,
              onClose: () => Navigator.of(context).maybePop(),
              onMenu: () {
                _chromeIdleTimer?.cancel();
                setState(() {
                  lineGuideMenuOpen = false;
                  menuOpen = true;
                });
              },
            ),
            if (opened && style.lineGuide.enabled)
              LineGuideCornerButton(
                paper: bg,
                ink: fg,
                onTap: () => setState(() {
                  menuOpen = false;
                  lineGuideMenuOpen = !lineGuideMenuOpen;
                }),
              ),
            if (lineGuideMenuOpen)
              LineGuideMenu(
                dark: dark,
                current: style.lineGuide,
                onSelect: _selectLineGuide,
                onDismiss: () => setState(() => lineGuideMenuOpen = false),
              ),
            if (menuOpen)
              ReaderMenu(
                dark: dark,
                fraction: fraction,
                annotationCount: bookmarks.length + highlights.values.where((h) => !h.hidden).length,
                bookmarked: _currentBookmark != null,
                onContents: _openToc,
                onAnnotations: _openAnnotations,
                onSearch: _openSearch,
                onStyle: _openStyle,
                pageTurn: style.pageTurn,
                lineGuide: style.lineGuide,
                onToggleFlow: () {
                  final next = PageTurn.values[(style.pageTurn.index + 1) % PageTurn.values.length];
                  _setStyle(style.copyWith(pageTurn: next));
                  _showHint(context.l.pageTurnMode(context.l.pageTurnLabel(next)));
                },
                onLineGuide: _toggleLineGuide,
                onBookmark: _toggleBookmark,
                onDismiss: () {
                  setState(() => menuOpen = false);
                  _scheduleChromeIdle();
                },
              ),
            // 选中即高亮时不弹选区菜单：松手就划线，随后弹的是划线菜单
            if (selection != null && !style.quickHighlight)
              SelectionMenu(
                anchor: selection!.rect,
                dark: dark,
                onHighlight: () async {
                  final rect = selection!.rect;
                  final r = await _createHighlight();
                  if (r != null) await _showHighlightMenu(r.$1, rect, mode: _MenuMode.palette);
                },
                onNote: () async {
                  final r = await _createHighlight();
                  if (r != null) await _openNoteSheet(r.$1, r.$2);
                },
                onCopy: () => _copy(selection!.text),
                onSearch: () => _openSearch(selection!.text),
              ),
            if (t != null && t.mode == _MenuMode.palette)
              PaletteMenu(
                anchor: t.rect,
                dark: dark,
                highlight: t.h,
                onColor: (c) => _restyle(t.h, color: c, hs: HighlightStyle.highlight),
                onUnderline: () => _restyle(t.h, hs: HighlightStyle.underline),
              ),
            if (t != null && t.mode == _MenuMode.highlight)
              HighlightMenu(
                key: ValueKey(t.h.id),
                anchor: t.rect,
                dark: dark,
                hasNote: t.hasNote,
                onPalette: () =>
                    setState(() => tapped = (h: t.h, rect: t.rect, hasNote: t.hasNote, mode: _MenuMode.palette)),
                onNote: () => _openNoteSheet(t.h),
                onRemove: (keepNote) => _delete(t.h, keepNote: keepNote),
                onCopy: () => _copy(t.h.text),
                onSearch: () => _openSearch(t.h.text),
              ),
            if (hint != null) ReaderHint(text: hint!),
            if (error != null) ReaderErrorBanner(message: error!, onClose: () => setState(() => error = null)),
          ]),
        ),
      ),
    );
  }
}

class SelectionInfo {
  final String cfiRange;
  final String text;
  final Rect rect;

  /// 和书上已有划线重叠时，引擎算好的并集；没有重叠为 null。
  final HighlightMergePlan? merge;
  const SelectionInfo(this.cfiRange, this.text, this.rect, {this.merge});
}

/// 引擎给的划线合并方案：并集的位置、原文，以及被并进来的划线（按它们的 cfiRange 认）。
class HighlightMergePlan {
  final String cfiRange;
  final String text;
  final List<String> absorbed;
  const HighlightMergePlan(this.cfiRange, this.text, this.absorbed);

  static HighlightMergePlan? fromJson(Object? json) {
    if (json is! Map) return null;
    final list = json['absorbed'];
    if (list is! List || list.isEmpty) return null;
    return HighlightMergePlan(json['cfiRange'] as String, json['text'] as String, [for (final c in list) c as String]);
  }
}

class TocItem {
  final String label;
  final String href;
  final int depth;
  const TocItem(this.label, this.href, this.depth);

  static List<TocItem> parseList(Object? raw, [int depth = 0]) {
    final out = <TocItem>[];
    if (raw is! List) return out;
    for (final i in raw) {
      if (i is! Map) continue;
      out.add(TocItem(i['label']?.toString() ?? '', i['href']?.toString() ?? '', depth));
      out.addAll(parseList(i['subitems'], depth + 1));
    }
    return out;
  }
}

Color parseHex(String hex) => Color(int.parse('FF${hex.substring(1)}', radix: 16));

/// 跟踪书页上的第一根手指：位置和横向速度（逻辑像素 / 毫秒，与卷页层的 end 约定一致）。
class _FingerTrack {
  int? _id;
  bool down = false;
  double x = 0, vx = 0;
  Duration _t = Duration.zero;

  void onDown(PointerDownEvent e) {
    if (_id != null) return; // 第二根手指不算
    _id = e.pointer;
    down = true;
    x = e.localPosition.dx;
    vx = 0;
    _t = e.timeStamp;
  }

  /// 是这根手指就更新并返回 true。
  bool onMove(PointerEvent e) {
    if (e.pointer != _id) return false;
    final dt = (e.timeStamp - _t).inMicroseconds / 1000;
    if (dt > 0) vx = (e.localPosition.dx - x) / dt;
    x = e.localPosition.dx;
    _t = e.timeStamp;
    return true;
  }

  bool onUp(PointerEvent e) {
    if (e.pointer != _id) return false;
    if (e is PointerUpEvent) onMove(e);
    _id = null;
    down = false;
    return true;
  }
}
