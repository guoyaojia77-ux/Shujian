<p align="center"><b>简体中文</b> · <a href="README.en.md">English</a> · <a href="README.ja.md">日本語</a></p>

# 书笺

**划下的每一句，都会变成便签。** 一个安卓本地阅读器加便签 App。

每划一条线，便签页对应书名下就多一条「书摘便签」：上面是原文，下面是你的笔记，点「回到原文」小字就跳回书里那一处。

- 宣传页：https://guoyaojia77-ux.github.io/Shujian/
- 下载：[Releases](https://github.com/guoyaojia77-ux/Shujian/releases/latest)（安卓 7.0 以上）

## 功能
- **导入**：EPUB、PDF（含扫描版）、TXT、MOBI、AZW3、FB2、CBZ；支持从别的 App「打开方式 / 分享」导入。不支持有版权加密（DRM）的书。
- **阅读**：仿真卷页、左右平滑、淡入淡出、上下滚动四种翻页；目录、书签、五色高亮加下划线、高亮写笔记；主题与深浅色；字号实时预览；逐行导读；音量键翻页；可下载霞鹜文楷等中文字体。
- **便签**：书摘便签与普通便签、笔记库、标题与富文本、撤回重做；删除可撤销。
- **隐私**：无账号、不收集任何数据，书和便签都在手机里的一个 SQLite 文件中，不上传。只在两种时候联网，都只连 GitHub、不带你的任何数据：你点「下载字体」时；检查更新时（打开书笺时一天最多查一次，可在设置里关掉自动检查）。
- **软件内更新**：设置 → 检查更新。新版安装包下载后核对大小和 sha256，对不上就不安装；安装要你在系统界面确认。
- **错误报告**：设置 → 诊断 → 「发给作者」，会打开你的邮件 App，附上诊断日志发到 guoyaojia77@gmail.com；发不发、发什么都由你在邮件 App 里决定，书笺不会自己上传。

## 从源码构建
需要 Flutter 3.50 以上与 Android SDK。
```bash
flutter pub get
flutter test
flutter build apk --debug
```
`--release` 需要你自己的签名密钥：在 `android/key.properties` 里写 `storeFile`、`storePassword`、`keyAlias`、`keyPassword`（这个文件不进仓库）。官方发布的安装包用作者的密钥签名，你自己打的包不能覆盖安装官方版，反过来也一样。

阅读引擎是 [foliate-js](https://github.com/johnfactotum/foliate-js)，跑在 WebView 里；书笺对它的每处改动都登记在 `assets/reader/foliate/PATCHES.md`。

## 版权与协议
© 2026 小郭奉孝。以 [MIT 协议](LICENSE) 开源。随附的第三方组件各自遵循其协议，见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
