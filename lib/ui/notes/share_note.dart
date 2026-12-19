// 便签分享：文字 / 图片 / Word 三种，都交给系统分享面板，发给谁由用户选。
// 没有「以链接形式分享」：链接要把便签存到服务器上，书笺只在本机保存、不上传，面板里如实写明。
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../contracts/share.dart';
import '../../l10n/l10n.dart';
import '../../share/note_export.dart';
import '../theme/tokens.dart';
import '../widgets/error_dialog.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/shujian_toast.dart';
import '../../design/fx.dart';
import '../widgets/shujian_logo.dart';
import 'attach/attachment_view.dart';
import 'rich_note_controller.dart';

const _docxMime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

/// 弹出分享面板。
Future<void> showNoteShareSheet(BuildContext context, {required Sharer sharer, required ShareableNote note}) {
  return showGlassBottomSheet<void>(
    context: context,
    builder: (sheetContext) {
      final l = sheetContext.l;
      final tok = Tok.of(sheetContext);
      Future<void> run(String source, Future<void> Function() action) async {
        Navigator.of(sheetContext).pop();
        try {
          await action();
        } catch (err, st) {
          if (context.mounted) await showErrorSheet(context, source: source, error: err, stackTrace: st);
        }
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
              child: Text(l.shareNote, style: tok.groupTitleStyle),
            ),
            GlassSheetActionRow(
              key: const ValueKey('share_as_text'),
              leadingIcon: Icons.notes_rounded,
              title: l.shareAsText,
              onTap: () => run(l.shareAsText, () => sharer.shareText(
                    noteToPlainText(note, missingLabel: l.attachGeneric),
                    chooserTitle: l.shareNote,
                    subject: note.title.trim().isEmpty ? null : note.title.trim(),
                  )),
            ),
            GlassSheetActionRow(
              key: const ValueKey('share_as_image'),
              leadingIcon: Icons.image_outlined,
              title: l.shareAsImage,
              subtitle: l.shareAsImageHint,
              onTap: () {
                Navigator.of(sheetContext).pop();
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ShareImagePage(note: note, sharer: sharer),
                ));
              },
            ),
            GlassSheetActionRow(
              key: const ValueKey('share_as_word'),
              leadingIcon: Icons.description_outlined,
              title: l.shareAsWord,
              onTap: () => run(l.shareAsWord, () async {
                final file = await _freshShareFile(sharer, '${shareFileStem(note, fallback: l.untitledNote)}.docx');
                await file.writeAsBytes(noteToDocx(note, missingLabel: l.attachGeneric), flush: true);
                await sharer.shareFiles([file], mime: _docxMime, chooserTitle: l.shareNote);
              }),
            ),
            GlassSheetActionRow(
              key: const ValueKey('share_as_link'),
              leadingIcon: Icons.link_rounded,
              title: l.shareAsLink,
              subtitle: l.shareAsLinkUnavailable,
              disabled: true,
            ),
          ],
        ),
      );
    },
  );
}

/// 清空分享目录（只留这一次的文件），返回要写的文件。
Future<File> _freshShareFile(Sharer sharer, String name) async {
  final dir = await sharer.shareDir();
  if (await dir.exists()) {
    for (final f in dir.listSync()) {
      await f.delete(recursive: true);
    }
  }
  await dir.create(recursive: true);
  return File(p.join(dir.path, name));
}

/// 图片分享的预览页：先看效果、选浅色或深色，再分享。
class ShareImagePage extends StatefulWidget {
  final ShareableNote note;
  final Sharer sharer;
  const ShareImagePage({super.key, required this.note, required this.sharer});

  @override
  State<ShareImagePage> createState() => _ShareImagePageState();
}

class _ShareImagePageState extends State<ShareImagePage> {
  /// 卡片的逻辑宽度；导出按 3 倍 = 1080 像素宽。
  static const double cardWidth = 360;
  static const double pixelRatio = 3;

  /// 一张图最多这么高（逻辑像素）。再长的便签切成几张一起分享，避免一张超大图把内存撑爆。
  static const double maxPageHeight = 3200;

  final _cardKey = GlobalKey();
  bool _dark = false;
  bool _busy = false;

  Future<void> _precacheEmbeds() => Future.wait([
        for (final e in widget.note.embeds.values)
          if (e.imageBytes != null) precacheImage(shareEmbedImage(e), context),
      ]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precacheEmbeds();
  }

  /// 相册名固定（不随界面语言变，换了语言也还存进同一个相册）。
  static const _album = '书笺'; // l10n-ok: 相册名固定（文件夹名），不随界面语言变

  Future<void> _share() => _run(context.l.shareAsImage, (files) async {
        await widget.sharer.shareFiles(files, mime: 'image/png', chooserTitle: context.l.shareNote);
      });

  /// 存到相册（作者 12-19：长图分享要能直接下载到本地）。
  Future<void> _save() => _run(context.l.saveToAlbum, (files) async {
        final where = await widget.sharer.saveImagesToGallery(files, album: _album);
        if (mounted) ShujianToast.show(context, message: context.l.savedToAlbum(where));
      });

  /// 截好图（长便签分几张）再交给 [then]；出错原话弹出来。
  Future<void> _run(String source, Future<void> Function(List<File> files) then) async {
    if (_busy) return;
    setState(() => _busy = true);
    final l = context.l;
    try {
      // 截图前确保正文里的图片都已解码画上，不然截出来是空框
      await _precacheEmbeds();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary = _cardKey.currentContext!.findRenderObject()! as _RenderSliceBoundary;
      final size = boundary.size;
      final pages = math.max(1, (size.height / maxPageHeight).ceil());
      final stem = shareFileStem(widget.note, fallback: l.untitledNote);
      final dir = await widget.sharer.shareDir();
      if (await dir.exists()) {
        for (final f in dir.listSync()) {
          await f.delete(recursive: true);
        }
      }
      await dir.create(recursive: true);
      final files = <File>[];
      for (var i = 0; i < pages; i++) {
        final top = i * maxPageHeight;
        final h = math.min(maxPageHeight, size.height - top);
        final image = await boundary.slice(Rect.fromLTWH(0, top, size.width, h), pixelRatio: pixelRatio);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('PNG encoding returned null');
          final name = pages == 1 ? '$stem.png' : '$stem-${i + 1}.png';
          final file = File(p.join(dir.path, name));
          await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
          files.add(file);
        } finally {
          image.dispose();
        }
      }
      await then(files);
    } catch (err, st) {
      if (mounted) await showErrorSheet(context, source: source, error: err, stackTrace: st);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final l = context.l;
    return Scaffold(
      backgroundColor: tok.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: l.back,
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 4),
                  Expanded(child: Text(l.shareAsImage, style: tok.groupTitleStyle)),
                  _StyleChip(label: l.themeLight, selected: !_dark, onTap: () => setState(() => _dark = false)),
                  const SizedBox(width: 6),
                  _StyleChip(label: l.themeDark, selected: _dark, onTap: () => setState(() => _dark = true)),
                ],
              ),
            ),
            Expanded(
              child: Container(
                color: tok.fill2.withValues(alpha: 0.5),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: cardWidth,
                        child: _SliceBoundary(
                          key: _cardKey,
                          child: Theme(
                            data: _dark ? ShujianTheme.dark : ShujianTheme.light,
                            child: NoteShareCard(note: widget.note),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('share_image_save'),
                      onPressed: _busy ? null : _save,
                      icon: const Icon(Icons.download_rounded),
                      label: Text(l.saveToAlbum),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('share_image_confirm'),
                      onPressed: _busy ? null : _share,
                      icon: _busy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.ios_share_rounded),
                      label: Text(_busy ? l.preparing : l.shareImage),
                    ),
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

/// 能按区域截图的 RepaintBoundary：长便签分几段截，不用先截一张超大整图。
class _SliceBoundary extends RepaintBoundary {
  const _SliceBoundary({super.key, super.child});

  @override
  RenderRepaintBoundary createRenderObject(BuildContext context) => _RenderSliceBoundary();
}

class _RenderSliceBoundary extends RenderRepaintBoundary {
  Future<ui.Image> slice(Rect rect, {required double pixelRatio}) {
    final l = layer;
    if (l is! OffsetLayer) throw StateError('share card is not painted yet');
    return l.toImage(rect, pixelRatio: pixelRatio);
  }
}

class _StyleChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _StyleChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    return Pressable(
      onTap: onTap,
      pressedScale: 0.95,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: ShapeDecoration(
          color: selected ? tok.label : tok.fill2,
          shape: const StadiumBorder(),
        ),
        child: Text(label, style: tok.microStyle.copyWith(color: selected ? tok.bg : tok.label, fontSize: 13)),
      ),
    );
  }
}

/// 分享图片上的那张卡片：标题、日期、原文、正文（样式照搬），底部落款「书笺」。
final _embedImages = Expando<MemoryImage>();

/// 同一件附件始终用同一个图片对象，预载和显示命中同一份缓存。
ImageProvider shareEmbedImage(ShareEmbed e) => _embedImages[e] ??= MemoryImage(e.imageBytes!);

class NoteShareCard extends StatefulWidget {
  final ShareableNote note;
  const NoteShareCard({super.key, required this.note});

  @override
  State<NoteShareCard> createState() => _NoteShareCardState();
}

class _NoteShareCardState extends State<NoteShareCard> {
  // 复用编辑器的样式渲染，保证图片里的加粗/下划线/字色和编辑时一模一样
  late final RichNoteEditingController _body =
      RichNoteEditingController(text: widget.note.body, marks: widget.note.marks)..embedBuilder = _embed;

  Widget _embed(BuildContext context, String ref) {
    final e = widget.note.embeds[ref];
    final bytes = e?.imageBytes;
    if (e != null && bytes != null) {
      return LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: w,
              height: w / (e.attachment.aspect ?? 4 / 3),
              child: Image(image: shareEmbedImage(e), fit: BoxFit.cover),
            ),
          ),
        );
      });
    }
    return AttachmentView(attachment: e?.attachment, file: e?.file);
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tok = Tok.of(context);
    final n = widget.note;
    final bodyStyle = tok.bodyStyle.copyWith(fontSize: 16, height: 1.72, color: tok.label);
    return Container(
      color: tok.bg,
      padding: const EdgeInsets.fromLTRB(28, 32, 28, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (n.title.trim().isNotEmpty) ...[
            Text(
              n.title.trim(),
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                height: 1.3,
                color: tok.label,
                locale: Tok.of(context).hanLocale,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (n.meta.trim().isNotEmpty) ...[
            Text(n.meta.trim(), style: tok.microStyle.copyWith(color: tok.label3)),
            const SizedBox(height: 18),
          ],
          if (n.quote != null && n.quote!.trim().isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: tok.accent.withValues(alpha: 0.55), width: 3)),
              ),
              child: Text(n.quote!.trim(), style: tok.excerptStyle.copyWith(color: tok.label2)),
            ),
            if (n.source != null && n.source!.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Text('—— ${n.source!.trim()}', style: tok.microStyle.copyWith(color: tok.label3)),
              ),
            ],
            const SizedBox(height: 18),
          ],
          if (n.body.trim().isNotEmpty)
            Text.rich(_body.buildTextSpan(context: context, style: bodyStyle, withComposing: false)),
          const SizedBox(height: 28),
          Divider(height: 1, color: tok.label3.withValues(alpha: 0.25)),
          const SizedBox(height: 12),
          Row(
            children: [
              const ShujianLogo(size: 18),
              const SizedBox(width: 6),
              Text(context.l.appName, style: tok.microStyle.copyWith(color: tok.label2, fontWeight: FontWeight.w600)),
              const Spacer(),
              Text(context.l.shareCardFooter, style: tok.microStyle.copyWith(color: tok.label3, fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }
}
