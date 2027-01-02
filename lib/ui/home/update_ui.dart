// 书笺 · 软件内更新的界面：设置面板里的「软件更新」一组，和「发现新版本」面板。
// 只依赖契约 AppUpdater，不知道新版从哪里来。出错一律用 showErrorSheet 给原话（D-026）。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import '../widgets/error_dialog.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/shujian_toast.dart';
import '../widgets/segmented_section.dart';
import '../../l10n/l10n.dart';

int _percent(UpdateTask t) {
  final total = t.total ?? 0;
  return total > 0 ? (t.received * 100 ~/ total).clamp(0, 100) : 0;
}

/// 设置面板里的「软件更新」：一行「检查更新 · 当前版本 / 下载进度」，一个「自动检查」开关；下面是「自动下载新版本」三选一。
class UpdateSettingsSection extends StatefulWidget {
  final AppUpdater updater;
  const UpdateSettingsSection({super.key, required this.updater});

  @override
  State<UpdateSettingsSection> createState() => _UpdateSettingsSectionState();
}

class _UpdateSettingsSectionState extends State<UpdateSettingsSection> {
  String? _version;
  bool? _auto;
  AutoDownloadMode? _autoDownload;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final v = await widget.updater.currentVersion();
      final a = await widget.updater.autoCheckEnabled();
      final d = await widget.updater.autoDownloadMode();
      if (mounted) {
        setState(() {
          _version = v;
          _auto = a;
          _autoDownload = d;
        });
      }
    } catch (e, st) {
      if (mounted) await showErrorSheet(context, source: context.l.errReadVersion, error: e, stackTrace: st);
    }
  }

  Future<void> _check() async {
    if (_checking) return;
    // 正在下或已经下好：直接看它，不用再联网查一遍
    final task = widget.updater.task.value;
    if (task != null && task.phase != UpdatePhase.paused) {
      await showUpdateSheet(context, updater: widget.updater, release: task.release, currentVersion: _version);
      return;
    }
    setState(() => _checking = true);
    AppRelease? release;
    Object? error;
    StackTrace? stack;
    try {
      release = await widget.updater.checkLatest();
    } catch (e, st) {
      error = e;
      stack = st;
    }
    if (!mounted) return;
    // 查完就停转圈，再展示结果（不能让转圈一直转在弹出的面板后面）
    setState(() => _checking = false);
    if (error != null) {
      await showErrorSheet(context, source: context.l.checkUpdates, error: error, stackTrace: stack, userHint: context.l.needGithub);
    } else if (release == null) {
      ShujianToast.show(context, message: context.l.upToDate(_version ?? '').trim());
    } else {
      await showUpdateSheet(context, updater: widget.updater, release: release, currentVersion: _version);
    }
  }

  Future<void> _setAuto(bool v) async {
    setState(() => _auto = v);
    try {
      await widget.updater.setAutoCheckEnabled(v);
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _auto = !v);
      await showErrorSheet(context, source: context.l.errSaveAutoCheck, error: e, stackTrace: st);
    }
  }

  Future<void> _setAutoDownload(AutoDownloadMode v) async {
    final before = _autoDownload;
    if (before == null || before == v) return;
    setState(() => _autoDownload = v);
    try {
      await widget.updater.setAutoDownloadMode(v);
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _autoDownload = before);
      await showErrorSheet(context, source: context.l.errSaveAutoDownload, error: e, stackTrace: st);
    }
  }

  String _status(BuildContext context, UpdateTask? t) => switch (t?.phase) {
        UpdatePhase.downloading => context.l.updateRowDownloading(t!.release.version, _percent(t)),
        UpdatePhase.paused => context.l.updateRowPaused(t!.release.version, _percent(t)),
        UpdatePhase.ready => context.l.updateRowReady(t!.release.version),
        null => _version == null ? context.l.readingVersion : context.l.currentVersion(_version!),
      };

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final mode = _autoDownload;
    // 用 Material 当底色：开关行的水波纹画在它上面，不会被底色盖住
    final checkCard = Material(
      color: tok.fill2.withValues(alpha: tok.dark ? 0.65 : 0.78),
      shape: Fx.squircle(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Pressable(
            key: const ValueKey('settings_check_update'),
            onTap: _check,
            pressedScale: 0.98,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.system_update_alt_rounded, size: 19, color: tok.label2),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.l.checkUpdates, style: tok.cardTitleStyle.copyWith(fontSize: 15)),
                        const SizedBox(height: 2),
                        ValueListenableBuilder<UpdateTask?>(
                          valueListenable: widget.updater.task,
                          builder: (context, task, _) => Text(
                            _status(context, task),
                            key: const ValueKey('settings_current_version'),
                            style: tok.microStyle.copyWith(color: task == null ? tok.label3 : tok.accent),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: Fx.quick,
                    child: _checking
                        ? SizedBox(
                            key: const ValueKey('checking'),
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: tok.label3),
                          )
                        : Icon(Icons.chevron_right_rounded, key: const ValueKey('idle'), size: 19, color: tok.label3),
                  ),
                ],
              ),
            ),
          ),
          SwitchListTile(
            key: const ValueKey('settings_auto_update'),
            contentPadding: const EdgeInsets.fromLTRB(14, 0, 8, 2),
            dense: true,
            title: Text(context.l.autoCheckUpdates, style: TextStyle(color: tok.label, fontSize: 14.5)),
            subtitle: Text(context.l.autoCheckHint, style: tok.microStyle.copyWith(color: tok.label3)),
            value: _auto ?? true,
            onChanged: _auto == null ? null : _setAuto,
          ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        checkCard,
        if (mode != null) ...[
          const SizedBox(height: 16),
          SegmentedSection<AutoDownloadMode>(
            icon: Icons.download_rounded,
            title: context.l.autoDownloadUpdates,
            keyPrefix: 'settings_auto_download',
            options: AutoDownloadMode.values,
            value: mode,
            labelOf: (m) => switch (m) {
              AutoDownloadMode.off => context.l.autoDownloadOff,
              AutoDownloadMode.wifi => context.l.autoDownloadWifi,
              AutoDownloadMode.always => context.l.autoDownloadAlways,
            },
            nameOf: (m) => m.name,
            onSelect: _setAutoDownload,
          ),
          const SizedBox(height: 8),
          Text(
            switch (mode) {
              AutoDownloadMode.off => context.l.autoDownloadOffHint,
              AutoDownloadMode.wifi => context.l.autoDownloadWifiHint,
              AutoDownloadMode.always => context.l.autoDownloadAlwaysHint,
            },
            style: tok.microStyle.copyWith(color: tok.label3),
          ),
        ],
      ],
    );
  }
}

/// 「发现新版本」面板：更新说明 → 下载（进度、可取消）→ 校验 → 交给系统安装器。
/// 下载任务在 [AppUpdater] 手里，这里只看进度：关掉面板照样下，再打开接着看。
Future<void> showUpdateSheet(
  BuildContext context, {
  required AppUpdater updater,
  required AppRelease release,
  String? currentVersion,
}) {
  return showGlassBottomSheet<void>(
    context: context,
    builder: (_) => _UpdateSheet(updater: updater, release: release, currentVersion: currentVersion),
  );
}

enum _Stage { idle, downloading, paused, ready, handedOff, needsPermission, installing }

class _UpdateSheet extends StatefulWidget {
  final AppUpdater updater;
  final AppRelease release;
  final String? currentVersion;
  const _UpdateSheet({required this.updater, required this.release, this.currentVersion});

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  /// 安装这一步的状态；还没走到安装时为 null，看下载任务的阶段。
  _Stage? _installStage;

  /// 在这个面板里点过「下载并安装」：下好就接着装；出错当场弹出来。
  bool _installWhenReady = false;

  @override
  void initState() {
    super.initState();
    widget.updater.task.addListener(_onTask);
    if (_task?.phase == UpdatePhase.ready) _markNoticed();
  }

  @override
  void dispose() {
    widget.updater.task.removeListener(_onTask);
    super.dispose();
  }

  /// 这个版本的下载任务。
  UpdateTask? get _task {
    final t = widget.updater.task.value;
    return t?.release.version == widget.release.version ? t : null;
  }

  _Stage get _stage =>
      _installStage ??
      switch (_task?.phase) {
        null => _Stage.idle,
        UpdatePhase.downloading => _Stage.downloading,
        UpdatePhase.paused => _Stage.paused,
        UpdatePhase.ready => _Stage.ready,
      };

  void _onTask() {
    if (!mounted) return;
    setState(() {});
    final t = _task;
    if (t?.phase == UpdatePhase.ready) {
      _markNoticed();
      if (_installWhenReady) {
        _installWhenReady = false;
        unawaited(_install());
      }
    } else if (t?.phase == UpdatePhase.paused && _installWhenReady) {
      _installWhenReady = false;
      if (t!.error != null) {
        unawaited(showErrorSheet(context, source: context.l.errDownloadUpdate, error: t.error!, stackTrace: t.stack));
      }
    }
  }

  /// 在面板里已经看到「下载好了」，主界面就不用再提示一次。
  Future<void> _markNoticed() async {
    try {
      await widget.updater.takeReadyNotice();
    } catch (e, st) {
      if (mounted) await showErrorSheet(context, source: context.l.errDownloadUpdate, error: e, stackTrace: st);
    }
  }

  void _download() {
    _installWhenReady = true;
    unawaited(widget.updater.startDownload(widget.release));
  }

  Future<void> _cancelDownload() async {
    _installWhenReady = false;
    try {
      await widget.updater.cancelDownload();
    } catch (e, st) {
      if (mounted) await showErrorSheet(context, source: context.l.errDownloadUpdate, error: e, stackTrace: st);
    }
  }

  Future<void> _install() async {
    final apk = _task?.apk;
    if (apk == null) return;
    setState(() => _installStage = _Stage.installing);
    try {
      final outcome = await widget.updater.install(apk);
      if (!mounted) return;
      setState(() => _installStage = outcome == InstallOutcome.needsPermission ? _Stage.needsPermission : _Stage.handedOff);
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _installStage = null);
      await showErrorSheet(context, source: context.l.errInstallUpdate, error: e, stackTrace: st);
    }
  }

  String _mb(int bytes) => '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final r = widget.release;
    final stage = _stage;
    final task = _task;
    final received = task?.received ?? 0;
    final total = task?.total ?? r.apkSize;
    final frac = (total != null && total > 0) ? (received / total).clamp(0.0, 1.0) : null;

    final String hint;
    switch (stage) {
      case _Stage.idle:
        hint = r.sha256 == null
            ? context.l.updateNoDigest
            : context.l.updateDigestHint;
      case _Stage.downloading:
        final size = frac == null
            ? context.l.downloadedSize(_mb(received))
            : context.l.downloadedOf(_mb(received), _mb(total!));
        hint = '$size\n${context.l.downloadKeepsGoing}';
      case _Stage.paused:
        // 后台出的错没有当场弹窗，在这里给原话
        final error = task?.error;
        hint = '${context.l.downloadPausedAt(_mb(received))}${error == null ? '' : '\n$error'}';
      case _Stage.installing:
        hint = context.l.openingInstaller;
      case _Stage.ready:
        hint = r.sha256 == null ? context.l.updateReadySizeOnly : context.l.updateReadyVerified;
      case _Stage.handedOff:
        hint = context.l.installerHandedOff;
      case _Stage.needsPermission:
        hint = context.l.installPermissionHint;
    }

    return Padding(
      key: const ValueKey('update_sheet'),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.l.newVersionFound(r.version), style: tok.groupTitleStyle.copyWith(fontSize: 19)),
          if (widget.currentVersion != null) ...[
            const SizedBox(height: 4),
            Text('${context.l.currentShort(widget.currentVersion!)}${r.apkSize != null ? ' · ${context.l.packageSize(_mb(r.apkSize!))}' : ''}',
                style: tok.microStyle.copyWith(color: tok.label3)),
          ],
          const SizedBox(height: 14),
          // 屏幕矮时让更新说明缩短（里面能滚），按钮始终在屏幕里
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: Text(r.notes.isEmpty ? context.l.noReleaseNotes : r.notes,
                    style: TextStyle(fontSize: 14, height: 1.6, color: tok.label2)),
              ),
            ),
          ),
          const SizedBox(height: 16),
          AnimatedSize(
            duration: Fx.quick,
            curve: Fx.fluid,
            child: stage == _Stage.downloading || stage == _Stage.paused
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        key: const ValueKey('update_progress'),
                        value: frac,
                        minHeight: 6,
                        color: tok.accent,
                        backgroundColor: tok.fill2,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          AnimatedSwitcher(
            duration: Fx.quick,
            child: Text(hint, key: ValueKey(stage), maxLines: 8, overflow: TextOverflow.ellipsis, style: tok.microStyle.copyWith(color: tok.label3, height: 1.5)),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _SheetButton(
                  key: const ValueKey('update_secondary'),
                  label: stage == _Stage.downloading ? context.l.cancel : context.l.later,
                  filled: false,
                  onTap: () {
                    if (stage == _Stage.downloading) {
                      _cancelDownload();
                    } else {
                      Navigator.of(context).maybePop();
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _SheetButton(
                  key: const ValueKey('update_primary'),
                  label: switch (stage) {
                    _Stage.idle => context.l.downloadAndInstall,
                    _Stage.downloading => context.l.downloadInBackground,
                    _Stage.paused => context.l.continueDownload,
                    _Stage.installing => context.l.opening,
                    _Stage.ready || _Stage.handedOff || _Stage.needsPermission => context.l.install,
                  },
                  filled: true,
                  onTap: switch (stage) {
                    _Stage.idle || _Stage.paused => _download,
                    _Stage.downloading => () => Navigator.of(context).maybePop(),
                    _Stage.ready || _Stage.handedOff || _Stage.needsPermission => _install,
                    _Stage.installing => null,
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SheetButton extends StatelessWidget {
  final String label;
  final bool filled;
  final FutureOr<void> Function()? onTap;
  const _SheetButton({super.key, required this.label, required this.filled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final enabled = onTap != null;
    return Pressable(
      onTap: enabled ? () => onTap!() : null,
      pressedScale: 0.96,
      child: AnimatedOpacity(
        duration: Fx.quick,
        opacity: enabled ? 1 : 0.55,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: filled ? tok.accent : tok.fill2.withValues(alpha: tok.dark ? 0.65 : 0.78),
            shape: Fx.squircle(14),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Center(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: filled ? Tok.toastFg : tok.label)),
            ),
          ),
        ),
      ),
    );
  }
}
