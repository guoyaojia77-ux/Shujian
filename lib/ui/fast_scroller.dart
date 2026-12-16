import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// 长列表的快速滚动条：右缘一根细滑块，按住拖动按比例跳，左侧气泡显示当前位置的标签。
///
/// 为几千章的目录而做——手指滑几十屏不现实。内容不到三屏时不出现。
/// 只管「滚到哪」，不管列表内容；[labelAt] 把 0..1 的位置换成要在气泡里显示的字。
class FastScroller extends StatefulWidget {
  final ScrollController controller;
  final Widget child;
  final String Function(double fraction)? labelAt;
  final Color accent;
  final bool dark;

  const FastScroller({
    super.key,
    required this.controller,
    required this.child,
    required this.accent,
    required this.dark,
    this.labelAt,
  });

  @override
  State<FastScroller> createState() => _FastScrollerState();
}

class _FastScrollerState extends State<FastScroller> {
  static const _thumbH = 44.0;
  static const _gutter = 28.0; // 右缘可抓的宽度，比滑块宽，手指好抓
  bool dragging = false;
  bool visible = false;
  Timer? hide;
  int lastTick = -1;

  ScrollController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onScroll);
    // 首帧布局后才知道内容多长：那时判断要不要出现，并像 iOS 一样把滑块亮一下，告诉人这里能拖
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_worth) return;
      setState(() => visible = true);
      _scheduleHide();
    });
  }

  @override
  void didUpdateWidget(FastScroller old) {
    super.didUpdateWidget(old);
    if (old.controller != c) {
      old.controller.removeListener(_onScroll);
      c.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    hide?.cancel();
    c.removeListener(_onScroll);
    super.dispose();
  }

  bool get _worth => c.hasClients && c.position.hasContentDimensions && c.position.maxScrollExtent > c.position.viewportDimension * 2;

  double get _fraction {
    if (!c.hasClients || !c.position.hasContentDimensions) return 0;
    final max = c.position.maxScrollExtent;
    return max <= 0 ? 0 : (c.offset / max).clamp(0.0, 1.0);
  }

  void _onScroll() {
    if (!_worth) return;
    if (!visible) setState(() => visible = true);
    _scheduleHide();
    setState(() {}); // 滑块跟着走
  }

  void _scheduleHide() {
    hide?.cancel();
    if (dragging) return;
    hide = Timer(const Duration(milliseconds: 1200), () {
      if (mounted && !dragging) setState(() => visible = false);
    });
  }

  void _dragTo(double dy, double height) {
    final track = height - _thumbH;
    if (track <= 0) return;
    final f = ((dy - _thumbH / 2) / track).clamp(0.0, 1.0);
    c.jumpTo(f * c.position.maxScrollExtent);
    // 每跨过约 2% 给一下轻触感，像拨过刻度
    final tick = (f * 50).floor();
    if (tick != lastTick) {
      lastTick = tick;
      HapticFeedback.selectionClick();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final h = box.maxHeight;
      final top = _fraction * (h - _thumbH);
      final show = _worth && (visible || dragging);
      final thumbColor = dragging ? widget.accent : (widget.dark ? Colors.white : Colors.black).withValues(alpha: .28);
      final label = dragging && widget.labelAt != null ? widget.labelAt!(_fraction) : null;
      return Stack(children: [
        widget.child,
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: _gutter,
          child: IgnorePointer(
            ignoring: !_worth,
            child: GestureDetector(
              key: const ValueKey('fast_scroller_gutter'),
              behavior: HitTestBehavior.translucent,
              onVerticalDragStart: (d) {
                hide?.cancel();
                setState(() => dragging = visible = true);
                _dragTo(d.localPosition.dy, h);
              },
              onVerticalDragUpdate: (d) => _dragTo(d.localPosition.dy, h),
              onVerticalDragEnd: (_) {
                setState(() => dragging = false);
                _scheduleHide();
              },
              onVerticalDragCancel: () {
                setState(() => dragging = false);
                _scheduleHide();
              },
              child: AnimatedOpacity(
                opacity: show ? 1 : 0,
                duration: Duration(milliseconds: show ? 120 : 360),
                child: Stack(children: [
                  AnimatedPositioned(
                    duration: Duration.zero,
                    top: top,
                    right: 6,
                    child: AnimatedContainer(
                      key: const ValueKey('fast_scroller_thumb'),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutBack,
                      width: dragging ? 8 : 4,
                      height: _thumbH,
                      decoration: BoxDecoration(color: thumbColor, borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
        // 气泡：拖动时浮在滑块左边，显示此处的章名
        if (label != null)
          Positioned(
            right: _gutter + 6,
            top: (top + _thumbH / 2 - 22).clamp(0.0, h - 44),
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: .85, end: 1),
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                builder: (_, s, child) => Transform.scale(scale: s, alignment: Alignment.centerRight, child: child),
                child: Container(
                  key: const ValueKey('fast_scroller_bubble'),
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .66),
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: widget.dark ? const Color(0xF22C2C2E) : const Color(0xF2FFFFFF),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .14), blurRadius: 18, offset: const Offset(0, 6))],
                  ),
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: widget.dark ? Colors.white : Colors.black87)),
                ),
              ),
            ),
          ),
      ]);
    });
  }
}
