// 第一次用「扫描文档」「提取文字」前，如实说明 Google ML Kit 会发用量统计。同意过一次就不再问。
import 'package:material_ui/material_ui.dart';

import '../../../contracts/repositories.dart';
import '../../../design/fx.dart';
import '../../../l10n/l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/glass_sheet.dart';

const String kVisionNoticeAckKey = 'vision.metrics_notice_ack';

/// 返回能不能继续：之前同意过、或这次点了「继续」为真；取消为假。
Future<bool> ensureVisionNoticeAccepted(BuildContext context, SettingsStore settings) async {
  if (await settings.get(kVisionNoticeAckKey) == '1') return true;
  if (!context.mounted) return false;
  final ok = await showGlassBottomSheet<bool>(
    context: context,
    builder: (sheetContext) {
      final tok = Tok.of(sheetContext);
      final l = sheetContext.l;
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.visionNoticeTitle, style: tok.groupTitleStyle),
            const SizedBox(height: 12),
            Text(l.visionNoticeBody, style: tok.bodyStyle.copyWith(fontSize: 14.5, height: 1.6, color: tok.label2)),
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
                    onPressed: () => Navigator.of(sheetContext).pop(false),
                    child: Text(l.cancel, style: tok.actionStyle),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('vision_notice_continue'),
                    style: FilledButton.styleFrom(
                      backgroundColor: tok.ink,
                      foregroundColor: tok.onInk,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: Fx.squircle(22),
                      elevation: 0,
                    ),
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                    child: Text(l.visionNoticeContinue, style: tok.actionStyle.copyWith(color: tok.onInk)),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  if (ok != true) return false;
  await settings.set(kVisionNoticeAckKey, '1');
  return true;
}
