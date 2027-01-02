import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';
import '../theme/tokens.dart';

/// 设置里的分段选择：标题 + 一排选项，选中的那格有一块滑动的白底。
class SegmentedSection<T> extends StatelessWidget {
  final IconData icon;
  final String title;
  final String keyPrefix;
  final List<T> options;
  final T value;
  final String Function(T) labelOf;
  final String Function(T) nameOf;
  final ValueChanged<T> onSelect;

  const SegmentedSection({
    super.key,
    required this.icon,
    required this.title,
    required this.keyPrefix,
    required this.options,
    required this.value,
    required this.labelOf,
    required this.nameOf,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final mode = value;
    final selectedIndex = options.indexOf(mode).clamp(0, options.length - 1);
    final alignX = -1.0 + (2.0 * selectedIndex / (options.length - 1));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: tok.label2),
            const SizedBox(width: 8),
            Flexible(child: Text(title, style: tok.cardTitleStyle)),
          ],
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: ShapeDecoration(
            color: tok.fill2.withValues(alpha: tok.dark ? 0.85 : 0.90),
            shape: Fx.squircle(18),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: SizedBox(
              height: 40,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedAlign(
                      duration: still ? Duration.zero : Fx.medium,
                      curve: Fx.spring,
                      alignment: Alignment(alignX, 0),
                      child: FractionallySizedBox(
                        widthFactor: 1 / options.length,
                        heightFactor: 1,
                        child: DecoratedBox(
                          key: ValueKey('${keyPrefix}_sliding_pill'),
                          decoration: ShapeDecoration(
                            color: tok.card,
                            shape: Fx.squircle(14),
                            shadows: [
                              BoxShadow(
                                color: tok.shadow.withValues(alpha: tok.dark ? 0.35 : 0.08),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final item in options)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: item == mode,
                            label: labelOf(item),
                            child: Pressable(
                              key: ValueKey('${keyPrefix}_${nameOf(item)}'),
                              onTap: () => onSelect(item),
                              pressedScale: 0.95,
                              child: Center(
                                child: AnimatedDefaultTextStyle(
                                  duration: still ? Duration.zero : Fx.quick,
                                  curve: Fx.fluid,
                                  style: tok.actionStyle.copyWith(
                                    fontSize: 14,
                                    fontWeight: item == mode ? FontWeight.w600 : FontWeight.w400,
                                    color: item == mode ? tok.label : tok.label2,
                                  ),
                                  child: Text(labelOf(item), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
