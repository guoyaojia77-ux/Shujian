// 便签导出：分享用的文字版和 Word 版。纯函数，不碰界面和平台，方便单测。
// 图片版要靠界面渲染，在 lib/ui/notes/share_note.dart。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../contracts/attachments.dart';
import '../contracts/models.dart';
import '../contracts/note_text.dart';

/// 分享时用到的便签内容。界面按当前语言把元信息（日期、出处）拼好再交进来。
class ShareableNote {
  final String title; // 普通便签的标题；书摘便签为空
  final String? quote; // 书摘原文
  final String? source; // 出处，如《书名》· 章节
  final String meta; // 日期等一行小字
  final String body;
  final List<NoteMark> marks;

  /// 正文里附件的内容（按附件 id）。缺的附件按「附件」一词带过，不假装有内容。
  final Map<String, ShareEmbed> embeds;
  const ShareableNote({
    required this.title,
    this.quote,
    this.source,
    required this.meta,
    required this.body,
    this.marks = const [],
    this.embeds = const {},
  });

  /// 正文的纯文字：附件换成它的文字说明（表格整张写出来）。
  String plainBody(String missingLabel) => NoteText.plain(body, marks, (ref) {
        final e = embeds[ref];
        if (e == null) return missingLabel;
        final t = e.table;
        return t == null ? e.label : t.toPlainText();
      });
}

/// 分享时一件附件带出去的东西。
class ShareEmbed {
  final NoteAttachment attachment;
  final String label; // 纯文字里代替它的一句话，如「[图片]」
  final File? file; // 图片、涂鸦、文件在本机的位置（分享图片版时显示）
  final Uint8List? imageBytes; // 图片、涂鸦的原图字节（Word 版嵌进去）
  final TableData? table;
  const ShareEmbed({required this.attachment, required this.label, this.file, this.imageBytes, this.table});
}

/// 文字版：标题、原文、出处、正文，空的部分不留空行。
String noteToPlainText(ShareableNote n, {String missingLabel = '[?]'}) {
  final body = n.plainBody(missingLabel);
  final parts = <String>[
    if (n.title.trim().isNotEmpty) n.title.trim(),
    if (n.quote != null && n.quote!.trim().isNotEmpty) n.quote!.trim(),
    if (n.source != null && n.source!.trim().isNotEmpty) '—— ${n.source!.trim()}',
    if (body.trim().isNotEmpty) body.trimRight(),
  ];
  return parts.join('\n\n');
}

/// 正文按样式切成段：相邻同样式的字合成一段。
class StyledRun {
  final String text;
  final bool bold;
  final bool underline;
  final NoteInk? ink;
  const StyledRun(this.text, {this.bold = false, this.underline = false, this.ink});
}

List<StyledRun> styledRuns(String body, List<NoteMark> marks) {
  if (body.isEmpty) return const [];
  final len = body.length;
  final cuts = <int>{0, len};
  for (final m in marks) {
    final s = m.start.clamp(0, len), e = m.end.clamp(0, len);
    if (s < e) cuts..add(s)..add(e);
  }
  final points = cuts.toList()..sort();
  final out = <StyledRun>[];
  for (var i = 0; i < points.length - 1; i++) {
    final a = points[i], b = points[i + 1];
    if (a >= b) continue;
    NoteInk? ink;
    for (final m in marks) {
      if (m.type == NoteMarkType.ink && m.start <= a && m.end >= b) ink = m.ink;
    }
    out.add(StyledRun(
      body.substring(a, b),
      bold: NoteText.covers(marks, NoteMarkType.bold, a, b),
      underline: NoteText.covers(marks, NoteMarkType.underline, a, b),
      ink: ink,
    ));
  }
  return out;
}

/// Word 打印用的字色（浅底深字，和书笺浅色主题一致）。
String _inkHex(NoteInk ink) => switch (ink) {
      NoteInk.red => 'C23F2A',
      NoteInk.orange => 'C86A1B',
      NoteInk.green => '2D7D53',
      NoteInk.blue => '2665A8',
      NoteInk.purple => '7B4DA8',
    };

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    // XML 1.0 不允许的控制字符直接去掉（制表、换行另行处理）
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

String _run(String text, {bool bold = false, bool underline = false, String? color, int? size, bool italic = false}) {
  final rPr = StringBuffer();
  if (bold) rPr.write('<w:b/>');
  if (italic) rPr.write('<w:i/>');
  if (underline) rPr.write('<w:u w:val="single"/>');
  if (color != null) rPr.write('<w:color w:val="$color"/>');
  if (size != null) rPr.write('<w:sz w:val="$size"/><w:szCs w:val="$size"/>');
  final props = rPr.isEmpty ? '' : '<w:rPr>$rPr</w:rPr>';
  // 制表符要写成 <w:tab/>
  final pieces = text.split('\t');
  final b = StringBuffer();
  for (var i = 0; i < pieces.length; i++) {
    if (i > 0) b.write('<w:r>$props<w:tab/></w:r>');
    if (pieces[i].isNotEmpty) b.write('<w:r>$props<w:t xml:space="preserve">${_esc(pieces[i])}</w:t></w:r>');
  }
  return b.toString();
}

String _para(String runs, {String pPr = ''}) => '<w:p>${pPr.isEmpty ? '' : '<w:pPr>$pPr</w:pPr>'}$runs</w:p>';

/// Word 页面正文宽度（A4 减两边 1 英寸页边距），EMU。
const _docxContentWidthEmu = 5731510;
const _emuPerPx = 9525; // 96 DPI 下 1 像素

String _imagePara(String rid, int index, int wPx, int hPx) {
  var cx = wPx * _emuPerPx, cy = hPx * _emuPerPx;
  if (cx > _docxContentWidthEmu) {
    cy = (cy * _docxContentWidthEmu / cx).round();
    cx = _docxContentWidthEmu;
  }
  return '<w:p><w:r><w:drawing>'
      '<wp:inline distT="0" distB="0" distL="0" distR="0">'
      '<wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$index" name="Picture $index"/>'
      '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
      '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<pic:nvPicPr><pic:cNvPr id="$index" name="image$index"/><pic:cNvPicPr/></pic:nvPicPr>'
      '<pic:blipFill><a:blip r:embed="$rid"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
      '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
      '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';
}

String _tableXml(TableData t) {
  final data = t.squared();
  if (data.rowCount == 0 || data.colCount == 0) return '';
  const border = '<w:top w:val="single" w:sz="4" w:color="BFBFBF"/><w:left w:val="single" w:sz="4" w:color="BFBFBF"/>'
      '<w:bottom w:val="single" w:sz="4" w:color="BFBFBF"/><w:right w:val="single" w:sz="4" w:color="BFBFBF"/>'
      '<w:insideH w:val="single" w:sz="4" w:color="BFBFBF"/><w:insideV w:val="single" w:sz="4" w:color="BFBFBF"/>';
  final b = StringBuffer('<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/><w:tblBorders>$border</w:tblBorders></w:tblPr>');
  b.write('<w:tblGrid>${'<w:gridCol/>' * data.colCount}</w:tblGrid>');
  for (var r = 0; r < data.rowCount; r++) {
    b.write('<w:tr>');
    for (final cell in data.rows[r]) {
      final lines = cell.split('\n');
      b.write('<w:tc><w:tcPr><w:tcW w:w="0" w:type="auto"/></w:tcPr>');
      for (final line in lines) {
        b.write(_para(_run(line, bold: r == 0)));
      }
      b.write('</w:tc>');
    }
    b.write('</w:tr>');
  }
  b.write('</w:tbl>');
  // 表格后面必须跟一个段落，否则连着的两张表会被 Word 合成一张
  b.write('<w:p/>');
  return b.toString();
}

/// Word 版（.docx）。正文的加粗、下划线、字色照搬；一行一个段落；
/// 图片、涂鸦嵌成真图片，表格是真 Word 表格，文件写成「[文件：名字]」。
Uint8List noteToDocx(ShareableNote n, {String missingLabel = '[?]'}) {
  final body = StringBuffer();
  final media = <(String, String, Uint8List)>[]; // (rId, 文件名, 字节)
  final embedAt = {for (final m in n.marks) if (m.type == NoteMarkType.embed) m.start: m.ref!};
  if (n.title.trim().isNotEmpty) {
    body.write(_para(_run(n.title.trim(), bold: true, size: 36), pPr: '<w:spacing w:after="120"/>'));
  }
  if (n.meta.trim().isNotEmpty) {
    body.write(_para(_run(n.meta.trim(), color: '8A8A8E', size: 18), pPr: '<w:spacing w:after="240"/>'));
  }
  if (n.quote != null && n.quote!.trim().isNotEmpty) {
    const quotePPr = '<w:pBdr><w:left w:val="single" w:sz="18" w:space="8" w:color="C9B79C"/></w:pBdr>'
        '<w:ind w:left="240"/>';
    for (final line in n.quote!.trim().split('\n')) {
      body.write(_para(_run(line, color: '555555'), pPr: quotePPr));
    }
    if (n.source != null && n.source!.trim().isNotEmpty) {
      body.write(_para(_run('—— ${n.source!.trim()}', color: '8A8A8E', size: 18),
          pPr: '<w:jc w:val="right"/><w:spacing w:after="240"/>'));
    }
  }
  // 正文：先按换行切成行，每行一个段落；行里的样式段照搬。
  // 图片、表格是块：遇到就先收掉当前段落，单独放；只有它自己的那一行不会多出空段落。
  final lines = <List<(StyledRun, int)>>[[]];
  var offset = 0;
  for (final r in styledRuns(n.body, n.marks)) {
    final pieces = r.text.split('\n');
    for (var i = 0; i < pieces.length; i++) {
      if (i > 0) {
        lines.add([]);
        offset++;
      }
      if (pieces[i].isNotEmpty) {
        lines.last.add((StyledRun(pieces[i], bold: r.bold, underline: r.underline, ink: r.ink), offset));
        offset += pieces[i].length;
      }
    }
  }
  if (n.body.isNotEmpty) {
    for (final segs in lines) {
      final para = StringBuffer();
      var wroteBlock = false;
      void closePara({bool force = false}) {
        if (para.isNotEmpty || force) body.write(_para(para.toString()));
        para.clear();
      }

      for (final (r, start) in segs) {
        final color = r.ink == null ? null : _inkHex(r.ink!);
        final text = StringBuffer();
        void writeText() {
          if (text.isEmpty) return;
          para.write(_run(text.toString(), bold: r.bold, underline: r.underline, color: color));
          text.clear();
        }

        for (var k = 0; k < r.text.length; k++) {
          final ch = r.text[k];
          if (ch != kEmbedChar) {
            text.write(ch);
            continue;
          }
          writeText();
          final ref = embedAt[start + k];
          if (ref == null) continue; // 孤立的占位字，编辑器里也不显示
          final e = n.embeds[ref];
          final img = e?.imageBytes;
          final w = e?.attachment.width, h = e?.attachment.height;
          if (e != null && img != null && w != null && h != null) {
            closePara();
            final idx = media.length + 1;
            final ext = switch (e.attachment.mime) { 'image/png' => 'png', 'image/gif' => 'gif', _ => 'jpeg' };
            media.add(('rIdImg$idx', 'image$idx.$ext', img));
            body.write(_imagePara('rIdImg$idx', idx, w, h));
            wroteBlock = true;
          } else if (e?.table != null) {
            closePara();
            body.write(_tableXml(e!.table!));
            wroteBlock = true;
          } else {
            para.write(_run(e?.label ?? missingLabel, color: '8A8A8E'));
          }
        }
        writeText();
      }
      // 空行照样占一个空段落；只装了块的行不再补空段落
      closePara(force: !wroteBlock);
    }
  }

  final document = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing">'
      '<w:body>$body<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="708" w:footer="708" w:gutter="0"/>'
      '</w:sectPr></w:body></w:document>';
  const contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="png" ContentType="image/png"/>'
      '<Default Extension="jpeg" ContentType="image/jpeg"/>'
      '<Default Extension="gif" ContentType="image/gif"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';
  const rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
      'Target="word/document.xml"/></Relationships>';

  final archive = Archive()
    ..add(ArchiveFile.bytes('[Content_Types].xml', utf8.encode(contentTypes)))
    ..add(ArchiveFile.bytes('_rels/.rels', utf8.encode(rels)))
    ..add(ArchiveFile.bytes('word/document.xml', utf8.encode(document)));
  if (media.isNotEmpty) {
    final docRels = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
    for (final (rid, name, bytes) in media) {
      docRels.write('<Relationship Id="$rid" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/$name"/>');
      archive.add(ArchiveFile.bytes('word/media/$name', bytes));
    }
    docRels.write('</Relationships>');
    archive.add(ArchiveFile.bytes('word/_rels/document.xml.rels', utf8.encode(docRels.toString())));
  }
  return ZipEncoder().encodeBytes(archive);
}

/// 分享出去的文件名：用标题（或原文开头），去掉文件名里不能用的字符，最长 40 字。
String shareFileStem(ShareableNote n, {required String fallback}) {
  var base = n.title.trim();
  if (base.isEmpty) base = (n.quote ?? n.body).trim().split('\n').first;
  base = base.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (base.length > 40) base = base.substring(0, 40).trim();
  return base.isEmpty ? fallback : base;
}
