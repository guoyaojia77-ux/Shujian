<p align="center"><a href="README.md">简体中文</a> · <b>English</b> · <a href="README.ja.md">日本語</a></p>

# Shujian (书笺)

**Every line you highlight becomes a note.** A local e-book reader and notebook for Android.

Each highlight adds a quote card under the book in the Notes tab: the original passage on top, your notes below. Tap "Back to text" to jump straight to that spot in the book.

- Website: https://guoyaojia77-ux.github.io/Shujian/
- Download: [Releases](https://github.com/guoyaojia77-ux/Shujian/releases/latest) (Android 7.0+)

> The app's interface is currently in Simplified Chinese only.

## Features
- **Import**: EPUB, PDF (including scanned), TXT, MOBI, AZW3, FB2, CBZ; open or share books from other apps. DRM-protected books are not supported.
- **Reading**: four page-turn styles (page curl, slide, fade, scroll); contents, bookmarks, five highlight colors plus underline, notes on highlights; themes and dark mode; live font-size preview; line guide; volume-key page turning; optional CJK fonts such as LXGW WenKai.
- **Notes**: quote notes and plain notes, notebooks, titles and rich text, undo/redo; deletes can be undone.
- **Privacy**: no account, no network (except when you choose to download a font), no data collection. Everything lives in one SQLite file on your phone.

## Build from source
Requires Flutter 3.50+ and the Android SDK.
```bash
flutter pub get
flutter test
flutter build apk --release
```
The reading engine is [foliate-js](https://github.com/johnfactotum/foliate-js) running in a WebView; every change Shujian makes to it is recorded in `assets/reader/foliate/PATCHES.md`.

## Copyright & license
© 2026 小郭奉孝 (Xiao Guo Fengxiao). Released under the [MIT License](LICENSE). Bundled third-party components keep their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
