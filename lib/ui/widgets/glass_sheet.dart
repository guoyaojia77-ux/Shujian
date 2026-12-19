import 'package:material_ui/material_ui.dart';

import '../../design/fx.dart';
import '../theme/tokens.dart';

/// 统一的毛玻璃底部面板（视觉语言 v2）：
/// 透出底层页面色光，配超椭圆圆角与玻璃边缘反光；内部不再嵌套 [Glass]。
/// 弹出输入法时整块面板浮到输入法上面（高度不够就让内容在里面滚），内容自己不用再管输入法（作者 12-19：被输入法盖住）。
Future<T?> showGlassBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showHandle = true,
}) {
  final tok = Tok.of(context);
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Tok.transparent,
    barrierColor: tok.scrim,
    elevation: 0,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: true,
    builder: (sheetContext) {
      final t = Tok.of(sheetContext);
      final bottomPad = MediaQuery.paddingOf(sheetContext).bottom;
      final keyboard = MediaQuery.viewInsetsOf(sheetContext).bottom;
      return Padding(
        padding: EdgeInsets.fromLTRB(10, 0, 10, keyboard > 0 ? keyboard + 10 : (bottomPad > 0 ? bottomPad : 10)),
        child: Glass(
          radius: Tok.sheetRadius,
          blur: 34,
          tint: t.glassSheetTint,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showHandle && enableDrag)
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(top: 10, bottom: 2),
                      decoration: ShapeDecoration(
                        color: t.label3.withValues(alpha: 0.45),
                        shape: Fx.squircle(2),
                      ),
                    ),
                  ),
                Flexible(child: builder(sheetContext)),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 玻璃面板里的菜单行：使用 [Pressable] 替代 [ListTile]/[InkWell]，彻底去掉灰色水波纹。
class GlassSheetActionRow extends StatelessWidget {
  final IconData? leadingIcon;
  final Color? leadingColor;
  final String title;
  final String? subtitle;
  final bool selected;
  final bool disabled;
  final IconData? trailingIcon;
  final Widget? trailing;
  final VoidCallback? onTap;

  const GlassSheetActionRow({
    super.key,
    this.leadingIcon,
    this.leadingColor,
    required this.title,
    this.subtitle,
    this.selected = false,
    this.disabled = false,
    this.trailingIcon,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final fg = disabled ? tok.label3 : tok.label;
    final subColor = disabled ? tok.label3 : tok.label2;
    return Pressable(
      onTap: onTap,
      pressedScale: 0.98,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            if (leadingIcon != null) ...[
              Icon(
                leadingIcon,
                size: 20,
                color: leadingColor ?? (disabled ? tok.label3 : (selected ? tok.accent : tok.label)),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tok.bodyStyle.copyWith(
                      fontSize: 15.5,
                      fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                      color: fg,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tok.microStyle.copyWith(color: subColor),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else if (selected)
              Icon(Icons.check_rounded, size: 19, color: tok.accent)
            else if (trailingIcon != null)
              Icon(trailingIcon, size: 19, color: disabled ? tok.label3 : tok.label2),
          ],
        ),
      ),
    );
  }
}

/// 面板内轻量化缩进分隔线（视觉语言 v2：非要分隔时只用缩进的半透明线）。
class SoftInsetDivider extends StatelessWidget {
  final double indent;
  final double verticalMargin;
  const SoftInsetDivider({super.key, this.indent = 16, this.verticalMargin = 4});

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: indent, vertical: verticalMargin),
      child: Container(
        height: 0.75,
        color: tok.sep.withValues(alpha: tok.dark ? 0.14 : 0.08),
      ),
    );
  }
}
