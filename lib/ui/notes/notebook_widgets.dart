import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../contracts/repositories.dart';
import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import '../widgets/fluid_transition.dart';
import '../widgets/formatters.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/highlight_card.dart';
import '../widgets/two_step_confirm_button.dart';
import '../../l10n/l10n.dart';

/// 文件夹形状卡片绘制器（视觉语言 v2）：
/// - 笔记库颜色标签改为柔和渐变的色块（不再是一根细条），从文件夹耳标自然晕染到卡面；
/// - 前面主体采用连续曲率超椭圆口袋与柔和层次阴影。
class FolderCardVisual extends StatelessWidget {
  final FolderColor color;
  final Widget? child;
  final double borderRadius;

  const FolderCardVisual({
    super.key,
    required this.color,
    this.child,
    this.borderRadius = 22.0,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final startColor = tok.folderColor(color);
    final endColor = tok.folderGradientEnd(color);

    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: Fx.squircle(borderRadius),
        shadows: tok.cardShadow,
      ),
      child: CustomPaint(
        painter: _FolderShapePainter(
          backColor: tok.folderBack,
          frontColor: tok.cardTranslucent,
          gradientStart: startColor,
          gradientEnd: endColor,
          borderColor: tok.sep.withValues(alpha: tok.dark ? 0.16 : 0.08),
          radius: borderRadius,
          dark: tok.dark,
        ),
        child: child ?? const SizedBox.expand(),
      ),
    );
  }
}

class _FolderShapePainter extends CustomPainter {
  final Color backColor;
  final Color frontColor;
  final Color gradientStart;
  final Color gradientEnd;
  final Color borderColor;
  final double radius;
  final bool dark;

  const _FolderShapePainter({
    required this.backColor,
    required this.frontColor,
    required this.gradientStart,
    required this.gradientEnd,
    required this.borderColor,
    required this.radius,
    required this.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final tabH = (h * 0.17).clamp(14.0, 24.0);
    final tabW = w * 0.48;
    final bodyTop = tabH + 6;

    // 1. 背面柔和渐变文件夹底板（耳标区域呈现饱满柔和的渐变色块）
    final backPath = Path()
      ..moveTo(0, radius * 0.65)
      ..quadraticBezierTo(0, 0, radius * 0.65, 0)
      ..lineTo(tabW - radius * 0.45, 0)
      ..quadraticBezierTo(tabW + 2, 0, tabW + 10, tabH * 0.6)
      ..lineTo(tabW + 16, tabH)
      ..lineTo(w - radius * 0.75, tabH)
      ..quadraticBezierTo(w, tabH, w, tabH + radius * 0.75)
      ..lineTo(w, h - radius)
      ..quadraticBezierTo(w, h, w - radius, h)
      ..lineTo(radius, h)
      ..quadraticBezierTo(0, h, 0, h - radius)
      ..close();

    final backRect = Offset.zero & size;
    final backPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(backColor, gradientStart, dark ? 0.48 : 0.36)!,
          Color.lerp(backColor, gradientEnd, dark ? 0.24 : 0.16)!,
        ],
      ).createShader(backRect);
    canvas.drawPath(backPath, backPaint);

    // 2. 左上渐变色块（柔和双色渐变块，露出在耳标与前袋之间）
    final swatchRect = Rect.fromLTWH(8, 5, (tabW - 6).clamp(38.0, w * 0.56), bodyTop + 14);
    final swatchShape = RSuperellipse.fromRectAndRadius(
      swatchRect,
      const Radius.circular(11),
    );
    final swatchPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [gradientStart, gradientEnd],
      ).createShader(swatchRect);
    canvas.drawRSuperellipse(swatchShape, swatchPaint);

    // 3. 前面超椭圆主体口袋 + 顶部极浅色光晕染
    final frontRect = Rect.fromLTWH(0, bodyTop, w, h - bodyTop);
    final frontShape = RSuperellipse.fromRectAndRadius(
      frontRect,
      Radius.circular(radius),
    );
    canvas.drawRSuperellipse(frontShape, Paint()..color = frontColor);

    final washPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          gradientStart.withValues(alpha: dark ? 0.16 : 0.12),
          gradientEnd.withValues(alpha: dark ? 0.04 : 0.03),
          Tok.transparent,
        ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(frontRect);
    canvas.drawRSuperellipse(frontShape, washPaint);

    canvas.drawRSuperellipse(
      RSuperellipse.fromRectAndRadius(frontRect.deflate(0.4), Radius.circular(radius)),
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75,
    );
  }

  @override
  bool shouldRepaint(covariant _FolderShapePainter oldDelegate) =>
      oldDelegate.backColor != backColor ||
      oldDelegate.frontColor != frontColor ||
      oldDelegate.gradientStart != gradientStart ||
      oldDelegate.gradientEnd != gradientEnd ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.radius != radius ||
      oldDelegate.dark != dark;
}

/// 新建 / 编辑笔记库毛玻璃弹窗（照 ColorOS 笔记 03 + 视觉语言 v2）：
/// - 名称输入框（左侧文件夹图标随颜色变色）
/// - 七个色点（FolderColor，带按压回弹）
/// - 描述输入框
/// - 底部「取消 / 保存」，名称为空时「保存」不可点
Future<T?> showNotebookEditorDialog<T>(
  BuildContext context, {
  required String title,
  String initialName = '',
  FolderColor initialColor = FolderColor.orange,
  String initialDescription = '',
  required Future<T> Function(String name, FolderColor color, String description) onSave,
}) {
  final tok = Tok.of(context);
  return showDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierColor: tok.scrim,
    builder: (dialogContext) => _NotebookEditorDialog<T>(
      title: title,
      initialName: initialName,
      initialColor: initialColor,
      initialDescription: initialDescription,
      onSave: onSave,
    ),
  );
}

class _NotebookEditorDialog<T> extends StatefulWidget {
  final String title;
  final String initialName;
  final FolderColor initialColor;
  final String initialDescription;
  final Future<T> Function(String name, FolderColor color, String description) onSave;

  const _NotebookEditorDialog({
    required this.title,
    required this.initialName,
    required this.initialColor,
    required this.initialDescription,
    required this.onSave,
  });

  @override
  State<_NotebookEditorDialog<T>> createState() => _NotebookEditorDialogState<T>();
}

class _NotebookEditorDialogState<T> extends State<_NotebookEditorDialog<T>> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late FolderColor _selectedColor;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _descCtrl = TextEditingController(text: widget.initialDescription);
    _selectedColor = widget.initialColor;
    _nameCtrl.addListener(_onNameChanged);
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onNameChanged);
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _onNameChanged() {
    setState(() {
      if (_errorText != null) _errorText = null;
    });
  }

  bool get _canSave => !_saving && _nameCtrl.text.trim().isNotEmpty;

  Future<void> _handleSave() async {
    if (!_canSave) return;
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      final result = await widget.onSave(
        _nameCtrl.text.trim(),
        _selectedColor,
        _descCtrl.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop(result);
      }
    } catch (err, st) {
      if (mounted) {
        final diagnostics = context.getInheritedWidgetOfExactType<AppScope>()?.services.diagnostics;
        diagnostics?.record(DiagLevel.error, widget.title, '${widget.title} 失败', error: err, stack: st);
        final msg = err is DataException ? '${err.op}: ${err.message}' : err.toString();
        setState(() {
          _saving = false;
          _errorText = msg;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final activeColor = tok.folderColor(_selectedColor);

    return Dialog(
      backgroundColor: Tok.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: Glass(
        radius: Tok.sheetRadius,
        blur: 34,
        tint: tok.glassSheetTint,
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: tok.groupTitleStyle.copyWith(fontSize: 18),
                ),
                const SizedBox(height: 18),
                // 名称 + 七个色点容器
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tok.fill2.withValues(alpha: 0.78),
                    shape: Fx.squircle(18),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.folder_rounded,
                              key: const ValueKey('notebook_editor_folder_icon'),
                              size: 26,
                              color: activeColor,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                key: const ValueKey('notebook_name_field'),
                                controller: _nameCtrl,
                                autofocus: widget.initialName.isEmpty,
                                style: tok.bodyStyle,
                                textInputAction: TextInputAction.next,
                                decoration: InputDecoration(
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 6),
                                  hintText: context.l.notebookNameHint,
                                  hintStyle: tok.bodyStyle.copyWith(color: tok.label3),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (final c in FolderColor.values)
                              _FolderColorDot(
                                key: ValueKey('folder_color_${c.name}'),
                                color: tok.folderColor(c),
                                selected: c == _selectedColor,
                                onTap: () => setState(() => _selectedColor = c),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // 描述输入框容器
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tok.fill2.withValues(alpha: 0.78),
                    shape: Fx.squircle(18),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: TextField(
                      key: const ValueKey('notebook_desc_field'),
                      controller: _descCtrl,
                      maxLines: 3,
                      minLines: 3,
                      style: tok.bodyStyle.copyWith(fontSize: 15),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        isCollapsed: true,
                        hintText: context.l.notebookDescHint,
                        hintStyle: tok.metaStyle.copyWith(fontSize: 14.5, color: tok.label3),
                      ),
                    ),
                  ),
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _errorText!,
                    style: tok.metaStyle.copyWith(color: tok.danger),
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: tok.fill.withValues(alpha: 0.85),
                          foregroundColor: tok.label,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: Fx.squircle(22),
                          elevation: 0,
                        ),
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                        child: Text(context.l.cancel, style: tok.actionStyle),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('notebook_save_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: _canSave ? tok.ink : tok.fill,
                          foregroundColor: _canSave ? tok.onInk : tok.label3,
                          disabledBackgroundColor: tok.fill.withValues(alpha: 0.7),
                          disabledForegroundColor: tok.label3,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: Fx.squircle(22),
                          elevation: 0,
                        ),
                        onPressed: _canSave ? _handleSave : null,
                        child: Text(
                          _saving ? context.l.saving : context.l.save,
                          style: tok.actionStyle.copyWith(
                            color: _canSave ? tok.onInk : tok.label3,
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
    );
  }
}

class _FolderColorDot extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _FolderColorDot({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final still = Fx.reduceMotion(context);
    return Pressable(
      onTap: onTap,
      pressedScale: 0.88,
      child: AnimatedContainer(
        duration: still ? Duration.zero : Fx.quick,
        curve: Fx.spring,
        width: 32,
        height: 32,
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? color : Tok.transparent,
            width: 2,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// 底部毛玻璃弹出「选择笔记库」（照 ColorOS 笔记 06）：列出各个自建笔记库与条数，右上角「新建」。
Future<NotebookSummary?> showSelectNotebookSheet(
  BuildContext context, {
  required List<NotebookSummary> folderNotebooks,
  required Future<Folder> Function(String name, FolderColor color, String description) onCreateFolder,
}) {
  return showGlassBottomSheet<NotebookSummary>(
    context: context,
    builder: (sheetContext) {
      final t = Tok.of(sheetContext);
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.68),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Pressable(
                    onTap: () => Navigator.of(sheetContext).pop(),
                    pressedScale: 0.94,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: t.fill2.withValues(alpha: 0.85),
                        shape: Fx.squircle(17),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        child: Text(context.l.cancel, style: t.actionStyle.copyWith(fontSize: 14)),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      context.l.chooseNotebook,
                      textAlign: TextAlign.center,
                      style: t.groupTitleStyle.copyWith(fontSize: 17),
                    ),
                  ),
                  const SizedBox(width: 58),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Text(context.l.notebooks, style: t.metaStyle),
                  const Spacer(),
                  Pressable(
                    key: const ValueKey('move_sheet_new_notebook_btn'),
                    onTap: () async {
                      final created = await showNotebookEditorDialog<Folder>(
                        sheetContext,
                        title: context.l.newNotebook,
                        onSave: onCreateFolder,
                      );
                      if (created != null && sheetContext.mounted) {
                        Navigator.of(sheetContext).pop(
                          NotebookSummary(
                            kind: NotebookKind.folder,
                            id: created.id,
                            title: created.name,
                            color: created.color,
                            count: 0,
                            withNoteCount: 0,
                          ),
                        );
                      }
                    },
                    pressedScale: 0.94,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Text(
                        context.l.newItem,
                        style: t.actionStyle.copyWith(fontSize: 14, color: t.accent),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: t.fill2.withValues(alpha: 0.72),
                    shape: Tok.cardShape(),
                  ),
                  child: ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(Tok.cardRadius),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: folderNotebooks.length,
                      separatorBuilder: (_, _) => const SoftInsetDivider(indent: 16, verticalMargin: 0),
                      itemBuilder: (context, index) {
                        final nb = folderNotebooks[index];
                        final startColor = t.folderColor(nb.color ?? FolderColor.gray);
                        final endColor = t.folderGradientEnd(nb.color ?? FolderColor.gray);
                        return Pressable(
                          key: ValueKey('select_notebook_${nb.id}'),
                          onTap: () => Navigator.of(sheetContext).pop(nb),
                          pressedScale: 0.98,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            child: Row(
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: ShapeDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [startColor, endColor],
                                    ),
                                    shape: Fx.squircle(4),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    context.l.notebookTitle(nb),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.bodyStyle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text('${nb.count}', style: t.metaStyle),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 便签卡片（视觉语言 v2）：
/// 长列表单项不用 Glass，使用带透明度的实底超椭圆卡片 + [Pressable] 按压回弹；
/// - 普通便签：标题 + 两行预览 + 「yyyy/MM/dd HH:mm 更新」 + ⋮（多选态右侧变为勾选框）；
/// - 书摘便签：书名/章节 + 高亮竖线原文块（宋体）+ 笔记预览 + 「yyyy/MM/dd HH:mm 更新」 + ⋮ / 勾选框。
class NoteListCard extends StatelessWidget {
  final NoteSummary summary;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback? onMoreTap;

  const NoteListCard({
    super.key,
    required this.summary,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.onMoreTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final isExcerpt = summary.note.kind == NoteKind.excerpt;
    final hl = summary.highlight;
    final hasNoteBody = summary.note.body.trim().isNotEmpty;
    final updatedLabel = UiFormatters.formatUpdatedLabel(context.l, summary.note.updatedAt);

    return Pressable(
      key: ValueKey('note_card_${summary.note.id}'),
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: 0.975,
      child: AnimatedContainer(
        duration: still ? Duration.zero : Fx.quick,
        curve: Fx.fluid,
        padding: const EdgeInsets.all(Tok.cardPadding),
        decoration: ShapeDecoration(
          color: selected ? tok.fill2 : tok.cardTranslucent,
          shape: Fx.squircle(
            Tok.cardRadius,
            side: BorderSide(
              color: selected
                  ? tok.accent.withValues(alpha: 0.50)
                  : tok.sep.withValues(alpha: tok.dark ? 0.14 : 0.06),
              width: selected ? 1.25 : 0.75,
            ),
          ),
          shadows: tok.cardShadow,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isExcerpt) ...[
                    Row(
                      children: [
                        Icon(Icons.menu_book_rounded, size: 14, color: tok.label2),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _excerptHeaderLine(context.l, summary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tok.metaStyle.copyWith(
                              color: summary.bookDeleted ? tok.label3 : tok.label2,
                            ),
                          ),
                        ),
                        if (hasNoteBody) ...[
                          const SizedBox(width: 6),
                          const HasNoteDot(),
                        ],
                      ],
                    ),
                    if (hl != null) ...[
                      const SizedBox(height: 8),
                      ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
                          decoration: BoxDecoration(
                            color: tok.excerptBg,
                            border: Border(
                              left: BorderSide(
                                color: tok.highlightColor(hl.color),
                                width: Tok.highlightBarWidth,
                              ),
                            ),
                          ),
                          child: Text(
                            hl.text,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: tok.excerptStyle.copyWith(fontSize: 14.5, height: 1.5),
                          ),
                        ),
                      ),
                    ],
                    if (hasNoteBody) ...[
                      const SizedBox(height: 8),
                      Text(
                        summary.preview.isNotEmpty ? summary.preview : summary.note.textBody.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tok.bodyStyle.copyWith(fontSize: 14.5, height: 1.45),
                      ),
                    ],
                  ] else ...[
                    Row(
                      children: [
                        if (summary.note.pinned) ...[
                          Icon(Icons.push_pin_rounded, size: 14, color: tok.accent),
                          const SizedBox(width: 5),
                        ],
                        Expanded(
                          child: Text(
                            summary.note.stickyTitle(context.l.untitledNote),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tok.cardTitleStyle,
                          ),
                        ),
                      ],
                    ),
                    if (summary.preview.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        summary.preview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tok.metaStyle.copyWith(height: 1.45),
                      ),
                    ],
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          updatedLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tok.microStyle.copyWith(color: tok.label3),
                        ),
                      ),
                      if (!selectionMode && onMoreTap != null)
                        Pressable(
                          key: ValueKey('note_card_more_${summary.note.id}'),
                          onTap: onMoreTap,
                          pressedScale: 0.88,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 10, top: 2, bottom: 2),
                            child: Icon(Icons.more_vert_rounded, size: 17, color: tok.label3),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: still ? kReduceMotionFadeDuration : Fx.quick,
              curve: Fx.fluid,
              alignment: Alignment.centerRight,
              child: FluidPresence(
                visible: selectionMode,
                duration: Fx.quick,
                reverseDuration: Fx.quick,
                beginScale: 0.6,
                curve: Fx.spring,
                reverseCurve: Fx.fluid,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: AnimatedScale(
                    scale: (!still && selected) ? 1.08 : 1.0,
                    duration: still ? Duration.zero : Fx.quick,
                    curve: Fx.spring,
                    child: Icon(
                      selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                      size: 22,
                      color: selected ? tok.accent : tok.label3,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _excerptHeaderLine(L10n l, NoteSummary summary) {
    final parts = <String>[];
    if (summary.bookTitle != null && summary.bookTitle!.isNotEmpty) {
      parts.add(l.bookTitleQuoted(summary.bookTitle!));
    }
    final hl = summary.highlight;
    if (hl != null && hl.chapter.trim().isNotEmpty) {
      parts.add(hl.chapter.trim());
    }
    if (hl != null) {
      parts.add('${UiFormatters.progressPercent(hl.fraction)}%');
    }
    if (summary.bookDeleted) {
      parts.add(l.bookDeleted);
    }
    return parts.join(' · ');
  }
}

/// 便签网格卡片（平铺卡片网格视图，视觉语言 v2）：
/// 长列表单项不用 Glass，使用带透明度的实底超椭圆卡片 + [Pressable] 按压回弹；
/// 严格约束行高与弹性空间，保证 320px 窄屏双列网格也绝不溢出。
class NoteGridCard extends StatelessWidget {
  final NoteSummary summary;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback? onMoreTap;

  const NoteGridCard({
    super.key,
    required this.summary,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.onMoreTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final still = Fx.reduceMotion(context);
    final isExcerpt = summary.note.kind == NoteKind.excerpt;
    final hl = summary.highlight;
    final hasNoteBody = summary.note.body.trim().isNotEmpty;
    final updatedLabel = UiFormatters.formatUpdatedLabel(context.l, summary.note.updatedAt);

    return Pressable(
      key: ValueKey('note_card_${summary.note.id}'),
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: 0.965,
      child: AnimatedContainer(
        duration: still ? Duration.zero : Fx.quick,
        curve: Fx.fluid,
        padding: const EdgeInsets.all(14),
        decoration: ShapeDecoration(
          color: selected ? tok.fill2 : tok.cardTranslucent,
          shape: Fx.squircle(
            Tok.cardRadius - 2,
            side: BorderSide(
              color: selected
                  ? tok.accent.withValues(alpha: 0.50)
                  : tok.sep.withValues(alpha: tok.dark ? 0.14 : 0.06),
              width: selected ? 1.25 : 0.75,
            ),
          ),
          shadows: tok.cardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: isExcerpt
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.menu_book_rounded, size: 13, color: tok.label2),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                summary.bookTitle ?? context.l.excerpts,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tok.microStyle.copyWith(
                                  color: summary.bookDeleted ? tok.label3 : tok.label2,
                                ),
                              ),
                            ),
                            if (hasNoteBody) ...[
                              const SizedBox(width: 4),
                              const HasNoteDot(size: 5.5),
                            ],
                          ],
                        ),
                        if (hl != null) ...[
                          const SizedBox(height: 8),
                          Flexible(
                            child: ClipRSuperellipse(
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                                decoration: BoxDecoration(
                                  color: tok.excerptBg,
                                  border: Border(
                                    left: BorderSide(
                                      color: tok.highlightColor(hl.color),
                                      width: Tok.highlightBarWidth,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  hl.text,
                                  maxLines: hasNoteBody ? 2 : 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: tok.excerptStyle.copyWith(fontSize: 13.5, height: 1.45),
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (hasNoteBody) ...[
                          const SizedBox(height: 6),
                          Text(
                            summary.preview.isNotEmpty ? summary.preview : summary.note.textBody.trim(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: tok.metaStyle.copyWith(
                              fontSize: 13,
                              color: tok.label,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (summary.note.pinned) ...[
                              Padding(
                                padding: const EdgeInsets.only(top: 3, right: 4),
                                child: Icon(Icons.push_pin_rounded, size: 13, color: tok.accent),
                              ),
                            ],
                            Expanded(
                              child: Text(
                                summary.note.stickyTitle(context.l.untitledNote),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: tok.cardTitleStyle.copyWith(fontSize: 15, height: 1.32),
                              ),
                            ),
                          ],
                        ),
                        if (summary.preview.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Flexible(
                            child: Text(
                              summary.preview,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: tok.metaStyle.copyWith(fontSize: 13, height: 1.45),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    updatedLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tok.microStyle.copyWith(fontSize: 10.5, color: tok.label3),
                  ),
                ),
                if (selectionMode)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: AnimatedScale(
                      scale: (!still && selected) ? 1.08 : 1.0,
                      duration: still ? Duration.zero : Fx.quick,
                      curve: Fx.spring,
                      child: Icon(
                        selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                        size: 19,
                        color: selected ? tok.accent : tok.label3,
                      ),
                    ),
                  )
                else if (onMoreTap != null)
                  Pressable(
                    key: ValueKey('note_card_more_${summary.note.id}'),
                    onTap: onMoreTap,
                    pressedScale: 0.88,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6, top: 2, bottom: 2),
                      child: Icon(Icons.more_vert_rounded, size: 16, color: tok.label3),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 多选顶栏（视觉语言 v2 毛玻璃胶囊钮）：「取消 · 已选择 N 项 · 全选」。
class NotesMultiSelectTopBar extends StatelessWidget {
  final int selectedCount;
  final bool allSelected;
  final VoidCallback onCancel;
  final VoidCallback onToggleSelectAll;

  const NotesMultiSelectTopBar({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.onCancel,
    required this.onToggleSelectAll,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tok.pageInset, 12, Tok.pageInset, 10),
      child: Row(
        children: [
          Pressable(
            key: const ValueKey('notes_multiselect_cancel'),
            onTap: onCancel,
            pressedScale: 0.94,
            child: Glass(
              radius: 18,
              blur: 20,
              shadow: false,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Text(context.l.cancel, style: tok.actionStyle.copyWith(fontSize: 14)),
            ),
          ),
          Expanded(
            child: Text(
              context.l.selectedItems(selectedCount),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tok.groupTitleStyle.copyWith(fontSize: 17),
            ),
          ),
          Pressable(
            key: const ValueKey('notes_multiselect_select_all'),
            onTap: onToggleSelectAll,
            pressedScale: 0.94,
            child: Glass(
              radius: 18,
              blur: 20,
              shadow: false,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Text(
                allSelected ? context.l.deselectAll : context.l.selectAll,
                style: tok.actionStyle.copyWith(fontSize: 14, color: tok.accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 多选底部毛玻璃浮动胶囊（照 ColorOS 笔记 05 + 视觉语言 v2）：复制全文 / 移动 / 删除（点一次执行并可撤销）。
///
/// 选中的项含书摘时，「移动」置灰（[Tok.label3]），点击它仍触发 [onMoveDisabledTap] 以提示原因。
class NotesMultiSelectDock extends StatelessWidget {
  final int selectedCount;
  final bool hasExcerpt;
  final VoidCallback onCopy;
  final VoidCallback onMove;
  final VoidCallback onMoveDisabledTap;
  final VoidCallback onDeleteConfirmed;

  const NotesMultiSelectDock({
    super.key,
    required this.selectedCount,
    required this.hasExcerpt,
    required this.onCopy,
    required this.onMove,
    required this.onMoveDisabledTap,
    required this.onDeleteConfirmed,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final hasSelection = selectedCount > 0;
    final moveDisabled = !hasSelection || hasExcerpt;

    return Padding(
      key: const ValueKey('notes_batch_dock'),
      padding: EdgeInsets.fromLTRB(Tok.pageInset, 0, Tok.pageInset, bottomInset + 14),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Glass(
            radius: Tok.navRadius,
            blur: 30,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: _DockActionButton(
                    key: const ValueKey('notes_batch_copy_btn'),
                    icon: Icons.copy_all_rounded,
                    label: context.l.copyFullText,
                    enabled: hasSelection,
                    onTap: hasSelection ? onCopy : null,
                  ),
                ),
                Expanded(
                  child: _DockActionButton(
                    key: const ValueKey('notes_batch_move_btn'),
                    icon: Icons.drive_file_move_outlined,
                    label: context.l.move,
                    enabled: !moveDisabled,
                    onTap: hasSelection
                        ? (hasExcerpt ? onMoveDisabledTap : onMove)
                        : null,
                  ),
                ),
                const SizedBox(width: 6),
                DangerActionButton(
                  key: const ValueKey('notes_batch_delete_btn'),
                  label: context.l.delete,
                  icon: Icons.delete_outline_rounded,
                  enabled: hasSelection,
                  compact: true,
                  onPressed: onDeleteConfirmed,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback? onTap;

  const _DockActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final color = enabled ? tok.label : tok.label3;
    return Semantics(
      enabled: enabled,
      button: true,
      label: label,
      child: Pressable(
        onTap: onTap,
        pressedScale: 0.93,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tok.microStyle.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 拼装选中便签的全文用于「复制全文」。
Future<void> copyNotesFullText(L10n l, List<NoteSummary> items) async {
  final blocks = <String>[];
  for (final item in items) {
    if (item.note.kind == NoteKind.excerpt) {
      final quote = item.highlight?.text.trim() ?? '';
      final body = NoteText.plain(item.note.body, item.note.marks, (_) => l.attachGeneric).trim();
      final header = item.bookTitle != null && item.bookTitle!.isNotEmpty
          ? l.bookTitleQuoted(item.bookTitle!)
          : '';
      final parts = <String>[
        if (header.isNotEmpty) header,
        if (quote.isNotEmpty) l.quoted(quote),
        if (body.isNotEmpty) body,
      ];
      if (parts.isNotEmpty) blocks.add(parts.join('\n'));
    } else {
      final title = item.note.title.trim();
      final body = NoteText.plain(item.note.body, item.note.marks, (_) => l.attachGeneric).trim();
      final parts = <String>[
        if (title.isNotEmpty) title,
        if (body.isNotEmpty) body,
      ];
      if (parts.isNotEmpty) blocks.add(parts.join('\n'));
    }
  }
  await Clipboard.setData(ClipboardData(text: blocks.join('\n\n---\n\n')));
}
