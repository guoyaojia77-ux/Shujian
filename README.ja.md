<p align="center"><a href="README.md">简体中文</a> · <a href="README.en.md">English</a> · <b>日本語</b></p>

# 書箋（书笺）

**引いた線が、そのままメモになる。** Android 向けのローカル電子書籍リーダー＋メモアプリです。

ハイライトするたびに、メモ画面の本ごとの欄に抜き書きが一件増えます。上に原文、下にあなたのメモ。「原文へ戻る」をタップすると本のその場所へ戻れます。

- 紹介ページ：https://guoyaojia77-ux.github.io/Shujian/
- ダウンロード：[Releases](https://github.com/guoyaojia77-ux/Shujian/releases/latest)（Android 7.0 以上）

> アプリの画面は現在、簡体字中国語のみです。

## 機能
- **取り込み**：EPUB、PDF（スキャン版を含む）、TXT、MOBI、AZW3、FB2、CBZ。他のアプリから「開く／共有」で取り込めます。DRM 付きの本には対応していません。
- **読書**：4 種類のページめくり（本物のようなめくり・スライド・フェード・スクロール）、目次、しおり、5 色のハイライトと下線、ハイライトへのメモ、テーマとダークモード、文字サイズのリアルタイムプレビュー、行ガイド、音量キーでのページめくり、霞鹜文楷などの中文フォント（任意ダウンロード）。
- **メモ**：抜き書きメモと通常のメモ、ノートブック、見出しとリッチテキスト、元に戻す／やり直し。削除も取り消せます。
- **プライバシー**：アカウント不要、通信なし（フォントをダウンロードするときのみ）、データ収集なし。すべてスマホ内の SQLite ファイル一つに保存されます。

## ソースからビルド
Flutter 3.50 以上と Android SDK が必要です。
```bash
flutter pub get
flutter test
flutter build apk --release
```
読書エンジンは WebView 上で動く [foliate-js](https://github.com/johnfactotum/foliate-js) です。書箋による変更はすべて `assets/reader/foliate/PATCHES.md` に記録しています。

## 著作権とライセンス
© 2026 小郭奉孝。[MIT ライセンス](LICENSE)で公開しています。同梱のサードパーティ製コンポーネントはそれぞれのライセンスに従います。[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) をご覧ください。
