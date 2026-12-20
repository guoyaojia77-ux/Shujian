import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';
import '../theme/tokens.dart';
import 'fluid_transition.dart';

class NavTabItem {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  const NavTabItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

/// 手机端底部毛玻璃三栏导航胶囊（主页 / 书库 / 便签）。
///
/// 切换动效：
/// - 整体使用 [Glass] 浮在内容之上，选中块沿 [Fx.spring] 弹性滑动（采用分数对齐，胶囊缩放宽度时依然严丝合缝）；
/// - 切到便签出现右侧「＋」玻璃圆钮时，由同一套 [AnimationController] 同步驱动：
///   胶囊按 [Fx.spring] 弹性缩短让位，「＋」从 0.4 放大带微回弹并淡入；
///   切走时反向收回并在结束后卸载「＋」，中间无跳动、无窄屏溢出；
/// - 开启系统「减少动态效果」时不缩放不回弹，仅做 120ms 柔和淡入淡出。
// 标签上方的小圆钮：直径比胶囊（62）略小一圈，和胶囊隔开一段，
// 落在「上方内容 ↔ 胶囊」之间那道空隙偏下的位置（作者 12-19 看真机后定）。
const double _accessorySize = 56;
const double _accessoryGap = 18;

class FloatingCapsuleBar extends StatefulWidget {
  final int currentIndex;
  final List<NavTabItem> items;
  final ValueChanged<int> onTap;
  final Widget? trailingAction;

  /// 悬在某个标签正上方的小按钮（如主页上「便签」标签上方的「＋」）：index 指哪个标签，visible 控制弹性出现 / 收起。
  /// 胶囊会把自己的高度往上加出这一截，按钮才点得到（Flutter 不把胶囊外的触点交给胶囊里的子组件）。
  final ({int index, bool visible, Widget child})? tabAccessory;
  final double trailingActionSize;
  final double trailingGap;

  const FloatingCapsuleBar({
    super.key,
    required this.currentIndex,
    required this.items,
    required this.onTap,
    this.trailingAction,
    this.tabAccessory,
    this.trailingActionSize = 56.0,
    this.trailingGap = 12.0,
  });

  @override
  State<FloatingCapsuleBar> createState() => _FloatingCapsuleBarState();
}

class _FloatingCapsuleBarState extends State<FloatingCapsuleBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _trailingCtrl;
  Widget? _cachedTrailing;

  @override
  void initState() {
    super.initState();
    _cachedTrailing = widget.trailingAction;
    _trailingCtrl = AnimationController(
      vsync: this,
      duration: Fx.medium,
      value: widget.trailingAction != null ? 1.0 : 0.0,
    );
    _trailingCtrl.addStatusListener(_handleTrailingStatus);
  }

  void _handleTrailingStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        widget.trailingAction == null &&
        _cachedTrailing != null) {
      setState(() => _cachedTrailing = null);
    }
  }

  @override
  void didUpdateWidget(covariant FloatingCapsuleBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final hasTrailing = widget.trailingAction != null;
    final hadTrailing = oldWidget.trailingAction != null;
    if (hasTrailing) {
      _cachedTrailing = widget.trailingAction;
    }
    if (hasTrailing != hadTrailing) {
      final still = Fx.reduceMotion(context);
      _trailingCtrl.duration = still ? kReduceMotionFadeDuration : Fx.medium;
      if (hasTrailing) {
        _trailingCtrl.forward();
      } else {
        _trailingCtrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _trailingCtrl.removeStatusListener(_handleTrailingStatus);
    _trailingCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final still = Fx.reduceMotion(context);
    final count = widget.items.isEmpty ? 1 : widget.items.length;
    final safeIndex = widget.items.isEmpty ? 0 : widget.currentIndex.clamp(0, widget.items.length - 1);
    final alignX = count <= 1 ? 0.0 : -1.0 + (2.0 * safeIndex) / (count - 1);
    final activeTrailing = widget.trailingAction ?? _cachedTrailing;
    final btnSize = widget.trailingActionSize;
    final gap = widget.trailingGap;

    final capsuleBody = Glass(
      radius: Tok.navRadius,
      padding: const EdgeInsets.all(5),
      child: Stack(
        children: [
          // 弹性滑动的亮玻璃选中块：基于分数对齐，在胶囊宽度弹性伸缩期间也能平滑贴合目标槽位
          Positioned.fill(
            child: AnimatedAlign(
              duration: still ? Duration.zero : Fx.medium,
              curve: Fx.spring,
              alignment: Alignment(alignX, 0),
              child: FractionallySizedBox(
                key: const ValueKey('phone_nav_sliding_pill'),
                widthFactor: 1 / count,
                heightFactor: 1,
                child: _SelectedGlassPill(
                  tok: tok,
                  radius: Tok.navRadius - 5,
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < widget.items.length; i++)
                Expanded(
                  child: _CapsuleTabButton(
                    item: widget.items[i],
                    selected: i == safeIndex,
                    tok: tok,
                    still: still,
                    onTap: () => widget.onTap(i),
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        Tok.pageInset,
        0,
        Tok.pageInset,
        bottomInset + Tok.navBottomMargin,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
          final rowMaxWidth = math.min(availWidth, 420.0);
          final fullCapsuleWidth = math.min(availWidth, 360.0);
          // 胶囊最窄 160，但绝不宽过可用宽度：小窗/分屏/超大字号下可用宽度可能不足 160，
          // 之前把 160 当硬下限，clamp(160, totalWidth) 下限大于上限直接抛 ArgumentError（12-19 华为诊断）
          final minCapsuleWidth = math.min(160.0, availWidth);
          final compactCapsuleWidth = math.min(
            math.min(300.0, availWidth),
            math.max(minCapsuleWidth, rowMaxWidth - btnSize - gap),
          );
          final compactRowWidth = math.min(availWidth, compactCapsuleWidth + gap + btnSize);

          return Center(
            heightFactor: 1,
            child: AnimatedBuilder(
              animation: _trailingCtrl,
              child: capsuleBody,
              builder: (context, child) {
                final raw = _trailingCtrl.value.clamp(0.0, 1.0);
                final reversing = _trailingCtrl.status == AnimationStatus.reverse;
                final s = still
                    ? raw
                    : (reversing
                        ? Fx.fluid.flipped.transform(raw)
                        : Fx.spring.transform(raw));
                final sClamped = s.clamp(0.0, 1.0);

                // 胶囊与「＋」严格由同一进度驱动：总宽始终 ≤ availWidth，不跳动不溢出
                final totalWidth = ui.lerpDouble(fullCapsuleWidth, compactRowWidth, sClamped)!;
                final capsuleWidth = ui
                    .lerpDouble(fullCapsuleWidth, compactCapsuleWidth, s)!
                    .clamp(minCapsuleWidth, totalWidth);

                final showTrailing =
                    activeTrailing != null && (widget.trailingAction != null || raw > 0.0);
                final trailingScale = still ? 1.0 : (0.4 + 0.6 * s).clamp(0.4, 1.12);
                final trailingOpacity = still
                    ? raw
                    : (reversing ? raw : Curves.easeOut.transform(raw)).clamp(0.0, 1.0);
                final trailingSlideX = still ? 0.0 : -(1.0 - sClamped) * 16.0;

                final acc = widget.tabAccessory;
                final accTop = acc == null ? 0.0 : _accessorySize + _accessoryGap;
                final accLeft = acc == null
                    ? 0.0
                    : 5 + (capsuleWidth - 10) * (acc.index.clamp(0, count - 1) + 0.5) / count - _accessorySize / 2;

                return SizedBox(
                  width: totalWidth,
                  height: Tok.navCapsuleHeight + accTop,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerLeft,
                    children: [
                      if (acc != null)
                        Positioned(
                          left: accLeft,
                          top: 0,
                          width: _accessorySize,
                          height: _accessorySize,
                          child: FluidPresence(
                            visible: acc.visible,
                            slideOffset: const Offset(0, 14),
                            beginScale: 0.5,
                            child: acc.child,
                          ),
                        ),
                      if (showTrailing)
                        Positioned(
                          right: 0,
                          top: accTop + (Tok.navCapsuleHeight - btnSize) / 2,
                          width: btnSize,
                          height: btnSize,
                          child: IgnorePointer(
                            ignoring: widget.trailingAction == null,
                            child: Opacity(
                              opacity: trailingOpacity,
                              child: Transform.translate(
                                offset: Offset(trailingSlideX, 0),
                                child: Transform.scale(
                                  scale: trailingScale,
                                  child: activeTrailing,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        left: 0,
                        top: accTop,
                        child: SizedBox(
                          key: const ValueKey('phone_bottom_nav_capsule'),
                          width: capsuleWidth,
                          height: Tok.navCapsuleHeight,
                          child: child,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// iPad（宽度 ≥ 700）顶部正中毛玻璃胶囊导航：主页 / 书库 / 便签 / 🔍，选中块带弹性滑动。
class TabletTopNavCapsule extends StatelessWidget {
  static const double _tabWidth = 72.0;
  static const double _searchWidth = 50.0;

  final int currentIndex;
  final List<String> tabLabels;
  final bool searchSelected;
  final ValueChanged<int> onTapTab;
  final VoidCallback onTapSearch;

  const TabletTopNavCapsule({
    super.key,
    required this.currentIndex,
    required this.tabLabels,
    required this.searchSelected,
    required this.onTapTab,
    required this.onTapSearch,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final safeIndex = tabLabels.isEmpty ? 0 : currentIndex.clamp(0, tabLabels.length - 1);
    final indicatorLeft = searchSelected ? tabLabels.length * _tabWidth : safeIndex * _tabWidth;
    final indicatorWidth = searchSelected ? _searchWidth : _tabWidth;
    final innerWidth = tabLabels.length * _tabWidth + _searchWidth;

    return SizedBox(
      key: const ValueKey('ipad_top_nav_capsule'),
      height: 44,
      child: Glass(
        radius: 22,
        padding: const EdgeInsets.all(4),
        child: SizedBox(
          width: innerWidth,
          height: 36,
          child: Stack(
            children: [
              AnimatedPositioned(
                key: const ValueKey('ipad_nav_sliding_pill'),
                duration: still ? Duration.zero : Fx.medium,
                curve: Fx.spring,
                left: indicatorLeft,
                top: 0,
                bottom: 0,
                width: indicatorWidth,
                child: _SelectedGlassPill(tok: tok, radius: 18),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < tabLabels.length; i++)
                    SizedBox(
                      width: _tabWidth,
                      height: 36,
                      child: _TabletCapsuleTextTab(
                        label: tabLabels[i],
                        selected: !searchSelected && safeIndex == i,
                        tok: tok,
                        still: still,
                        onTap: () => onTapTab(i),
                      ),
                    ),
                  SizedBox(
                    width: _searchWidth,
                    height: 36,
                    child: _TabletCapsuleSearchTab(
                      selected: searchSelected,
                      tok: tok,
                      onTap: onTapSearch,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 玻璃胶囊内部的「更亮小玻璃」选中滑块。
class _SelectedGlassPill extends StatelessWidget {
  final Tok tok;
  final double radius;

  const _SelectedGlassPill({required this.tok, required this.radius});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tok.glassPillActiveFill,
        shape: Fx.squircle(
          radius,
          side: BorderSide(color: tok.glassPillActiveRim, width: 0.75),
        ),
        shadows: [
          BoxShadow(
            color: tok.shadow.withValues(alpha: tok.dark ? 0.30 : 0.08),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _TabletCapsuleTextTab extends StatelessWidget {
  final String label;
  final bool selected;
  final Tok tok;
  final bool still;
  final VoidCallback onTap;

  const _TabletCapsuleTextTab({
    required this.label,
    required this.selected,
    required this.tok,
    required this.still,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      pressedScale: 0.94,
      child: Center(
        child: AnimatedDefaultTextStyle(
          duration: still ? kReduceMotionFadeDuration : Fx.quick,
          curve: Fx.fluid,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? tok.label : tok.label2,
            height: 1.2,
            locale: Tok.of(context).hanLocale,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

class _TabletCapsuleSearchTab extends StatelessWidget {
  final bool selected;
  final Tok tok;
  final VoidCallback onTap;

  const _TabletCapsuleSearchTab({
    required this.selected,
    required this.tok,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      key: const ValueKey('ipad_top_nav_search_btn'),
      onTap: onTap,
      pressedScale: 0.92,
      child: Center(
        child: Icon(
          Icons.search_rounded,
          size: 19,
          color: selected ? tok.accent : tok.label2,
        ),
      ),
    );
  }
}

class _CapsuleTabButton extends StatelessWidget {
  final NavTabItem item;
  final bool selected;
  final Tok tok;
  final bool still;
  final VoidCallback onTap;

  const _CapsuleTabButton({
    required this.item,
    required this.selected,
    required this.tok,
    required this.still,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      pressedScale: 0.94,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedScale(
            scale: (!still && selected) ? 1.06 : 1.0,
            duration: still ? Duration.zero : Fx.medium,
            curve: Fx.spring,
            child: Icon(
              selected ? item.activeIcon : item.icon,
              size: 21,
              color: selected ? tok.accent : tok.label2,
            ),
          ),
          const SizedBox(height: 2),
          AnimatedDefaultTextStyle(
            duration: still ? kReduceMotionFadeDuration : Fx.quick,
            curve: Fx.fluid,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? tok.label : tok.label2,
              height: 1.2,
              locale: Tok.of(context).hanLocale,
            ),
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
