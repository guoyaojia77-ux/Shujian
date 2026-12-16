# foliate-js 本地补丁清单

上游：https://github.com/johnfactotum/foliate-js ，commit 78914ae（2026-05-01）。原样副本在 `third_party/foliate-js/`。
升级上游时：先用新版本覆盖这个目录，再按下表逐条重放补丁，并跑一遍坑清单的黑箱用例。

| 编号 | 文件 | 改了什么 | 为什么 |
|---|---|---|---|
| P1 | pdf.js | getDocument 加 `wasmUrl`，并补上 `vendor/pdfjs/wasm/`（取自 pdfjs-dist 5.5.207） | 扫描版 PDF 用到 JBIG2 / JPEG2000 时，没有 wasm 解码器会直接抛错（DeepSeek 盲审第 2 条） |
| P2 | fixed-layout.js | 每个页面帧挂 Overlayer（无 onZoom 时 load 后立即挂；PDF 在每次 onZoom 渲染完成后重挂），覆盖层与 iframe 同尺寸同变换；getContents 返回 index 与 overlayer | 上游固定版式不画高亮、点不中高亮、showAnnotation 抛错（盲审 DS1 / AG#01） |
| P2b | view.js | addAnnotation 里 `#tocProgress?.`；showAnnotation 覆盖层不存在时返回 | PDF 没有 tocProgress，加高亮会抛 TypeError |
| P2c | pdf.js | 重渲染前清空 textLayer 与 annotationLayer | 防止文字节点重复导致 CFI 错位 |
| P3 | paginator.js | 触摸移动时若文档有选区就不滚动、松手不吸附；选区越界自动翻页只对鼠标生效 | 手指拖选字手柄会被当成翻页手势（盲审 DS6 / AG#05） |
| P4 | fixed-layout.js | `plateCaption` setter；首张跨页（#index 0）缩进 76%×62% 区域，加圆角投影；shadow root 里加书名作者 | 作者 12-14：封面顶满两边没有呼吸感，要留白并在下方标书名与作者 |
| P5 | paginator.js | 宿主有 `nodrag` 属性时 onTouchMove / onTouchEnd 直接返回 | 仿真翻页时手势交给 Flutter 卷页层，引擎自己不能再拖动 |
| P6 | view.js | addAnnotation 允许 `annotation.cfi` 与 `value` 分开（value 只作覆盖层名字）；位置解析不到时抛带原位置的错 | 回原文闪烁用 `flash:`+CFI 作名字，旧代码把名字当位置解析得到 null，抛「Cannot destructure property 'index'」（作者 12-14 截图） |
| P7 | pdf.js（+bridge.js warn 通道） | onZoom 渲染后 canvas 照常立刻显示；后台 toBlob 转 PNG，解码好后换成像素相同的 `<img>`（blob 地址换掉时释放）；失败经 `shujianWarn` 进诊断日志 | Android `WebView.draw` 拍不到 canvas 内容，仿真翻页的 PDF 书页是空白纸。真机对照：同页把 canvas 换成同内容 img 后快照有字。先试过 `willReadFrequently` 无效，已撤；第一版等 PNG 编码完才显示，真机快速连翻时页面空白 1 秒多，改为先显示后替换 |
| P8 | paginator.js | 宿主有 `previewing` 属性时，`View` 的 `ResizeObserver` 与 `setStyles` 里的 `fonts.ready` 不触发 `expand()`；新增 `commitPreview()` 在退出预览时执行一次 `expand()` 重锚定位并派发一次 `relocate` | 字号滑杆拖动时若每次都走 `setStyles` + `expand()`，每档都会整章重算列宽、重绘 Overlayer、跑 TreeWalker/bisectNode 与 CFI 计算并频繁写库，导致卡顿；改为拖动中仅更新 `--sj-font-size` CSS 变量，松手再 `commitPreview()` 一次 |
| P9 | paginator.js | 宿主有 `fade` 属性时 `#turnPage` 跳过 `!animated` 路径上的 `wait(100)` 人为锁延迟，并将 `#locked` 复位包进 `try/finally` | 淡入淡出翻页采用非动画即时切页 + 外层 `opacity` 过渡（总时长 ≤ 220ms），上游 100ms 延迟会与外层连点队列撞锁丢翻；`finally` 保证章节加载异常时不会永久锁死翻页 |
| P10 | paginator.js | 新增 `#selPin` / `#pinSelection` / `#unpinSelection`：文档出现非空选区时，书页元素改用 `transform` 停在当前滚动位置、容器改 `overflow:clip`（不再是滚动容器）；`start` 钉住期间返回钉住值；选区消失、`scrollBy`、`#scrollTo`、`#turnPage`、`#goTo` 前还原成 scrollLeft。另加 `clampSelectionTo` + 公开方法 `settleSelection()`：选区稳定后（Chromium 新建浮动 ActionMode = 长按松手 / 拖把手结束 → MainActivity 通道 `shujian/selection` → bridge `settleSelection`；拖把手时把手是独立弹窗，Flutter 与网页都收不到触点）才把选区两端（保持方向）夹回 `#lastVisibleRange`；越界端点落到手指那一行的行首 / 行尾。拖动途中绝不改选区：拖把手时脚本改选区会让 Chromium 收掉把手、中断拖动、选区随后被清掉（作者 12-14 真机）。不变量：分页模式下选字只发生在当前页——页面不动、选区不出页 | 真机（12-14）：长按拖选到屏边，Chromium 为露出选区末端横滚容器，书页卡在两页中间、选区终点被算到别页（选中即高亮会直接划上）。第一版「滚了再拉回」不够：scroll 事件晚于滚动，DevTools 实测选区已按滚开的位置算歪；改成选字期间根本不可滚。拖手柄不经过 touch 事件，所以按「有没有选区」判断。夹回：分页容器两侧各有一窄条（网格外栏）在容器外，DevTools 逐点实测 x≥350 / x≤5 被算进下一页 / 上一页的字 |
