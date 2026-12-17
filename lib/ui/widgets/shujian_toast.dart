import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import 'fluid_transition.dart';
import '../../l10n/l10n.dart';

/// 底部毛玻璃胶囊提示条控制器，全局维护当前可见的提示条（新提示自动替换旧提示）。
///
/// 视觉语言 v2 + 任务书 09：
/// - 跟随明暗主题实时更新：浅色用浅色玻璃配深色字与朱砂「撤销」，深色用深色玻璃配浅色字与琥珀「撤销」；
/// - 每次展示绑定独立的 [_ToastHandle]，计时到期或点击操作直接移除自身，不依赖外部静态引用比对，
///   且 `OverlayEntry(maintainState: true)` 保证压栈/换主题时不被卸载成僵尸浮层；
/// - 页面或测试卸载 Overlay 时，[_ToastLifetime] 的 dispose 自动取消计时器，不留挂起 Timer。
abstract final class ShujianToast {
  static _ToastHandle? _current;

  static void dismiss() {
    final prev = _current;
    _current = null;
    prev?.remove();
  }

  static void show(
    BuildContext context, {
    required String message,
    String? actionLabel,
    FutureOr<void> Function()? onAction,
    Duration duration = const Duration(seconds: 4),
    double bottomOffset = 96.0,
  }) {
    dismiss();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    // 找不到 Overlay 是调用方传错了 context（比如已经关掉的页面）：开发期直接报出来，不能悄悄不显示
    assert(overlay != null, 'ShujianToast.show 找不到 Overlay：传入的 context 不在 Navigator/Overlay 之下（「$message」没显示出来）');
    if (overlay == null) return;
    final diagnostics = context.getInheritedWidgetOfExactType<AppScope>()?.services.diagnostics;

    late final _ToastHandle handle;
    handle = _ToastHandle(
      onRemoved: () {
        if (identical(_current, handle)) {
          _current = null;
        }
      },
      entry: OverlayEntry(
        maintainState: true,
        builder: (overlayContext) {
          final bottomPadding = MediaQuery.of(overlayContext).padding.bottom;
          return _ToastLifetime(
            handle: handle,
            duration: duration,
            child: Positioned(
              left: Tok.pageInset,
              right: Tok.pageInset,
              bottom: bottomPadding + bottomOffset,
              child: Center(
                // 纯文字提示没有可点的东西，不该挡住下面的按钮：点击穿透；带「撤销」时照常接收点击。
                child: IgnorePointer(
                  ignoring: actionLabel == null || onAction == null,
                  child: Material(
                    color: Tok.transparent,
                    child: _ToastCapsule(
                      message: message,
                      actionLabel: actionLabel,
                      onAction: onAction == null
                          ? null
                          : () async {
                              handle.remove();
                              try {
                                await onAction();
                              } catch (err, st) {
                                diagnostics?.record(
                                  DiagLevel.error,
                                  'undo',
                                  context.l.undoFailed,
                                  error: err,
                                  stack: st,
                                );
                                if (overlay.mounted) {
                                  show(
                                    overlay.context,
                                    message: context.l.undoFailedWith(err),
                                    duration: const Duration(seconds: 5),
                                    bottomOffset: bottomOffset,
                                  );
                                }
                              }
                            },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    _current = handle;
    overlay.insert(handle.entry);
  }
}

/// 单条提示条的独立生命周期句柄：自身负责计时取消与 OverlayEntry 移除，绝不会因外部状态清空而卡死。
class _ToastHandle {
  final OverlayEntry entry;
  final VoidCallback onRemoved;
  Timer? _timer;
  bool _removed = false;

  _ToastHandle({
    required this.entry,
    required this.onRemoved,
  });

  bool get isRemoved => _removed;

  void startTimer(Duration duration) {
    if (_removed) return;
    _timer?.cancel();
    _timer = Timer(duration, remove);
  }

  void cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void remove() {
    if (_removed) return;
    _removed = true;
    cancelTimer();
    onRemoved();
    if (entry.mounted) {
      entry.remove();
    }
  }
}

class _ToastLifetime extends StatefulWidget {
  final _ToastHandle handle;
  final Duration duration;
  final Widget child;

  const _ToastLifetime({
    required this.handle,
    required this.duration,
    required this.child,
  });

  @override
  State<_ToastLifetime> createState() => _ToastLifetimeState();
}

class _ToastLifetimeState extends State<_ToastLifetime> {
  @override
  void initState() {
    super.initState();
    widget.handle.startTimer(widget.duration);
  }

  @override
  void dispose() {
    // 仅取消计时器以防测试/卸载后残留挂起 Timer，绝不篡改全局句柄引用。
    widget.handle.cancelTimer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _ToastCapsule extends StatelessWidget {
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _ToastCapsule({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final capsule = ConstrainedBox(
      key: const ValueKey('shujian_toast_capsule'),
      constraints: const BoxConstraints(maxWidth: 420),
      child: Glass(
        radius: 24,
        blur: 28,
        tint: tok.toastBg,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: tok.toastText,
                  height: 1.35,
                  locale: Tok.of(context).hanLocale,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(width: 12),
              Pressable(
                key: const ValueKey('shujian_toast_action'),
                onTap: onAction,
                pressedScale: 0.93,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tok.toastActionFg.withValues(alpha: tok.dark ? 0.18 : 0.12),
                    shape: Fx.squircle(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: Text(
                      actionLabel!,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: tok.toastActionFg,
                        locale: Tok.of(context).hanLocale,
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

    if (still) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: kReduceMotionFadeDuration,
        builder: (_, v, c) => Opacity(opacity: v.clamp(0.0, 1.0), child: c),
        child: capsule,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Fx.medium,
      curve: Fx.spring,
      builder: (_, v, c) {
        final t = v.clamp(0.0, 1.0);
        final scale = (0.94 + 0.06 * v).clamp(0.94, 1.04);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * 12),
            child: Transform.scale(
              scale: scale,
              child: c,
            ),
          ),
        );
      },
      child: capsule,
    );
  }
}
