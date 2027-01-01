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
| P11 | paginator.js | 新增 `SEL_EDGE_HOLD_MS`（650ms）/ `atPageEnd`；`#trackSelection` 只记录：正在动的那一端顶到页尾（越过页尾或离页尾不到两个字）从何时起，顶住满 650ms 派发 `selection-edge-hold`；`settleSelection` 时若已顶住够久且不在本章最后一页，走 `#extendSelectionToNextPage`：翻到下一页，选区从原来不动的那一端接到下一页第一个字（`sel.modify('extend','forward','character')`），派发 `selection-crossed-page`，并记下 `#crossAnchor`；`clampSelectionTo` 新增 `keep` 参数，等于 `#crossAnchor` 的那一端不夹回。选区消失时清掉 `#crossAnchor` | 作者 12-19：笔记标注超出当前页就没法标下一页（P10 的不变量「选字只在当前页」）。学 Apple 图书：拖到页尾停住 → 翻页并框上下一页第一个字，再接着选；配合 bridge.js 的划线合并（重叠就并成一条）。改选区仍只在选区稳定后（松手后）做，拖动途中不碰（P10 教训）。浏览器实测：顶住 650ms 发出提示、松手翻到下一页并选中首字、再次稳定时前一页那端保留 |
| P12 | paginator.js | 新增 `springTo` / `releaseVelocity` / `#snapVelocity` / `#releaseTime`：拖动翻页松手后的吸附，由固定 300ms easeOutQuad 改为临界阻尼弹簧（ω=0.018/ms），起始速度＝手指松开时的速度（朝目标方向封顶 ω·剩余距离，保证不冲过页边），时间原点取松手时刻（本窗口 performance.now，不用 iframe 事件的 timeStamp——时基不同）；松手速度改为最近 100ms 样本的平均，松手前停住超过 80ms 记 0。点按 / 音量键翻页仍走原来的定长缓动 | 用户反馈（12-20）：书页翻页「卡、不跟手」。原版松手速度只取最后一次 touchmove 的 dx/dt（抖一下就乱跳、dt=0 时为无穷大），吸附动画起速只由剩余距离决定，与手指速度无关：松手那一刻页面突然换速；且松手后要等两帧才动。浏览器真引擎模拟触摸实测：快滑翻到下一页、停住再松回原页、反向滑回上一页，松手后速度从手指速度连续过渡、无过冲，落点在页边界（误差 <0.001 页）。旧 WebView 上的渲染卡顿（每帧改 scrollLeft 触发分栏重排）未在真机测，另查 |
| P13 | epub.js | `Loader.loadReplaced` 补上 `image[href], feImage[href]` 重写，并把 `[*|href]:not([href])` 改为重写所有带 `NS.XLINK` `href` 的元素；`loadHref` 跳过空串与 `#` 锚点 | 用户反馈（12-21，言心，Xiaomi 0.2.3）：多本精排书部分页面无法显示，诊断报 `presentImagePage: Failed to construct 'URL': Invalid URL`。根因：上游只替换 `link[href]` 和 `[*|href]:not([href])`，会漏掉 SVG 2 写法 `<image href="...">` 以及同时写 `href` 与 `xlink:href` 的兼容写法；章节在 `blob:` iframe 里，未替换的相对路径既加载不出图，又让 `new URL(href, doc.baseURI)` 抛错 |
| P14 | mobi.js | 新增 `BlockReader`：`PDB.loadRecord` / `loadMagic` 按 1 MB 整块读文件并留最近 4 块；新增 `GrowableBytes`：`KF8.loadRaw` 的 `#rawHead` / `#rawTail` 改为按倍数扩容 | 用户反馈 MOBI（12-29，《蛊真人》39 MB 混合 MOBI，正文 7485 条记录）：桌面浏览器跳到书中间要 39.7 秒。两个原因：每条 4 KB 记录单独 `file.slice().arrayBuffer()` 一次约 5 ms；每解压一条就把已解压内容整体复制一遍（平方增长，只修前者仍要 11.5 秒）。两处都改后约 0.3 秒。全书 2347 章从前往后、从后往前两种读法逐字一致；去掉 KF8 标记走 MOBI6 路径也能打开 |
| P15 | xml.js（新增）、epub.js、fb2.js、mobi.js | 新增 `fixComments` / `parseXML`：解析前把注释里不合规的连字符（`--`、结尾的 `-`）换成空格，长度不变，CDATA 与处理指令不动。EPUB 的 container / opf / encryption / ncx / nav / smil、FB2 正文、KF8 的 RESC 记录改走 `parseXML`；EPUB 与 KF8 的 SVG 资源解析前过 `fixComments`。EPUB 章节解析收成一份 `parseContent`，`loadDocument`（搜索、脚注）与显示用同一套「XHTML 无效就退回 HTML」 | 用户反馈（2027-01-01，PHY110，0.2.4）：《聊斋志异》打不开，导入时也读不出作者和封面。根因：XML 规范不许注释里出现 `--`，转换工具把书名「（精）--中华经典名著」原样抄进 opf 的注释，DOMParser 便判整份文件无效。同一根因在 FB2 里不报错，而是丢掉出错处之后的正文。章节显示仍按原来的方式退回 HTML，不改成修注释后按 XHTML 解析，以免已有划线的位置（CFI）变动。其他不合规之处照旧报错。检查：`node tools/engine-xml-check.mjs [真书]` |

## 运行环境基线（12-19）

华为等手机的系统 WebView 较旧（没有谷歌服务，WebView 不随商店更新），开书报「Object.groupBy is not a function」。
foliate-js 和 pdf.js 的现代构建都按最新 Chromium 写。处理方式（不改上游代码）：

- `assets/reader/compat.js`：在引擎之前加载，按规范补上 foliate / bridge 用到、较旧 WebView 缺的内置函数（Object.groupBy、Map.groupBy、at、findLast(Index)、Object.hasOwn、replaceAll）；已有的不动。
- `vendor/pdfjs/pdf.mjs`、`pdf.worker.mjs` 换成 pdfjs-dist 5.5.207 的 **legacy 构建**（自带 core-js，主线程和 worker 都补齐）。升级 pdf.js 时同样取 `legacy/build/`。
- 基线 Chrome 89（引擎用了模块顶层 await，再老的连脚本都解析不了）。`test/reader/engine_baseline_test.dart` 扫描引擎代码：用到基线之后的新内置函数又没在 compat.js 补上就失败；同时检查 pdf.js 是 legacy 构建、compat.js 先于 bridge.js 加载。
- 引擎报错随附系统 WebView 内核版本（bridge.js `fail` 的 `webview` 字段），诊断里能直接看到是哪个版本的 WebView。

