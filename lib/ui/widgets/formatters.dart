import 'package:material_ui/material_ui.dart';

import '../../contracts/models.dart';
import '../../l10n/l10n.dart';
import '../theme/tokens.dart';

/// 界面通用文本格式化与高亮匹配工具。
abstract final class UiFormatters {
  /// 作者兜底：契约规定空串显示「佚名」。
  static String authorOrUnknown(L10n l, String author) {
    final trimmed = author.trim();
    return trimmed.isEmpty ? l.unknownAuthor : trimmed;
  }

  /// 进度百分比（0%–100%）。
  static int progressPercent(double fraction) {
    return (fraction.clamp(0.0, 1.0) * 100).round();
  }

  /// 进度标签文本。
  static String progressLabel(L10n l, double fraction) {
    final pct = progressPercent(fraction);
    if (pct <= 0) return l.unread;
    if (pct >= 100) return l.finished;
    return '$pct%';
  }

  /// 格式简短标签。
  static String formatBadge(BookFormat format) => format.name.toUpperCase();

  /// 日期格式化：`yyyy/MM/dd`。
  static String formatDate(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true).toLocal();
    final mo = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    return '${dt.year}/$mo/$dd';
  }

  /// 日期时间格式化：`yyyy/MM/dd HH:mm`（照 ColorOS 笔记列表与详情）。
  static String formatDateTime(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true).toLocal();
    final mo = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}/$mo/$dd $hh:$mm';
  }

  /// 笔记卡片更新时间文案：`yyyy/MM/dd HH:mm 更新`。
  static String formatUpdatedLabel(L10n l, int epochMs) => l.updatedAt(formatDateTime(epochMs));

  /// 统计正文有效字数（去除换行符和首尾空白，保留中文/英文字符计数）。
  static int charCount(String text) {
    return text.replaceAll(RegExp(r'\s+'), '').runes.length;
  }

  /// 把命中关键词的片段高亮成 [TextSpan]（不区分大小写）。
  static TextSpan highlightedSpan({
    required String text,
    required String query,
    required TextStyle baseStyle,
    required Tok tok,
  }) {
    final q = query.trim();
    if (q.isEmpty || text.isEmpty) {
      return TextSpan(text: text, style: baseStyle);
    }
    final lowerText = text.toLowerCase();
    final lowerQuery = q.toLowerCase();
    final spans = <InlineSpan>[];
    var start = 0;
    while (true) {
      final index = lowerText.indexOf(lowerQuery, start);
      if (index < 0) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start), style: baseStyle));
        }
        break;
      }
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index), style: baseStyle));
      }
      final end = index + q.length;
      spans.add(
        TextSpan(
          text: text.substring(index, end),
          style: baseStyle.copyWith(
            backgroundColor: tok.matchBg,
            color: tok.matchText,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
      start = end;
    }
    return TextSpan(children: spans);
  }
}
