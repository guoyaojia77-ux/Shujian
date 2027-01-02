// 由 tools/gen-l10n.py 根据 lib/l10n/strings.jsonl 生成，不要手改。
// ignore_for_file: lines_longer_than_80_chars

abstract class L10n {
  const L10n();
  /// 语言代码：zh / en / ja。
  String get code;
  String get settings;
  String get errSwitchAppearance;
  String get aboutShujian;
  String get copyright;
  String get diagnostics;
  String diagNewErrors(int count);
  String get diagSubtitle;
  String get appearance;
  String get tabHome;
  String get tabLibrary;
  String get tabNotes;
  String updateAvailable(String version);
  String get view;
  String get errExternalImport;
  String get hintExternalImport;
  String get errOpenBook;
  String get emptyShelfTitle;
  String get emptyShelfSubtitle;
  String get importBooks;
  String get recentlyRead;
  String bookCount(int count);
  String get more;
  String get importBookTitle;
  String get search;
  String get continueReading;
  String get startReading;
  String readPercent(int percent);
  String get notStarted;
  String get loadLibraryFailed;
  String get retry;
  String get errOpenNote;
  String get back;
  String get searchEmptyTitle;
  String get searchEmptySubtitle;
  String get searchFailed;
  String get noResults;
  String noResultsFor(String query);
  String booksSection(int count);
  String notesSection(int count);
  String get searchHint;
  String failedTo(String source);
  String get gotIt;
  String get nameEmpty;
  String get cancel;
  String get saving;
  String get hasNote;
  String get originalText;
  String get bookDeleted;
  String get pickFromFiles;
  String get pickFromFilesHint;
  String get importFromWechat;
  String get importFromWechatSteps;
  String get importFromCloud;
  String get importFromCloudSteps;
  String get errPickFiles;
  String get hintPickFiles;
  String importedCount(int count);
  String get importing;
  String get importResult;
  String progressDone(int done, int total);
  String importSummary(int ok, int failed);
  String importInterrupted(Object? error);
  String get externalFileFailed;
  String get done;
  String get logoLabel;
  String undoFailedWith(Object error);
  String get undoFailed;
  String get followSystem;
  String get themeLight;
  String get themeDark;
  String get language;
  String get errSwitchLanguage;
  String get appName;
  String get startFailed;
  String get startFailedHint;
  String get all;
  String movedTo(String name);
  String get undo;
  String get errMoveBooks;
  String get newShelf;
  String get shelfNameHintExample;
  String get createAndMove;
  String get shelfNameHint;
  String get create;
  String shelfCreated(String name);
  String get errDeleteBooks;
  String get select;
  String get viewGrid;
  String get viewAccordion;
  String get sortBy;
  String get sortRecent;
  String get sortTitle;
  String get sortAuthor;
  String get sortManual;
  String get shelves;
  String get edit;
  String get newShelfEllipsis;
  String get moveToShelfEllipsis;
  String get markFinished;
  String get markedFinished;
  String get errMarkFinished;
  String get editTitleAuthorEllipsis;
  String get deleteBookHint;
  String get delete;
  String get moveToShelf;
  String get newItem;
  String shelfNamed(String name);
  String get deleteShelfHint;
  String get renameShelf;
  String get newShelfNameHint;
  String get save;
  String get rename;
  String get deleteShelf;
  String get confirmDelete;
  String shelfDeleted(String name);
  String get noBooksYet;
  String get shelfEmpty;
  String get noBooksHint;
  String get shelfEmptyHint;
  String selectedBooks(int count);
  String get selectBooks;
  String get selectAll;
  String get switchToGrid;
  String get switchToAccordion;
  String tapShelfToMove(int count);
  String get selectBooksFirst;
  String get plusNewShelf;
  String get titleEmpty;
  String get editTitleAuthor;
  String get authorBlankHint;
  String get newNotebook;
  String notebookCreated(String name);
  String get newNote;
  String copiedItems(int count);
  String get errMoveNotes;
  String get excerptCantMoveLong;
  String get errDeleteNotes;
  String get viewCards;
  String get viewList;
  String get groupByNotebook;
  String get unpin;
  String get pin;
  String get errPinNote;
  String get copyFullText;
  String get copiedFullText;
  String get moveToNotebook;
  String get excerptCantMove;
  String get deleteUndoable;
  String get loadNotesFailed;
  String get notesEmptyTitle;
  String get notesEmptySubtitle;
  String get noNotebooks;
  String get noNotebooksHint;
  String get viewLabel;
  String get viewCardsShort;
  String get viewListShort;
  String get category;
  String get stickyNotes;
  String get excerpts;
  String get notebooks;
  String get notesTagline;
  String get deleted;
  String get notebookEmpty;
  String get notebookNameHint;
  String get notebookDescHint;
  String get chooseNotebook;
  String selectedItems(int count);
  String get deselectAll;
  String get move;
  String bookTitleQuoted(String title);
  String quoted(String text);
  String get deleteNotebook;
  String get editNotebook;
  String notebookNamed(String name);
  String notebookDeleted(String name);
  String get sortDefault;
  String get sortUpdated;
  String get sortName;
  String get sortCount;
  String allCount(int count);
  String get sort;
  String get loadNotebooksFailed;
  String get notebooksEmptyHint;
  String get noContent;
  String get addNote;
  String get bookGoneCantRead;
  String get showAllExcerpts;
  String get onlyExcerptsWithNotes;
  String get deleteNotebookHint;
  String itemCount(int count);
  String get bookDeletedExcerptsKept;
  String get notebookStillEmpty;
  String get noExcerptsWithNotes;
  String get bookNoExcerpts;
  String get addFirstNoteHint;
  String get excerptNotesHint;
  String get highlightHint;
  String get formatted;
  String get errOpenSource;
  String get unknownBook;
  String autoSaveFailed(Object? error);
  String get noteGone;
  String get noteGoneHint;
  String timeAndChars(String time, int count);
  String get titleHint;
  String get excerptNoteHint;
  String get noteHint;
  String timeAndCharsBar(String time, int count);
  String get undoEdit;
  String get redo;
  String get bold;
  String get underline;
  String get textColor;
  String get autoFormat;
  String get defaultColor;
  String get defaultColorShort;
  String get defaultName;
  String get close;
  String get menu;
  String get lineGuideSettings;
  String get dimBackground;
  String get turnOffLineGuide;
  String tocWithPercent(int percent);
  String get bookmarksAndHighlights;
  String get searchInBook;
  String get themesAndSettings;
  String get sizeGlyph;
  String get lineGuideOnTapOff;
  String get lineGuide;
  String get removeBookmark;
  String get addBookmark;
  String get highlight;
  String get addNoteToHighlight;
  String get copy;
  String get removeHighlightAndNote;
  String get removeHighlightOnly;
  String get confirmRemove;
  String get viewNote;
  String get remove;
  String get pageIsImage;
  String engineError(Object? stage, Object? message);
  String saveProgressFailed(Object error);
  String loadNotesFailedWith(Object error);
  String highlightFailed(Object error);
  String recolorFailed(Object error);
  String get highlightRemovedNoteKept;
  String deleteFailed(Object error);
  String get copied;
  String get bookmarkRemoved;
  String get bookmarkAdded;
  String bookmarkFailed(Object error);
  String saveStyleFailed(Object error);
  String get searchUnsupportedFixed;
  String get lastPageOfChapter;
  String pagesLeftInChapter(int count);
  String saveFailed(Object error);
  String get note;
  String get addNoteHint;
  String get noToc;
  String get noTocHint;
  String get noBookmarks;
  String get noBookmarksHint;
  String deleteBookmarkFailed(Object error);
  String get bookmark;
  String get noHighlights;
  String get noHighlightsHint;
  String get notDownloaded;
  String get downloading;
  String get download;
  String get inUse;
  String get builtIn;
  String get downloaded;
  String get volumeKeys;
  String get volumeKeysHint;
  String get quickHighlight;
  String get quickHighlightHint;
  String get font;
  String get customize;
  String get customTheme;
  String get themePreviewText;
  String get textGroup;
  String get boldText;
  String get layoutGroup;
  String get lineSpacing;
  String get letterSpacing;
  String get margins;
  String get justify;
  String get resetTheme;
  String searchError(Object? error);
  String notFoundQuery(String query);
  String get enterKeyword;
  String get turnCurl;
  String get turnSlide;
  String get turnFade;
  String get turnScroll;
  String get turnTapScroll;
  String get turnCurlHint;
  String get turnSlideHint;
  String get turnFadeHint;
  String get turnScrollHint;
  String get turnTapScrollHint;
  String pageTurnMode(String mode);
  String pageTurnModeTapNext(String mode);
  String get guideOff;
  String get guideHigh;
  String get guideMid;
  String get guideLow;
  String get guideNone;
  String get themeOriginal;
  String get themeQuiet;
  String get themePaper;
  String get themeBold;
  String get themeCalm;
  String get themeNight;
  String get fontSystemSerif;
  String get fontSystemSans;
  String get fontLxgwWenkai;
  String get fontLxgwNeoZhisong;
  String get fontZhuqueFangsong;
  String get fontLxgwNeoXihei;
  String get fontSystemSerifSub;
  String get fontSystemSansSub;
  String get fontLxgwWenkaiSub;
  String get fontLxgwNeoZhisongSub;
  String get fontZhuqueFangsongSub;
  String get fontLxgwNeoXiheiSub;
  String approxMb(String mb);
  String fontDownloadFailed(String name, Object error);
  String get sampleBig;
  String get sampleSmall;
  String get removedFromBook;
  String todayAt(String time);
  String dateYmd(int y, int m, int d);
  String webViewTooOld(int current, int min);
  String get unknownAuthor;
  String get unread;
  String get finished;
  String updatedAt(String time);
  String get noDiagToCopy;
  String get diagCopied;
  String get errCopyDiag;
  String get errSendReport;
  String sendReportFallback(String email);
  String get diagCleared;
  String get errClearDiag;
  String get copyAll;
  String get clear;
  String get confirmClear;
  String get diagAllGood;
  String get diagEmptyHint;
  String get diagAdbHint;
  String get sendReportTitle;
  String sendReportHint(String email);
  String get preparing;
  String get sendToAuthor;
  String get levelError;
  String get levelWarning;
  String get levelInfo;
  String get hideStack;
  String get showStack;
  String get errReadVersion;
  String get checkUpdates;
  String get needGithub;
  String get errSaveAutoCheck;
  String get readingVersion;
  String currentVersion(String version);
  String get autoCheckUpdates;
  String get autoCheckHint;
  String get autoDownloadUpdates;
  String get autoDownloadOff;
  String get autoDownloadWifi;
  String get autoDownloadAlways;
  String get autoDownloadOffHint;
  String get autoDownloadWifiHint;
  String get autoDownloadAlwaysHint;
  String get errSaveAutoDownload;
  String updateReadyToast(String version);
  String updateRowDownloading(String version, int percent);
  String updateRowPaused(String version, int percent);
  String updateRowReady(String version);
  String get downloadKeepsGoing;
  String downloadPausedAt(String size);
  String get downloadInBackground;
  String get continueDownload;
  String get updateReadyVerified;
  String get updateReadySizeOnly;
  String get errDownloadUpdate;
  String get errInstallUpdate;
  String get updateNoDigest;
  String get updateDigestHint;
  String get openingInstaller;
  String get installerHandedOff;
  String get installPermissionHint;
  String newVersionFound(String version);
  String get noReleaseNotes;
  String get later;
  String get downloadAndInstall;
  String get opening;
  String get install;
  String upToDate(String version);
  String downloadedSize(String size);
  String downloadedOf(String done, String total);
  String currentShort(String version);
  String packageSize(String size);
  String get importUnsupported;
  String get importDrm;
  String get importDuplicate;
  String get importUnreadable;
  String get importDecodeFailed;
  String get importStorageFailed;
  String get ok;
  String undoDeletedBooks(int count);
  String get undoDeletedHighlight;
  String undoDeletedNotes(int count);
  String get untitledNote;
  String get reportBodyHint;
  String get reportChooserTitle;
  String get shareNote;
  String get shareAsText;
  String get shareAsImage;
  String get shareAsImageHint;
  String get shareAsWord;
  String get shareAsLink;
  String get shareAsLinkUnavailable;
  String get shareImage;
  String get shareCardFooter;
  String get attachAdd;
  String get attachAlbum;
  String get attachCamera;
  String get attachDoodle;
  String get attachTable;
  String get attachFile;
  String get attachScan;
  String get attachExtractText;
  String get attachImageLabel;
  String get attachDoodleLabel;
  String get attachTableLabel;
  String attachFileLabel(String name);
  String get attachMissing;
  String get tableEditHint;
  String get tableAddRow;
  String get tableAddCol;
  String get doodleClear;
  String get doodleEraser;
  String get errAddAttachment;
  String get errOpenAttachment;
  String get attachRemove;
  String get attachEdit;
  String get attachOpenWith;
  String get attachViewLarge;
  String get extractingText;
  String get noTextFound;
  String textExtracted(int count);
  String get extractFromWhere;
  String get attachGeneric;
  String get visionNoticeTitle;
  String get visionNoticeBody;
  String get visionNoticeContinue;
  String undoMergedHighlights(int count);
  String get readerSelEdgeHint;
  String get saveToAlbum;
  String savedToAlbum(String where);
  String fontSizeIgnoredRule(String rule);
  String get fontSizeIgnoredUnknown;
  String get fullscreenReading;
  String get fullscreenReadingHint;
  String get importLocalFont;
  String get importLocalFontHint;
  String get localFontTag;
  String fontImportFailed(Object err);
  String fontImported(String name);
  String get confirmDeleteFont;
  String get useLocalFontInstead;
}

class L10nZh extends L10n {
  const L10nZh();
  @override
  String get code => 'zh';
  @override
  String get settings => '设置';
  @override
  String get errSwitchAppearance => '切换外观';
  @override
  String get aboutShujian => '关于书笺';
  @override
  String get copyright => '© 2026 小郭奉孝 · MIT 开源协议';
  @override
  String get diagnostics => '诊断';
  @override
  String diagNewErrors(int count) => '检测到 ${count} 条新错误';
  @override
  String get diagSubtitle => '后台检测与错误日志';
  @override
  String get appearance => '外观';
  @override
  String get tabHome => '主页';
  @override
  String get tabLibrary => '书库';
  @override
  String get tabNotes => '便签';
  @override
  String updateAvailable(String version) => '书笺有新版本 ${version}';
  @override
  String get view => '查看';
  @override
  String get errExternalImport => '外部导入';
  @override
  String get hintExternalImport => '接收外部应用传来的文件时出错。';
  @override
  String get errOpenBook => '打开书籍';
  @override
  String get emptyShelfTitle => '书架还是空的';
  @override
  String get emptyShelfSubtitle => '导入本地 EPUB、PDF 或 TXT 电子书，划线即沉淀为便签。';
  @override
  String get importBooks => '导入书籍';
  @override
  String get recentlyRead => '最近读过';
  @override
  String bookCount(int count) => '${count} 本';
  @override
  String get more => '更多';
  @override
  String get importBookTitle => '导入书';
  @override
  String get search => '搜索';
  @override
  String get continueReading => '继续阅读';
  @override
  String get startReading => '开始阅读';
  @override
  String readPercent(int percent) => '已读 ${percent}%';
  @override
  String get notStarted => '未开始';
  @override
  String get loadLibraryFailed => '加载书库失败';
  @override
  String get retry => '重试';
  @override
  String get errOpenNote => '打开便签';
  @override
  String get back => '返回';
  @override
  String get searchEmptyTitle => '找一本书，或一段念头';
  @override
  String get searchEmptySubtitle => '搜索书名、作者、便签正文或书摘原文';
  @override
  String get searchFailed => '搜索失败';
  @override
  String get noResults => '暂未匹配到结果';
  @override
  String noResultsFor(String query) => '没有找到与「${query}」相关的内容';
  @override
  String booksSection(int count) => '书 · ${count}';
  @override
  String notesSection(int count) => '便签 · ${count}';
  @override
  String get searchHint => '搜索书名、作者、便签或书摘';
  @override
  String failedTo(String source) => '${source} 失败';
  @override
  String get gotIt => '知道了';
  @override
  String get nameEmpty => '名称不能为空';
  @override
  String get cancel => '取消';
  @override
  String get saving => '保存中…';
  @override
  String get hasNote => '有笔记';
  @override
  String get originalText => '原文';
  @override
  String get bookDeleted => '书已删除';
  @override
  String get pickFromFiles => '从手机文件选择';
  @override
  String get pickFromFilesHint => '支持 EPUB、PDF、TXT，可多选导入';
  @override
  String get importFromWechat => '从微信 / QQ 导入';
  @override
  String get importFromWechatSteps => '在微信里打开那本书的文件 → 右上角「···」→「用其他应用打开」→ 选「书笺」';
  @override
  String get importFromCloud => '从谷歌云盘 / 网盘导入';
  @override
  String get importFromCloudSteps => '在云盘 App 里选文件 →「打开方式」或「分享」→ 选「书笺」';
  @override
  String get errPickFiles => '选择文件';
  @override
  String get hintPickFiles => '无法打开系统文件选择器。';
  @override
  String importedCount(int count) => '已导入 ${count} 本';
  @override
  String get importing => '正在导入书籍';
  @override
  String get importResult => '导入结果';
  @override
  String progressDone(int done, int total) => '已完成 ${done} / ${total}';
  @override
  String importSummary(int ok, int failed) => '成功 ${ok} 本 · 失败 ${failed} 本';
  @override
  String importInterrupted(Object? error) => '导入过程中断：${error}';
  @override
  String get externalFileFailed => '外部文件读取失败';
  @override
  String get done => '完成';
  @override
  String get logoLabel => '书笺标志';
  @override
  String undoFailedWith(Object error) => '撤销失败：${error}';
  @override
  String get undoFailed => '撤销失败';
  @override
  String get followSystem => '跟随系统';
  @override
  String get themeLight => '浅色';
  @override
  String get themeDark => '深色';
  @override
  String get language => '语言';
  @override
  String get errSwitchLanguage => '切换语言';
  @override
  String get appName => '书笺';
  @override
  String get startFailed => '书笺没能启动';
  @override
  String get startFailedHint => '下面是原始报错，截图发给开发者即可：';
  @override
  String get all => '全部';
  @override
  String movedTo(String name) => '已移到 ${name}';
  @override
  String get undo => '撤销';
  @override
  String get errMoveBooks => '移动书籍';
  @override
  String get newShelf => '新建书架';
  @override
  String get shelfNameHintExample => '输入书架名称，例如「围棋」';
  @override
  String get createAndMove => '新建并移入';
  @override
  String get shelfNameHint => '输入书架名称';
  @override
  String get create => '创建';
  @override
  String shelfCreated(String name) => '已创建书架「${name}」';
  @override
  String get errDeleteBooks => '删除书籍';
  @override
  String get select => '选择';
  @override
  String get viewGrid => '网格';
  @override
  String get viewAccordion => '手风琴';
  @override
  String get sortBy => '排序方式';
  @override
  String get sortRecent => '最近阅读';
  @override
  String get sortTitle => '书名';
  @override
  String get sortAuthor => '作者';
  @override
  String get sortManual => '手动';
  @override
  String get shelves => '书架';
  @override
  String get edit => '编辑';
  @override
  String get newShelfEllipsis => '新建书架…';
  @override
  String get moveToShelfEllipsis => '移到书架…';
  @override
  String get markFinished => '标记为已读完';
  @override
  String get markedFinished => '已标记为已读完';
  @override
  String get errMarkFinished => '标记已读完';
  @override
  String get editTitleAuthorEllipsis => '编辑书名和作者…';
  @override
  String get deleteBookHint => '删除后保留相关书摘，并可随时撤销';
  @override
  String get delete => '删除';
  @override
  String get moveToShelf => '移到书架';
  @override
  String get newItem => '新建';
  @override
  String shelfNamed(String name) => '书架「${name}」';
  @override
  String get deleteShelfHint => '删除书架不会删除里面的书，书籍会自动移回「默认」书架。';
  @override
  String get renameShelf => '重命名书架';
  @override
  String get newShelfNameHint => '输入新的书架名称';
  @override
  String get save => '保存';
  @override
  String get rename => '重命名';
  @override
  String get deleteShelf => '删除书架';
  @override
  String get confirmDelete => '确认删除？';
  @override
  String shelfDeleted(String name) => '已删除书架「${name}」';
  @override
  String get noBooksYet => '还没有导入书籍';
  @override
  String get shelfEmpty => '这个书架还没有书';
  @override
  String get noBooksHint => '点击右上角按钮从本地导入电子书';
  @override
  String get shelfEmptyHint => '长按其他书架中的封面，可以批量移到这里';
  @override
  String selectedBooks(int count) => '已选 ${count} 本';
  @override
  String get selectBooks => '请选择书籍';
  @override
  String get selectAll => '全选';
  @override
  String get switchToGrid => '切换平铺视图';
  @override
  String get switchToAccordion => '切换手风琴视图';
  @override
  String tapShelfToMove(int count) => '轻点书架立即移入（已选 ${count} 本）';
  @override
  String get selectBooksFirst => '请先点选要整理的书籍';
  @override
  String get plusNewShelf => '＋ 新建书架';
  @override
  String get titleEmpty => '书名不能为空';
  @override
  String get editTitleAuthor => '编辑书名和作者';
  @override
  String get authorBlankHint => '留空显示「佚名」';
  @override
  String get newNotebook => '新建笔记库';
  @override
  String notebookCreated(String name) => '已创建笔记库「${name}」';
  @override
  String get newNote => '新建便签';
  @override
  String copiedItems(int count) => '已复制 ${count} 项全文';
  @override
  String get errMoveNotes => '移动便签';
  @override
  String get excerptCantMoveLong => '书摘便签属于原书笔记库，不能移动到其他笔记库';
  @override
  String get errDeleteNotes => '删除便签';
  @override
  String get viewCards => '平铺卡片';
  @override
  String get viewList => '列表视图';
  @override
  String get groupByNotebook => '按笔记库分组';
  @override
  String get unpin => '取消置顶';
  @override
  String get pin => '置顶';
  @override
  String get errPinNote => '置顶便签';
  @override
  String get copyFullText => '复制全文';
  @override
  String get copiedFullText => '已复制全文';
  @override
  String get moveToNotebook => '移动到笔记库';
  @override
  String get excerptCantMove => '书摘便签属于原书，不能移动';
  @override
  String get deleteUndoable => '删除后可撤销';
  @override
  String get loadNotesFailed => '加载便签失败';
  @override
  String get notesEmptyTitle => '这里还空着';
  @override
  String get notesEmptySubtitle => '点右下角「＋」记一条想法，或在阅读时划线自动落入便签';
  @override
  String get noNotebooks => '还没有笔记库';
  @override
  String get noNotebooksHint => '新建一个笔记库，或在书里划线自动生成专属书摘库';
  @override
  String get viewLabel => '视图';
  @override
  String get viewCardsShort => '平铺';
  @override
  String get viewListShort => '列表';
  @override
  String get category => '类别';
  @override
  String get stickyNotes => '普通便签';
  @override
  String get excerpts => '书摘';
  @override
  String get notebooks => '笔记库';
  @override
  String get notesTagline => '随手记下所思所感，书摘自动归档';
  @override
  String get deleted => '已删除';
  @override
  String get notebookEmpty => '这个笔记库暂无内容';
  @override
  String get notebookNameHint => '请输入笔记库名称';
  @override
  String get notebookDescHint => '描述一下你的笔记库，如：生活中的小趣味、一些奇思妙想…';
  @override
  String get chooseNotebook => '选择笔记库';
  @override
  String selectedItems(int count) => '已选择 ${count} 项';
  @override
  String get deselectAll => '取消全选';
  @override
  String get move => '移动';
  @override
  String bookTitleQuoted(String title) => '《${title}》';
  @override
  String quoted(String text) => '「${text}」';
  @override
  String get deleteNotebook => '删除笔记库';
  @override
  String get editNotebook => '编辑笔记库';
  @override
  String notebookNamed(String name) => '笔记库「${name}」';
  @override
  String notebookDeleted(String name) => '已删除笔记库「${name}」';
  @override
  String get sortDefault => '默认顺序';
  @override
  String get sortUpdated => '最近更新';
  @override
  String get sortName => '名称';
  @override
  String get sortCount => '条数';
  @override
  String allCount(int count) => '全部 ${count}';
  @override
  String get sort => '排序';
  @override
  String get loadNotebooksFailed => '加载笔记库失败';
  @override
  String get notebooksEmptyHint => '为不同的主题建一个笔记库，每本书也会自动沉淀自己的书摘库';
  @override
  String get noContent => '暂无内容';
  @override
  String get addNote => '添加便签';
  @override
  String get bookGoneCantRead => '原书已删除，无法继续阅读';
  @override
  String get showAllExcerpts => '显示全部书摘';
  @override
  String get onlyExcerptsWithNotes => '仅看有笔记的书摘';
  @override
  String get deleteNotebookHint => '删除笔记库不会删除里面的便签';
  @override
  String itemCount(int count) => '${count} 项内容';
  @override
  String get bookDeletedExcerptsKept => '书已删除 · 书摘已保留';
  @override
  String get notebookStillEmpty => '这个笔记库还空着';
  @override
  String get noExcerptsWithNotes => '暂无写过笔记的书摘';
  @override
  String get bookNoExcerpts => '这本书还没有书摘';
  @override
  String get addFirstNoteHint => '点下方「添加便签」开始记录第一条想法';
  @override
  String get excerptNotesHint => '打开任意书摘写下思考，便会出现在这里';
  @override
  String get highlightHint => '阅读时选中喜欢的句子，划线即沉淀于此';
  @override
  String get formatted => '已排版';
  @override
  String get errOpenSource => '打开原文';
  @override
  String get unknownBook => '未知书籍';
  @override
  String autoSaveFailed(Object? error) => '自动保存失败：${error}';
  @override
  String get noteGone => '这条便签已不存在';
  @override
  String get noteGoneHint => '可能已被删除或移除';
  @override
  String timeAndChars(String time, int count) => '${time}  ·  ${count} 字';
  @override
  String get titleHint => '标题';
  @override
  String get excerptNoteHint => '写下关于这段原文的笔记…';
  @override
  String get noteHint => '记点什么…';
  @override
  String timeAndCharsBar(String time, int count) => '${time}  |  ${count} 字  |';
  @override
  String get undoEdit => '撤回';
  @override
  String get redo => '重做';
  @override
  String get bold => '加粗';
  @override
  String get underline => '下划线';
  @override
  String get textColor => '字色';
  @override
  String get autoFormat => '自动排版';
  @override
  String get defaultColor => '默认色';
  @override
  String get defaultColorShort => '默';
  @override
  String get defaultName => '默认';
  @override
  String get close => '关闭';
  @override
  String get menu => '菜单';
  @override
  String get lineGuideSettings => '逐行导读设置';
  @override
  String get dimBackground => '背景调暗';
  @override
  String get turnOffLineGuide => '关闭逐行导读';
  @override
  String tocWithPercent(int percent) => '目录 · ${percent}%';
  @override
  String get bookmarksAndHighlights => '书签与高亮';
  @override
  String get searchInBook => '在书中搜索';
  @override
  String get themesAndSettings => '主题与设置';
  @override
  String get sizeGlyph => '大小';
  @override
  String get lineGuideOnTapOff => '逐行导读：已开启（点按关闭）';
  @override
  String get lineGuide => '逐行导读';
  @override
  String get removeBookmark => '移除书签';
  @override
  String get addBookmark => '加书签';
  @override
  String get highlight => '高亮标记';
  @override
  String get addNoteToHighlight => '添加笔记';
  @override
  String get copy => '拷贝';
  @override
  String get removeHighlightAndNote => '删除划线和笔记';
  @override
  String get removeHighlightOnly => '只去掉划线';
  @override
  String get confirmRemove => '确认移除';
  @override
  String get viewNote => '查看笔记';
  @override
  String get remove => '移除';
  @override
  String get pageIsImage => '这页是图片，没有文字可以划线';
  @override
  String engineError(Object? stage, Object? message) => '阅读引擎[${stage}]：${message}';
  @override
  String saveProgressFailed(Object error) => '保存进度失败：${error}';
  @override
  String loadNotesFailedWith(Object error) => '读取笔记失败：${error}';
  @override
  String highlightFailed(Object error) => '划线失败：${error}';
  @override
  String recolorFailed(Object error) => '改颜色失败：${error}';
  @override
  String get highlightRemovedNoteKept => '已去掉划线，笔记还在便签里';
  @override
  String deleteFailed(Object error) => '删除失败：${error}';
  @override
  String get copied => '已拷贝';
  @override
  String get bookmarkRemoved => '已移除书签';
  @override
  String get bookmarkAdded => '已加书签';
  @override
  String bookmarkFailed(Object error) => '书签失败：${error}';
  @override
  String saveStyleFailed(Object error) => '保存排版设置失败：${error}';
  @override
  String get searchUnsupportedFixed => '图片版式的书（PDF、漫画）暂不支持书内搜索';
  @override
  String get lastPageOfChapter => '本章最后一页';
  @override
  String pagesLeftInChapter(int count) => '本章还剩 ${count} 页';
  @override
  String saveFailed(Object error) => '保存失败：${error}';
  @override
  String get note => '笔记';
  @override
  String get addNoteHint => '添加笔记…';
  @override
  String get noToc => '没有目录';
  @override
  String get noTocHint => '这本书没有带目录。可以在菜单里「在书中搜索」找内容。';
  @override
  String get noBookmarks => '无书签';
  @override
  String get noBookmarksHint => '在要加书签的页面轻点一下，再轻点右下角的菜单钮，然后轻点书签按钮。';
  @override
  String deleteBookmarkFailed(Object error) => '删除书签失败：${error}';
  @override
  String get bookmark => '书签';
  @override
  String get noHighlights => '无高亮标记';
  @override
  String get noHighlightsHint => '长按选中文字，轻点「高亮标记」。划过的句子会同时出现在便签里。';
  @override
  String get notDownloaded => '未下载';
  @override
  String get downloading => '下载中…';
  @override
  String get download => '下载';
  @override
  String get inUse => '使用中';
  @override
  String get builtIn => '系统内置';
  @override
  String get downloaded => '已下载';
  @override
  String get volumeKeys => '音量键翻页';
  @override
  String get volumeKeysHint => '下键下一页，上键上一页';
  @override
  String get quickHighlight => '选中即高亮';
  @override
  String get quickHighlightHint => '松手就划线并存进书摘；划错了点「删除」，书摘一起撤掉';
  @override
  String get font => '字体';
  @override
  String get customize => '自定义';
  @override
  String get customTheme => '自定义主题';
  @override
  String get themePreviewText => '任何形态的社会均是幸福之源，而政府即使处于最佳的状态亦只是必要之恶。';
  @override
  String get textGroup => '文本';
  @override
  String get boldText => '粗体文本';
  @override
  String get layoutGroup => '布局';
  @override
  String get lineSpacing => '行间距';
  @override
  String get letterSpacing => '字符间距';
  @override
  String get margins => '页边空白';
  @override
  String get justify => '两端对齐';
  @override
  String get resetTheme => '还原主题';
  @override
  String searchError(Object? error) => '搜索出错：${error}';
  @override
  String notFoundQuery(String query) => '没有找到「${query}」';
  @override
  String get enterKeyword => '输入关键词后按回车';
  @override
  String get turnCurl => '仿真';
  @override
  String get turnSlide => '平滑';
  @override
  String get turnFade => '淡入淡出';
  @override
  String get turnScroll => '上下滚动';
  @override
  String get turnTapScroll => '点击上下';
  @override
  String get turnCurlHint => '书页卷起，跟着手指走';
  @override
  String get turnSlideHint => '左右滑动，松手平滑停到位';
  @override
  String get turnFadeHint => '轻点或轻扫，页面快速淡出淡入';
  @override
  String get turnScrollHint => '连续往下读，章末继续下拉接下一章';
  @override
  String get turnTapScrollHint => '点下半屏翻到下一屏，点上半屏回上一屏';
  @override
  String pageTurnMode(String mode) => '翻页方式：${mode}';
  @override
  String pageTurnModeTapNext(String mode) => '翻页方式：${mode}（点按换下一种）';
  @override
  String get guideOff => '关闭';
  @override
  String get guideHigh => '高';
  @override
  String get guideMid => '中';
  @override
  String get guideLow => '低';
  @override
  String get guideNone => '无';
  @override
  String get themeOriginal => '原始';
  @override
  String get themeQuiet => '安静';
  @override
  String get themePaper => '纸张';
  @override
  String get themeBold => '粗体';
  @override
  String get themeCalm => '平静';
  @override
  String get themeNight => '夜间';
  @override
  String get fontSystemSerif => '系统宋体';
  @override
  String get fontSystemSans => '系统黑体';
  @override
  String get fontLxgwWenkai => '霞鹜文楷';
  @override
  String get fontLxgwNeoZhisong => '霞鹜新致宋';
  @override
  String get fontZhuqueFangsong => '朱雀仿宋';
  @override
  String get fontLxgwNeoXihei => '霞鹜新晰黑';
  @override
  String get fontSystemSerifSub => '系统默认衬线';
  @override
  String get fontSystemSansSub => '系统默认无衬线';
  @override
  String get fontLxgwWenkaiSub => '楷意、柔和';
  @override
  String get fontLxgwNeoZhisongSub => '柔和宋体';
  @override
  String get fontZhuqueFangsongSub => '舒缓仿宋';
  @override
  String get fontLxgwNeoXiheiSub => '圆润无衬线';
  @override
  String approxMb(String mb) => '约 ${mb} MB';
  @override
  String fontDownloadFailed(String name, Object error) => '下载「${name}」失败：${error}';
  @override
  String get sampleBig => '大';
  @override
  String get sampleSmall => '小';
  @override
  String get removedFromBook => '已从书里去掉';
  @override
  String todayAt(String time) => '今天 ${time}';
  @override
  String dateYmd(int y, int m, int d) => '${y}年${m}月${d}日';
  @override
  String webViewTooOld(int current, int min) => '系统 WebView 版本过低（当前 Chrome ${current}，需要 ${min} 以上），书可能打不开。请到应用商店更新「Android System WebView」。';
  @override
  String get unknownAuthor => '佚名';
  @override
  String get unread => '未读';
  @override
  String get finished => '已读完';
  @override
  String updatedAt(String time) => '${time} 更新';
  @override
  String get noDiagToCopy => '暂无可复制的诊断日志';
  @override
  String get diagCopied => '已复制全部诊断日志';
  @override
  String get errCopyDiag => '复制诊断日志';
  @override
  String get errSendReport => '发送错误报告';
  @override
  String sendReportFallback(String email) => '也可以点右上角「复制全部」，自己发到 ${email}。';
  @override
  String get diagCleared => '已清空诊断日志';
  @override
  String get errClearDiag => '清空诊断日志';
  @override
  String get copyAll => '复制全部';
  @override
  String get clear => '清空';
  @override
  String get confirmClear => '确认清空？';
  @override
  String get diagAllGood => '运行状态正常';
  @override
  String get diagEmptyHint => '目前没有诊断记录，后续出现报错或导入异常会自动原样记在这里。';
  @override
  String get diagAdbHint => '连接电脑可用 adb 拉取';
  @override
  String get sendReportTitle => '遇到问题？把诊断日志发给作者';
  @override
  String sendReportHint(String email) => '打开邮件 App 发到 ${email}，发送前可以看全部内容';
  @override
  String get preparing => '准备中…';
  @override
  String get sendToAuthor => '发给作者';
  @override
  String get levelError => '错误';
  @override
  String get levelWarning => '警告';
  @override
  String get levelInfo => '信息';
  @override
  String get hideStack => '收起堆栈';
  @override
  String get showStack => '查看堆栈';
  @override
  String get errReadVersion => '读取版本信息';
  @override
  String get checkUpdates => '检查更新';
  @override
  String get needGithub => '需要能访问 GitHub。';
  @override
  String get errSaveAutoCheck => '保存自动检查更新';
  @override
  String get readingVersion => '读取当前版本…';
  @override
  String currentVersion(String version) => '当前版本 ${version}';
  @override
  String get autoCheckUpdates => '自动检查更新';
  @override
  String get autoCheckHint => '打开书笺时，一天最多查一次 GitHub；连不上时改试第三方镜像';
  @override
  String get autoDownloadUpdates => '自动下载新版本';
  @override
  String get autoDownloadOff => '关闭';
  @override
  String get autoDownloadWifi => '仅 Wi-Fi';
  @override
  String get autoDownloadAlways => '任何网络';
  @override
  String get autoDownloadOffHint => '发现新版只提醒，由你自己点下载';
  @override
  String get autoDownloadWifiHint => '连着 Wi-Fi 时在后台下好再提醒你安装；用流量时只提醒，不下载';
  @override
  String get autoDownloadAlwaysHint => 'Wi-Fi 和移动网络都会自动下载；用移动网络会消耗流量，一个安装包约 40 MB';
  @override
  String get errSaveAutoDownload => '保存自动下载新版本';
  @override
  String updateReadyToast(String version) => '新版本 ${version} 已下载好';
  @override
  String updateRowDownloading(String version, int percent) => '正在后台下载 ${version} · ${percent}%';
  @override
  String updateRowPaused(String version, int percent) => '${version} 下载暂停在 ${percent}%，点这里继续';
  @override
  String updateRowReady(String version) => '${version} 已下载好，点这里安装';
  @override
  String get downloadKeepsGoing => '关掉这个面板也会继续下。离开书笺太久可能被系统暂停，回来会接着下。';
  @override
  String downloadPausedAt(String size) => '下载已暂停，已下 ${size}，可以接着下。用移动网络继续会消耗流量。';
  @override
  String get downloadInBackground => '后台下载';
  @override
  String get continueDownload => '继续下载';
  @override
  String get updateReadyVerified => '已下载好，大小和 sha256 都核对过。';
  @override
  String get updateReadySizeOnly => '已下载好。这次发布没有校验摘要，只核对了文件大小。';
  @override
  String get errDownloadUpdate => '下载新版本';
  @override
  String get errInstallUpdate => '安装新版本';
  @override
  String get updateNoDigest => '这次发布没有提供校验摘要，下载后只核对文件大小。';
  @override
  String get updateDigestHint => '下载后会核对大小和 sha256，对不上就不安装。';
  @override
  String get openingInstaller => '正在打开系统安装器…';
  @override
  String get installerHandedOff => '已交给系统安装器，按系统提示确认安装。安装后书笺会重新打开，书和便签都还在。';
  @override
  String get installPermissionHint => '系统需要你允许「书笺」安装应用：在刚打开的设置页里打开开关，回来再点「安装」。';
  @override
  String newVersionFound(String version) => '发现新版本 ${version}';
  @override
  String get noReleaseNotes => '（这次发布没有写更新说明）';
  @override
  String get later => '以后再说';
  @override
  String get downloadAndInstall => '下载并安装';
  @override
  String get opening => '打开中…';
  @override
  String get install => '安装';
  @override
  String upToDate(String version) => '已是最新版本 ${version}';
  @override
  String downloadedSize(String size) => '已下载 ${size}';
  @override
  String downloadedOf(String done, String total) => '已下载 ${done} / ${total}';
  @override
  String currentShort(String version) => '当前 ${version}';
  @override
  String packageSize(String size) => '安装包 ${size}';
  @override
  String get importUnsupported => '这个格式暂不支持';
  @override
  String get importDrm => '这本书有版权加密，打不开';
  @override
  String get importDuplicate => '书库里已经有这本了';
  @override
  String get importUnreadable => '这个文件读不了';
  @override
  String get importDecodeFailed => '这个 TXT 的编码认不出来';
  @override
  String get importStorageFailed => '导入失败（复制或写库出错）';
  @override
  String get ok => '确定';
  @override
  String undoDeletedBooks(int count) => '已删除 ${count} 本书';
  @override
  String get undoDeletedHighlight => '已删除这条划线和书摘';
  @override
  String undoDeletedNotes(int count) => '已删除 ${count} 条便签';
  @override
  String get untitledNote => '新便签';
  @override
  String get reportBodyHint => '（完整日志在附件里。可以在这里补一句：当时在做什么、看到了什么。）';
  @override
  String get reportChooserTitle => '用哪个 App 发送错误报告';
  @override
  String get shareNote => '分享便签';
  @override
  String get shareAsText => '以文字形式分享';
  @override
  String get shareAsImage => '以图片形式分享';
  @override
  String get shareAsImageHint => '先预览，可选浅色或深色';
  @override
  String get shareAsWord => '以 Word 文档分享';
  @override
  String get shareAsLink => '以链接形式分享';
  @override
  String get shareAsLinkUnavailable => '书笺只在本机保存、不上传任何内容，所以没有链接可分享';
  @override
  String get shareImage => '分享图片';
  @override
  String get shareCardFooter => '记于书笺';
  @override
  String get attachAdd => '添加';
  @override
  String get attachAlbum => '相册';
  @override
  String get attachCamera => '拍摄';
  @override
  String get attachDoodle => '涂鸦';
  @override
  String get attachTable => '表格';
  @override
  String get attachFile => '文件';
  @override
  String get attachScan => '扫描文档';
  @override
  String get attachExtractText => '提取文字';
  @override
  String get attachImageLabel => '[图片]';
  @override
  String get attachDoodleLabel => '[涂鸦]';
  @override
  String get attachTableLabel => '[表格]';
  @override
  String attachFileLabel(String name) => '[文件：${name}]';
  @override
  String get attachMissing => '附件找不到了';
  @override
  String get tableEditHint => '点格子直接写；长按行号或列号删掉那一行、那一列';
  @override
  String get tableAddRow => '加一行';
  @override
  String get tableAddCol => '加一列';
  @override
  String get doodleClear => '清空';
  @override
  String get doodleEraser => '橡皮';
  @override
  String get errAddAttachment => '添加附件';
  @override
  String get errOpenAttachment => '打开附件';
  @override
  String get attachRemove => '从便签里移除';
  @override
  String get attachEdit => '编辑';
  @override
  String get attachOpenWith => '用其他应用打开';
  @override
  String get attachViewLarge => '查看大图';
  @override
  String get extractingText => '正在识别文字…';
  @override
  String get noTextFound => '这张图里没有认出文字';
  @override
  String textExtracted(int count) => '已识别 ${count} 个字，插在光标处';
  @override
  String get extractFromWhere => '从哪张图里提取文字？';
  @override
  String get attachGeneric => '[附件]';
  @override
  String get visionNoticeTitle => '扫描和识字会联网发用量统计';
  @override
  String get visionNoticeBody => '这两项用的是 Google ML Kit。图片和认出的文字只在手机上处理，不会发出去；但 ML Kit 会向 Google 发送用量统计：手机型号、系统版本、书笺版本、一个安装标识、耗时、图片尺寸、出错码。Google 没有提供关闭办法。扫描文档还需要手机有 Google Play 服务。\n\n书笺的其他功能不受影响，也不会因此联网。';
  @override
  String get visionNoticeContinue => '知道了，继续';
  @override
  String undoMergedHighlights(int count) => '已把 ${count} 条划线并成一条';
  @override
  String get readerSelEdgeHint => '松手翻到下一页，接着选';
  @override
  String get saveToAlbum => '存到相册';
  @override
  String savedToAlbum(String where) => '已存到相册：${where}';
  @override
  String fontSizeIgnoredRule(String rule) => '这本书自己把正文字号写死了，调字号对它不起作用（不是书笺出错，换个版本的书文件即可）。书里的样式：${rule}';
  @override
  String get fontSizeIgnoredUnknown => '这本书的正文没有跟着字号设置变大变小，书里没查到具体是哪条样式，详情已记入诊断。';
  @override
  String get fullscreenReading => '全屏阅读';
  @override
  String get fullscreenReadingHint => '隐藏顶部状态栏，在页脚显示时间与电量';
  @override
  String get importLocalFont => '导入本地字体';
  @override
  String get importLocalFontHint => '支持 .ttf、.otf、.woff2';
  @override
  String get localFontTag => '本地字体';
  @override
  String fontImportFailed(Object err) => '导入字体失败：${err}';
  @override
  String fontImported(String name) => '已导入字体「${name}」';
  @override
  String get confirmDeleteFont => '确认删除';
  @override
  String get useLocalFontInstead => '改用本地字体';
}

class L10nEn extends L10n {
  const L10nEn();
  @override
  String get code => 'en';
  @override
  String get settings => 'Settings';
  @override
  String get errSwitchAppearance => 'Switch appearance';
  @override
  String get aboutShujian => 'About Shujian';
  @override
  String get copyright => '© 2026 小郭奉孝 · MIT License';
  @override
  String get diagnostics => 'Diagnostics';
  @override
  String diagNewErrors(int count) => '${count} new ${count == 1 ? 'error' : 'errors'}';
  @override
  String get diagSubtitle => 'Background checks and error log';
  @override
  String get appearance => 'Appearance';
  @override
  String get tabHome => 'Home';
  @override
  String get tabLibrary => 'Library';
  @override
  String get tabNotes => 'Notes';
  @override
  String updateAvailable(String version) => 'Shujian ${version} is available';
  @override
  String get view => 'View';
  @override
  String get errExternalImport => 'Import from another app';
  @override
  String get hintExternalImport => 'Something went wrong receiving a file from another app.';
  @override
  String get errOpenBook => 'Open book';
  @override
  String get emptyShelfTitle => 'Your shelf is empty';
  @override
  String get emptyShelfSubtitle => 'Import EPUB, PDF or TXT e-books from your phone. Every highlight becomes a note.';
  @override
  String get importBooks => 'Import books';
  @override
  String get recentlyRead => 'Recently read';
  @override
  String bookCount(int count) => '${count} ${count == 1 ? 'book' : 'books'}';
  @override
  String get more => 'More';
  @override
  String get importBookTitle => 'Import books';
  @override
  String get search => 'Search';
  @override
  String get continueReading => 'Continue reading';
  @override
  String get startReading => 'Start reading';
  @override
  String readPercent(int percent) => '${percent}% read';
  @override
  String get notStarted => 'Not started';
  @override
  String get loadLibraryFailed => 'Couldn\'t load your library';
  @override
  String get retry => 'Retry';
  @override
  String get errOpenNote => 'Open note';
  @override
  String get back => 'Back';
  @override
  String get searchEmptyTitle => 'Find a book, or a thought';
  @override
  String get searchEmptySubtitle => 'Search titles, authors, notes and highlighted passages';
  @override
  String get searchFailed => 'Search failed';
  @override
  String get noResults => 'No results';
  @override
  String noResultsFor(String query) => 'Nothing found for “${query}”';
  @override
  String booksSection(int count) => 'Books · ${count}';
  @override
  String notesSection(int count) => 'Notes · ${count}';
  @override
  String get searchHint => 'Search titles, authors, notes, highlights';
  @override
  String failedTo(String source) => '${source} failed';
  @override
  String get gotIt => 'Got it';
  @override
  String get nameEmpty => 'Name can\'t be empty';
  @override
  String get cancel => 'Cancel';
  @override
  String get saving => 'Saving…';
  @override
  String get hasNote => 'Has note';
  @override
  String get originalText => 'Original';
  @override
  String get bookDeleted => 'Book deleted';
  @override
  String get pickFromFiles => 'Choose from phone files';
  @override
  String get pickFromFilesHint => 'EPUB, PDF and TXT; select several at once';
  @override
  String get importFromWechat => 'From WeChat / QQ';
  @override
  String get importFromWechatSteps => 'Open the book file in WeChat → “···” at the top right → “Open with other app” → choose “Shujian”';
  @override
  String get importFromCloud => 'From Google Drive / cloud storage';
  @override
  String get importFromCloudSteps => 'Pick the file in your cloud app → “Open with” or “Share” → choose “Shujian”';
  @override
  String get errPickFiles => 'Choose files';
  @override
  String get hintPickFiles => 'Couldn\'t open the system file picker.';
  @override
  String importedCount(int count) => 'Imported ${count} ${count == 1 ? 'book' : 'books'}';
  @override
  String get importing => 'Importing books';
  @override
  String get importResult => 'Import results';
  @override
  String progressDone(int done, int total) => '${done} / ${total} done';
  @override
  String importSummary(int ok, int failed) => '${ok} imported · ${failed} failed';
  @override
  String importInterrupted(Object? error) => 'Import stopped: ${error}';
  @override
  String get externalFileFailed => 'Couldn\'t read the shared file';
  @override
  String get done => 'Done';
  @override
  String get logoLabel => 'Shujian logo';
  @override
  String undoFailedWith(Object error) => 'Undo failed: ${error}';
  @override
  String get undoFailed => 'Undo failed';
  @override
  String get followSystem => 'System';
  @override
  String get themeLight => 'Light';
  @override
  String get themeDark => 'Dark';
  @override
  String get language => 'Language';
  @override
  String get errSwitchLanguage => 'Switch language';
  @override
  String get appName => 'Shujian';
  @override
  String get startFailed => 'Shujian couldn\'t start';
  @override
  String get startFailedHint => 'Here is the original error. Send a screenshot to the developer:';
  @override
  String get all => 'All';
  @override
  String movedTo(String name) => 'Moved to ${name}';
  @override
  String get undo => 'Undo';
  @override
  String get errMoveBooks => 'Move books';
  @override
  String get newShelf => 'New shelf';
  @override
  String get shelfNameHintExample => 'Shelf name, e.g. “Go”';
  @override
  String get createAndMove => 'Create and move';
  @override
  String get shelfNameHint => 'Shelf name';
  @override
  String get create => 'Create';
  @override
  String shelfCreated(String name) => 'Created shelf “${name}”';
  @override
  String get errDeleteBooks => 'Delete books';
  @override
  String get select => 'Select';
  @override
  String get viewGrid => 'Grid';
  @override
  String get viewAccordion => 'Accordion';
  @override
  String get sortBy => 'Sort by';
  @override
  String get sortRecent => 'Recently read';
  @override
  String get sortTitle => 'Title';
  @override
  String get sortAuthor => 'Author';
  @override
  String get sortManual => 'Manual';
  @override
  String get shelves => 'Shelves';
  @override
  String get edit => 'Edit';
  @override
  String get newShelfEllipsis => 'New shelf…';
  @override
  String get moveToShelfEllipsis => 'Move to shelf…';
  @override
  String get markFinished => 'Mark as finished';
  @override
  String get markedFinished => 'Marked as finished';
  @override
  String get errMarkFinished => 'Mark as finished';
  @override
  String get editTitleAuthorEllipsis => 'Edit title and author…';
  @override
  String get deleteBookHint => 'Highlights are kept, and you can undo';
  @override
  String get delete => 'Delete';
  @override
  String get moveToShelf => 'Move to shelf';
  @override
  String get newItem => 'New';
  @override
  String shelfNamed(String name) => 'Shelf “${name}”';
  @override
  String get deleteShelfHint => 'Deleting a shelf keeps its books; they go back to the “Default” shelf.';
  @override
  String get renameShelf => 'Rename shelf';
  @override
  String get newShelfNameHint => 'New shelf name';
  @override
  String get save => 'Save';
  @override
  String get rename => 'Rename';
  @override
  String get deleteShelf => 'Delete shelf';
  @override
  String get confirmDelete => 'Delete?';
  @override
  String shelfDeleted(String name) => 'Deleted shelf “${name}”';
  @override
  String get noBooksYet => 'No books yet';
  @override
  String get shelfEmpty => 'This shelf is empty';
  @override
  String get noBooksHint => 'Tap the button at the top right to import e-books';
  @override
  String get shelfEmptyHint => 'Long-press covers on another shelf to move them here';
  @override
  String selectedBooks(int count) => '${count} selected';
  @override
  String get selectBooks => 'Select books';
  @override
  String get selectAll => 'Select all';
  @override
  String get switchToGrid => 'Switch to grid view';
  @override
  String get switchToAccordion => 'Switch to accordion view';
  @override
  String tapShelfToMove(int count) => 'Tap a shelf to move them (${count} selected)';
  @override
  String get selectBooksFirst => 'Select the books to organize first';
  @override
  String get plusNewShelf => '＋ New shelf';
  @override
  String get titleEmpty => 'Title can\'t be empty';
  @override
  String get editTitleAuthor => 'Edit title and author';
  @override
  String get authorBlankHint => 'Leave blank for “Unknown”';
  @override
  String get newNotebook => 'New notebook';
  @override
  String notebookCreated(String name) => 'Created notebook “${name}”';
  @override
  String get newNote => 'New note';
  @override
  String copiedItems(int count) => 'Copied ${count} ${count == 1 ? 'item' : 'items'}';
  @override
  String get errMoveNotes => 'Move notes';
  @override
  String get excerptCantMoveLong => 'Highlight notes belong to their book\'s notebook and can\'t be moved';
  @override
  String get errDeleteNotes => 'Delete notes';
  @override
  String get viewCards => 'Cards';
  @override
  String get viewList => 'List';
  @override
  String get groupByNotebook => 'Group by notebook';
  @override
  String get unpin => 'Unpin';
  @override
  String get pin => 'Pin';
  @override
  String get errPinNote => 'Pin note';
  @override
  String get copyFullText => 'Copy full text';
  @override
  String get copiedFullText => 'Copied';
  @override
  String get moveToNotebook => 'Move to notebook';
  @override
  String get excerptCantMove => 'Highlight notes belong to their book and can\'t be moved';
  @override
  String get deleteUndoable => 'You can undo this';
  @override
  String get loadNotesFailed => 'Couldn\'t load notes';
  @override
  String get notesEmptyTitle => 'Nothing here yet';
  @override
  String get notesEmptySubtitle => 'Tap “＋” at the bottom right to jot a thought, or highlight while reading';
  @override
  String get noNotebooks => 'No notebooks yet';
  @override
  String get noNotebooksHint => 'Create a notebook, or highlight in a book to get one for it automatically';
  @override
  String get viewLabel => 'View';
  @override
  String get viewCardsShort => 'Cards';
  @override
  String get viewListShort => 'List';
  @override
  String get category => 'Category';
  @override
  String get stickyNotes => 'Notes';
  @override
  String get excerpts => 'Highlights';
  @override
  String get notebooks => 'Notebooks';
  @override
  String get notesTagline => 'Jot down your thoughts; highlights are filed automatically';
  @override
  String get deleted => 'Deleted';
  @override
  String get notebookEmpty => 'This notebook is empty';
  @override
  String get notebookNameHint => 'Notebook name';
  @override
  String get notebookDescHint => 'Describe your notebook, e.g. little joys, stray ideas…';
  @override
  String get chooseNotebook => 'Choose notebook';
  @override
  String selectedItems(int count) => '${count} selected';
  @override
  String get deselectAll => 'Deselect all';
  @override
  String get move => 'Move';
  @override
  String bookTitleQuoted(String title) => '“${title}”';
  @override
  String quoted(String text) => '“${text}”';
  @override
  String get deleteNotebook => 'Delete notebook';
  @override
  String get editNotebook => 'Edit notebook';
  @override
  String notebookNamed(String name) => 'Notebook “${name}”';
  @override
  String notebookDeleted(String name) => 'Deleted notebook “${name}”';
  @override
  String get sortDefault => 'Default order';
  @override
  String get sortUpdated => 'Recently updated';
  @override
  String get sortName => 'Name';
  @override
  String get sortCount => 'Count';
  @override
  String allCount(int count) => 'All ${count}';
  @override
  String get sort => 'Sort';
  @override
  String get loadNotebooksFailed => 'Couldn\'t load notebooks';
  @override
  String get notebooksEmptyHint => 'Make a notebook for each topic; every book also gets its own highlight notebook';
  @override
  String get noContent => 'Empty';
  @override
  String get addNote => 'Add note';
  @override
  String get bookGoneCantRead => 'The book was deleted, so it can’t be opened';
  @override
  String get showAllExcerpts => 'Show all highlights';
  @override
  String get onlyExcerptsWithNotes => 'Only highlights with notes';
  @override
  String get deleteNotebookHint => 'Deleting a notebook keeps its notes';
  @override
  String itemCount(int count) => '${count} ${count == 1 ? 'item' : 'items'}';
  @override
  String get bookDeletedExcerptsKept => 'Book deleted · highlights kept';
  @override
  String get notebookStillEmpty => 'This notebook is still empty';
  @override
  String get noExcerptsWithNotes => 'No highlights with notes yet';
  @override
  String get bookNoExcerpts => 'No highlights from this book yet';
  @override
  String get addFirstNoteHint => 'Tap “Add note” below to write your first thought';
  @override
  String get excerptNotesHint => 'Open any highlight and write a note; it will show up here';
  @override
  String get highlightHint => 'Select a sentence you like while reading; highlights collect here';
  @override
  String get formatted => 'Formatted';
  @override
  String get errOpenSource => 'Open original passage';
  @override
  String get unknownBook => 'Unknown book';
  @override
  String autoSaveFailed(Object? error) => 'Auto-save failed: ${error}';
  @override
  String get noteGone => 'This note no longer exists';
  @override
  String get noteGoneHint => 'It may have been deleted';
  @override
  String timeAndChars(String time, int count) => '${time}  ·  ${count} ${count == 1 ? 'char' : 'chars'}';
  @override
  String get titleHint => 'Title';
  @override
  String get excerptNoteHint => 'Write a note about this passage…';
  @override
  String get noteHint => 'Write something…';
  @override
  String timeAndCharsBar(String time, int count) => '${time}  |  ${count} ${count == 1 ? 'char' : 'chars'}  |';
  @override
  String get undoEdit => 'Undo';
  @override
  String get redo => 'Redo';
  @override
  String get bold => 'Bold';
  @override
  String get underline => 'Underline';
  @override
  String get textColor => 'Text color';
  @override
  String get autoFormat => 'Auto format';
  @override
  String get defaultColor => 'Default color';
  @override
  String get defaultColorShort => 'A';
  @override
  String get defaultName => 'Default';
  @override
  String get close => 'Close';
  @override
  String get menu => 'Menu';
  @override
  String get lineGuideSettings => 'Line guide settings';
  @override
  String get dimBackground => 'Dim background';
  @override
  String get turnOffLineGuide => 'Turn off line guide';
  @override
  String tocWithPercent(int percent) => 'Contents · ${percent}%';
  @override
  String get bookmarksAndHighlights => 'Bookmarks & highlights';
  @override
  String get searchInBook => 'Search in book';
  @override
  String get themesAndSettings => 'Themes & settings';
  @override
  String get sizeGlyph => 'Aa';
  @override
  String get lineGuideOnTapOff => 'Line guide: on (tap to turn off)';
  @override
  String get lineGuide => 'Line guide';
  @override
  String get removeBookmark => 'Remove bookmark';
  @override
  String get addBookmark => 'Add bookmark';
  @override
  String get highlight => 'Highlight';
  @override
  String get addNoteToHighlight => 'Add note';
  @override
  String get copy => 'Copy';
  @override
  String get removeHighlightAndNote => 'Delete highlight and note';
  @override
  String get removeHighlightOnly => 'Remove highlight only';
  @override
  String get confirmRemove => 'Remove';
  @override
  String get viewNote => 'View note';
  @override
  String get remove => 'Remove';
  @override
  String get pageIsImage => 'This page is an image; there\'s no text to highlight';
  @override
  String engineError(Object? stage, Object? message) => 'Reading engine [${stage}]: ${message}';
  @override
  String saveProgressFailed(Object error) => 'Couldn\'t save reading progress: ${error}';
  @override
  String loadNotesFailedWith(Object error) => 'Couldn\'t load notes: ${error}';
  @override
  String highlightFailed(Object error) => 'Highlight failed: ${error}';
  @override
  String recolorFailed(Object error) => 'Couldn\'t change the color: ${error}';
  @override
  String get highlightRemovedNoteKept => 'Highlight removed; the note is still in Notes';
  @override
  String deleteFailed(Object error) => 'Delete failed: ${error}';
  @override
  String get copied => 'Copied';
  @override
  String get bookmarkRemoved => 'Bookmark removed';
  @override
  String get bookmarkAdded => 'Bookmark added';
  @override
  String bookmarkFailed(Object error) => 'Bookmark failed: ${error}';
  @override
  String saveStyleFailed(Object error) => 'Couldn\'t save layout settings: ${error}';
  @override
  String get searchUnsupportedFixed => 'Search isn\'t available for image-based books (PDF, comics) yet';
  @override
  String get lastPageOfChapter => 'Last page of chapter';
  @override
  String pagesLeftInChapter(int count) => '${count} ${count == 1 ? 'page' : 'pages'} left in chapter';
  @override
  String saveFailed(Object error) => 'Save failed: ${error}';
  @override
  String get note => 'Note';
  @override
  String get addNoteHint => 'Add a note…';
  @override
  String get noToc => 'No contents';
  @override
  String get noTocHint => 'This book has no table of contents. Use “Search in book” in the menu to find things.';
  @override
  String get noBookmarks => 'No bookmarks';
  @override
  String get noBookmarksHint => 'On the page you want, tap once, tap the menu button at the bottom right, then tap the bookmark button.';
  @override
  String deleteBookmarkFailed(Object error) => 'Couldn\'t delete the bookmark: ${error}';
  @override
  String get bookmark => 'Bookmark';
  @override
  String get noHighlights => 'No highlights';
  @override
  String get noHighlightsHint => 'Long-press to select text, then tap “Highlight”. Highlighted sentences also appear in Notes.';
  @override
  String get notDownloaded => 'Not downloaded';
  @override
  String get downloading => 'Downloading…';
  @override
  String get download => 'Download';
  @override
  String get inUse => 'In use';
  @override
  String get builtIn => 'Built in';
  @override
  String get downloaded => 'Downloaded';
  @override
  String get volumeKeys => 'Turn pages with volume keys';
  @override
  String get volumeKeysHint => 'Down for next page, up for previous';
  @override
  String get quickHighlight => 'Highlight on select';
  @override
  String get quickHighlightHint => 'Lifting your finger highlights and saves it; tap “Delete” to undo both';
  @override
  String get font => 'Font';
  @override
  String get customize => 'Customize';
  @override
  String get customTheme => 'Custom theme';
  @override
  String get themePreviewText => 'Society in every state is a blessing, but government even in its best state is but a necessary evil.';
  @override
  String get textGroup => 'Text';
  @override
  String get boldText => 'Bold text';
  @override
  String get layoutGroup => 'Layout';
  @override
  String get lineSpacing => 'Line spacing';
  @override
  String get letterSpacing => 'Character spacing';
  @override
  String get margins => 'Margins';
  @override
  String get justify => 'Justify';
  @override
  String get resetTheme => 'Reset theme';
  @override
  String searchError(Object? error) => 'Search error: ${error}';
  @override
  String notFoundQuery(String query) => 'No matches for “${query}”';
  @override
  String get enterKeyword => 'Type a keyword and press Enter';
  @override
  String get turnCurl => 'Curl';
  @override
  String get turnSlide => 'Slide';
  @override
  String get turnFade => 'Fade';
  @override
  String get turnScroll => 'Scroll';
  @override
  String get turnTapScroll => 'Tap to scroll';
  @override
  String get turnCurlHint => 'The page curls and follows your finger';
  @override
  String get turnSlideHint => 'Swipe sideways; it settles smoothly when you let go';
  @override
  String get turnFadeHint => 'Tap or swipe; pages fade quickly in and out';
  @override
  String get turnScrollHint => 'Read continuously; pull past the chapter end for the next one';
  @override
  String get turnTapScrollHint => 'Tap the bottom half for the next screen, the top half to go back';
  @override
  String pageTurnMode(String mode) => 'Page turn: ${mode}';
  @override
  String pageTurnModeTapNext(String mode) => 'Page turn: ${mode} (tap for the next)';
  @override
  String get guideOff => 'Off';
  @override
  String get guideHigh => 'High';
  @override
  String get guideMid => 'Medium';
  @override
  String get guideLow => 'Low';
  @override
  String get guideNone => 'None';
  @override
  String get themeOriginal => 'Original';
  @override
  String get themeQuiet => 'Quiet';
  @override
  String get themePaper => 'Paper';
  @override
  String get themeBold => 'Bold';
  @override
  String get themeCalm => 'Calm';
  @override
  String get themeNight => 'Night';
  @override
  String get fontSystemSerif => 'System Serif';
  @override
  String get fontSystemSans => 'System Sans';
  @override
  String get fontLxgwWenkai => 'LXGW WenKai';
  @override
  String get fontLxgwNeoZhisong => 'LXGW Neo ZhiSong';
  @override
  String get fontZhuqueFangsong => 'Zhuque Fangsong';
  @override
  String get fontLxgwNeoXihei => 'LXGW Neo XiHei';
  @override
  String get fontSystemSerifSub => 'System default serif';
  @override
  String get fontSystemSansSub => 'System default sans-serif';
  @override
  String get fontLxgwWenkaiSub => 'Brush-like, gentle';
  @override
  String get fontLxgwNeoZhisongSub => 'Soft serif';
  @override
  String get fontZhuqueFangsongSub => 'Relaxed Fangsong';
  @override
  String get fontLxgwNeoXiheiSub => 'Rounded sans-serif';
  @override
  String approxMb(String mb) => 'About ${mb} MB';
  @override
  String fontDownloadFailed(String name, Object error) => 'Couldn\'t download “${name}”: ${error}';
  @override
  String get sampleBig => 'A';
  @override
  String get sampleSmall => 'a';
  @override
  String get removedFromBook => 'removed from book';
  @override
  String todayAt(String time) => 'Today ${time}';
  @override
  String dateYmd(int y, int m, int d) => '${m}/${d}/${y}';
  @override
  String webViewTooOld(int current, int min) => 'The system WebView is too old (Chrome ${current}; ${min} or newer is needed), so books may not open. Please update “Android System WebView” in your app store.';
  @override
  String get unknownAuthor => 'Unknown author';
  @override
  String get unread => 'Unread';
  @override
  String get finished => 'Finished';
  @override
  String updatedAt(String time) => 'Updated ${time}';
  @override
  String get noDiagToCopy => 'No diagnostic log to copy';
  @override
  String get diagCopied => 'Copied the whole diagnostic log';
  @override
  String get errCopyDiag => 'Copy diagnostic log';
  @override
  String get errSendReport => 'Send error report';
  @override
  String sendReportFallback(String email) => 'You can also tap “Copy all” at the top right and send it to ${email} yourself.';
  @override
  String get diagCleared => 'Diagnostic log cleared';
  @override
  String get errClearDiag => 'Clear diagnostic log';
  @override
  String get copyAll => 'Copy all';
  @override
  String get clear => 'Clear';
  @override
  String get confirmClear => 'Clear?';
  @override
  String get diagAllGood => 'Everything is running fine';
  @override
  String get diagEmptyHint => 'No diagnostic records yet. Errors and import problems will be recorded here as they happen.';
  @override
  String get diagAdbHint => 'Can be pulled with adb from a computer';
  @override
  String get sendReportTitle => 'Having trouble? Send the diagnostic log to the author';
  @override
  String sendReportHint(String email) => 'Opens your mail app to send to ${email}; you can review everything before sending';
  @override
  String get preparing => 'Preparing…';
  @override
  String get sendToAuthor => 'Send to author';
  @override
  String get levelError => 'Error';
  @override
  String get levelWarning => 'Warning';
  @override
  String get levelInfo => 'Info';
  @override
  String get hideStack => 'Hide stack trace';
  @override
  String get showStack => 'Show stack trace';
  @override
  String get errReadVersion => 'Read version info';
  @override
  String get checkUpdates => 'Check for updates';
  @override
  String get needGithub => 'GitHub must be reachable.';
  @override
  String get errSaveAutoCheck => 'Save auto-update setting';
  @override
  String get readingVersion => 'Reading current version…';
  @override
  String currentVersion(String version) => 'Current version ${version}';
  @override
  String get autoCheckUpdates => 'Check for updates automatically';
  @override
  String get autoCheckHint => 'When Shujian opens, checks GitHub at most once a day; tries third-party mirrors if GitHub is unreachable';
  @override
  String get autoDownloadUpdates => 'Auto-download new versions';
  @override
  String get autoDownloadOff => 'Off';
  @override
  String get autoDownloadWifi => 'Wi-Fi only';
  @override
  String get autoDownloadAlways => 'Any network';
  @override
  String get autoDownloadOffHint => 'Only notifies you about new versions; you start the download yourself';
  @override
  String get autoDownloadWifiHint => 'On Wi-Fi, downloads in the background, then reminds you to install; on mobile data it only notifies you';
  @override
  String get autoDownloadAlwaysHint => 'Downloads on both Wi-Fi and mobile data; on mobile data each package uses about 40 MB';
  @override
  String get errSaveAutoDownload => 'Save auto-download setting';
  @override
  String updateReadyToast(String version) => 'Version ${version} is ready to install';
  @override
  String updateRowDownloading(String version, int percent) => 'Downloading ${version} in background · ${percent}%';
  @override
  String updateRowPaused(String version, int percent) => '${version} paused at ${percent}%; tap to continue';
  @override
  String updateRowReady(String version) => '${version} is downloaded; tap to install';
  @override
  String get downloadKeepsGoing => 'It keeps going after you close this panel. Android may pause it while you\'re away from Shujian; it picks up when you return.';
  @override
  String downloadPausedAt(String size) => 'Paused at ${size}; you can continue from here. Continuing on mobile data uses your allowance.';
  @override
  String get downloadInBackground => 'Hide';
  @override
  String get continueDownload => 'Continue';
  @override
  String get updateReadyVerified => 'Downloaded; size and sha256 verified.';
  @override
  String get updateReadySizeOnly => 'Downloaded. This release has no checksum, so only the file size was verified.';
  @override
  String get errDownloadUpdate => 'Download new version';
  @override
  String get errInstallUpdate => 'Install new version';
  @override
  String get updateNoDigest => 'This release has no checksum, so only the file size will be verified.';
  @override
  String get updateDigestHint => 'Size and sha256 are verified after download; it won’t install if they don’t match.';
  @override
  String get openingInstaller => 'Opening the system installer…';
  @override
  String get installerHandedOff => 'Handed to the system installer; follow its prompts. Shujian reopens afterwards, with your books and notes intact.';
  @override
  String get installPermissionHint => 'Android needs your permission for Shujian to install apps: turn on the switch in the settings page that just opened, then come back and tap “Install”.';
  @override
  String newVersionFound(String version) => 'New version ${version}';
  @override
  String get noReleaseNotes => '(No release notes this time)';
  @override
  String get later => 'Later';
  @override
  String get downloadAndInstall => 'Download and install';
  @override
  String get opening => 'Opening…';
  @override
  String get install => 'Install';
  @override
  String upToDate(String version) => 'You\'re up to date ${version}';
  @override
  String downloadedSize(String size) => 'Downloaded ${size}';
  @override
  String downloadedOf(String done, String total) => 'Downloaded ${done} / ${total}';
  @override
  String currentShort(String version) => 'Current ${version}';
  @override
  String packageSize(String size) => 'Package ${size}';
  @override
  String get importUnsupported => 'This format isn\'t supported yet';
  @override
  String get importDrm => 'This book is DRM-protected and can\'t be opened';
  @override
  String get importDuplicate => 'This book is already in your library';
  @override
  String get importUnreadable => 'This file can\'t be read';
  @override
  String get importDecodeFailed => 'Couldn\'t detect this TXT file\'s encoding';
  @override
  String get importStorageFailed => 'Import failed (copying or saving went wrong)';
  @override
  String get ok => 'OK';
  @override
  String undoDeletedBooks(int count) => 'Deleted ${count} ${count == 1 ? 'book' : 'books'}';
  @override
  String get undoDeletedHighlight => 'Deleted this highlight and its note';
  @override
  String undoDeletedNotes(int count) => 'Deleted ${count} ${count == 1 ? 'note' : 'notes'}';
  @override
  String get untitledNote => 'Untitled note';
  @override
  String get reportBodyHint => '(The full log is attached. Feel free to add a line here: what you were doing and what you saw.)';
  @override
  String get reportChooserTitle => 'Send the error report with';
  @override
  String get shareNote => 'Share note';
  @override
  String get shareAsText => 'Share as text';
  @override
  String get shareAsImage => 'Share as image';
  @override
  String get shareAsImageHint => 'Preview first, in light or dark';
  @override
  String get shareAsWord => 'Share as Word document';
  @override
  String get shareAsLink => 'Share as link';
  @override
  String get shareAsLinkUnavailable => 'Shujian keeps everything on this device and uploads nothing, so there\'s no link to share';
  @override
  String get shareImage => 'Share image';
  @override
  String get shareCardFooter => 'Written in Shujian';
  @override
  String get attachAdd => 'Add';
  @override
  String get attachAlbum => 'Photos';
  @override
  String get attachCamera => 'Camera';
  @override
  String get attachDoodle => 'Doodle';
  @override
  String get attachTable => 'Table';
  @override
  String get attachFile => 'File';
  @override
  String get attachScan => 'Scan document';
  @override
  String get attachExtractText => 'Extract text';
  @override
  String get attachImageLabel => '[Image]';
  @override
  String get attachDoodleLabel => '[Doodle]';
  @override
  String get attachTableLabel => '[Table]';
  @override
  String attachFileLabel(String name) => '[File: ${name}]';
  @override
  String get attachMissing => 'Attachment not found';
  @override
  String get tableEditHint => 'Tap a cell to type; long-press a row or column number to delete it';
  @override
  String get tableAddRow => 'Add row';
  @override
  String get tableAddCol => 'Add column';
  @override
  String get doodleClear => 'Clear';
  @override
  String get doodleEraser => 'Eraser';
  @override
  String get errAddAttachment => 'Add attachment';
  @override
  String get errOpenAttachment => 'Open attachment';
  @override
  String get attachRemove => 'Remove from note';
  @override
  String get attachEdit => 'Edit';
  @override
  String get attachOpenWith => 'Open with another app';
  @override
  String get attachViewLarge => 'View full size';
  @override
  String get extractingText => 'Recognizing text…';
  @override
  String get noTextFound => 'No text was found in this image';
  @override
  String textExtracted(int count) => 'Inserted ${count} recognized ${count == 1 ? 'character' : 'characters'} at the cursor';
  @override
  String get extractFromWhere => 'Extract text from which image?';
  @override
  String get attachGeneric => '[Attachment]';
  @override
  String get visionNoticeTitle => 'Scanning and text recognition send usage metrics';
  @override
  String get visionNoticeBody => 'These two features use Google ML Kit. Images and recognized text are processed on your phone and never sent, but ML Kit sends usage metrics to Google: device model, OS version, app version, an installation identifier, latency, image size and error codes. Google offers no way to turn this off. Scanning also requires Google Play services.\n\nNothing else in Shujian is affected or goes online because of this.';
  @override
  String get visionNoticeContinue => 'Got it, continue';
  @override
  String undoMergedHighlights(int count) => 'Merged ${count} highlights into one';
  @override
  String get readerSelEdgeHint => 'Release to continue on the next page';
  @override
  String get saveToAlbum => 'Save to Photos';
  @override
  String savedToAlbum(String where) => 'Saved to Photos: ${where}';
  @override
  String fontSizeIgnoredRule(String rule) => 'This book fixes its own text size, so changing the font size has no effect (this isn\'t a Shujian bug; another copy of the book may work). The book\'s style: ${rule}';
  @override
  String get fontSizeIgnoredUnknown => 'This book\'s text doesn\'t follow the font size setting. The exact style in the book couldn\'t be found; details are in Diagnostics.';
  @override
  String get fullscreenReading => 'Fullscreen reading';
  @override
  String get fullscreenReadingHint => 'Hide the status bar and show time and battery at the bottom';
  @override
  String get importLocalFont => 'Import local font';
  @override
  String get importLocalFontHint => 'Supports .ttf, .otf, .woff2';
  @override
  String get localFontTag => 'Local font';
  @override
  String fontImportFailed(Object err) => 'Failed to import font: ${err}';
  @override
  String fontImported(String name) => 'Imported font "${name}"';
  @override
  String get confirmDeleteFont => 'Confirm delete';
  @override
  String get useLocalFontInstead => 'Import local font instead';
}

class L10nJa extends L10n {
  const L10nJa();
  @override
  String get code => 'ja';
  @override
  String get settings => '設定';
  @override
  String get errSwitchAppearance => '外観の切り替え';
  @override
  String get aboutShujian => '書箋について';
  @override
  String get copyright => '© 2026 小郭奉孝 · MIT ライセンス';
  @override
  String get diagnostics => '診断';
  @override
  String diagNewErrors(int count) => '新しいエラー ${count} 件';
  @override
  String get diagSubtitle => 'バックグラウンド検査とエラーログ';
  @override
  String get appearance => '外観';
  @override
  String get tabHome => 'ホーム';
  @override
  String get tabLibrary => 'ライブラリ';
  @override
  String get tabNotes => 'メモ';
  @override
  String updateAvailable(String version) => '書箋の新しいバージョン ${version} があります';
  @override
  String get view => '見る';
  @override
  String get errExternalImport => '外部からの取り込み';
  @override
  String get hintExternalImport => '他のアプリからファイルを受け取るときにエラーが発生しました。';
  @override
  String get errOpenBook => '本を開く';
  @override
  String get emptyShelfTitle => '本棚はまだ空です';
  @override
  String get emptyShelfSubtitle => '端末内の EPUB・PDF・TXT を取り込みましょう。線を引くとそのままメモになります。';
  @override
  String get importBooks => '本を取り込む';
  @override
  String get recentlyRead => '最近読んだ本';
  @override
  String bookCount(int count) => '${count} 冊';
  @override
  String get more => 'その他';
  @override
  String get importBookTitle => '本を取り込む';
  @override
  String get search => '検索';
  @override
  String get continueReading => '続きを読む';
  @override
  String get startReading => '読み始める';
  @override
  String readPercent(int percent) => '${percent}% 読了';
  @override
  String get notStarted => '未読';
  @override
  String get loadLibraryFailed => 'ライブラリを読み込めませんでした';
  @override
  String get retry => '再試行';
  @override
  String get errOpenNote => 'メモを開く';
  @override
  String get back => '戻る';
  @override
  String get searchEmptyTitle => '本を、あるいはひとつの思いを探す';
  @override
  String get searchEmptySubtitle => '書名・著者・メモ本文・抜き書きの原文を検索';
  @override
  String get searchFailed => '検索に失敗しました';
  @override
  String get noResults => '一致する結果はありません';
  @override
  String noResultsFor(String query) => '「${query}」に関する内容は見つかりませんでした';
  @override
  String booksSection(int count) => '本 · ${count}';
  @override
  String notesSection(int count) => 'メモ · ${count}';
  @override
  String get searchHint => '書名・著者・メモ・抜き書きを検索';
  @override
  String failedTo(String source) => '${source}に失敗しました';
  @override
  String get gotIt => '了解';
  @override
  String get nameEmpty => '名前を入力してください';
  @override
  String get cancel => 'キャンセル';
  @override
  String get saving => '保存中…';
  @override
  String get hasNote => 'メモあり';
  @override
  String get originalText => '原文';
  @override
  String get bookDeleted => '本は削除済み';
  @override
  String get pickFromFiles => '端末のファイルから選ぶ';
  @override
  String get pickFromFilesHint => 'EPUB・PDF・TXT に対応、複数選択できます';
  @override
  String get importFromWechat => 'WeChat / QQ から';
  @override
  String get importFromWechatSteps => 'WeChat でその本のファイルを開く → 右上の「···」→「他のアプリで開く」→「書箋」を選ぶ';
  @override
  String get importFromCloud => 'Google ドライブ / クラウドから';
  @override
  String get importFromCloudSteps => 'クラウドアプリでファイルを選ぶ →「アプリで開く」または「共有」→「書箋」を選ぶ';
  @override
  String get errPickFiles => 'ファイルの選択';
  @override
  String get hintPickFiles => 'システムのファイル選択画面を開けませんでした。';
  @override
  String importedCount(int count) => '${count} 冊を取り込みました';
  @override
  String get importing => '本を取り込み中';
  @override
  String get importResult => '取り込み結果';
  @override
  String progressDone(int done, int total) => '${done} / ${total} 完了';
  @override
  String importSummary(int ok, int failed) => '成功 ${ok} 冊 · 失敗 ${failed} 冊';
  @override
  String importInterrupted(Object? error) => '取り込みが中断されました：${error}';
  @override
  String get externalFileFailed => '共有されたファイルを読み込めませんでした';
  @override
  String get done => '完了';
  @override
  String get logoLabel => '書箋のロゴ';
  @override
  String undoFailedWith(Object error) => '元に戻せませんでした：${error}';
  @override
  String get undoFailed => '元に戻せませんでした';
  @override
  String get followSystem => 'システム';
  @override
  String get themeLight => 'ライト';
  @override
  String get themeDark => 'ダーク';
  @override
  String get language => '言語';
  @override
  String get errSwitchLanguage => '言語の切り替え';
  @override
  String get appName => '書箋';
  @override
  String get startFailed => '書箋を起動できませんでした';
  @override
  String get startFailedHint => '以下は元のエラーです。スクリーンショットを開発者に送ってください：';
  @override
  String get all => 'すべて';
  @override
  String movedTo(String name) => '${name} に移動しました';
  @override
  String get undo => '元に戻す';
  @override
  String get errMoveBooks => '本の移動';
  @override
  String get newShelf => '新しい本棚';
  @override
  String get shelfNameHintExample => '本棚の名前（例：「囲碁」）';
  @override
  String get createAndMove => '作成して移動';
  @override
  String get shelfNameHint => '本棚の名前';
  @override
  String get create => '作成';
  @override
  String shelfCreated(String name) => '本棚「${name}」を作成しました';
  @override
  String get errDeleteBooks => '本の削除';
  @override
  String get select => '選択';
  @override
  String get viewGrid => 'グリッド';
  @override
  String get viewAccordion => 'アコーディオン';
  @override
  String get sortBy => '並べ替え';
  @override
  String get sortRecent => '最近読んだ順';
  @override
  String get sortTitle => '書名';
  @override
  String get sortAuthor => '著者';
  @override
  String get sortManual => '手動';
  @override
  String get shelves => '本棚';
  @override
  String get edit => '編集';
  @override
  String get newShelfEllipsis => '新しい本棚…';
  @override
  String get moveToShelfEllipsis => '本棚に移動…';
  @override
  String get markFinished => '読了にする';
  @override
  String get markedFinished => '読了にしました';
  @override
  String get errMarkFinished => '読了にする';
  @override
  String get editTitleAuthorEllipsis => '書名と著者を編集…';
  @override
  String get deleteBookHint => '抜き書きは残り、いつでも元に戻せます';
  @override
  String get delete => '削除';
  @override
  String get moveToShelf => '本棚に移動';
  @override
  String get newItem => '新規';
  @override
  String shelfNamed(String name) => '本棚「${name}」';
  @override
  String get deleteShelfHint => '本棚を削除しても本は消えません。本は「デフォルト」の本棚に戻ります。';
  @override
  String get renameShelf => '本棚の名前を変更';
  @override
  String get newShelfNameHint => '新しい本棚の名前';
  @override
  String get save => '保存';
  @override
  String get rename => '名前を変更';
  @override
  String get deleteShelf => '本棚を削除';
  @override
  String get confirmDelete => '削除しますか？';
  @override
  String shelfDeleted(String name) => '本棚「${name}」を削除しました';
  @override
  String get noBooksYet => 'まだ本がありません';
  @override
  String get shelfEmpty => 'この本棚にはまだ本がありません';
  @override
  String get noBooksHint => '右上のボタンから電子書籍を取り込めます';
  @override
  String get shelfEmptyHint => '他の本棚で表紙を長押しすると、まとめてここへ移動できます';
  @override
  String selectedBooks(int count) => '${count} 冊を選択';
  @override
  String get selectBooks => '本を選んでください';
  @override
  String get selectAll => 'すべて選択';
  @override
  String get switchToGrid => 'グリッド表示に切り替え';
  @override
  String get switchToAccordion => 'アコーディオン表示に切り替え';
  @override
  String tapShelfToMove(int count) => '本棚をタップすると移動します（${count} 冊選択中）';
  @override
  String get selectBooksFirst => '整理する本を先に選んでください';
  @override
  String get plusNewShelf => '＋ 新しい本棚';
  @override
  String get titleEmpty => '書名を入力してください';
  @override
  String get editTitleAuthor => '書名と著者を編集';
  @override
  String get authorBlankHint => '空欄なら「著者不明」と表示';
  @override
  String get newNotebook => '新しいノート';
  @override
  String notebookCreated(String name) => 'ノート「${name}」を作成しました';
  @override
  String get newNote => '新しいメモ';
  @override
  String copiedItems(int count) => '${count} 件の全文をコピーしました';
  @override
  String get errMoveNotes => 'メモの移動';
  @override
  String get excerptCantMoveLong => '抜き書きメモは元の本のノートに属するため、移動できません';
  @override
  String get errDeleteNotes => 'メモの削除';
  @override
  String get viewCards => 'カード表示';
  @override
  String get viewList => 'リスト表示';
  @override
  String get groupByNotebook => 'ノートごとに表示';
  @override
  String get unpin => '固定を解除';
  @override
  String get pin => '先頭に固定';
  @override
  String get errPinNote => 'メモの固定';
  @override
  String get copyFullText => '全文をコピー';
  @override
  String get copiedFullText => '全文をコピーしました';
  @override
  String get moveToNotebook => 'ノートに移動';
  @override
  String get excerptCantMove => '抜き書きメモは元の本に属するため移動できません';
  @override
  String get deleteUndoable => '削除しても元に戻せます';
  @override
  String get loadNotesFailed => 'メモを読み込めませんでした';
  @override
  String get notesEmptyTitle => 'まだ何もありません';
  @override
  String get notesEmptySubtitle => '右下の「＋」で思いつきを書き留めるか、読書中に線を引くと自動でメモになります';
  @override
  String get noNotebooks => 'まだノートがありません';
  @override
  String get noNotebooksHint => 'ノートを作るか、本に線を引くとその本専用のノートが自動でできます';
  @override
  String get viewLabel => '表示';
  @override
  String get viewCardsShort => 'カード';
  @override
  String get viewListShort => 'リスト';
  @override
  String get category => '種類';
  @override
  String get stickyNotes => '通常のメモ';
  @override
  String get excerpts => '抜き書き';
  @override
  String get notebooks => 'ノート';
  @override
  String get notesTagline => '思ったことを書き留めて。抜き書きは自動で整理されます';
  @override
  String get deleted => '削除済み';
  @override
  String get notebookEmpty => 'このノートはまだ空です';
  @override
  String get notebookNameHint => 'ノートの名前';
  @override
  String get notebookDescHint => 'ノートの説明（例：暮らしの小さな楽しみ、ふとした思いつき…）';
  @override
  String get chooseNotebook => 'ノートを選ぶ';
  @override
  String selectedItems(int count) => '${count} 件を選択';
  @override
  String get deselectAll => 'すべて選択解除';
  @override
  String get move => '移動';
  @override
  String bookTitleQuoted(String title) => '『${title}』';
  @override
  String quoted(String text) => '「${text}」';
  @override
  String get deleteNotebook => 'ノートを削除';
  @override
  String get editNotebook => 'ノートを編集';
  @override
  String notebookNamed(String name) => 'ノート「${name}」';
  @override
  String notebookDeleted(String name) => 'ノート「${name}」を削除しました';
  @override
  String get sortDefault => 'デフォルトの順';
  @override
  String get sortUpdated => '最近更新した順';
  @override
  String get sortName => '名前';
  @override
  String get sortCount => '件数';
  @override
  String allCount(int count) => 'すべて ${count}';
  @override
  String get sort => '並べ替え';
  @override
  String get loadNotebooksFailed => 'ノートを読み込めませんでした';
  @override
  String get notebooksEmptyHint => 'テーマごとにノートを作りましょう。本ごとの抜き書きノートも自動でできます';
  @override
  String get noContent => 'まだ空です';
  @override
  String get addNote => 'メモを追加';
  @override
  String get bookGoneCantRead => '元の本が削除されたため、続きを読めません';
  @override
  String get showAllExcerpts => 'すべての抜き書きを表示';
  @override
  String get onlyExcerptsWithNotes => 'メモのある抜き書きだけ';
  @override
  String get deleteNotebookHint => 'ノートを削除しても中のメモは消えません';
  @override
  String itemCount(int count) => '${count} 件';
  @override
  String get bookDeletedExcerptsKept => '本は削除済み · 抜き書きは残っています';
  @override
  String get notebookStillEmpty => 'このノートはまだ空です';
  @override
  String get noExcerptsWithNotes => 'メモを書いた抜き書きはまだありません';
  @override
  String get bookNoExcerpts => 'この本の抜き書きはまだありません';
  @override
  String get addFirstNoteHint => '下の「メモを追加」で最初の思いを書き留めましょう';
  @override
  String get excerptNotesHint => '抜き書きを開いて考えを書くと、ここに表示されます';
  @override
  String get highlightHint => '読書中に好きな文を選んで線を引くと、ここに集まります';
  @override
  String get formatted => '整形しました';
  @override
  String get errOpenSource => '原文を開く';
  @override
  String get unknownBook => '不明な本';
  @override
  String autoSaveFailed(Object? error) => '自動保存に失敗しました：${error}';
  @override
  String get noteGone => 'このメモはもうありません';
  @override
  String get noteGoneHint => '削除された可能性があります';
  @override
  String timeAndChars(String time, int count) => '${time}  ·  ${count} 文字';
  @override
  String get titleHint => 'タイトル';
  @override
  String get excerptNoteHint => 'この一節についてメモを書く…';
  @override
  String get noteHint => '何か書く…';
  @override
  String timeAndCharsBar(String time, int count) => '${time}  |  ${count} 文字  |';
  @override
  String get undoEdit => '取り消す';
  @override
  String get redo => 'やり直す';
  @override
  String get bold => '太字';
  @override
  String get underline => '下線';
  @override
  String get textColor => '文字色';
  @override
  String get autoFormat => '自動整形';
  @override
  String get defaultColor => 'デフォルトの色';
  @override
  String get defaultColorShort => '既';
  @override
  String get defaultName => 'デフォルト';
  @override
  String get close => '閉じる';
  @override
  String get menu => 'メニュー';
  @override
  String get lineGuideSettings => 'ラインガイドの設定';
  @override
  String get dimBackground => '背景を暗く';
  @override
  String get turnOffLineGuide => 'ラインガイドをオフ';
  @override
  String tocWithPercent(int percent) => '目次 · ${percent}%';
  @override
  String get bookmarksAndHighlights => 'しおりとハイライト';
  @override
  String get searchInBook => '本の中を検索';
  @override
  String get themesAndSettings => 'テーマと設定';
  @override
  String get sizeGlyph => 'Aa';
  @override
  String get lineGuideOnTapOff => 'ラインガイド：オン（タップでオフ）';
  @override
  String get lineGuide => 'ラインガイド';
  @override
  String get removeBookmark => 'しおりを外す';
  @override
  String get addBookmark => 'しおりを挟む';
  @override
  String get highlight => 'ハイライト';
  @override
  String get addNoteToHighlight => 'メモを追加';
  @override
  String get copy => 'コピー';
  @override
  String get removeHighlightAndNote => 'ハイライトとメモを削除';
  @override
  String get removeHighlightOnly => 'ハイライトだけ消す';
  @override
  String get confirmRemove => '削除する';
  @override
  String get viewNote => 'メモを見る';
  @override
  String get remove => '削除';
  @override
  String get pageIsImage => 'このページは画像のため、線を引ける文字がありません';
  @override
  String engineError(Object? stage, Object? message) => '読書エンジン[${stage}]：${message}';
  @override
  String saveProgressFailed(Object error) => '読書位置を保存できませんでした：${error}';
  @override
  String loadNotesFailedWith(Object error) => 'メモを読み込めませんでした：${error}';
  @override
  String highlightFailed(Object error) => 'ハイライトに失敗しました：${error}';
  @override
  String recolorFailed(Object error) => '色を変更できませんでした：${error}';
  @override
  String get highlightRemovedNoteKept => 'ハイライトを消しました。メモはメモ一覧に残っています';
  @override
  String deleteFailed(Object error) => '削除に失敗しました：${error}';
  @override
  String get copied => 'コピーしました';
  @override
  String get bookmarkRemoved => 'しおりを外しました';
  @override
  String get bookmarkAdded => 'しおりを挟みました';
  @override
  String bookmarkFailed(Object error) => 'しおりの操作に失敗しました：${error}';
  @override
  String saveStyleFailed(Object error) => 'レイアウト設定を保存できませんでした：${error}';
  @override
  String get searchUnsupportedFixed => '画像形式の本（PDF・マンガ）では本の中の検索にまだ対応していません';
  @override
  String get lastPageOfChapter => 'この章の最後のページ';
  @override
  String pagesLeftInChapter(int count) => 'この章の残り ${count} ページ';
  @override
  String saveFailed(Object error) => '保存に失敗しました：${error}';
  @override
  String get note => 'メモ';
  @override
  String get addNoteHint => 'メモを追加…';
  @override
  String get noToc => '目次がありません';
  @override
  String get noTocHint => 'この本には目次がありません。メニューの「本の中を検索」で探せます。';
  @override
  String get noBookmarks => 'しおりはありません';
  @override
  String get noBookmarksHint => 'しおりを挟みたいページで一度タップし、右下のメニューボタン、続いてしおりボタンをタップします。';
  @override
  String deleteBookmarkFailed(Object error) => 'しおりを削除できませんでした：${error}';
  @override
  String get bookmark => 'しおり';
  @override
  String get noHighlights => 'ハイライトはありません';
  @override
  String get noHighlightsHint => '文字を長押しで選び、「ハイライト」をタップ。線を引いた文はメモにも表示されます。';
  @override
  String get notDownloaded => '未ダウンロード';
  @override
  String get downloading => 'ダウンロード中…';
  @override
  String get download => 'ダウンロード';
  @override
  String get inUse => '使用中';
  @override
  String get builtIn => '内蔵';
  @override
  String get downloaded => 'ダウンロード済み';
  @override
  String get volumeKeys => '音量キーでページ送り';
  @override
  String get volumeKeysHint => '下キーで次へ、上キーで前へ';
  @override
  String get quickHighlight => '選択と同時にハイライト';
  @override
  String get quickHighlightHint => '指を離すとハイライトして抜き書きに保存。間違えたら「削除」で抜き書きごと取り消せます';
  @override
  String get font => 'フォント';
  @override
  String get customize => 'カスタマイズ';
  @override
  String get customTheme => 'カスタムテーマ';
  @override
  String get themePreviewText => '社会はいかなる状態においても恵みであるが、政府は最良の状態にあっても必要悪にすぎない。';
  @override
  String get textGroup => 'テキスト';
  @override
  String get boldText => '太字';
  @override
  String get layoutGroup => 'レイアウト';
  @override
  String get lineSpacing => '行間';
  @override
  String get letterSpacing => '字間';
  @override
  String get margins => '余白';
  @override
  String get justify => '両端揃え';
  @override
  String get resetTheme => 'テーマを元に戻す';
  @override
  String searchError(Object? error) => '検索エラー：${error}';
  @override
  String notFoundQuery(String query) => '「${query}」は見つかりませんでした';
  @override
  String get enterKeyword => 'キーワードを入力して Enter';
  @override
  String get turnCurl => 'めくり';
  @override
  String get turnSlide => 'スライド';
  @override
  String get turnFade => 'フェード';
  @override
  String get turnScroll => 'スクロール';
  @override
  String get turnTapScroll => 'タップで上下';
  @override
  String get turnCurlHint => 'ページがめくれ、指に合わせて動きます';
  @override
  String get turnSlideHint => '左右にスワイプ。指を離すとなめらかに止まります';
  @override
  String get turnFadeHint => 'タップかスワイプで、ページがすばやくフェードします';
  @override
  String get turnScrollHint => '続けて読めます。章末でさらに引くと次の章へ';
  @override
  String get turnTapScrollHint => '画面下半分で次へ、上半分で前へ';
  @override
  String pageTurnMode(String mode) => 'ページ送り：${mode}';
  @override
  String pageTurnModeTapNext(String mode) => 'ページ送り：${mode}（タップで切り替え）';
  @override
  String get guideOff => 'オフ';
  @override
  String get guideHigh => '強';
  @override
  String get guideMid => '中';
  @override
  String get guideLow => '弱';
  @override
  String get guideNone => 'なし';
  @override
  String get themeOriginal => 'オリジナル';
  @override
  String get themeQuiet => '静か';
  @override
  String get themePaper => 'ペーパー';
  @override
  String get themeBold => 'ボールド';
  @override
  String get themeCalm => '穏やか';
  @override
  String get themeNight => '夜間';
  @override
  String get fontSystemSerif => 'システム明朝';
  @override
  String get fontSystemSans => 'システムゴシック';
  @override
  String get fontLxgwWenkai => '霞鶩文楷';
  @override
  String get fontLxgwNeoZhisong => '霞鶩新致宋';
  @override
  String get fontZhuqueFangsong => '朱雀仿宋';
  @override
  String get fontLxgwNeoXihei => '霞鶩新晰黒';
  @override
  String get fontSystemSerifSub => 'システム標準の明朝体';
  @override
  String get fontSystemSansSub => 'システム標準のゴシック体';
  @override
  String get fontLxgwWenkaiSub => '楷書風でやわらか';
  @override
  String get fontLxgwNeoZhisongSub => 'やわらかい明朝体';
  @override
  String get fontZhuqueFangsongSub => 'ゆったりした仿宋体';
  @override
  String get fontLxgwNeoXiheiSub => '丸みのあるゴシック体';
  @override
  String approxMb(String mb) => '約 ${mb} MB';
  @override
  String fontDownloadFailed(String name, Object error) => '「${name}」をダウンロードできませんでした：${error}';
  @override
  String get sampleBig => '大';
  @override
  String get sampleSmall => '小';
  @override
  String get removedFromBook => '本からは消去済み';
  @override
  String todayAt(String time) => '今日 ${time}';
  @override
  String dateYmd(int y, int m, int d) => '${y}年${m}月${d}日';
  @override
  String webViewTooOld(int current, int min) => 'システムの WebView が古すぎます（現在 Chrome ${current}、${min} 以上が必要）。本が開けない場合があります。アプリストアで「Android System WebView」を更新してください。';
  @override
  String get unknownAuthor => '著者不明';
  @override
  String get unread => '未読';
  @override
  String get finished => '読了';
  @override
  String updatedAt(String time) => '${time} 更新';
  @override
  String get noDiagToCopy => 'コピーできる診断ログはありません';
  @override
  String get diagCopied => '診断ログをすべてコピーしました';
  @override
  String get errCopyDiag => '診断ログのコピー';
  @override
  String get errSendReport => 'エラーレポートの送信';
  @override
  String sendReportFallback(String email) => '右上の「すべてコピー」から、ご自身で ${email} に送ることもできます。';
  @override
  String get diagCleared => '診断ログを消去しました';
  @override
  String get errClearDiag => '診断ログの消去';
  @override
  String get copyAll => 'すべてコピー';
  @override
  String get clear => '消去';
  @override
  String get confirmClear => '消去しますか？';
  @override
  String get diagAllGood => '正常に動作しています';
  @override
  String get diagEmptyHint => 'まだ診断記録はありません。エラーや読み込みの問題が起きると、そのままここに記録されます。';
  @override
  String get diagAdbHint => 'PC から adb で取り出せます';
  @override
  String get sendReportTitle => '困ったときは診断ログを作者に送ってください';
  @override
  String sendReportHint(String email) => 'メールアプリで ${email} 宛てに送ります。送信前に内容をすべて確認できます';
  @override
  String get preparing => '準備中…';
  @override
  String get sendToAuthor => '作者に送る';
  @override
  String get levelError => 'エラー';
  @override
  String get levelWarning => '警告';
  @override
  String get levelInfo => '情報';
  @override
  String get hideStack => 'スタックを閉じる';
  @override
  String get showStack => 'スタックを見る';
  @override
  String get errReadVersion => 'バージョン情報の読み込み';
  @override
  String get checkUpdates => 'アップデートを確認';
  @override
  String get needGithub => 'GitHub に接続できる必要があります。';
  @override
  String get errSaveAutoCheck => '自動確認の設定の保存';
  @override
  String get readingVersion => '現在のバージョンを確認中…';
  @override
  String currentVersion(String version) => '現在のバージョン ${version}';
  @override
  String get autoCheckUpdates => 'アップデートを自動確認';
  @override
  String get autoCheckHint => '書箋を開いたとき、1 日 1 回まで GitHub を確認します。接続できないときは第三者のミラーを試します';
  @override
  String get autoDownloadUpdates => '新しいバージョンの自動ダウンロード';
  @override
  String get autoDownloadOff => 'オフ';
  @override
  String get autoDownloadWifi => 'Wi-Fi のみ';
  @override
  String get autoDownloadAlways => 'すべての回線';
  @override
  String get autoDownloadOffHint => '新しいバージョンはお知らせのみ。ダウンロードは自分で開始します';
  @override
  String get autoDownloadWifiHint => 'Wi-Fi 接続時はバックグラウンドでダウンロードしてからお知らせします。モバイル通信では通知のみです';
  @override
  String get autoDownloadAlwaysHint => 'Wi-Fi とモバイル通信の両方で自動ダウンロードします。モバイル通信では 1 回約 40 MB を消費します';
  @override
  String get errSaveAutoDownload => '自動ダウンロードの設定の保存';
  @override
  String updateReadyToast(String version) => 'バージョン ${version} の準備ができました';
  @override
  String updateRowDownloading(String version, int percent) => '${version} をダウンロード中 · ${percent}%';
  @override
  String updateRowPaused(String version, int percent) => '${version} は ${percent}% で一時停止中。タップで再開';
  @override
  String updateRowReady(String version) => '${version} をダウンロード済み。タップでインストール';
  @override
  String get downloadKeepsGoing => 'このパネルを閉じても続きます。書箋から離れると一時停止することがありますが、戻ると続きから再開します。';
  @override
  String downloadPausedAt(String size) => '${size} で一時停止中。続きから再開できます。モバイル通信では通信量を消費します。';
  @override
  String get downloadInBackground => 'バックグラウンドへ';
  @override
  String get continueDownload => '再開';
  @override
  String get updateReadyVerified => 'ダウンロード済み。サイズと sha256 を確認しました。';
  @override
  String get updateReadySizeOnly => 'ダウンロード済み。チェックサムがないため、ファイルサイズだけを確認しました。';
  @override
  String get errDownloadUpdate => '新しいバージョンのダウンロード';
  @override
  String get errInstallUpdate => '新しいバージョンのインストール';
  @override
  String get updateNoDigest => 'このリリースにはチェックサムがないため、ファイルサイズだけを確認します。';
  @override
  String get updateDigestHint => 'ダウンロード後にサイズと sha256 を確認し、一致しなければインストールしません。';
  @override
  String get openingInstaller => 'システムのインストーラーを開いています…';
  @override
  String get installerHandedOff => 'システムのインストーラーに渡しました。画面の案内に従ってください。インストール後に書箋が再び開き、本もメモもそのままです。';
  @override
  String get installPermissionHint => '「書箋」にアプリのインストールを許可する必要があります。開いた設定画面でスイッチをオンにし、戻って「インストール」をタップしてください。';
  @override
  String newVersionFound(String version) => '新しいバージョン ${version}';
  @override
  String get noReleaseNotes => '（今回のリリースノートはありません）';
  @override
  String get later => 'あとで';
  @override
  String get downloadAndInstall => 'ダウンロードしてインストール';
  @override
  String get opening => '開いています…';
  @override
  String get install => 'インストール';
  @override
  String upToDate(String version) => '最新のバージョンです ${version}';
  @override
  String downloadedSize(String size) => '${size} ダウンロード済み';
  @override
  String downloadedOf(String done, String total) => '${done} / ${total} ダウンロード済み';
  @override
  String currentShort(String version) => '現在 ${version}';
  @override
  String packageSize(String size) => 'パッケージ ${size}';
  @override
  String get importUnsupported => 'この形式にはまだ対応していません';
  @override
  String get importDrm => 'この本は DRM で保護されているため開けません';
  @override
  String get importDuplicate => 'この本はすでにライブラリにあります';
  @override
  String get importUnreadable => 'このファイルは読み込めません';
  @override
  String get importDecodeFailed => 'この TXT の文字コードを判別できません';
  @override
  String get importStorageFailed => '取り込みに失敗しました（コピーまたは保存のエラー）';
  @override
  String get ok => 'OK';
  @override
  String undoDeletedBooks(int count) => '${count} 冊の本を削除しました';
  @override
  String get undoDeletedHighlight => 'このハイライトと抜き書きを削除しました';
  @override
  String undoDeletedNotes(int count) => '${count} 件のメモを削除しました';
  @override
  String get untitledNote => '無題のメモ';
  @override
  String get reportBodyHint => '（ログ全文は添付ファイルにあります。ここに、そのとき何をしていて何が起きたかを一言書き添えてください。）';
  @override
  String get reportChooserTitle => 'エラーレポートを送信するアプリ';
  @override
  String get shareNote => 'メモを共有';
  @override
  String get shareAsText => 'テキストで共有';
  @override
  String get shareAsImage => '画像で共有';
  @override
  String get shareAsImageHint => 'プレビューしてから、ライトかダークを選べます';
  @override
  String get shareAsWord => 'Word 文書で共有';
  @override
  String get shareAsLink => 'リンクで共有';
  @override
  String get shareAsLinkUnavailable => '書箋はこの端末だけに保存し何もアップロードしないため、共有できるリンクはありません';
  @override
  String get shareImage => '画像を共有';
  @override
  String get shareCardFooter => '書箋にて';
  @override
  String get attachAdd => '追加';
  @override
  String get attachAlbum => '写真';
  @override
  String get attachCamera => '撮影';
  @override
  String get attachDoodle => '手描き';
  @override
  String get attachTable => '表';
  @override
  String get attachFile => 'ファイル';
  @override
  String get attachScan => '書類をスキャン';
  @override
  String get attachExtractText => '文字を抽出';
  @override
  String get attachImageLabel => '[画像]';
  @override
  String get attachDoodleLabel => '[手描き]';
  @override
  String get attachTableLabel => '[表]';
  @override
  String attachFileLabel(String name) => '[ファイル：${name}]';
  @override
  String get attachMissing => '添付が見つかりません';
  @override
  String get tableEditHint => 'セルをタップして入力。行番号・列番号を長押しで削除';
  @override
  String get tableAddRow => '行を追加';
  @override
  String get tableAddCol => '列を追加';
  @override
  String get doodleClear => 'すべて消す';
  @override
  String get doodleEraser => '消しゴム';
  @override
  String get errAddAttachment => '添付の追加';
  @override
  String get errOpenAttachment => '添付を開く';
  @override
  String get attachRemove => 'メモから削除';
  @override
  String get attachEdit => '編集';
  @override
  String get attachOpenWith => '他のアプリで開く';
  @override
  String get attachViewLarge => '大きく表示';
  @override
  String get extractingText => '文字を認識中…';
  @override
  String get noTextFound => 'この画像から文字は見つかりませんでした';
  @override
  String textExtracted(int count) => '${count} 文字を認識してカーソル位置に挿入しました';
  @override
  String get extractFromWhere => 'どの画像から文字を抽出しますか？';
  @override
  String get attachGeneric => '[添付]';
  @override
  String get visionNoticeTitle => 'スキャンと文字認識は利用統計を送信します';
  @override
  String get visionNoticeBody => 'この 2 つは Google ML Kit を使います。画像と認識した文字は端末内で処理され、送信されません。ただし ML Kit は利用統計（機種、OS バージョン、アプリのバージョン、インストール識別子、処理時間、画像サイズ、エラーコード）を Google に送信し、オフにする方法はありません。スキャンには Google Play 開発者サービスも必要です。\n\n書箋のほかの機能には影響せず、これが理由で通信することもありません。';
  @override
  String get visionNoticeContinue => '了解して続ける';
  @override
  String undoMergedHighlights(int count) => '${count} 件のハイライトを 1 つにまとめました';
  @override
  String get readerSelEdgeHint => '指を離すと次のページへ続けて選択';
  @override
  String get saveToAlbum => '写真に保存';
  @override
  String savedToAlbum(String where) => '写真に保存しました：${where}';
  @override
  String fontSizeIgnoredRule(String rule) => 'この本は本文の文字サイズを固定しているため、文字サイズを変えても反映されません（書笺の不具合ではありません。別の版のファイルなら変えられる場合があります）。本のスタイル：${rule}';
  @override
  String get fontSizeIgnoredUnknown => 'この本の本文は文字サイズの設定に追従しません。原因のスタイルは特定できませんでした。詳細は診断に記録しました。';
  @override
  String get fullscreenReading => 'フルスクリーン読書';
  @override
  String get fullscreenReadingHint => 'ステータスバーを隠し、下部に時刻とバッテリーを表示';
  @override
  String get importLocalFont => 'ローカルフォントを読み込む';
  @override
  String get importLocalFontHint => '.ttf・.otf・.woff2 に対応';
  @override
  String get localFontTag => 'ローカル';
  @override
  String fontImportFailed(Object err) => 'フォントの読み込みに失敗しました：${err}';
  @override
  String fontImported(String name) => 'フォント「${name}」を読み込みました';
  @override
  String get confirmDeleteFont => '削除を確認';
  @override
  String get useLocalFontInstead => 'ローカルフォントを使う';
}
