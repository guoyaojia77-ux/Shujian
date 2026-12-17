import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';
import '../theme/tokens.dart';
import 'fluid_transition.dart';
import '../../l10n/l10n.dart';

/// 不可撤销危险操作的两步确认按钮（不弹系统对话框；仅用于无法撤销的操作，如彻底清空或永久删除书架/笔记库）。
///
/// 第一次点击变为确认文案（如「确认删除？」），在 [resetDelay] 内再次点击才触发 [onConfirmed]。
/// 计时器在 dispose 时立即取消，不留挂起 Timer。
class TwoStepConfirmButton extends StatefulWidget {
  final String? label; // 不给就用当前语言的「删除」
  final String? confirmLabel; // 不给就用当前语言的「确认删除？」
  final IconData? icon;
  final bool enabled;
  final bool compact;
  final Duration resetDelay;
  final VoidCallback onConfirmed;

  const TwoStepConfirmButton({
    super.key,
    this.label,
    this.confirmLabel,
    this.icon,
    this.enabled = true,
    this.compact = false,
    this.resetDelay = const Duration(seconds: 3),
    required this.onConfirmed,
  });

  @override
  State<TwoStepConfirmButton> createState() => _TwoStepConfirmButtonState();
}

class _TwoStepConfirmButtonState extends State<TwoStepConfirmButton> {
  bool _armed = false;
  Timer? _timer;

  @override
  void didUpdateWidget(covariant TwoStepConfirmButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _armed) {
      _disarm();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _disarm() {
    _timer?.cancel();
    _timer = null;
    if (mounted) {
      setState(() => _armed = false);
    }
  }

  void _handleTap() {
    if (!widget.enabled) return;
    if (!_armed) {
      setState(() => _armed = true);
      _timer?.cancel();
      _timer = Timer(widget.resetDelay, _disarm);
      return;
    }
    _disarm();
    widget.onConfirmed();
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final bgColor = !widget.enabled
        ? tok.fill2.withValues(alpha: 0.7)
        : _armed
            ? tok.danger
            : tok.danger.withValues(alpha: tok.dark ? 0.16 : 0.10);
    final fgColor = !widget.enabled
        ? tok.label3
        : _armed
            ? Tok.toastFg
            : tok.danger;

    return Pressable(
      onTap: widget.enabled ? _handleTap : null,
      pressedScale: 0.94,
      child: AnimatedContainer(
        duration: still ? kReduceMotionFadeDuration : Fx.quick,
        curve: Fx.fluid,
        padding: EdgeInsets.symmetric(
          horizontal: widget.compact ? 12 : 16,
          vertical: widget.compact ? 8 : 10,
        ),
        decoration: ShapeDecoration(
          color: bgColor,
          shape: Fx.squircle(widget.compact ? 17 : 20),
        ),
        child: AnimatedSize(
          duration: still ? kReduceMotionFadeDuration : Fx.quick,
          curve: still ? Curves.easeOut : Fx.spring,
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 16, color: fgColor),
                const SizedBox(width: 5),
              ],
              Text(
                _armed ? (widget.confirmLabel ?? context.l.confirmDelete) : (widget.label ?? context.l.delete),
                style: TextStyle(
                  fontSize: widget.compact ? 13 : 14,
                  fontWeight: FontWeight.w500,
                  color: fgColor,
                  locale: Tok.of(context).hanLocale,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 可撤销危险操作的一步执行按钮（直接执行 + 底部提示条「撤销」兜底）。
///
/// 视觉与 [TwoStepConfirmButton] 同源：超椭圆微红胶囊 + [Pressable] 按压回弹，点一次立即触发 [onPressed]。
class DangerActionButton extends StatelessWidget {
  final String? label; // 不给就用当前语言的「删除」
  final IconData? icon;
  final bool enabled;
  final bool compact;
  final VoidCallback onPressed;

  const DangerActionButton({
    super.key,
    this.label,
    this.icon,
    this.enabled = true,
    this.compact = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final bgColor = !enabled
        ? tok.fill2.withValues(alpha: 0.7)
        : tok.danger.withValues(alpha: tok.dark ? 0.16 : 0.10);
    final fgColor = !enabled ? tok.label3 : tok.danger;

    return Pressable(
      onTap: enabled ? onPressed : null,
      pressedScale: 0.94,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: bgColor,
          shape: Fx.squircle(compact ? 17 : 20),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16,
            vertical: compact ? 8 : 10,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fgColor),
                const SizedBox(width: 5),
              ],
              Text(
                label ?? context.l.delete,
                style: TextStyle(
                  fontSize: compact ? 13 : 14,
                  fontWeight: FontWeight.w500,
                  color: fgColor,
                  locale: Tok.of(context).hanLocale,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
