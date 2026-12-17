// 便签正文里的附件长什么样：图片/涂鸦是圆角图，表格是一张小表，文件是一张卡片。
// 点一下：图片放大看、表格和涂鸦进编辑、文件交给别的 App 打开；长按：弹出更多操作（由编辑页给）。
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../contracts/attachments.dart';
import '../../../design/fx.dart';
import '../../../l10n/l10n.dart';
import '../../theme/tokens.dart';

class AttachmentView extends StatelessWidget {
  final NoteAttachment? attachment; // null = 还在读或已找不到
  final File? file;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  const AttachmentView({super.key, required this.attachment, this.file, this.onTap, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final a = attachment;
    return LayoutBuilder(builder: (context, c) {
      final maxW = c.maxWidth.isFinite ? c.maxWidth : 320.0;
      final Widget child;
      if (a == null) {
        child = _Missing(width: maxW);
      } else {
        child = switch (a.kind) {
          AttachmentKind.image || AttachmentKind.doodle => _ImageBox(attachment: a, file: file, maxWidth: maxW),
          AttachmentKind.table => _TableBox(attachment: a, maxWidth: maxW),
          AttachmentKind.file => _FileCard(attachment: a, width: maxW),
        };
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Pressable(
          key: a == null ? null : ValueKey('attachment_${a.id}'),
          onTap: onTap,
          onLongPress: onLongPress,
          pressedScale: 0.98,
          child: Semantics(
            label: a == null ? null : describeAttachment(context.l, a),
            child: child,
          ),
        ),
      );
    });
  }
}

/// 一句话描述附件：纯文字出口（拷贝、分享文字版）和读屏都用它。
String describeAttachment(L10n l, NoteAttachment a) => switch (a.kind) {
      AttachmentKind.image => l.attachImageLabel,
      AttachmentKind.doodle => l.attachDoodleLabel,
      AttachmentKind.table => l.attachTableLabel,
      AttachmentKind.file => l.attachFileLabel(a.name),
    };

class _ImageBox extends StatelessWidget {
  final NoteAttachment attachment;
  final File? file;
  final double maxWidth;
  const _ImageBox({required this.attachment, required this.file, required this.maxWidth});

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final natural = attachment.width == null ? maxWidth : attachment.width! / dpr;
    // 小图按原大小（不放大糊掉），大图铺满一行
    final w = natural.clamp(48.0, maxWidth);
    final aspect = attachment.aspect ?? 4 / 3;
    final f = file;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: w,
        height: w / aspect,
        color: attachment.kind == AttachmentKind.doodle ? Colors.white : tok.fill2,
        child: f == null
            ? null
            : Image.file(
                f,
                key: ValueKey('${attachment.id}@${attachment.updatedAt}'),
                fit: BoxFit.cover,
                cacheWidth: (w * dpr).round(),
                gaplessPlayback: true,
                errorBuilder: (context, error, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('$error', style: tok.microStyle.copyWith(color: tok.danger)),
                  ),
                ),
              ),
      ),
    );
  }
}

class _TableBox extends StatelessWidget {
  final NoteAttachment attachment;
  final double maxWidth;
  const _TableBox({required this.attachment, required this.maxWidth});

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    TableData data;
    try {
      data = TableData.fromJson(jsonDecode(attachment.data));
    } catch (e) {
      // 数据坏了就把原话摆出来，不假装是空表
      return Container(
        width: maxWidth,
        padding: const EdgeInsets.all(12),
        decoration: ShapeDecoration(color: tok.fill2, shape: Tok.controlShape()),
        child: Text('$e', style: tok.microStyle.copyWith(color: tok.danger)),
      );
    }
    final line = BorderSide(color: tok.label3.withValues(alpha: 0.35), width: 0.8);
    // 列少时平分整行；列多时每列至少这么宽，横着滑
    final minCol = maxWidth / data.colCount.clamp(1, 4);
    final maxCol = minCol > 240.0 ? minCol : 240.0;
    return Container(
      width: maxWidth,
      decoration: ShapeDecoration(
        color: tok.cardTranslucent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: maxWidth),
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder(horizontalInside: line, verticalInside: line),
            children: [
              for (var r = 0; r < data.rowCount; r++)
                TableRow(
                  decoration: r == 0 ? BoxDecoration(color: tok.fill2.withValues(alpha: 0.6)) : null,
                  children: [
                    for (final cell in data.rows[r])
                      ConstrainedBox(
                        constraints: BoxConstraints(minWidth: minCol, maxWidth: maxCol),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Text(
                            cell,
                            style: tok.bodyStyle.copyWith(
                              fontSize: 14.5,
                              height: 1.4,
                              fontWeight: r == 0 ? FontWeight.w600 : FontWeight.w400,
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
    );
  }
}

class _FileCard extends StatelessWidget {
  final NoteAttachment attachment;
  final double width;
  const _FileCard({required this.attachment, required this.width});

  IconData get _icon {
    final e = p.extension(attachment.name).toLowerCase();
    return switch (e) {
      '.pdf' => Icons.picture_as_pdf_outlined,
      '.doc' || '.docx' || '.txt' || '.md' || '.rtf' => Icons.description_outlined,
      '.xls' || '.xlsx' || '.csv' => Icons.table_chart_outlined,
      '.ppt' || '.pptx' => Icons.slideshow_outlined,
      '.mp3' || '.m4a' || '.wav' || '.aac' || '.flac' => Icons.audiotrack_outlined,
      '.mp4' || '.mov' || '.mkv' => Icons.movie_outlined,
      '.zip' || '.rar' || '.7z' => Icons.folder_zip_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final mb = attachment.sizeBytes / 1024 / 1024;
    final size = mb >= 1 ? '${mb.toStringAsFixed(1)} MB' : '${(attachment.sizeBytes / 1024).ceil()} KB';
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: ShapeDecoration(color: tok.fill2, shape: Tok.controlShape()),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: ShapeDecoration(color: tok.accent.withValues(alpha: 0.12), shape: Fx.squircle(12)),
            child: Icon(_icon, color: tok.accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(attachment.name,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: tok.bodyStyle.copyWith(fontSize: 15)),
                const SizedBox(height: 2),
                Text(size, style: tok.microStyle.copyWith(color: tok.label3)),
              ],
            ),
          ),
          Icon(Icons.open_in_new_rounded, size: 18, color: tok.label3),
        ],
      ),
    );
  }
}

class _Missing extends StatelessWidget {
  final double width;
  const _Missing({required this.width});

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Container(
      width: width,
      height: 56,
      alignment: Alignment.center,
      decoration: ShapeDecoration(color: tok.fill2, shape: Tok.controlShape()),
      child: Text(context.l.attachMissing, style: tok.microStyle.copyWith(color: tok.label3)),
    );
  }
}
