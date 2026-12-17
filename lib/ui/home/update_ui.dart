// 书笺 · 软件内更新的界面：设置面板里的「软件更新」一组，和「发现新版本」面板。
// 只依赖契约 AppUpdater，不知道新版从哪里来。出错一律用 showErrorSheet 给原话（D-026）。

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import '../widgets/error_dialog.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/shujian_toast.dart';
import '../../l10n/l10n.dart';

/// 设置面板里的「软件更新」：一行「检查更新 · 当前版本」，一个「自动检查更新」开关。
class UpdateSettingsSection extends StatefulWidget {
  final AppUpdater updater;
  const UpdateSettingsSection({super.key, required this.updater});

  @override
  State<UpdateSettingsSection> createState() => _UpdateSettingsSectionState();
}

class _UpdateSettingsSectionState extends State<UpdateSettingsSection> {
  String? _version;
  bool? _auto;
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
      if (mounted) {
        setState(() {
          _version = v;
          _auto = a;
        });
      }
    } catch (e, st) {
      if (mounted) await showErrorSheet(context, source: context.l.errReadVersion, error: e, stackTrace: st);
    }
  }

  Future<void> _check() async {
    if (_checking) return;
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

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    // 用 Material 当底色：开关行的水波纹画在它上面，不会被底色盖住
    return Material(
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
                        Text(
                          _version == null ? context.l.readingVersion : context.l.currentVersion(_version!),
                          key: const ValueKey('settings_current_version'),
                          style: tok.microStyle.copyWith(color: tok.label3),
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
  }
}

/// 「发现新版本」面板：更新说明 → 下载（进度、可取消）→ 校验 → 交给系统安装器。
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

enum _Stage { idle, downloading, ready, needsPermission, installing }

class _UpdateSheet extends StatefulWidget {
  final AppUpdater updater;
  final AppRelease release;
  final String? currentVersion;
  const _UpdateSheet({required this.updater, required this.release, this.currentVersion});

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  _Stage _stage = _Stage.idle;
  int _received = 0;
  int? _total;
  File? _apk;
  UpdateDownloadCancel? _cancel;

  @override
  void dispose() {
    _cancel?.cancel(); // 面板关了就别在后台接着下
    super.dispose();
  }

  Future<void> _download() async {
    final cancel = widget.updater.newCancelToken();
    setState(() {
      _stage = _Stage.downloading;
      _received = 0;
      _total = widget.release.apkSize;
      _cancel = cancel;
    });
    try {
      final apk = await widget.updater.download(
        widget.release,
        cancel: cancel,
        onProgress: (r, t) {
          if (mounted) {
            setState(() {
              _received = r;
              _total = t ?? widget.release.apkSize;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _apk = apk;
        _cancel = null;
      });
      await _install();
    } on UpdateCancelledException {
      if (mounted) setState(_reset);
    } catch (e, st) {
      if (!mounted) return;
      setState(_reset);
      await showErrorSheet(context, source: context.l.errDownloadUpdate, error: e, stackTrace: st);
    }
  }

  Future<void> _install() async {
    final apk = _apk;
    if (apk == null) return;
    setState(() => _stage = _Stage.installing);
    try {
      final outcome = await widget.updater.install(apk);
      if (!mounted) return;
      setState(() => _stage = outcome == InstallOutcome.needsPermission ? _Stage.needsPermission : _Stage.ready);
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _stage = _Stage.ready);
      await showErrorSheet(context, source: context.l.errInstallUpdate, error: e, stackTrace: st);
    }
  }

  void _reset() {
    _stage = _Stage.idle;
    _cancel = null;
  }

  String _mb(int bytes) => '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final r = widget.release;
    final frac = (_total != null && _total! > 0) ? (_received / _total!).clamp(0.0, 1.0) : null;

    final String hint;
    switch (_stage) {
      case _Stage.idle:
        hint = r.sha256 == null
            ? context.l.updateNoDigest
            : context.l.updateDigestHint;
      case _Stage.downloading:
        hint = frac == null
            ? context.l.downloadedSize(_mb(_received))
            : context.l.downloadedOf(_mb(_received), _mb(_total!));
      case _Stage.installing:
        hint = context.l.openingInstaller;
      case _Stage.ready:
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
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: Text(r.notes.isEmpty ? context.l.noReleaseNotes : r.notes,
                  style: TextStyle(fontSize: 14, height: 1.6, color: tok.label2)),
            ),
          ),
          const SizedBox(height: 16),
          AnimatedSize(
            duration: Fx.quick,
            curve: Fx.fluid,
            child: _stage == _Stage.downloading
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
            child: Text(hint, key: ValueKey(hint), style: tok.microStyle.copyWith(color: tok.label3, height: 1.5)),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _SheetButton(
                  key: const ValueKey('update_secondary'),
                  label: _stage == _Stage.downloading ? context.l.cancel : context.l.later,
                  filled: false,
                  onTap: () {
                    if (_stage == _Stage.downloading) {
                      _cancel?.cancel();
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
                  label: switch (_stage) {
                    _Stage.idle => context.l.downloadAndInstall,
                    _Stage.downloading => context.l.downloading,
                    _Stage.installing => context.l.opening,
                    _Stage.ready || _Stage.needsPermission => context.l.install,
                  },
                  filled: true,
                  onTap: switch (_stage) {
                    _Stage.idle => _download,
                    _Stage.ready || _Stage.needsPermission => _install,
                    _ => null,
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
