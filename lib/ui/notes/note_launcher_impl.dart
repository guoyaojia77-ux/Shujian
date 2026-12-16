import 'package:material_ui/material_ui.dart';

import '../../contracts/services.dart';
import 'note_detail_page.dart';

/// 契约 [NoteLauncher] 的正式实现：用于便签列表、搜索页和阅读页打开便签详情。
class NoteLauncherImpl implements NoteLauncher {
  const NoteLauncherImpl();

  @override
  Future<void> openNote(
    BuildContext context,
    String noteId, {
    bool focusInput = false,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NoteDetailPage(
          noteId: noteId,
          focusInput: focusInput,
        ),
      ),
    );
  }
}
