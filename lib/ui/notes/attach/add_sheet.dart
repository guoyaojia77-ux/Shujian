// 「添加」面板：相册、拍摄、涂鸦、表格、文件、扫描文档、提取文字。
import 'package:material_ui/material_ui.dart';

import '../../../design/fx.dart';
import '../../../l10n/l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/glass_sheet.dart';

enum AddAction { album, camera, doodle, table, file, scan, extractText }

/// [withVision] 为假（没有扫描/识字能力）时不显示「扫描文档」「提取文字」。
Future<AddAction?> showAddAttachmentSheet(BuildContext context, {required bool withVision}) {
  return showGlassBottomSheet<AddAction>(
    context: context,
    builder: (sheetContext) {
      final l = sheetContext.l;
      final tok = Tok.of(sheetContext);
      final items = <(AddAction, IconData, String)>[
        (AddAction.album, Icons.photo_outlined, l.attachAlbum),
        (AddAction.camera, Icons.photo_camera_outlined, l.attachCamera),
        (AddAction.doodle, Icons.draw_outlined, l.attachDoodle),
        (AddAction.table, Icons.grid_on_rounded, l.attachTable),
        (AddAction.file, Icons.folder_outlined, l.attachFile),
        if (withVision) (AddAction.scan, Icons.document_scanner_outlined, l.attachScan),
        if (withVision) (AddAction.extractText, Icons.text_snippet_outlined, l.attachExtractText),
      ];
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(l.attachAdd, textAlign: TextAlign.center, style: tok.groupTitleStyle),
            ),
            LayoutBuilder(builder: (context, c) {
              const gap = 14.0;
              final w = (c.maxWidth - gap * 3) / 4;
              return Wrap(
                spacing: gap,
                runSpacing: 16,
                children: [
                  for (final (action, icon, label) in items)
                    SizedBox(
                      width: w,
                      child: Pressable(
                        key: ValueKey('add_${action.name}'),
                        onTap: () => Navigator.of(sheetContext).pop(action),
                        child: Column(
                          children: [
                            Container(
                              height: w * 0.86,
                              decoration: ShapeDecoration(color: tok.fill2, shape: Fx.squircle(20)),
                              child: Icon(icon, size: 28, color: tok.label),
                            ),
                            const SizedBox(height: 8),
                            Text(label,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                style: tok.microStyle.copyWith(color: tok.label2, fontSize: 12.5)),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            }),
          ],
        ),
      );
    },
  );
}
