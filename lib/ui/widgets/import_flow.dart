import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../contracts/formats.dart';
import '../../contracts/services.dart';
import '../../design/fx.dart';
import '../theme/tokens.dart';
import 'error_dialog.dart';
import 'glass_sheet.dart';
import 'shujian_toast.dart';
import '../../l10n/l10n.dart';

/// 文件选择器抽象回调，默认调用 `FilePicker.pickFiles`，测试可注入替代。
typedef BookFilePicker = Future<List<PickedBookFile>> Function();

class PickedBookFile {
  final String name;
  final String? path;
  final String rawUri;
  const PickedBookFile({required this.name, required this.path, required this.rawUri});
}

Future<List<PickedBookFile>> defaultBookFilePicker() async {
  final picked = await FilePicker.pickFiles(type: FileType.any);
  return [
    for (final file in picked)
      PickedBookFile(
        name: file.name,
        path: file.path,
        rawUri: file.uri.toString(),
      ),
  ];
}

/// 统一「导入书籍」毛玻璃底部面板（主页 ＋ 与书库导入按钮共用）：
/// 1. 从手机文件选择（走系统 file_picker）；
/// 2. 从微信 / QQ 导入（说明用其他应用打开选书笺）；
/// 3. 从谷歌云盘 / 网盘导入（说明打开方式或分享选书笺）。
Future<void> showBookImportSheet(
  BuildContext context, {
  BookFilePicker filePicker = defaultBookFilePicker,
}) async {
  final pickLocal = await showGlassBottomSheet<bool>(
    context: context,
    builder: (sheetContext) {
      final tok = Tok.of(sheetContext);
      return SingleChildScrollView(
        key: const ValueKey('book_import_sheet'),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(context.l.importBooks, style: tok.groupTitleStyle.copyWith(fontSize: 19)),
            ),
            const SizedBox(height: 14),
            Pressable(
              key: const ValueKey('import_option_local_files'),
              onTap: () => Navigator.of(sheetContext).pop(true),
              pressedScale: 0.975,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: tok.fill2.withValues(alpha: tok.dark ? 0.85 : 0.92),
                  shape: Fx.squircle(
                    18,
                    side: BorderSide(
                      color: tok.accent.withValues(alpha: tok.dark ? 0.35 : 0.24),
                      width: 0.9,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: ShapeDecoration(
                          color: tok.accent.withValues(alpha: tok.dark ? 0.20 : 0.12),
                          shape: Fx.squircle(12),
                        ),
                        child: Icon(Icons.folder_open_rounded, size: 21, color: tok.accent),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.l.pickFromFiles, style: tok.cardTitleStyle.copyWith(fontSize: 15.5)),
                            const SizedBox(height: 2),
                            Text(context.l.pickFromFilesHint, style: tok.microStyle),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(Icons.chevron_right_rounded, size: 20, color: tok.label2),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _ExternalImportGuideCard(
              key: ValueKey('import_guide_wechat'),
              icon: Icons.chat_bubble_outline_rounded,
              title: context.l.importFromWechat,
              steps: context.l.importFromWechatSteps,
            ),
            const SizedBox(height: 10),
            _ExternalImportGuideCard(
              key: ValueKey('import_guide_cloud'),
              icon: Icons.cloud_outlined,
              title: context.l.importFromCloud,
              steps: context.l.importFromCloudSteps,
            ),
          ],
        ),
      );
    },
  );

  if (pickLocal == true && context.mounted) {
    await runBookImportFlow(context, filePicker: filePicker);
  }
}

class _ExternalImportGuideCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String steps;

  const _ExternalImportGuideCard({
    super.key,
    required this.icon,
    required this.title,
    required this.steps,
  });

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tok.fill2.withValues(alpha: tok.dark ? 0.62 : 0.76),
        shape: Fx.squircle(
          18,
          side: BorderSide(color: tok.sep, width: 0.75),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: ShapeDecoration(
                color: tok.card.withValues(alpha: tok.dark ? 0.6 : 0.85),
                shape: Fx.squircle(11),
              ),
              child: Icon(icon, size: 19, color: tok.label2),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: tok.cardTitleStyle.copyWith(fontSize: 15)),
                  const SizedBox(height: 5),
                  Text(
                    steps,
                    style: tok.metaStyle.copyWith(color: tok.label2, height: 1.5),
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

/// 触发多文件书籍导入（P-43）：选文件 → 毛玻璃进度面板 → 失败逐条按原因显示一句人话和原样 `detail`（D-026）。
Future<void> runBookImportFlow(
  BuildContext context, {
  BookFilePicker filePicker = defaultBookFilePicker,
}) async {
  List<PickedBookFile> picked;
  try {
    picked = await filePicker();
  } catch (err, st) {
    if (context.mounted) {
      await showErrorSheet(
        context,
        source: context.l.errPickFiles,
        error: err,
        stackTrace: st,
        userHint: context.l.hintPickFiles,
      );
    }
    return;
  }

  if (picked.isEmpty || !context.mounted) return;

  final validPaths = <String>[];
  final preFailures = <ImportFailure>[];
  for (final item in picked) {
    final path = item.path;
    if (path == null || path.isEmpty) {
      preFailures.add(
        ImportFailure(
          fileName: item.name,
          code: ImportFailureCode.unreadable,
          detail: 'Picked file has no local path (uri=${item.rawUri})',
        ),
      );
    } else {
      validPaths.add(path);
    }
  }

  await runBookImportPaths(
    context,
    paths: validPaths,
    preFailures: preFailures,
  );
}

/// 将已知本地路径列表（来自文件选择器或外部 App 传入的 [IntakeBatch]）交给 `services.importer.importFiles` 导入：
/// - 显示毛玻璃进度面板；
/// - 全部成功时关闭面板并弹提示条「已导入 N 本」；
/// - 存在失败或 [intakeErrors] 时，在同一结果面板里逐条照原话列出并记入诊断日志。
Future<void> runBookImportPaths(
  BuildContext context, {
  required List<String> paths,
  List<ImportFailure> preFailures = const [],
  List<String> intakeErrors = const [],
}) async {
  if (paths.isEmpty && preFailures.isEmpty && intakeErrors.isEmpty) return;
  if (!context.mounted) return;
  final services = AppScope.of(context);

  await showGlassBottomSheet<void>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    showHandle: false,
    builder: (sheetContext) => _ImportProgressSheet(
      importer: services.importer,
      diagnostics: services.diagnostics,
      paths: paths,
      preFailures: preFailures,
      intakeErrors: intakeErrors,
      onAllSucceeded: (count) {
        if (context.mounted) {
          ShujianToast.show(context, message: context.l.importedCount(count));
        }
      },
    ),
  );
}

class _ImportProgressSheet extends StatefulWidget {
  final BookImporter importer;
  final Diagnostics diagnostics;
  final List<String> paths;
  final List<ImportFailure> preFailures;
  final List<String> intakeErrors;
  final ValueChanged<int> onAllSucceeded;

  const _ImportProgressSheet({
    required this.importer,
    required this.diagnostics,
    required this.paths,
    required this.preFailures,
    required this.intakeErrors,
    required this.onAllSucceeded,
  });

  @override
  State<_ImportProgressSheet> createState() => _ImportProgressSheetState();
}

class _ImportProgressSheetState extends State<_ImportProgressSheet> {
  int _done = 0;
  late int _total;
  bool _running = true;
  int _okCount = 0;
  List<ImportFailure> _failures = const [];
  List<String> _intakeErrors = const [];
  String? _fatalError;

  @override
  void initState() {
    super.initState();
    _total = widget.paths.length + widget.preFailures.length + widget.intakeErrors.length;
    _start();
  }

  Future<void> _start() async {
    final failures = List<ImportFailure>.from(widget.preFailures);
    final intakeErrors = List<String>.from(widget.intakeErrors);
    var okCount = 0;
    try {
      if (widget.paths.isNotEmpty) {
        final results = await widget.importer.importFiles(
          widget.paths,
          onProgress: (done, total) {
            if (!mounted) return;
            setState(() {
              _done = done + widget.preFailures.length + widget.intakeErrors.length;
              _total = total + widget.preFailures.length + widget.intakeErrors.length;
            });
          },
        );
        for (final r in results) {
          if (r.ok) {
            okCount++;
          } else if (r.failure != null) {
            failures.add(r.failure!);
          }
        }
      }
      for (final f in failures) {
        widget.diagnostics.record(
          DiagLevel.error,
          'import',
          '${f.fileName}：${f.code.name}（${f.detail}）',
        );
      }
      for (final err in intakeErrors) {
        widget.diagnostics.record(DiagLevel.error, 'intake', err);
      }
      if (!mounted) return;
      if (failures.isEmpty && intakeErrors.isEmpty) {
        Navigator.of(context).pop();
        widget.onAllSucceeded(okCount);
        return;
      }
      setState(() {
        _running = false;
        _done = _total;
        _okCount = okCount;
        _failures = failures;
        _intakeErrors = intakeErrors;
      });
    } catch (err, st) {
      widget.diagnostics.record(DiagLevel.error, 'import', '导入过程中断', error: err, stack: st);
      if (!mounted) return;
      setState(() {
        _running = false;
        _okCount = okCount;
        _failures = failures;
        _intakeErrors = intakeErrors;
        _fatalError = err.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final progress = _total > 0 ? (_done / _total).clamp(0.0, 1.0) : 0.0;
    final failCount = _failures.length + _intakeErrors.length;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(_running ? context.l.importing : context.l.importResult, style: tok.groupTitleStyle),
                ),
                if (!_running)
                  Pressable(
                    key: const ValueKey('import_result_close_btn'),
                    onTap: () => Navigator.of(context).pop(),
                    pressedScale: 0.90,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded, size: 20, color: tok.label2),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_running) ...[
              ClipRSuperellipse(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  backgroundColor: tok.fill2,
                  valueColor: AlwaysStoppedAnimation<Color>(tok.accent),
                ),
              ),
              const SizedBox(height: 10),
              Text(context.l.progressDone(_done, _total), style: tok.metaStyle),
            ] else ...[
              Text(
                context.l.importSummary(_okCount, failCount),
                style: tok.metaStyle.copyWith(color: tok.label),
              ),
              if (_fatalError != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: ShapeDecoration(
                    color: tok.fill2.withValues(alpha: 0.78),
                    shape: Tok.controlShape(),
                  ),
                  child: SelectableText(
                    context.l.importInterrupted(_fatalError),
                    style: tok.metaStyle.copyWith(color: tok.danger),
                  ),
                ),
              ],
              if (_intakeErrors.isNotEmpty || _failures.isNotEmpty) ...[
                const SizedBox(height: 12),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (var i = 0; i < _intakeErrors.length; i++) ...[
                        if (i > 0) const SoftInsetDivider(indent: 0, verticalMargin: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.l.externalFileFailed,
                              style: tok.cardTitleStyle.copyWith(fontSize: 14.5, color: tok.danger),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              _intakeErrors[i],
                              style: tok.microStyle.copyWith(color: tok.label2, height: 1.4),
                            ),
                          ],
                        ),
                      ],
                      if (_intakeErrors.isNotEmpty && _failures.isNotEmpty)
                        const SoftInsetDivider(indent: 0, verticalMargin: 8),
                      for (var i = 0; i < _failures.length; i++) ...[
                        if (i > 0) const SoftInsetDivider(indent: 0, verticalMargin: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _failures[i].fileName,
                              style: tok.cardTitleStyle.copyWith(fontSize: 14.5),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              context.l.importFailureMessage(_failures[i].code),
                              style: tok.bodyStyle.copyWith(fontSize: 14, color: tok.danger),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              _failures[i].detail,
                              style: tok.microStyle.copyWith(color: tok.label2, height: 1.4),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: tok.ink,
                    foregroundColor: tok.onInk,
                    shape: Fx.squircle(20),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.l.done),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
