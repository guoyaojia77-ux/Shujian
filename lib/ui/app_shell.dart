import 'dart:async';
import 'dart:collection';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../contracts/models.dart';
import '../contracts/services.dart';
import '../design/fx.dart';
import 'home/home_page.dart';
import 'home/update_ui.dart';
import 'library/library_page.dart';
import 'notes/notes_page.dart';
import 'search/search_page.dart';
import 'theme/tokens.dart';
import 'widgets/error_dialog.dart';
import 'widgets/floating_capsule_bar.dart';
import 'widgets/fluid_transition.dart';
import 'widgets/import_flow.dart';
import 'widgets/shujian_toast.dart';
import '../l10n/l10n.dart';

/// 书笺主界面壳组件（视觉语言 v2 + 流体切换动效）：
/// - 模块互切使用 [FluidPageTransitionStack]：旧页模糊（0→12）淡出微缩（0.98）、新页清晰淡入放大回 1.0，
///   时长 320ms 走 [Fx.fluid]；结束后立即撤除滤镜，开启减少动态效果时改走 120ms 纯淡入淡出；
/// - 手机（宽度 < 700）：底部毛玻璃三栏胶囊浮于页面层之上（不参与模糊），切到便签时胶囊与「＋」由同一控制器联动；
/// - iPad（宽度 ≥ 700）：顶部正中毛玻璃胶囊（主页 / 书库 / 便签 / 🔍）同样不参与模糊，走同一页面过渡；
/// - 进入/退出多选态时，导航胶囊通过 [FluidPresence] 平滑退场与回弹呈现。
class AppShell extends StatefulWidget {
  final int initialIndex;
  final BookFilePicker filePicker;

  const AppShell({
    super.key,
    this.initialIndex = 0,
    this.filePicker = defaultBookFilePicker,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// 底部三个标签（文字跟界面语言走，所以每次 build 时取）。
  List<NavTabItem> _tabs(BuildContext context) => [
    NavTabItem(
      label: context.l.tabHome,
      icon: Icons.auto_stories_outlined,
      activeIcon: Icons.auto_stories_rounded,
    ),
    NavTabItem(
      label: context.l.tabLibrary,
      icon: Icons.collections_bookmark_outlined,
      activeIcon: Icons.collections_bookmark_rounded,
    ),
    NavTabItem(
      label: context.l.tabNotes,
      icon: Icons.sticky_note_2_outlined,
      activeIcon: Icons.sticky_note_2_rounded,
    ),
  ];

  List<String> _tabletLabels(BuildContext context) => [context.l.tabHome, context.l.tabLibrary, context.l.tabNotes];
  static const _tabCount = 3;

  final GlobalKey<NotesPageState> _notesKey = GlobalKey<NotesPageState>();

  late int _currentIndex;
  bool _tabletSearchActive = false;
  bool _librarySelecting = false;
  bool _notesSelecting = false;

  AppServices? _boundServices;
  StreamSubscription<IntakeBatch>? _intakeSub;
  final Queue<IntakeBatch> _intakeQueue = Queue<IntakeBatch>();
  bool _processingIntake = false;

  AppUpdater? _updater;
  AppRelease? _availableNotice; // 查到新版、但没有静默下载，等主界面在最前时提示
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, _tabCount - 1);
    // 离开书笺太久，系统会冻住进程、断掉下载；回来接着下
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_updater?.resumeDownload()));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = AppScope.of(context);
    if (!identical(_boundServices, services)) {
      _intakeSub?.cancel();
      _boundServices = services;
      _intakeSub = services.intake.incoming.listen(
        _onIntakeBatch,
        onError: _onIntakeError,
      );
      _updater?.task.removeListener(_flushUpdateNotices);
      _updater = services.updater?..task.addListener(_flushUpdateNotices);
      _availableNotice = null;
      _scheduleAutoUpdateCheck(services);
    }
    // 从阅读页、设置面板等回到主界面时这里会再走一遍：补上刚才没打扰用户的更新提示
    if (ModalRoute.isCurrentOf(context) ?? true) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _flushUpdateNotices());
    }
  }

  /// 启动后自动检查更新（开关和「一天一次」由 updater 自己管；出错只记诊断，不打扰）。
  /// 等首屏稳定几秒再查，不跟启动抢资源。能静默下载就不出声，下好了再提示。
  void _scheduleAutoUpdateCheck(AppServices services) {
    final updater = services.updater;
    if (updater == null) return;
    Future<void>.delayed(const Duration(seconds: 3), () async {
      if (!mounted || !identical(_boundServices, services)) return;
      await updater.resumeDownload();
      final release = await updater.autoCheck();
      if (release == null || await updater.startSilentDownload(release)) return;
      if (!mounted || !identical(_boundServices, services)) return;
      _availableNotice = release;
      await _flushUpdateNotices();
    });
  }

  /// 更新提示只在主界面就是最前页面时才弹：看书时不打扰，等回来再说。
  Future<void> _flushUpdateNotices() async {
    final updater = _updater;
    bool canShow() => mounted && identical(_updater, updater) && (ModalRoute.of(context)?.isCurrent ?? true);
    if (updater == null || !canShow()) return;
    final task = updater.task.value;
    // 用户已经自己点了下载，就不用再告诉他有新版
    if (task?.phase == UpdatePhase.downloading) _availableNotice = null;
    final ready = task?.phase == UpdatePhase.ready ? task!.release : null;
    final AppRelease release;
    final String Function(String version) message;
    if (ready != null) {
      if (!await updater.takeReadyNotice()) return;
      if (!mounted || !canShow()) return;
      release = ready;
      message = context.l.updateReadyToast;
    } else if (_availableNotice != null) {
      release = _availableNotice!;
      message = context.l.updateAvailable;
    } else {
      return;
    }
    _availableNotice = null;
    String? current;
    try {
      current = await updater.currentVersion();
    } catch (_) {
      current = null; // 读不到当前版本也照样提示新版，面板里就不写「当前」那一行
    }
    if (!mounted) return;
    ShujianToast.show(
      context,
      message: message(release.version),
      actionLabel: context.l.view,
      duration: const Duration(seconds: 8),
      onAction: () => showUpdateSheet(context, updater: updater, release: release, currentVersion: current),
    );
  }

  @override
  void dispose() {
    _updater?.task.removeListener(_flushUpdateNotices);
    _lifecycle.dispose();
    _intakeSub?.cancel();
    _intakeQueue.clear();
    super.dispose();
  }

  void _onIntakeBatch(IntakeBatch batch) {
    if (batch.paths.isEmpty && batch.errors.isEmpty) return;
    _intakeQueue.add(batch);
    _scheduleDrainIntake();
  }

  void _onIntakeError(Object error, StackTrace stack) {
    if (!mounted) return;
    void show() {
      if (!mounted) return;
      unawaited(
        showErrorSheet(
          context,
          source: context.l.errExternalImport,
          error: error,
          stackTrace: stack,
          userHint: context.l.hintExternalImport,
        ),
      );
    }

    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) => show());
    } else {
      show();
    }
  }

  void _scheduleDrainIntake() {
    if (_processingIntake || !mounted) return;
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _drainIntakeQueue());
    } else {
      unawaited(_drainIntakeQueue());
    }
  }

  Future<void> _drainIntakeQueue() async {
    if (_processingIntake || !mounted) return;
    _processingIntake = true;
    try {
      while (_intakeQueue.isNotEmpty && mounted) {
        final batch = _intakeQueue.removeFirst();
        await runBookImportPaths(
          context,
          paths: batch.paths,
          intakeErrors: batch.errors,
        );
      }
    } finally {
      _processingIntake = false;
    }
  }

  /// 主页「便签」标签上方的「＋」：不用先切到便签页，直接在默认笔记库里新建一条并打开（作者 12-19：
  /// 进软件→点便签→再点新建，步骤多到宁可用别的软件记）。便签详情里可以再换笔记库。
  Future<void> _quickNewNote() async {
    final services = AppScope.of(context);
    try {
      final note = await services.notes.createSticky(folderId: kDefaultFolderId);
      if (!mounted) return;
      await services.noteLauncher.openNote(context, note.id, focusInput: true);
    } catch (err) {
      if (mounted) await showErrorSheet(context, source: context.l.newNote, error: err);
    }
  }

  bool get _isSelecting {
    if (_tabletSearchActive) return false;
    if (_currentIndex == 1 && _librarySelecting) return true;
    if (_currentIndex == 2 && _notesSelecting) return true;
    return false;
  }

  void _openSearchOnPhone() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SearchPage(showBackButton: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final isTablet = MediaQuery.sizeOf(context).width >= Tok.tabletBreakpoint;
    final stackIndex = (isTablet && _tabletSearchActive) ? 3 : _currentIndex;

    // 系统返回键：在书库 / 便签（或 iPad 搜索）时先回主页，在主页再按才退到后台。
    // 页面自己的临时状态（多选）由页面的 BackDismissScope 先收，这里不抢。
    final atRoot = _currentIndex == 0 && !_tabletSearchActive;
    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _isSelecting || atRoot) return;
        setState(() {
          _currentIndex = 0;
          _tabletSearchActive = false;
        });
      },
      child: Scaffold(
      backgroundColor: tok.bg,
      body: Stack(
        children: [
          FluidPageTransitionStack(
            index: stackIndex,
            // 手机上在页面空白处左右滑切换主页 / 书库 / 便签（作者 12-19）；多选时不滑
            onSwipe: isTablet ? null : (i) => setState(() => _currentIndex = i),
            swipeEnabled: !_isSelecting,
            children: [
              HomePage(
                filePicker: widget.filePicker,
                onOpenSearch: isTablet
                    ? () => setState(() => _tabletSearchActive = true)
                    : _openSearchOnPhone,
              ),
              LibraryPage(
                filePicker: widget.filePicker,
                onOpenSearch: isTablet
                    ? () => setState(() => _tabletSearchActive = true)
                    : _openSearchOnPhone,
                onSelectionModeChanged: (active) {
                  if (_librarySelecting != active) {
                    setState(() => _librarySelecting = active);
                  }
                },
              ),
              NotesPage(
                key: _notesKey,
                showFloatingAddButton: isTablet,
                onOpenSearch: isTablet
                    ? () => setState(() => _tabletSearchActive = true)
                    : _openSearchOnPhone,
                onSelectionModeChanged: (active) {
                  if (_notesSelecting != active) {
                    setState(() => _notesSelecting = active);
                  }
                },
              ),
              const SearchPage(),
            ],
          ),
          // iPad 顶部正中毛玻璃胶囊导航（浮于页面切换层之上，不参与页面模糊）
          if (isTablet)
            Positioned(
              left: 0,
              right: 0,
              top: MediaQuery.of(context).padding.top + 10,
              child: FluidPresence(
                visible: !_isSelecting,
                slideOffset: const Offset(0, -18),
                beginScale: 0.96,
                curve: Fx.spring,
                reverseCurve: Fx.fluid,
                child: Center(
                  child: TabletTopNavCapsule(
                    currentIndex: _currentIndex,
                    tabLabels: _tabletLabels(context),
                    searchSelected: _tabletSearchActive,
                    onTapTab: (index) {
                      setState(() {
                        _currentIndex = index;
                        _tabletSearchActive = false;
                      });
                    },
                    onTapSearch: () {
                      setState(() => _tabletSearchActive = true);
                    },
                  ),
                ),
              ),
            ),
          // 手机底部毛玻璃三栏胶囊（浮于页面切换层之上，不参与页面模糊；切到便签时与「＋」联动）
          if (!isTablet)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FluidPresence(
                visible: !_isSelecting,
                slideOffset: const Offset(0, 26),
                beginScale: 0.96,
                curve: Fx.spring,
                reverseCurve: Fx.fluid,
                child: FloatingCapsuleBar(
                  currentIndex: _currentIndex,
                  items: _tabs(context),
                  tabAccessory: (
                    index: 2,
                    visible: _currentIndex == 0,
                    child: Semantics(
                      button: true,
                      label: context.l.newNote,
                      child: Pressable(
                        key: const ValueKey('home_quick_new_note'),
                        onTap: _quickNewNote,
                        pressedScale: 0.86,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: tok.accent,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: tok.accent.withValues(alpha: 0.32),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Center(child: Icon(Icons.add_rounded, size: 30, color: tok.onAccent)),
                        ),
                      ),
                    ),
                  ),
                  onTap: (index) {
                    if (_currentIndex != index || _tabletSearchActive) {
                      setState(() {
                        _currentIndex = index;
                        _tabletSearchActive = false;
                      });
                    }
                  },
                  trailingAction: _currentIndex == 2
                      ? Pressable(
                          key: const ValueKey('notes_new_sticky_fab'),
                          onTap: () => _notesKey.currentState?.createStickyNote(),
                          pressedScale: 0.90,
                          child: Glass(
                            radius: 28,
                            child: SizedBox(
                              width: 56,
                              height: 56,
                              child: Icon(Icons.add_rounded, size: 28, color: tok.accent),
                            ),
                          ),
                        )
                      : null,
                ),
              ),
            ),
        ],
      ),
    ),
    );
  }
}
