# 第三方组件声明 · Third-party notices

书笺本身以 MIT 协议开源，版权所有 © 2026 小郭奉孝（见 `LICENSE`）。
Shujian is MIT-licensed, © 2026 小郭奉孝. It bundles the components below, each under its own license; their license files ship alongside them.

| 组件 Component | 位置 Location | 协议 License | 版权 Copyright |
|---|---|---|---|
| [foliate-js](https://github.com/johnfactotum/foliate-js)（78914ae，带书笺补丁，见 `PATCHES.md`） | `assets/reader/foliate/`, `third_party/foliate-js/` | MIT | © 2022 John Factotum |
| [PDF.js](https://github.com/mozilla/pdf.js)（pdfjs-dist 5.5.207，legacy 构建） | `assets/reader/foliate/vendor/pdfjs/` | Apache-2.0 | © Mozilla Foundation |
| [core-js](https://github.com/zloirock/core-js) 3.48.0（PDF.js legacy 构建内含，用于在旧版系统 WebView 上补齐内置函数） | `assets/reader/foliate/vendor/pdfjs/pdf.mjs`、`pdf.worker.mjs` | MIT | © Denis Pushkarev 等 |
| PDF.js wasm：JBIG2、OpenJPEG、qcms | `assets/reader/foliate/vendor/pdfjs/wasm/` | 见同目录 `LICENSE_*`（BSD/MIT 类） | PDFium Authors；OpenJPEG 贡献者；Mozilla |
| Liberation 字体、Foxit 字体（PDF.js 标准字体） | `assets/reader/foliate/vendor/pdfjs/standard_fonts/` | SIL OFL 1.1 / BSD（见 `LICENSE_*`） | Red Hat 等；PDFium Authors |
| [zip.js](https://github.com/gildas-lormeau/zip.js) | `assets/reader/foliate/vendor/zip.js` | BSD-3-Clause | © Gildas Lormeau |
| [fflate](https://github.com/101arrowz/fflate) | `assets/reader/foliate/vendor/fflate.js` | MIT | © 101arrowz |
| [Google ML Kit](https://developers.google.com/ml-kit) 文字识别（中文，离线模型打进安装包） | 安卓原生库 `com.google.mlkit:text-recognition-chinese` | [ML Kit 服务条款](https://developers.google.com/ml-kit/terms)（非开源，免费使用） | © Google LLC |
| Google ML Kit 文档扫描（调用 Google Play 服务，不打进安装包） | `com.google.android.gms:play-services-mlkit-document-scanner` | 同上 | © Google LLC |
| Flutter 与 pub 依赖（见 `pubspec.yaml`） | 构建时获取 | 各自协议（多为 BSD-3-Clause / MIT） | 各自作者 |

**可下载字体**（霞鹜文楷、霞鹜新致宋、霞鹜新晰黑、朱雀仿宋）不随安装包分发：用户在 App 里点下载时，直接从字体作者的官方发布地址获取，遵循各自的 SIL OFL 1.1 协议。
Downloadable fonts are not bundled; they are fetched from their authors' official releases on demand and remain under their own SIL OFL 1.1 licenses.
