// 书笺 · 界面语言：跟随系统 / 简体中文 / English / 日本語。
// 文字本身在 strings.jsonl（三种语言并排），由 tools/gen-l10n.py 生成 l10n_gen.dart；
// 这里只管「现在用哪种语言」和「界面怎么拿到文字」：
//   context.l.xxx        —— 界面里用（语言一换，用到的地方自动重建）
//   L10n 不在树里时（单测直接 pump 某个页面）退回简体中文，和改造前一致。
//
// 不翻译的东西（有意为之）：报错原话和日志（给作者排查用，D-026 要原样保留）、
// 书的内容（TXT 导入生成的章节名）、开发预览的假数据。
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../contracts/formats.dart' show ImportFailureCode;
import '../contracts/models.dart';
import '../contracts/repositories.dart';
import 'l10n_gen.dart';

export 'l10n_gen.dart';

const kLanguageKey = 'app.language';

/// 用户在设置里选的语言。
enum AppLanguage { system, zh, en, ja }

/// 书笺支持的界面语言（MaterialApp.supportedLocales 同此）。
const kSupportedLocales = [Locale('zh', 'CN'), Locale('en'), Locale('ja')];

/// 跟随系统时怎么选：系统是任何中文（含繁体）→ 简体中文；日文 → 日文；其他 → 英文。
Locale resolveSystemLocale(List<Locale>? deviceLocales) {
  for (final l in deviceLocales ?? const <Locale>[]) {
    if (l.languageCode == 'zh') return kSupportedLocales[0];
    if (l.languageCode == 'ja') return kSupportedLocales[2];
    if (l.languageCode == 'en') return kSupportedLocales[1];
  }
  return kSupportedLocales[1];
}

/// 选定的语言 → 要交给 MaterialApp 的 locale；跟随系统返回 null（交给 localeListResolutionCallback）。
Locale? localeFor(AppLanguage lang) => switch (lang) {
      AppLanguage.system => null,
      AppLanguage.zh => kSupportedLocales[0],
      AppLanguage.en => kSupportedLocales[1],
      AppLanguage.ja => kSupportedLocales[2],
    };

L10n l10nFor(Locale locale) => switch (locale.languageCode) {
      'zh' => const L10nZh(),
      'ja' => const L10nJa(),
      _ => const L10nEn(),
    };

class LanguageController extends ValueNotifier<AppLanguage> {
  final SettingsStore _store;
  LanguageController(this._store) : super(AppLanguage.system);

  /// 读不到或存的值不认识就用「跟随系统」；读库出错照实抛给调用方（启动流程会显示原始报错）。
  Future<void> load() async {
    final raw = await _store.get(kLanguageKey);
    value = AppLanguage.values.firstWhere((m) => m.name == raw, orElse: () => AppLanguage.system);
  }

  Future<void> set(AppLanguage lang) async {
    if (lang == value) return;
    value = lang;
    await _store.set(kLanguageKey, lang.name);
  }
}

/// 让设置页拿到语言控制器：`Language.maybeOf(context)`。
class Language extends InheritedNotifier<LanguageController> {
  const Language({super.key, required LanguageController controller, required super.child})
      : super(notifier: controller);

  static LanguageController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Language>()?.notifier;
}

class L10nDelegate extends LocalizationsDelegate<L10n> {
  const L10nDelegate();
  @override
  bool isSupported(Locale locale) => const {'zh', 'en', 'ja'}.contains(locale.languageCode);
  @override
  Future<L10n> load(Locale locale) => SynchronousFuture(l10nFor(locale));
  @override
  bool shouldReload(L10nDelegate old) => false;
}

/// MaterialApp 要配的全部本地化代理：书笺自己的文字 + 系统控件（复制/粘贴菜单等）。
const List<LocalizationsDelegate<dynamic>> kLocalizationsDelegates = [
  L10nDelegate(),
  ...GlobalMaterialLocalizations.delegates,
];

/// 系统种下的默认书架/默认文件夹按界面语言显示「默认」；用户起的名字原样显示。
extension L10nNames on L10n {
  bool _seeded(String id, String defaultId, String name) => id == defaultId && name == kSeededDefaultName;
  String shelfName(Shelf s) => _seeded(s.id, kDefaultShelfId, s.name) ? defaultName : s.name;
  String folderName(Folder f) => _seeded(f.id, kDefaultFolderId, f.name) ? defaultName : f.name;
  String notebookTitle(NotebookSummary nb) =>
      nb.kind == NotebookKind.folder && _seeded(nb.id, kDefaultFolderId, nb.title) ? defaultName : nb.title;
}

/// 撤销提示：数据层只给「删了什么、删了几项」，句子在这里按语言拼。
extension L10nUndo on L10n {
  String undoMessage(UndoToken t) => switch (t.kind) {
        UndoKind.deletedBooks => undoDeletedBooks(t.count),
        UndoKind.deletedHighlight => undoDeletedHighlight,
        UndoKind.deletedNotes => undoDeletedNotes(t.count),
        UndoKind.mergedHighlights => undoMergedHighlights(t.count),
      };
}

/// 导入失败按原因说一句人话；原始报错（detail）由界面另外原样显示。
extension L10nImport on L10n {
  String importFailureMessage(ImportFailureCode code) => switch (code) {
        ImportFailureCode.unsupportedFormat => importUnsupported,
        ImportFailureCode.drmProtected => importDrm,
        ImportFailureCode.duplicate => importDuplicate,
        ImportFailureCode.unreadable => importUnreadable,
        ImportFailureCode.decodeFailed => importDecodeFailed,
        ImportFailureCode.storageFailed => importStorageFailed,
      };
}

extension L10nContext on BuildContext {
  /// 当前界面语言的文字。
  L10n get l => Localizations.of<L10n>(this, L10n) ?? const L10nZh();
}
