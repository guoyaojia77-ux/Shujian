import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import '../widgets/circle_action_button.dart';
import '../widgets/empty_state_view.dart';
import '../widgets/error_dialog.dart';
import '../widgets/fluid_transition.dart';
import '../widgets/shujian_toast.dart';
import '../widgets/two_step_confirm_button.dart';

/// 设置里保存上次已查看诊断页的时间戳键（UTC 毫秒字符串）。
const String kDiagLastSeenKey = 'diag.lastSeen';

/// 计算自上次打开诊断页之后新出现的 error 条数。
int countUnreadDiagErrors(List<DiagEntry> entries, int lastSeenMs) {
  var count = 0;
  for (final e in entries) {
    if (e.level == DiagLevel.error && e.time > lastSeenMs) {
      count++;
    }
  }
  return count;
}

/// 设置 → 诊断（「后台检测」页面）：
/// - 最新日志在上；按级别配色（错误红、警告琥珀、信息灰）；
/// - 每条显示时间、来源、原话，带堆栈的条目可点击展开查看；
/// - 顶部提供「复制全部」（`exportText()` 写入剪贴板）和「清空」（彻底清空不可恢复，保留两步确认）；
/// - 底部小字展示 `logPath`，注明「连接电脑可用 adb 拉取」；
/// - 打开后自动更新 `diag.lastSeen`，清零设置里的未读红点。
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  AppServices? _boundServices;
  final Set<int> _expandedIndices = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = AppScope.of(context);
    if (!identical(_boundServices, services)) {
      _boundServices?.diagnostics.changes.removeListener(_onDiagnosticsChanged);
      _boundServices = services;
      services.diagnostics.changes.addListener(_onDiagnosticsChanged);
      unawaited(_markAllSeen());
    }
  }

  @override
  void dispose() {
    _boundServices?.diagnostics.changes.removeListener(_onDiagnosticsChanged);
    super.dispose();
  }

  void _onDiagnosticsChanged() {
    if (!mounted) return;
    unawaited(_markAllSeen());
    setState(() {});
  }

  Future<void> _markAllSeen() async {
    final services = _boundServices;
    if (services == null) return;
    final entries = services.diagnostics.entries;
    final latest = entries.isEmpty
        ? DateTime.now().toUtc().millisecondsSinceEpoch
        : entries.map((e) => e.time).reduce(math.max);
    try {
      await services.settings.set(kDiagLastSeenKey, '$latest');
    } catch (_) {
      // 写入已读位失败不阻塞诊断页展示
    }
  }

  Future<void> _copyAll() async {
    final services = _boundServices;
    if (services == null) return;
    final text = services.diagnostics.exportText();
    if (text.trim().isEmpty) {
      ShujianToast.show(context, message: '暂无可复制的诊断日志');
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ShujianToast.show(context, message: '已复制全部诊断日志');
      }
    } catch (err, st) {
      if (mounted) {
        await showErrorSheet(context, source: '复制诊断日志', error: err, stackTrace: st);
      }
    }
  }

  bool _sending = false;

  /// 把全部诊断日志整理成报告，打开邮件 App 发给作者；发不发由用户在邮件 App 里决定。
  Future<void> _sendReport() async {
    final reporter = _boundServices?.reporter;
    if (reporter == null || _sending) return;
    setState(() => _sending = true);
    try {
      await reporter.send(_boundServices!.diagnostics.exportText());
    } catch (err, st) {
      if (mounted) {
        await showErrorSheet(context, source: '发送错误报告', error: err, stackTrace: st,
            userHint: '也可以点右上角「复制全部」，自己发到 $kReportEmail。');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _clearAll() async {
    final services = _boundServices;
    if (services == null) return;
    try {
      await services.diagnostics.clear();
      _expandedIndices.clear();
      await _markAllSeen();
      if (mounted) {
        ShujianToast.show(context, message: '已清空诊断日志');
      }
    } catch (err, st) {
      if (mounted) {
        await showErrorSheet(context, source: '清空诊断日志', error: err, stackTrace: st);
      }
    }
  }

  String _formatEntryTime(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true).toLocal();
    final mo = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$mo/$dd $hh:$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final services = _boundServices ?? AppScope.of(context);
    final entries = services.diagnostics.entries.reversed.toList();
    final logPath = services.diagnostics.logPath;

    return Scaffold(
      backgroundColor: tok.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Tok.pageInset, 12, Tok.pageInset, 6),
              child: Row(
                children: [
                  CircleActionButton(
                    key: const ValueKey('diag_back_btn'),
                    tooltip: '返回',
                    icon: Icons.arrow_back_rounded,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('诊断', style: tok.groupTitleStyle.copyWith(fontSize: 20)),
                  ),
                  Pressable(
                    key: const ValueKey('diag_copy_all_btn'),
                    onTap: _copyAll,
                    pressedScale: 0.94,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: tok.fill2,
                        shape: Fx.squircle(17),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Text(
                          '复制全部',
                          style: tok.actionStyle.copyWith(fontSize: 13),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 清空会直接截断并覆写磁盘上的 diagnostics.log，无法撤销，按规则保留两步确认。
                  TwoStepConfirmButton(
                    key: const ValueKey('diag_clear_btn'),
                    label: '清空',
                    confirmLabel: '确认清空？',
                    compact: true,
                    enabled: entries.isNotEmpty,
                    onConfirmed: _clearAll,
                  ),
                ],
              ),
            ),
            Expanded(
              child: entries.isEmpty
                  ? const EmptyStateView(
                      art: EmptyArtKind.notes,
                      title: '运行状态正常',
                      subtitle: '目前没有诊断记录，后续出现报错或导入异常会自动原样记在这里。',
                    )
                  : ListView.separated(
                      key: const PageStorageKey<String>('diagnostics_entries_list'),
                      padding: const EdgeInsets.fromLTRB(Tok.pageInset, 10, Tok.pageInset, 16),
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final originalIndex = entries.length - 1 - index;
                        final expanded = _expandedIndices.contains(originalIndex);
                        return _DiagEntryCard(
                          key: ValueKey('diag_entry_$originalIndex'),
                          entry: entry,
                          timeLabel: _formatEntryTime(entry.time),
                          expanded: expanded,
                          onToggleExpand: (entry.detail != null && entry.detail!.trim().isNotEmpty)
                              ? () {
                                  setState(() {
                                    if (!_expandedIndices.add(originalIndex)) {
                                      _expandedIndices.remove(originalIndex);
                                    }
                                  });
                                }
                              : null,
                        );
                      },
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(Tok.pageInset, 10, Tok.pageInset, 12),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: tok.sep, width: 0.75)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (services.reporter != null) ...[
                    _SendReportBar(onTap: _sendReport, sending: _sending),
                    const SizedBox(height: 10),
                  ],
                  SelectableText(
                    logPath,
                    key: const ValueKey('diag_log_path'),
                    style: tok.microStyle.copyWith(color: tok.label2, height: 1.35),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '连接电脑可用 adb 拉取',
                    style: tok.microStyle.copyWith(color: tok.label3),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 「遇到问题？发给作者」：写明收件邮箱，点了打开邮件 App（附件是完整日志），发前能看到全部内容。
class _SendReportBar extends StatelessWidget {
  final VoidCallback onTap;
  final bool sending;
  const _SendReportBar({required this.onTap, required this.sending});

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('遇到问题？把诊断日志发给作者', style: tok.cardTitleStyle.copyWith(fontSize: 14)),
              const SizedBox(height: 2),
              Text('打开邮件 App 发到 $kReportEmail，发送前可以看全部内容',
                  key: const ValueKey('diag_report_hint'),
                  style: tok.microStyle.copyWith(color: tok.label3, height: 1.35)),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Pressable(
          key: const ValueKey('diag_send_report_btn'),
          onTap: sending ? null : onTap,
          pressedScale: 0.94,
          child: AnimatedOpacity(
            duration: Fx.quick,
            opacity: sending ? 0.55 : 1,
            child: DecoratedBox(
              decoration: ShapeDecoration(color: tok.accent, shape: Fx.squircle(17)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text(sending ? '准备中…' : '发给作者',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Tok.toastFg)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DiagEntryCard extends StatelessWidget {
  final DiagEntry entry;
  final String timeLabel;
  final bool expanded;
  final VoidCallback? onToggleExpand;

  const _DiagEntryCard({
    super.key,
    required this.entry,
    required this.timeLabel,
    required this.expanded,
    required this.onToggleExpand,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final levelColor = switch (entry.level) {
      DiagLevel.error => tok.danger,
      DiagLevel.warning => tok.diagWarning,
      DiagLevel.info => tok.label2,
    };
    final levelLabel = switch (entry.level) {
      DiagLevel.error => '错误',
      DiagLevel.warning => '警告',
      DiagLevel.info => '信息',
    };
    final hasDetail = onToggleExpand != null;

    final card = DecoratedBox(
      decoration: ShapeDecoration(
        color: tok.cardTranslucent,
        shape: Fx.squircle(
          18,
          side: BorderSide(
            color: entry.level == DiagLevel.error
                ? tok.danger.withValues(alpha: tok.dark ? 0.30 : 0.20)
                : tok.sep,
            width: 0.75,
          ),
        ),
        shadows: tok.cardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: levelColor.withValues(alpha: tok.dark ? 0.20 : 0.12),
                    shape: Fx.squircle(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    child: Text(
                      levelLabel,
                      style: tok.microStyle.copyWith(
                        color: levelColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tok.metaStyle.copyWith(
                      color: tok.label,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  timeLabel,
                  style: tok.microStyle.copyWith(color: tok.label3),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              entry.message,
              style: tok.bodyStyle.copyWith(
                fontSize: 14,
                height: 1.5,
                color: entry.level == DiagLevel.error ? tok.label : tok.label2,
              ),
            ),
            if (hasDetail) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    expanded ? '收起堆栈' : '查看堆栈',
                    style: tok.microStyle.copyWith(
                      color: levelColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 2),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0.0,
                    duration: still ? kReduceMotionFadeDuration : Fx.quick,
                    curve: Fx.fluid,
                    child: Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: levelColor),
                  ),
                ],
              ),
              FluidExpandable(
                expanded: expanded,
                duration: Fx.quick,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: ShapeDecoration(
                      color: tok.fill2.withValues(alpha: 0.85),
                      shape: Tok.controlShape(),
                    ),
                    child: SelectableText(
                      entry.detail!,
                      style: tok.microStyle.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        height: 1.45,
                        color: tok.label2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    if (!hasDetail) return card;
    return Pressable(
      onTap: onToggleExpand,
      pressedScale: 0.985,
      child: card,
    );
  }
}
