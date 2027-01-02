<p align="center"><a href="README.md">简体中文</a> · <b>English</b> · <a href="README.ja.md">日本語</a></p>

# Shujian (书笺)

**Every line you highlight becomes a note.** A local e-book reader and notebook for Android.

Each highlight adds a quote card under the book in the Notes tab: the original passage on top, your notes below. Tap "Back to text" to jump straight to that spot in the book.

- Website: https://guoyaojia77-ux.github.io/Shujian/
- Download: [Releases](https://github.com/guoyaojia77-ux/Shujian/releases/latest) (Android 7.0+). Most phones want `-arm64-v8a.apk`; if unsure, take the universal `-all.apk` (larger, installs anywhere). In-app updates pick the right one automatically

## Features
- **Import**: EPUB, PDF (including scanned), TXT, MOBI, AZW3, FB2, CBZ; open or share books from other apps. DRM-protected books are not supported.
- **Reading**: four page-turn styles (page curl, slide, fade, scroll); contents, bookmarks, five highlight colors plus underline, notes on highlights; themes and dark mode; live font-size preview; line guide; volume-key page turning; optional CJK fonts such as LXGW WenKai, or import your own font files.
- **Notes**: quote notes and plain notes, notebooks, titles and rich text, undo/redo; deletes can be undone. Add photos, doodles, tables and files, scan documents, extract text from images; share as text, image or Word document.
- **Interface language**: Simplified Chinese, English, Japanese, or follow the system.
- **Privacy**: no account, no ads, and Shujian itself collects no statistics. Your books and notes live in one SQLite file on your phone and are never uploaded. Shujian itself goes online (to GitHub) only in two cases, carrying none of your data: when you choose to download a font, and when it checks for updates (at most once a day on launch; auto-check can be turned off in Settings; when a new version is found, the package is downloaded in the background, by default only on Wi-Fi; in Settings you can turn this off or also allow mobile data). If GitHub is unreachable it tries third-party mirrors (jsDelivr, gh-proxy.com, ghfast.top), again with none of your data; like any website you visit, they can see your IP address.
- **Exception: Scan document and Extract text** use Google ML Kit. Images and recognized text are processed on the phone and never sent, but ML Kit sends usage metrics to Google (device model, OS version, app version, an installation identifier, latency, image size, error codes), with no way to turn this off (see [ML Kit data disclosure](https://developers.google.com/ml-kit/android-data-disclosure)). Scanning also requires Google Play services. Nothing is sent unless you use these two features, and the app explains this the first time you do.
- **In-app updates**: Settings → Check for updates. The new APK is verified by size and sha256 before install, and you confirm the install in the system dialog.
- **Error reports**: Settings → Diagnostics → "发给作者" (send to author) opens your email app with the diagnostic log attached, addressed to guoyaojia77@gmail.com. You decide whether to send it; the app never uploads anything by itself.

## Build from source
Requires Flutter 3.50+ and the Android SDK.
```bash
flutter pub get
flutter test
flutter build apk --debug
```
`--release` needs your own signing key: put `storeFile`, `storePassword`, `keyAlias` and `keyPassword` in `android/key.properties` (never committed). Official releases are signed with the author's key, so your own build cannot update the official app, and vice versa.

The reading engine is [foliate-js](https://github.com/johnfactotum/foliate-js) running in a WebView; every change Shujian makes to it is recorded in `assets/reader/foliate/PATCHES.md`.

## Copyright & license
© 2026 小郭奉孝 (Xiao Guo Fengxiao). Released under the [MIT License](LICENSE). Bundled third-party components keep their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
