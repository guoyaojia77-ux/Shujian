// 书笺 · 阅读引擎桥。协议见 lib/contracts/reader_bridge.dart
import './foliate/view.js'
import { Overlayer } from './foliate/overlayer.js'

const post = (type, data = {}) => {
    try { Shujian.postMessage(JSON.stringify({ type, ...data })) }
    catch (e) { console.error('postMessage failed', e) }
}
// 系统 WebView 的内核版本：引擎报错多半和它有关（老 WebView 缺新函数），随错误一起报，诊断里一眼能看到
const WEBVIEW = (navigator.userAgent.match(/Chrome\/[\d.]+/) ?? [navigator.userAgent])[0]
const fail = (stage, e) => post('error', {
    stage, message: String(e?.message ?? e), stack: String(e?.stack ?? ''), webview: WEBVIEW,
})
// 真正抛出的异常带 Error 对象 → 报给 Flutter 显示原话。
// 没有 Error 对象的是浏览器通报（如键盘弹起时的「ResizeObserver loop completed with undelivered
// notifications」：规范要求的提示，表示部分尺寸通知顺延到下一帧，没有东西失败）→ 只写控制台，logcat 可查。
window.addEventListener('error', e => {
    if (e.error) fail('window', e.error)
    else console.warn('[bridge] 浏览器通报（非异常）：', e.message)
})
window.addEventListener('unhandledrejection', e => fail('promise', e.reason))
// 不影响读书的问题：交给 Flutter 记进诊断日志（引擎里的补丁代码用 globalThis.shujianWarn 报）
globalThis.shujianWarn = (stage, e) => post('warn', { stage, message: String(e?.message ?? e) })

// 五色：浅色用半透明底色，深色背景下同样可读（overlayer 用 mix-blend-mode）
const COLORS = {
    yellow: '#F7D154', green: '#8FD19E', blue: '#8EC5F2',
    pink: '#F4A3C0', purple: '#C3A6F0',
}

let view = null
let style = {}
let stylesInitialized = false
let lastLayoutKey = ''
let lastCheckedFontSize = null // 上次做过「字号跟不跟」检查的字号：只在用户改了字号时查一次
let lastSwipeAt = 0
const annotations = new Map() // value -> {value, color, style}
let selectionTimer = null
let lastSelectionKey = ''

const formatLang = x => !x ? '' : typeof x === 'string' ? x : x[Object.keys(x)[0]] ?? ''
const formatContributor = c => Array.isArray(c)
    ? c.map(formatContributor).filter(Boolean).join('、')
    : typeof c === 'string' ? c : formatLang(c?.name)

const setAttrIfChanged = (el, name, val) => {
    if (el.getAttribute(name) !== val) el.setAttribute(name, val)
}

const fontFormatOf = url => {
    const u = String(url).toLowerCase()
    if (u.endsWith('.otf')) return 'opentype'
    if (u.endsWith('.woff2')) return 'woff2'
    return 'truetype'
}

const cssFor = s => {
    const customFace = s.fontUrl && s.fontCssFamily
        ? `@font-face { font-family: "${String(s.fontCssFamily).replace(/"/g, '')}"; src: url("${String(s.fontUrl).replace(/"/g, '')}") format("${fontFormatOf(s.fontUrl)}"); font-display: swap; }\n`
        : ''
    const fontStack = s.fontUrl && s.fontCssFamily
        ? `"${String(s.fontCssFamily).replace(/"/g, '')}", ${s.fontFallback === 'sans-serif'
            ? '"Noto Sans CJK SC", "Source Han Sans SC", sans-serif'
            : '"Noto Serif CJK SC", "Source Han Serif SC", "Songti SC", serif'}`
        : s.fontFamily === 'sans'
            ? '"Noto Sans CJK SC", "Source Han Sans SC", sans-serif'
            : '"Noto Serif CJK SC", "Source Han Serif SC", "Songti SC", serif'
    return `${customFace}
    html { color-scheme: ${isDark(s.background) ? 'dark' : 'light'}; }
    /* 书页里不刷底色，纸色由外层页面（applyStyle）垫着：
       - 不用 background 简写：简写会把书自己的 background-image 一起清掉；
       - 也不刷纸色：html 一有底色，body 的背景就不再铺满画布、只画在 body 那一小块里，
         foliate 已经搬到外层 #background 的整页图又被纸色盖住。
       多看式「全面屏插画页」（body 背景图 + 隐藏标题）两种写法都会变成一张白纸（遮天 12-14）。
       仿真翻页的快照由原生截整个 WebView，外层纸色一起进图，不受影响。 */
    html, body {
        background-color: transparent !important;
        color: ${s.foreground} !important;
        -webkit-tap-highlight-color: transparent;
    }
    body * { color: inherit !important; background-color: transparent !important; }
    body {
        font-size: var(--sj-font-size, ${s.fontSize}px) !important;
        font-weight: ${s.bold ? 600 : 'inherit'} !important;
        letter-spacing: ${s.letterSpacing ?? 0}em !important;
        font-family: ${fontStack} !important;
    }
    p, li, blockquote, dd, div {
        line-height: ${s.lineHeight} !important;
        text-align: ${s.justify === false ? 'start' : 'justify'};
        widows: 2; orphans: 2;
    }
    img, svg { max-width: 100%; height: auto; }
    a:link { color: ${isDark(s.background) ? '#9BB8E0' : '#3A5F8F'} !important; }
    ::selection { background: rgba(194, 63, 42, .28); }
`
}
// ── 字号设置失效检查（12-20 用户反馈「字体大小改不了」）──
// 我们的字号只写在 body 上（var(--sj-font-size)），书里正文的字号若在自己的 CSS / style 属性里写成
// px、pt 这类绝对值，就会压过 body，滑杆怎么拖都不变。这里不改书的样式，只检测并原样报出是哪条规则。
// 检测法：把 --sj-font-size 临时放大 1.5 倍，看正文文字的计算字号跟没跟着变（同一任务里改完立刻还原，不会画出来）。
const ABSOLUTE_FONT_SIZE = /^-?[\d.]+(px|pt|pc|cm|mm|q|in)$|^(xx-small|x-small|small|medium|large|x-large|xx-large|xxx-large)$/i
function textSamples(doc, limit = 240) {
    const out = []
    const walker = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT)
    for (let n = walker.nextNode(); n && out.length < limit; n = walker.nextNode()) {
        const len = n.nodeValue.trim().length
        if (len >= 2 && n.parentElement) out.push({ el: n.parentElement, len })
    }
    return out
}
function cssRulesOf(doc) {
    const rules = []
    const walk = list => {
        for (const r of list ?? []) {
            if (r.cssRules && !r.selectorText) walk(r.cssRules) // @media / @supports / @layer
            else if (r.selectorText && r.style?.fontSize) rules.push(r)
        }
    }
    for (const sheet of doc.styleSheets) {
        try { walk(sheet.cssRules) } catch { /* 跨源样式表读不了规则，跳过 */ }
    }
    return rules
}
// 从这个元素往上找，第一个「自己定了绝对字号」的祖先及那条规则（style 属性优先于样式表；同元素取最后一条）
function fixedFontRuleFor(el, rules) {
    for (let e = el; e && e.localName !== 'html'; e = e.parentElement) {
        const inline = e.style?.fontSize
        if (inline && ABSOLUTE_FONT_SIZE.test(inline.trim())) return `<${e.localName}${e.className ? ' class="' + e.className + '"' : ''} style="font-size: ${inline}">`
        let hit = null
        for (const r of rules) {
            if (/--sj-font-size|\.sj-/.test(r.cssText)) continue // 我们自己的样式
            let ok = false
            try { ok = e.matches(r.selectorText) } catch { /* 书里有当前内核不认识的选择器 */ }
            if (ok) hit = r
        }
        if (hit) {
            const v = hit.style.fontSize.trim()
            // 最近的一条是相对单位（em/%）就说明这一层跟着父级走，继续往上找
            if (ABSOLUTE_FONT_SIZE.test(v)) return `${hit.selectorText} { font-size: ${v}${hit.style.getPropertyPriority('font-size') ? ' !important' : ''} }`
        }
        if (e.localName === 'body') break
    }
    return null
}
function reportFixedFontSize(renderer) {
    if (view?.isFixedLayout) return // PDF / 固定版式本来就不随字号重排，不算书的问题
    for (const { doc, index } of renderer.getContents?.() ?? []) {
        if (!doc?.body) continue
        const samples = textSamples(doc)
        if (!samples.length) continue
        const before = samples.map(s => parseFloat(doc.defaultView.getComputedStyle(s.el).fontSize))
        const root = doc.documentElement.style
        const prev = root.getPropertyValue('--sj-font-size')
        root.setProperty('--sj-font-size', `${style.fontSize * 1.5}px`)
        const after = samples.map(s => parseFloat(doc.defaultView.getComputedStyle(s.el).fontSize))
        if (prev) root.setProperty('--sj-font-size', prev); else root.removeProperty('--sj-font-size')

        let total = 0, stuck = 0
        const stuckEls = []
        samples.forEach((s, i) => {
            total += s.len
            if (!(after[i] > before[i] * 1.2)) { stuck += s.len; stuckEls.push(s.el) }
        })
        if (stuck / total < 0.5) continue // 大部分正文跟着变了：个别标题、注释写死字号不算问题
        const rules = cssRulesOf(doc)
        const found = []
        for (const el of stuckEls) {
            const r = fixedFontRuleFor(el, rules)
            if (r && !found.includes(r)) found.push(r)
            if (found.length >= 3) break
        }
        post('fontSizeIgnored', {
            fontSize: style.fontSize,
            ratio: Math.round(stuck / total * 100),
            rules: found,
            section: view?.book?.sections?.[index]?.id ?? String(index ?? ''),
        })
        return
    }
}

function isDark(hex = '#ffffff') {
    const n = parseInt(hex.slice(1), 16)
    const r = n >> 16 & 255, g = n >> 8 & 255, b = n & 255
    return (r * 299 + g * 587 + b * 114) / 1000 < 128
}

function layoutKeyFor(s) {
    return JSON.stringify([
        s.fontSize, s.lineHeight, s.fontFamily, s.fontUrl ?? '', s.fontCssFamily ?? '',
        s.background, s.foreground, s.bold, s.letterSpacing, s.margin, s.justify, s.scrolled,
    ])
}

function applyStyle(s) {
    style = { ...style, ...s }
    document.documentElement.style.background = style.background
    document.body.style.background = style.background
    // 和书页（iframe）的 color-scheme 保持一致：不一致时 Chromium 会给透明 iframe 垫一层不透明底
    const darkPaper = isDark(style.background)
    document.documentElement.style.colorScheme = darkPaper ? 'dark' : 'light'
    // 浅底用正片叠底（实心不盖字），深底叠底会变黑，改为普通混合 + 低不透明度
    const hex = style.background.replace('#', '')
    const lum = (parseInt(hex.slice(0, 2), 16) * 299 + parseInt(hex.slice(2, 4), 16) * 587 + parseInt(hex.slice(4, 6), 16) * 114) / 255000
    const root = document.documentElement.style
    root.setProperty('--overlayer-highlight-blend-mode', lum < 0.4 ? 'normal' : 'multiply')
    root.setProperty('--overlayer-highlight-opacity', lum < 0.4 ? '.38' : '.62')
    if (!view?.renderer) return

    const r = view.renderer
    const wasPreviewing = r.hasAttribute('previewing')
    setAttrIfChanged(r, 'flow', style.scrolled ? 'scrolled' : 'paginated')
    // 翻页、点按翻页、松手回弹都平滑过去；仿真与淡入淡出模式下真实页面瞬间换好，不水平位移
    const instantTurn = style.pageTurn === 'curl' || style.pageTurn === 'fade'
    r.toggleAttribute('animated', !instantTurn)
    r.toggleAttribute('nodrag', instantTurn && !style.scrolled)
    r.toggleAttribute('fade', style.pageTurn === 'fade' && !style.scrolled)
    setAttrIfChanged(r, 'gap', `${style.margin ?? 7}%`)
    setAttrIfChanged(r, 'margin', '56px')
    setAttrIfChanged(r, 'max-inline-size', '720px')
    setAttrIfChanged(r, 'max-column-count', '1')

    const nextKey = layoutKeyFor(style)
    if (!stylesInitialized || wasPreviewing || nextKey !== lastLayoutKey) {
        stylesInitialized = true
        lastLayoutKey = nextKey
        for (const { doc } of r.getContents?.() ?? [])
            doc?.documentElement?.style?.removeProperty('--sj-font-size')
        // 若刚结束字号拖动预览，先在 previewing 状态下更新样式表，再 commitPreview() 触发唯一一次 expand + relocate
        r.setStyles?.(cssFor(style))
        if (wasPreviewing) r.commitPreview?.()
        // 用户改了字号（不是开书时的第一次套样式）：查书里的字跟没跟着变，书自带固定字号就如实报出来
        if (lastCheckedFontSize !== null && lastCheckedFontSize !== style.fontSize) {
            try { reportFixedFontSize(r) } catch (e) { shujianWarn('fontSizeCheck', e) }
        }
        lastCheckedFontSize = style.fontSize
    }
    // 固定版式（PDF）封面陈列；书名取元数据，没有就只留白不配字（不拿文件名冒充书名）
    if (view.isFixedLayout && view.book) r.plateCaption = {
        title: shelf.title || formatLang(view.book.metadata?.title).trim(),
        author: shelf.author || formatContributor(view.book.metadata?.author),
        color: style.foreground,
    }
    lineGuide.configure(style.lineGuide ?? 'off', darkPaper, style.lineGuideDim)
}

// 拖动字号滑杆时只改 CSS 变量，不触发 paginator.setStyles / expand / relocate（补丁 P8）
function previewFontSize({ fontSize }) {
    if (typeof fontSize !== 'number' || !view?.renderer) return
    style = { ...style, fontSize }
    if (!view.isFixedLayout) view.renderer.setAttribute('previewing', '')
    for (const { doc } of view.renderer.getContents?.() ?? [])
        doc?.documentElement?.style?.setProperty('--sj-font-size', `${fontSize}px`)
    if (lineGuide.isEnabled()) requestAnimationFrame(() => lineGuide.refresh({ instant: true }))
}

// 把 iframe 内的矩形换算成 WebView 视口坐标
function outerRect(range, doc) {
    const frame = doc.defaultView?.frameElement
    const f = frame?.getBoundingClientRect() ?? { left: 0, top: 0 }
    // 跨页选区有一截在前一页（屏外）：只量屏上看得见的那几段，菜单才会贴着看得见的字
    const W = window.innerWidth, H = window.innerHeight
    let l = Infinity, t = Infinity, r = -Infinity, b = -Infinity
    for (const x of range.getClientRects()) {
        if (!x.width && !x.height) continue
        if (x.right + f.left <= 0 || x.left + f.left >= W || x.bottom + f.top <= 0 || x.top + f.top >= H) continue
        l = Math.min(l, x.left); t = Math.min(t, x.top); r = Math.max(r, x.right); b = Math.max(b, x.bottom)
    }
    if (l === Infinity) {
        const x = range.getBoundingClientRect()
        return { x: x.left + f.left, y: x.top + f.top, w: x.width, h: x.height }
    }
    return { x: l + f.left, y: t + f.top, w: r - l, h: b - t }
}

// 划线合并（学 Apple 图书）：新选区和书上已有的划线有重叠，就并成一条。
// 只看同一章里画在书上的（annotations 里的）；返回并集的位置、原文，以及被并进来的那些划线的位置。
function mergeWithExisting(index, range) {
    const absorbed = []
    const union = range.cloneRange()
    for (const a of annotations.values()) {
        if (a.cfi || a.flash) continue
        let r
        try {
            const { index: i, anchor } = view.resolveCFI(a.value)
            if (i !== index) continue
            const doc = view.renderer.getContents().find(c => c.index === i)?.doc
            r = doc && anchor(doc)
        } catch { continue }
        if (!r?.startContainer) continue
        const overlaps = range.compareBoundaryPoints(Range.START_TO_END, r) > 0
            && range.compareBoundaryPoints(Range.END_TO_START, r) < 0
        if (!overlaps) continue
        absorbed.push(a.value)
        if (union.compareBoundaryPoints(Range.START_TO_START, r) > 0) union.setStart(r.startContainer, r.startOffset)
        if (union.compareBoundaryPoints(Range.END_TO_END, r) < 0) union.setEnd(r.endContainer, r.endOffset)
    }
    if (!absorbed.length) return null
    return { cfiRange: view.getCFI(index, union), text: rangeText(union), absorbed }
}

// 区间的纯文本，段与段之间空一行——和选区文字（selection.toString）一个样子。
// Range.toString 不分段（浏览器实测：两段直接连在一起），并起来的划线原文要和单独划的一致。
const BLOCK = /^(P|DIV|H[1-6]|LI|BLOCKQUOTE|PRE|SECTION|ARTICLE|TR|DD|DT|FIGCAPTION)$/
function rangeText(range) {
    const root = range.commonAncestorContainer
    const doc = root.ownerDocument ?? root
    const walker = doc.createTreeWalker(root.nodeType === 3 ? root.parentNode : root, NodeFilter.SHOW_TEXT)
    let out = '', lastBlock = null
    for (let n = walker.nextNode(); n; n = walker.nextNode()) {
        if (!range.intersectsNode(n)) continue
        const s = n === range.startContainer ? range.startOffset : 0
        const e = n === range.endContainer ? range.endOffset : n.length
        const t = n.data.slice(s, e)
        if (!t) continue
        let b = n.parentNode
        while (b && b.nodeType === 1 && !BLOCK.test(b.nodeName.toUpperCase())) b = b.parentNode
        if (lastBlock && b !== lastBlock && out && !out.endsWith('\n')) out += '\n\n'
        lastBlock = b
        out += t
    }
    return out || range.toString()
}

// 封面 / 整页插图：只有一张图、几乎没有字的页。照实体书的陈列方式：四周留白、圆角投影、居中；
// 书开头的那张封面下面再用正式排版写书名与作者（视觉 v2「内容要有呼吸感」）。
const SVG_COMPLEX = 'path, rect, circle, ellipse, line, polyline, polygon, text, tspan, foreignObject, use'
function presentImagePage(doc, index) {
    const body = doc.body
    if (!body || doc.documentElement.classList.contains('sj-plate')) return
    const media = body.querySelectorAll('img, svg')
    if (media.length !== 1 || (body.textContent ?? '').trim().length > 30) return
    const img = media[0]
    // SVG 封面（<svg><image/></svg>）换成普通 <img>：SVG 自带 100% 宽高，框会比图片高，上下露出底色。
    // 只处理「纯单图包装」的 SVG；多图 / 带矢量或文字的精排 SVG 原样保留，不加 sj-plate 也不替换。
    let resolvedSvgHref = null
    if (img.localName === 'svg') {
        const pics = img.querySelectorAll('image')
        if (pics.length !== 1 || img.querySelector(SVG_COMPLEX)) return
        const pic = pics[0]
        const raw = (pic.getAttribute('href') ?? pic.getAttributeNS('http://www.w3.org/1999/xlink', 'href') ?? '').trim()
        if (!raw || raw.startsWith('#')) return
        try {
            resolvedSvgHref = new URL(raw, doc.baseURI).href
        } catch {
            // 书内资源未在 manifest 登记或地址无效时，blob 文档无法解析相对路径：记诊断并保留原页，不半途破坏 DOM
            shujianWarn('presentImagePage', `跳过无法解析的 SVG 图片地址: ${raw}`)
            return
        }
    }
    doc.documentElement.classList.add('sj-plate')
    const css = doc.createElement('style')
    css.textContent = `
        html.sj-plate, html.sj-plate body { height: 100% !important; margin: 0 !important; padding: 0 !important; }
        html.sj-plate body {
            display: flex !important; flex-direction: column !important;
            align-items: center !important; justify-content: center !important;
            box-sizing: border-box !important; padding: 9vh 0 7vh !important; gap: 0 !important;
        }
        html.sj-plate body > *:not(.sj-caption) { margin: 0 !important; padding: 0 !important; text-align: center !important; max-width: 100% !important; }
        html.sj-plate .sj-frame {
            max-width: 76% !important; max-height: 66vh !important; width: auto !important; height: auto !important;
            object-fit: contain !important; border-radius: 6px !important;
            box-shadow: 0 1px 2px rgba(0,0,0,.18), 0 14px 34px rgba(0,0,0,.22) !important;
        }
        .sj-caption { margin-top: 5.5vh !important; text-align: center !important; user-select: none !important;
            -webkit-user-select: none !important; pointer-events: none !important; max-width: 80% !important; }
        .sj-caption, .sj-caption * { text-align: center !important; text-indent: 0 !important; }
        .sj-caption .t { font-family: "Noto Serif CJK SC", "Source Han Serif SC", serif !important;
            font-size: 19px !important; font-weight: 600 !important; letter-spacing: .06em !important; line-height: 1.4 !important; }
        .sj-caption .a { margin-top: 10px !important; font-size: 13px !important; letter-spacing: .12em !important; opacity: .55 !important; }
        .sj-caption .rule { display: block !important; width: 28px !important; height: 1px !important;
            margin: 14px auto 0 !important; background: currentColor !important; opacity: .3 !important; }
    `
    doc.head?.append(css)
    let frame = img
    if (resolvedSvgHref) {
        frame = doc.createElement('img')
        frame.src = resolvedSvgHref
        frame.alt = ''
        img.replaceWith(frame)
    }
    frame.classList.add('sj-frame')
    // 只给书开头的封面配题名（插图页只留白不配字）
    const meta = view?.book?.metadata
    if (index > 1 || !meta) return
    const title = shelf.title || formatLang(meta.title)
    const author = shelf.author || formatContributor(meta.author)
    if (!title) return
    const cap = doc.createElement('div')
    cap.className = 'sj-caption'
    const t = doc.createElement('div'); t.className = 't'; t.textContent = title
    cap.append(t)
    if (author) {
        const rule = doc.createElement('div'); rule.className = 'rule'; cap.append(rule)
        const a = doc.createElement('div'); a.className = 'a'; a.textContent = author; cap.append(a)
    }
    body.append(cap)
}

function attachDoc(doc, index) {
    if (!view?.isFixedLayout) {
        try { presentImagePage(doc, index) } catch (e) { fail('presentImagePage', e) }
    }
    // 固定版式（PDF）页面没有文字层内容时告诉 Dart：这页只能看、不能划（P-02）
    // 固定版式（PDF/漫画）上游只有点击翻页，没有横滑：这里补上（有选区时不算翻页）
    if (view?.isFixedLayout) {
        let sx = 0, sy = 0, st = 0
        doc.addEventListener('touchstart', e => {
            const t = e.changedTouches[0]; sx = t.screenX; sy = t.screenY; st = e.timeStamp
        }, { passive: true })
        doc.addEventListener('touchend', e => {
            if (style.pageTurn === 'curl') return // 仿真模式由卷页层接手
            const sel = doc.getSelection()
            if (sel && !sel.isCollapsed) return
            const t = e.changedTouches[0]
            const dx = t.screenX - sx, dy = t.screenY - sy
            if (e.timeStamp - st < 600 && Math.abs(dx) > 48 && Math.abs(dx) > Math.abs(dy) * 1.5) {
                lastSwipeAt = performance.now()
                if (style.pageTurn === 'fade') fadeTurn(dx < 0 ? 1 : -1)
                else dx < 0 ? view.next() : view.prev()
            }
        }, { passive: true })
    }
    // 淡入淡出翻页（流式排版）：轻扫不拖动位移，松手即排队完成一次淡出淡入，不许停半路
    let fadeTouch = null
    doc.addEventListener('touchstart', e => {
        if (style.pageTurn !== 'fade' || style.scrolled || view?.isFixedLayout || e.touches.length > 1) {
            fadeTouch = null
            return
        }
        const t = e.changedTouches[0]
        fadeTouch = { x: t.screenX, y: t.screenY, t: e.timeStamp }
    }, { passive: true })
    doc.addEventListener('touchend', e => {
        if (!fadeTouch) return
        const start = fadeTouch
        fadeTouch = null
        if (style.pageTurn !== 'fade' || style.scrolled) return
        const sel = doc.getSelection()
        if (sel && !sel.isCollapsed) return
        const t = e.changedTouches[0]
        const dx = t.screenX - start.x, dy = t.screenY - start.y
        if (e.timeStamp - start.t < 700 && Math.abs(dx) > 36 && Math.abs(dx) > Math.abs(dy) * 1.2) {
            lastSwipeAt = performance.now()
            fadeTurn(dx < 0 ? 1 : -1)
        }
    }, { passive: true })
    doc.addEventListener('touchcancel', () => { fadeTouch = null }, { passive: true })
    if (view?.isFixedLayout) setTimeout(() => {
        const text = doc.querySelector('.textLayer')?.textContent ?? doc.body?.textContent ?? ''
        post('pageText', { index, hasText: text.trim().length > 0 })
    }, 1500)
    const emitSelection = () => {
        const sel = doc.getSelection()
        if (!sel || sel.isCollapsed || sel.rangeCount === 0) {
            if (lastSelectionKey) { lastSelectionKey = ''; post('selectionCleared') }
            return
        }
        const range = sel.getRangeAt(0)
        const text = sel.toString()
        if (!text.trim()) return
        let cfiRange
        try { cfiRange = view.getCFI(index, range) }
        catch (e) { fail('getCFI', e); return }
        const key = cfiRange
        if (key === lastSelectionKey) return
        lastSelectionKey = key
        let merge = null
        try { merge = mergeWithExisting(index, range) }
        catch (e) { fail('mergeWithExisting', e) }
        post('selection', { cfiRange, text, rect: outerRect(range, doc), merge })
    }
    doc.addEventListener('selectionchange', () => {
        clearTimeout(selectionTimer)
        selectionTimer = setTimeout(emitSelection, 350)
    })
    // 仿真翻页：这里只判断「这是一次横滑」并报 start；之后的移动 / 松手 / 取消全由 Flutter 的 Listener 接
    // （根因：翻到新章时旧 iframe 被换掉，手指下的文档没了，touchend 永远不来，书页卡在半路且之后都翻不动）。
    // 坐标是 WebView 视口里的 CSS 像素，等于 Flutter 逻辑像素。
    let curl = null
    const toView = t => {
        const fr = doc.defaultView?.frameElement?.getBoundingClientRect() ?? { left: 0, top: 0 }
        return { x: t.clientX + fr.left, y: t.clientY + fr.top }
    }
    doc.addEventListener('touchstart', e => {
        if (style.pageTurn !== 'curl' || style.scrolled || e.touches.length > 1) { curl = null; return }
        const p = toView(e.changedTouches[0])
        curl = { x0: p.x, y0: p.y, started: false }
    }, { passive: true })
    doc.addEventListener('touchmove', e => {
        if (!curl || curl.started) return
        const sel = doc.getSelection()
        if (sel && !sel.isCollapsed) { curl = null; return }
        const p = toView(e.changedTouches[0])
        const dx = p.x - curl.x0, dy = p.y - curl.y0
        if (Math.abs(dx) < 12 || Math.abs(dx) < Math.abs(dy)) return
        curl.started = true
        post('curl', { phase: 'start', dir: dx < 0 ? 1 : -1, x: p.x, y: p.y, x0: curl.x0, y0: curl.y0 })
    }, { passive: true })
    doc.addEventListener('touchend', () => { curl = null }, { passive: true })
    doc.addEventListener('touchcancel', () => { curl = null }, { passive: true })
    // 上下滚动：滚到章末继续上拉 → 下一章；章首继续下拉 → 上一章（引擎一次只排一章，章与章之间靠这里接上）
    let pullY = null
    doc.addEventListener('touchstart', e => { pullY = e.changedTouches[0]?.screenY ?? null }, { passive: true })
    doc.addEventListener('touchend', e => {
        if (!style.scrolled || pullY == null || !view?.renderer) return
        const sel = doc.getSelection()
        if (sel && !sel.isCollapsed) return
        const dy = pullY - (e.changedTouches[0]?.screenY ?? pullY)
        const r = view.renderer
        if (dy > 70 && r.end >= r.viewSize - 2) hopSection(1)
        else if (dy < -70 && r.start <= 1) hopSection(-1)
    }, { passive: true })
    doc.addEventListener('click', e => {
        if (e.defaultPrevented) return
        if (performance.now() - lastSwipeAt < 350) return
        const sel = doc.getSelection()
        if (sel && !sel.isCollapsed) return
        if (e.target.closest?.('a[href]')) return
        const frame = doc.defaultView?.frameElement
        const f = frame?.getBoundingClientRect() ?? { left: 0 }
        const x = e.clientX + f.left
        const w = window.innerWidth
        const zone = x < w * 0.28 ? 'left' : x > w * 0.72 ? 'right' : 'center'
        const y = (e.clientY + (f.top ?? 0)) / window.innerHeight
        // 先让 overlayer 的命中检测跑（它也在 click 上），稍后再判定是否为空白点击
        setTimeout(() => { if (!annotationJustTapped) post('tap', { zone, y }) ; annotationJustTapped = false }, 0)
    })
    doc.fonts?.ready?.then(() => {
        if (lineGuide.isEnabled()) requestAnimationFrame(() => lineGuide.refresh({ instant: true }))
    })
}
let annotationJustTapped = false

// 淡入淡出翻页（新 PageTurn）：120ms 淡出 + 非动画切页（P9） + 100ms 淡入（总 ≤ 220ms），
// FIFO 队列保证连点不丢不叠；finally 兜底 opacity=1，永不停在半路。
const fadeQueue = []
let fadeRunning = false
async function fadeTurn(dir) {
    if (!view) return
    fadeQueue.push(dir > 0 ? 1 : -1)
    if (fadeRunning) return
    fadeRunning = true
    const reduced = window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches
    try {
        while (fadeQueue.length > 0 && view) {
            const d = fadeQueue.shift()
            if (!view.isFixedLayout && ((d < 0 && view.renderer?.atStart) || (d > 0 && view.renderer?.atEnd)))
                continue
            try {
                if (reduced) {
                    await (d > 0 ? view.next() : view.prev())
                    continue
                }
                for (const a of view.getAnimations?.() ?? []) a.cancel()
                const outAnim = view.animate(
                    [{ opacity: 1 }, { opacity: 0 }],
                    { duration: 120, easing: 'ease-out', fill: 'forwards' },
                )
                await outAnim.finished.catch(() => {})
                view.style.opacity = '0'
                outAnim.cancel()
                await (d > 0 ? view.next() : view.prev())
                await new Promise(r => requestAnimationFrame(r))
                view.style.opacity = '1'
                const inAnim = view.animate(
                    [{ opacity: 0 }, { opacity: 1 }],
                    { duration: 100, easing: 'ease-in' },
                )
                await inAnim.finished.catch(() => {})
            } catch (e) {
                fail('fadeTurn', e)
            } finally {
                for (const a of view?.getAnimations?.() ?? []) a.cancel()
                if (view) view.style.opacity = '1'
            }
        }
    } finally {
        fadeRunning = false
        if (view) view.style.opacity = '1'
    }
}

// 逐行导读模块：在顶层文档铺一层 pointer-events:none 的 SVG 遮罩（不改书页 DOM 流），
// 用 Range.getClientRects 求当前页可见文本行盒并合并成行，当前行镂空亮条、其余按档位压暗。
// 压暗多少只由 Dart 的 LineGuide.dimOpacity 决定（随 style.lineGuideDim 传进来），这里不另存一份。
const LINE_GUIDE_MODES = ['high', 'mid', 'low', 'none']
const lineGuide = (() => {
    const NS = 'http://www.w3.org/2000/svg'
    let mode = 'off'
    let dimOpacity = 0
    // 遮罩出现/消失/换档时告诉 Flutter 当前压暗多少：书页外的状态栏那条由 Flutter 按同一值压暗，不留亮边
    let shownDim = -1
    const show = on => {
        if (svg) svg.style.display = on ? 'block' : 'none'
        const d = on ? dimOpacity : 0
        if (d !== shownDim) { shownDim = d; post('lineGuideDim', { opacity: d }) }
    }
    let darkPaper = false
    let lines = []
    let index = 0
    let pendingEdge = null // 'first' | 'last' | null
    let svg = null, cutout = null, dim = null, band = null
    let currentBox = null
    let animRaf = 0

    function ensureOverlay() {
        if (svg) return
        svg = document.createElementNS(NS, 'svg')
        svg.id = 'sj-line-guide'
        Object.assign(svg.style, {
            position: 'fixed', inset: '0', width: '100%', height: '100%',
            pointerEvents: 'none', zIndex: '10', display: 'none',
        })
        const defs = document.createElementNS(NS, 'defs')
        const mask = document.createElementNS(NS, 'mask')
        mask.id = 'sj-lg-mask'
        const full = document.createElementNS(NS, 'rect')
        full.setAttribute('x', '0'); full.setAttribute('y', '0')
        full.setAttribute('width', '100%'); full.setAttribute('height', '100%')
        full.setAttribute('fill', 'white')
        cutout = document.createElementNS(NS, 'rect')
        cutout.setAttribute('rx', '8'); cutout.setAttribute('ry', '8')
        cutout.setAttribute('fill', 'black')
        mask.append(full, cutout)
        defs.append(mask)

        dim = document.createElementNS(NS, 'rect')
        dim.setAttribute('x', '0'); dim.setAttribute('y', '0')
        dim.setAttribute('width', '100%'); dim.setAttribute('height', '100%')
        dim.setAttribute('fill', '#000000')
        dim.setAttribute('mask', 'url(#sj-lg-mask)')

        band = document.createElementNS(NS, 'rect')
        band.setAttribute('rx', '8'); band.setAttribute('ry', '8')
        band.setAttribute('stroke-width', '1')

        svg.append(defs, dim, band)
        document.body.append(svg)
    }

    function applyBox(b) {
        currentBox = b
        const x = b.left.toFixed(1), y = b.top.toFixed(1)
        const w = Math.max(0, b.right - b.left).toFixed(1)
        const h = Math.max(0, b.bottom - b.top).toFixed(1)
        for (const el of [cutout, band]) {
            el.setAttribute('x', x); el.setAttribute('y', y)
            el.setAttribute('width', w); el.setAttribute('height', h)
        }
    }

    function animateTo(target, smooth) {
        if (animRaf) { cancelAnimationFrame(animRaf); animRaf = 0 }
        const reduced = window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches
        if (!smooth || reduced || !currentBox) {
            applyBox(target)
            return
        }
        const from = { ...currentBox }
        const start = performance.now()
        const dur = 95
        const tick = now => {
            const p = Math.min(1, (now - start) / dur)
            const k = 1 - (1 - p) * (1 - p)
            applyBox({
                left: from.left + (target.left - from.left) * k,
                right: from.right + (target.right - from.right) * k,
                top: from.top + (target.top - from.top) * k,
                bottom: from.bottom + (target.bottom - from.bottom) * k,
            })
            if (p < 1) animRaf = requestAnimationFrame(tick)
            else animRaf = 0
        }
        animRaf = requestAnimationFrame(tick)
    }

    function computeLines() {
        const content = view?.renderer?.getContents?.()?.[0]
        const doc = content?.doc
        if (!doc?.body || doc.documentElement.classList.contains('sj-plate')) return []
        const frame = doc.defaultView?.frameElement
        const fr = frame?.getBoundingClientRect() ?? { left: 0, top: 0 }
        const vw = window.innerWidth, vh = window.innerHeight
        const rects = []
        const range = doc.createRange()
        const walker = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT)
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            if (!node.nodeValue || !node.nodeValue.trim()) continue
            const el = node.parentElement
            if (!el) continue
            const tag = el.localName
            if (tag === 'script' || tag === 'style' || tag === 'noscript' || tag === 'template') continue
            if (el.closest?.('.sj-caption')) continue
            range.selectNodeContents(node)
            for (const r of range.getClientRects()) {
                if (r.width < 1 || r.height < 1) continue
                const left = r.left + fr.left, right = r.right + fr.left
                const top = r.top + fr.top, bottom = r.bottom + fr.top
                const cx = (left + right) / 2, cy = (top + bottom) / 2
                if (cx < 2 || cx > vw - 2 || cy < 2 || cy > vh - 2) continue
                rects.push({ left, right, top, bottom })
            }
        }
        if (rects.length === 0) return []
        rects.sort((a, b) => a.top - b.top || a.left - b.left)
        const merged = []
        for (const r of rects) {
            const cy = (r.top + r.bottom) / 2
            const h = r.bottom - r.top
            let hit = null
            for (let i = merged.length - 1; i >= 0; i--) {
                const m = merged[i]
                const mcy = (m.top + m.bottom) / 2
                const mh = m.bottom - m.top
                if (Math.abs(cy - mcy) <= Math.min(h, mh) * 0.55) { hit = m; break }
                if (r.top - m.bottom > Math.max(h, mh)) break
            }
            if (hit) {
                hit.top = Math.min(hit.top, r.top)
                hit.bottom = Math.max(hit.bottom, r.bottom)
                hit.left = Math.min(hit.left, r.left)
                hit.right = Math.max(hit.right, r.right)
            } else {
                merged.push({ ...r })
            }
        }
        merged.sort((a, b) => a.top - b.top)
        let colLeft = Infinity, colRight = -Infinity
        for (const m of merged) {
            if (m.left < colLeft) colLeft = m.left
            if (m.right > colRight) colRight = m.right
        }
        const x1 = Math.max(8, colLeft - 10)
        const x2 = Math.min(vw - 8, colRight + 10)
        return merged.map(m => {
            const padY = Math.max(2, (m.bottom - m.top) * 0.14)
            return {
                left: x1,
                right: Math.max(x2, x1 + 24),
                top: Math.max(2, m.top - padY),
                bottom: Math.min(vh - 2, m.bottom + padY),
            }
        })
    }

    function render(smooth) {
        ensureOverlay()
        if (mode === 'off' || lines.length === 0) {
            show(false)
            return
        }
        show(true)
        const opacity = dimOpacity
        dim.setAttribute('fill-opacity', String(opacity))
        if (mode === 'none') {
            band.setAttribute('fill', darkPaper ? 'rgba(255,255,255,0.11)' : 'rgba(194,63,42,0.08)')
            band.setAttribute('stroke', darkPaper ? 'rgba(255,255,255,0.28)' : 'rgba(194,63,42,0.28)')
        } else {
            band.setAttribute('fill', darkPaper ? 'rgba(255,255,255,0.04)' : 'rgba(255,255,255,0.07)')
            band.setAttribute('stroke', darkPaper ? 'rgba(255,255,255,0.16)' : 'rgba(0,0,0,0.08)')
        }
        animateTo(lines[index], smooth)
    }

    function refresh({ instant = true } = {}) {
        if (mode === 'off') {
            show(false)
            return
        }
        lines = computeLines()
        if (lines.length === 0) {
            show(false)
            return
        }
        if (pendingEdge === 'first') { index = 0; pendingEdge = null }
        else if (pendingEdge === 'last') { index = lines.length - 1; pendingEdge = null }
        else index = Math.max(0, Math.min(index, lines.length - 1))
        render(!instant)
    }

    return {
        isEnabled: () => mode !== 'off',
        reset() {
            lines = []; index = 0; pendingEdge = null; currentBox = null
            show(false)
        },
        configure(nextMode, dark, dim) {
            const wasOff = mode === 'off'
            mode = LINE_GUIDE_MODES.includes(nextMode) ? nextMode : 'off'
            dimOpacity = Number(dim) || 0
            darkPaper = !!dark
            if (mode === 'off') {
                if (animRaf) { cancelAnimationFrame(animRaf); animRaf = 0 }
                show(false)
                currentBox = null
                return
            }
            if (wasOff) index = 0
            requestAnimationFrame(() => refresh({ instant: wasOff }))
        },
        refresh,
        step(delta) {
            if (mode === 'off') return
            if (lines.length === 0) lines = computeLines()
            if (lines.length === 0) {
                pendingEdge = delta > 0 ? 'first' : 'last'
                post('lineGuideTurn', { dir: delta > 0 ? 1 : -1 })
                return
            }
            const next = index + (delta > 0 ? 1 : -1)
            if (next >= lines.length) {
                pendingEdge = 'first'
                post('lineGuideTurn', { dir: 1 })
                return
            }
            if (next < 0) {
                pendingEdge = 'last'
                post('lineGuideTurn', { dir: -1 })
                return
            }
            index = next
            render(true)
        },
    }
})()

window.addEventListener('resize', () => {
    if (lineGuide.isEnabled()) requestAnimationFrame(() => lineGuide.refresh({ instant: true }))
})

// 换章时淡出淡入，不是一下闪过去
let hopping = false
async function hopSection(dir) {
    if (hopping) return
    hopping = true
    try {
        view.style.transition = 'opacity 160ms ease'
        view.style.opacity = '0'
        await new Promise(r => setTimeout(r, 160))
        await (dir > 0 ? view.next() : view.prev())
    } catch (e) { fail('hopSection', e) }
    finally {
        view.style.opacity = '1'
        hopping = false
    }
}

function tocTree(items = []) {
    return items.map(i => ({
        label: (i.label ?? '').trim(), href: i.href ?? '',
        subitems: tocTree(i.subitems ?? []),
    }))
}

// 用 HTTP Range 按需读取的「文件」：只实现 pdf.js 用到的 size / slice().arrayBuffer()
async function remoteFile(url) {
    const head = await fetch(url, { headers: { Range: 'bytes=0-0' } })
    const total = Number(head.headers.get('Content-Range')?.split('/')[1])
    if (!head.ok || !total) throw new Error(`读取文件失败：${head.status} ${head.statusText}`)
    const name = decodeURIComponent(new URL(url).pathname.split('/').pop())
    const slice = (begin, end = total) => ({
        arrayBuffer: async () => {
            const r = await fetch(url, { headers: { Range: `bytes=${begin}-${end - 1}` } })
            if (r.status !== 206) throw new Error(`分段读取失败：${r.status} ${r.statusText}`)
            return r.arrayBuffer()
        },
    })
    return { name, size: total, slice }
}

async function makeSource(url) {
    if (/\.pdf$/i.test(new URL(url).pathname)) {
        const { makePDF } = await import('./foliate/pdf.js')
        return makePDF(await remoteFile(url))
    }
    return url
}

let shelf = { title: '', author: '' } // 书库里的书名/作者，封面题名以它为准

async function open({ url, lastCfi, annotations: list = [], style: s, title = '', author = '' }) {
    shelf = { title, author }
    try {
        view?.close?.(); view?.remove()
        annotations.clear()
        stylesInitialized = false
        lastLayoutKey = ''
        lastCheckedFontSize = null
        fadeQueue.length = 0
        lineGuide.reset()
        view = document.createElement('foliate-view')
        document.body.append(view)
        if (s) style = s
        await view.open(await makeSource(url))
        const { book } = view
        book.transformTarget?.addEventListener('data', ({ detail }) => {
            detail.data = Promise.resolve(detail.data).catch(e => {
                fail('resource', new Error(`资源加载失败 ${detail.name}: ${e?.message}`))
                return ''
            })
        })
        view.addEventListener('load', e => attachDoc(e.detail.doc, e.detail.index))
        // 跨页选字（P11）：顶在页尾停住 → 提示「松手翻页」；翻过去了 → 让外层收起提示
        view.renderer?.addEventListener?.('selection-edge-hold', () => post('selectionEdgeHold'))
        view.renderer?.addEventListener?.('selection-crossed-page', () => post('selectionCrossedPage'))
        view.addEventListener('relocate', e => {
            const d = e.detail
            post('relocate', {
                cfi: d.cfi, fraction: d.fraction ?? 0,
                tocLabel: (d.tocItem?.label ?? '').trim(), tocHref: d.tocItem?.href ?? '',
                pageLabel: d.pageItem?.label ?? null,
                // 「本章还剩 N 页」：paginator 首尾各有一张空白页，所以减 2（固定版式没有这个概念，给 null）
                chapterPagesLeft: view.isFixedLayout ? null
                    : Math.max(0, (view.renderer.pages ?? 2) - 2 - (view.renderer.page ?? 0)),
            })
            if (lineGuide.isEnabled()) requestAnimationFrame(() => lineGuide.refresh({ instant: true }))
        })
        view.addEventListener('create-overlay', e => {
            for (const a of annotations.values()) view.addAnnotation(a)
        })
        view.addEventListener('draw-annotation', e => {
            const { draw, annotation } = e.detail
            if (annotation.flash) return draw(Overlayer.outline, { color: '#C23F2A', width: 3, radius: 4 })
            const color = COLORS[annotation.color] ?? COLORS.yellow
            if (annotation.style === 'underline')
                draw(Overlayer.underline, { color, width: 2.5 })
            else draw(roundedHighlight, { color })
        })
        view.addEventListener('show-annotation', e => {
            annotationJustTapped = true
            const { value, range } = e.detail
            const doc = range?.startContainer?.ownerDocument
            post('annotationTap', { cfiRange: value, rect: doc ? outerRect(range, doc) : null })
        })
        for (const a of list) annotations.set(a.value, a)
        // 不少 EPUB 把封面页标成 linear="no"，引擎就永远翻不到它。照苹果图书：封面是第一页，
        // 从正文开头往回翻就能看到（只放开书首、且确实是封面的那一页）
        const first = book.sections?.[0]
        const coverHref = book.landmarks?.find(m => m.type?.includes('cover'))?.href?.split('#')[0]
        if (first?.linear === 'no' && (/cover/i.test(first.id ?? '') || (coverHref && first.id?.endsWith(coverHref))))
            first.linear = 'yes'
        applyStyle(style)
        await view.init({ lastLocation: lastCfi || null, showTextStart: !lastCfi })
        const fractions = view.getSectionFractions?.() ?? []
        post('opened', {
            title: formatLang(book.metadata?.title),
            author: formatContributor(book.metadata?.author),
            toc: tocTree(book.toc ?? []),
            sectionFractions: fractions,
            fixedLayout: !!view.isFixedLayout,
        })
    } catch (e) { fail('open', e) }
}

async function probe({ url }) {
    try {
        const { makeBook } = await import('./foliate/view.js')
        const src = await makeSource(url)
        const book = typeof src === 'string' ? await makeBook(src) : src
        let coverBase64 = null, coverMime = null
        try {
            const blob = await book.getCover?.()
            if (blob) {
                coverMime = blob.type || 'image/jpeg'
                const buf = new Uint8Array(await blob.arrayBuffer())
                let s = ''
                for (let i = 0; i < buf.length; i += 0x8000)
                    s += String.fromCharCode.apply(null, buf.subarray(i, i + 0x8000))
                coverBase64 = btoa(s)
            }
        } catch (e) { fail('probe-cover', e) }
        post('probed', {
            title: formatLang(book.metadata?.title),
            author: formatContributor(book.metadata?.author),
            coverBase64, coverMime,
        })
        book.destroy?.()
    } catch (e) { fail('probe', e) }
}

let searchToken = 0
async function search({ query }) {
    const token = ++searchToken
    try {
        view.clearSearch()
        let batch = []
        for await (const r of view.search({ query })) {
            if (token !== searchToken) return
            if (r === 'done') break
            if (r.subitems) for (const s of r.subitems)
                batch.push({ cfi: s.cfi, excerpt: s.excerpt, label: r.label ?? '' })
            if (batch.length >= 20) { post('search', { done: false, items: batch }); batch = [] }
        }
        if (token === searchToken) post('search', { done: true, items: batch })
    } catch (e) { fail('search', e) }
}

// 「回到原文」后让那条高亮呼吸闪烁约 1 秒（作者追加 / P-16）
async function flash({ value }) {
    try {
        const key = 'flash:' + value
        const a = { value: key, cfi: value, flash: true } // 名字带前缀避免和高亮同名，位置单独给（补丁 P6）
        for (let i = 0; i < 3; i++) {
            await view.addAnnotation(a)
            await new Promise(r => setTimeout(r, 260))
            await view.deleteAnnotation(a)
            await new Promise(r => setTimeout(r, 160))
        }
    } catch (e) { fail('flash', e) }
}

// 实心圆角高亮（照 Apple Books 实测截图：色块饱和、四角圆，不是半透明淡色）
function roundedHighlight(rects, { color }) {
    const ns = 'http://www.w3.org/2000/svg'
    const g = document.createElementNS(ns, 'g')
    g.setAttribute('fill', color)
    g.style.opacity = 'var(--overlayer-highlight-opacity, .55)'
    g.style.mixBlendMode = 'var(--overlayer-highlight-blend-mode, multiply)'
    for (const { left, top, height, width } of rects) {
        const el = document.createElementNS(ns, 'rect')
        el.setAttribute('x', left - 1); el.setAttribute('y', top)
        el.setAttribute('height', height); el.setAttribute('width', width + 2)
        el.setAttribute('rx', 4)
        g.append(el)
    }
    return g
}

const handlers = {
    open, probe, search, flash,
    goTo: async ({ target, fraction }) => {
        try {
            if (typeof fraction === 'number') await view.goToFraction(fraction)
            else await view.goTo(target)
        } catch (e) { fail('goTo', e) }
    },
    // 上下排版时一次翻「一屏少一点」，留一行上下文，不会读丢；淡入淡出模式走 fadeTurn 队列
    next: () => style.pageTurn === 'fade' && !style.scrolled
        ? fadeTurn(1)
        : view?.next(style.scrolled ? view.renderer.size * .88 : undefined),
    prev: () => style.pageTurn === 'fade' && !style.scrolled
        ? fadeTurn(-1)
        : view?.prev(style.scrolled ? view.renderer.size * .88 : undefined),
    addAnnotation: a => { annotations.set(a.value, a); return view?.addAnnotation(a) },
    removeAnnotation: ({ value }) => {
        const a = annotations.get(value) ?? { value }
        annotations.delete(value)
        return view?.deleteAnnotation(a)
    },
    setStyle: s => applyStyle(s),
    previewFontSize,
    lineGuideStep: ({ delta }) => lineGuide.step(delta),
    clearSearch: () => { searchToken++; view?.clearSearch() },
    // 选区稳定后才夹（原生 ActionMode 信号经 Flutter 转来）：拖把手时脚本一改选区，内核就收掉把手、中断拖动（P10）
    settleSelection: () => view?.renderer?.settleSelection?.(),
    clearSelection: () => {
        lastSelectionKey = ''
        for (const { doc } of view?.renderer?.getContents?.() ?? [])
            doc?.getSelection()?.removeAllRanges()
    },
}

window.bridge = {
    handle(cmd) {
        const h = handlers[cmd.type]
        if (!h) return fail('handle', new Error(`未知命令 ${cmd.type}`))
        Promise.resolve(h(cmd)).catch(e => fail(cmd.type, e))
    },
}
post('ready')
