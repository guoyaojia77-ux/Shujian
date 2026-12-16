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
      if (mounted) await showErrorSheet(context, source: '读取版本信息', error: e, stackTrace: st);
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
      await showErrorSheet(context, source: '检查更新', error: error, stackTrace: stack, userHint: '需要能访问 GitHub。');
    } else if (release == null) {
      ShujianToast.show(context, message: '已是最新版本 ${_version ?? ''}'.trim());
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
      await showErrorSheet(context, source: '保存自动检查更新', error: e, stackTrace: st);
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
                        Text('检查更新', style: tok.cardTitleStyle.copyWith(fontSize: 15)),
                        const SizedBox(height: 2),
                        Text(
                          _version == null ? '读取当前版本…' : '当前版本 $_version',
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
            title: Text('自动检查更新', style: TextStyle(color: tok.label, fontSize: 14.5)),
            subtitle: Text('打开书笺时，一天最多查一次 GitHub', style: tok.microStyle.copyWith(color: tok.label3)),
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
      await showErrorSheet(context, source: '下载新版本', error: e, stackTrace: st);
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
      await showErrorSheet(context, source: '安装新版本', error: e, stackTrace: st);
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
            ? '这次发布没有提供校验摘要，下载后只核对文件大小。'
            : '下载后会核对大小和 sha256，对不上就不安装。';
      case _Stage.downloading:
        hint = frac == null ? '已下载 ${_mb(_received)}' : '已下载 ${_mb(_received)} / ${_mb(_total!)}';
      case _Stage.installing:
        hint = '正在打开系统安装器…';
      case _Stage.ready:
        hint = '已交给系统安装器，按系统提示确认安装。安装后书笺会重新打开，书和便签都还在。';
      case _Stage.needsPermission:
        hint = '系统需要你允许「书笺」安装应用：在刚打开的设置页里打开开关，回来再点「安装」。';
    }

    return Padding(
      key: const ValueKey('update_sheet'),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('发现新版本 ${r.version}', style: tok.groupTitleStyle.copyWith(fontSize: 19)),
          if (widget.currentVersion != null) ...[
            const SizedBox(height: 4),
            Text('当前 ${widget.currentVersion}${r.apkSize != null ? ' · 安装包 ${_mb(r.apkSize!)}' : ''}',
                style: tok.microStyle.copyWith(color: tok.label3)),
          ],
          const SizedBox(height: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: Text(r.notes.isEmpty ? '（这次发布没有写更新说明）' : r.notes,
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
                  label: _stage == _Stage.downloading ? '取消' : '以后再说',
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
                    _Stage.idle => '下载并安装',
                    _Stage.downloading => '下载中…',
                    _Stage.installing => '打开中…',
                    _Stage.ready || _Stage.needsPermission => '安装',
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
