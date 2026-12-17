import 'package:material_ui/material_ui.dart';

import '../../contracts/repositories.dart';
import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import 'glass_sheet.dart';
import '../../l10n/l10n.dart';

/// 展示原始错误信息（说真话：保留来源与原始错误，不按状态码猜、不吞错；同时写入诊断日志）。
Future<void> showErrorSheet(
  BuildContext context, {
  required String source,
  required Object error,
  StackTrace? stackTrace,
  String? userHint,
}) {
  final rawDetail = error is DataException ? '${error.op}: ${error.message}' : error.toString();
  final diagnostics = context.getInheritedWidgetOfExactType<AppScope>()?.services.diagnostics;
  diagnostics?.record(
    DiagLevel.error,
    source,
    userHint != null && userHint.isNotEmpty ? userHint : context.l.failedTo(source),
    error: error,
    stack: stackTrace,
  );

  return showGlassBottomSheet<void>(
    context: context,
    builder: (sheetContext) {
      final t = Tok.of(sheetContext);
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 20, color: t.danger),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l.failedTo(source),
                    style: t.groupTitleStyle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (userHint != null && userHint.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(userHint, style: t.bodyStyle),
            ],
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: ShapeDecoration(
                color: t.fill2.withValues(alpha: 0.78),
                shape: Tok.controlShape(),
              ),
              child: SelectableText(
                rawDetail,
                style: t.metaStyle.copyWith(fontSize: 12.5, color: t.label2),
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: t.ink,
                  foregroundColor: t.onInk,
                  shape: Fx.squircle(20),
                ),
                onPressed: () => Navigator.of(sheetContext).pop(),
                child: Text(context.l.gotIt),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// 底部毛玻璃名称输入面板（用于新建/重命名书架或文件夹）。
///
/// 提交回调 [onSubmit] 抛出异常时，直接在面板中如实展示原始错误，不关闭面板。
Future<T?> showNameInputSheet<T>(
  BuildContext context, {
  required String title,
  required String hintText,
  String initialValue = '',
  String? confirmLabel, // 不给就用当前语言的「确定」
  required Future<T> Function(String name) onSubmit,
}) {
  return showGlassBottomSheet<T>(
    context: context,
    builder: (sheetContext) => _NameInputSheetContent<T>(
      title: title,
      hintText: hintText,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
      onSubmit: onSubmit,
    ),
  );
}

class _NameInputSheetContent<T> extends StatefulWidget {
  final String title;
  final String hintText;
  final String initialValue;
  final String? confirmLabel;
  final Future<T> Function(String name) onSubmit;

  const _NameInputSheetContent({
    required this.title,
    required this.hintText,
    required this.initialValue,
    required this.confirmLabel,
    required this.onSubmit,
  });

  @override
  State<_NameInputSheetContent<T>> createState() => _NameInputSheetContentState<T>();
}

class _NameInputSheetContentState<T> extends State<_NameInputSheetContent<T>> {
  late final TextEditingController _controller;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = context.l.nameEmpty);
      return;
    }
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      final result = await widget.onSubmit(name);
      if (mounted) {
        Navigator.of(context).pop(result);
      }
    } catch (err, st) {
      if (mounted) {
        final diagnostics = context.getInheritedWidgetOfExactType<AppScope>()?.services.diagnostics;
        diagnostics?.record(DiagLevel.error, widget.title, '${widget.title} 失败', error: err, stack: st);
        final message = err is DataException ? '${err.op}: ${err.message}' : err.toString();
        setState(() {
          _submitting = false;
          _errorText = message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: tok.groupTitleStyle),
          const SizedBox(height: 14),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: tok.fill2.withValues(alpha: 0.78),
              shape: Tok.controlShape(),
            ),
            child: TextField(
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: tok.bodyStyle,
              decoration: InputDecoration(
                hintText: widget.hintText,
                hintStyle: tok.bodyStyle.copyWith(color: tok.label3),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              ),
            ),
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 8),
            Text(
              _errorText!,
              style: tok.metaStyle.copyWith(color: tok.danger),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Pressable(
                onTap: _submitting ? null : () => Navigator.of(context).pop(),
                pressedScale: 0.95,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Text(context.l.cancel, style: tok.actionStyle.copyWith(color: tok.label2)),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: tok.ink,
                  foregroundColor: tok.onInk,
                  shape: Fx.squircle(20),
                ),
                onPressed: _submitting ? null : _submit,
                child: Text(_submitting ? context.l.saving : widget.confirmLabel ?? context.l.ok),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
