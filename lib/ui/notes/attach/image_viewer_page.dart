// 看大图：双指放大、拖动；右上角可以分享这张图、从图里提取文字。
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';

class ImageViewerPage extends StatelessWidget {
  final File file;
  final String heroTag;
  final VoidCallback? onShare;
  final VoidCallback? onExtractText;
  const ImageViewerPage({super.key, required this.file, required this.heroTag, this.onShare, this.onExtractText});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 6,
                child: Center(
                  child: Hero(tag: heroTag, child: Image.file(file, fit: BoxFit.contain)),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: l.close,
                    color: Colors.white,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  if (onExtractText != null)
                    IconButton(
                      key: const ValueKey('viewer_extract_text'),
                      tooltip: l.attachExtractText,
                      color: Colors.white,
                      icon: const Icon(Icons.document_scanner_outlined),
                      onPressed: () {
                        Navigator.of(context).pop();
                        onExtractText!();
                      },
                    ),
                  if (onShare != null)
                    IconButton(
                      tooltip: l.shareImage,
                      color: Colors.white,
                      icon: const Icon(Icons.ios_share_rounded),
                      onPressed: onShare,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
