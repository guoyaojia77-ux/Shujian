// 用无头 Chrome 跑真正的阅读引擎，检查「书里的 XML 注释不合规」时各个解析入口是否正常（foliate 补丁 P15）。
// 用法：node tools/engine-xml-check.mjs [真书路径 ...]
// 合成样例全在内存里生成；真书只读，不复制、不进仓库。任何一项不符就以非 0 退出。
import { spawn } from 'node:child_process'
import { createServer } from 'node:http'
import { mkdtemp, readFile, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { extname, join, resolve, sep } from 'node:path'

const ROOT = resolve(import.meta.dirname, '../assets/reader')
const CHROME = process.env.CHROME ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe'
const books = process.argv.slice(2)
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.wasm': 'application/wasm' }

const server = createServer(async (req, res) => {
    const path = decodeURIComponent(new URL(req.url, 'http://x').pathname)
    const book = path.match(/^\/book\/(\d+)\./)
    const file = book ? books[+book[1]] : resolve(join(ROOT, path))
    if (!file || (!book && !file.startsWith(ROOT + sep))) return res.writeHead(404).end()
    try {
        const body = await readFile(file)
        res.writeHead(200, { 'Content-Type': TYPES[extname(file)] ?? 'application/octet-stream' }).end(body)
    } catch { res.writeHead(404).end() }
})
await new Promise(r => server.listen(0, '127.0.0.1', r))
const origin = `http://127.0.0.1:${server.address().port}`

const profile = await mkdtemp(join(tmpdir(), 'shujian-check-'))
const chrome = spawn(CHROME, ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--window-size=412,915', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] })

let failures = 0
const check = (name, ok, detail = '') => {
    if (!ok) failures++
    console.log(`${ok ? '通过' : '失败'}  ${name}${detail ? `\n      ${String(detail).replace(/\n/g, '\n      ')}` : ''}`)
}

try {
    const port = await new Promise((ok, no) => {
        let err = ''
        chrome.stderr.on('data', d => { err += d; const m = err.match(/DevTools listening on ws:\/\/[^:]+:(\d+)/); if (m) ok(m[1]) })
        chrome.on('exit', c => no(new Error(`Chrome 提前退出（${c}）：${err}`)))
        chrome.on('error', no)
    })
    const page = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(t => t.type === 'page')
    const ws = new WebSocket(page.webSocketDebuggerUrl)
    await new Promise((ok, no) => { ws.onopen = ok; ws.onerror = no })
    let id = 0
    const pending = new Map()
    ws.onmessage = m => { const d = JSON.parse(m.data); pending.get(d.id)?.(d); pending.delete(d.id) }
    const cdp = (method, params = {}) => new Promise((ok, no) => {
        pending.set(++id, d => d.error ? no(new Error(d.error.message)) : ok(d.result))
        ws.send(JSON.stringify({ id, method, params }))
    })
    // 在页面里执行一个异步函数，返回它的结果；抛错时返回 { threw: 原话 }
    const run = async (fn, ...args) => {
        const r = await cdp('Runtime.evaluate', { awaitPromise: true, returnByValue: true,
            expression: `(${fn})(...${JSON.stringify(args)}).catch(e => ({ threw: String(e?.message ?? e) }))` })
        if (r.exceptionDetails) return { threw: r.exceptionDetails.exception?.description ?? r.exceptionDetails.text }
        return r.result.value
    }
    await cdp('Page.enable')
    await cdp('Page.addScriptToEvaluateOnNewDocument', { source: 'if (top === self) { window.msgs = []; window.Shujian = { postMessage: s => msgs.push(JSON.parse(s)) } }' })
    await cdp('Page.navigate', { url: `${origin}/index.html` })
    for (let i = 0; i < 100 && !(await run(async () => typeof bridge !== 'undefined' && typeof bridge.handle === 'function')).valueOf(); i++)
        await new Promise(r => setTimeout(r, 100))

    // ---- 合成 EPUB：每个 XML 入口各放一种不合规注释 ----
    const epub = async ({ opfExtra = '', item = '' } = {}) => {
        const { EPUB } = await import('/foliate/epub.js')
        const xhtml = body => `<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>t</title></head><body>${body}</body></html>`
        const files = {
            'META-INF/container.xml': `<?xml version="1.0"?><!-- a--b --><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="O/c.opf" media-type="application/oebps-package+xml"/></rootfiles></container>`,
            'O/c.opf': `<?xml version="1.0"?><package version="2.0" xmlns="http://www.idpf.org/2007/opf" unique-identifier="u"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="u">1</dc:identifier><dc:title><![CDATA[甲 <!-- x--y --> 乙]]></dc:title><dc:creator>作者--某</dc:creator><dc:language>zh</dc:language>
<!-- <meta content="书名（精）--中华"/> a---b ---><!----></metadata>${opfExtra}<manifest><item id="ncx" href="t.ncx" media-type="application/x-dtbncx+xml"/><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/><item id="s" href="s.svg" media-type="image/svg+xml"/>${item}</manifest><spine toc="ncx"><itemref idref="a"/><itemref idref="s"/></spine></package>`,
            'O/t.ncx': `<?xml version="1.0"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><!-- c--d --><navMap><navPoint id="n"><navLabel><text>第一章</text></navLabel><content src="a.xhtml"/></navPoint></navMap></ncx>`,
            'O/a.xhtml': xhtml('<p>前文</p><!-- e--f --><p>后文</p>'),
            'O/s.svg': `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 9 9"><!-- g--h --><rect id="r" width="9" height="9"/></svg>`,
        }
        const book = await new EPUB({
            loadText: async n => files[n] ?? null,
            loadBlob: async n => new Blob([files[n] ?? '']),
            getSize: n => files[n]?.length ?? 0,
        }).init()
        const svg = await (await fetch(await book.sections[1].load())).text()
        const beforeOpen = (await book.sections[0].createDocument()).documentElement.textContent
        await book.sections[0].load()
        return {
            title: book.metadata.title, toc: book.toc?.[0]?.label, sections: book.sections.length, beforeOpen,
            svgOk: !new DOMParser().parseFromString(svg, 'image/svg+xml').querySelector('parsererror'),
        }
    }
    const r = await run(epub)
    check('EPUB：container / opf 的注释含 -- 也能打开', !r.threw && r.sections === 2, r.threw)
    check('EPUB：CDATA 里长得像注释的正文一字不动', r.title === '甲 <!-- x--y --> 乙', JSON.stringify(r.title))
    check('EPUB：目录（ncx）注释含 -- 时目录不丢', r.toc === '第一章', JSON.stringify(r.toc))
    check('EPUB：SVG 资源注释含 -- 时图片有效', r.svgOk === true)
    check('EPUB：章节注释含 -- 时，没打开过也能取到全文（搜索用）', /前文[\s\S]*后文/.test(r.beforeOpen ?? ''), JSON.stringify(r.beforeOpen))

    const bad = await run(epub, { opfExtra: '<broken>' })
    check('真正损坏的 opf 仍然报错，并保留浏览器原话', /XML parsing error: O\/c\.opf[\s\S]*error on line 2/.test(bad.threw ?? '') && !/double-hyphen/.test(bad.threw), bad.threw ?? '没有报错')

    const fb2 = await run(async () => {
        const { makeFB2 } = await import('/foliate/fb2.js')
        const s = `<?xml version="1.0" encoding="utf-8"?><FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0"><description><title-info><book-title>书</book-title></title-info></description><body><section><p>前文</p></section><!-- a--b --><section><p>后文</p></section></body></FictionBook>`
        const book = await makeFB2(new Blob([s]))
        let text = ''
        for (const x of book.sections) text += (await x.createDocument()).documentElement.textContent
        return { text }
    })
    check('FB2：注释含 -- 时后半本不丢', /前文[\s\S]*后文/.test(fb2.text ?? ''), fb2.threw ?? JSON.stringify(fb2.text))

    // ---- 真书：走 App 同一条路（bridge 的 probe 与 open），再翻到中间、搜一个词 ----
    for (const [i, path] of books.entries()) {
        console.log(`\n真书：${path.split(/[\\/]/).pop()}`)
        const b = await run(async url => {
            const until = async (...types) => {
                for (let n = 0; n < 300; n++) {
                    const m = msgs.find(m => types.includes(m.type) || m.type === 'error')
                    if (m) return m
                    await new Promise(r => setTimeout(r, 100))
                }
                return { type: 'timeout' }
            }
            msgs.length = 0
            bridge.handle({ type: 'probe', url })
            const probed = await until('probed')
            msgs.length = 0
            bridge.handle({ type: 'open', url, lastCfi: null, annotations: [], title: '', author: '', style: {
                fontSize: 19, lineHeight: 1.8, fontFamily: 'serif', background: '#FBFAF7', foreground: '#222222', bold: false,
                letterSpacing: 0, margin: 24, justify: true, scrolled: false, pageTurn: 'fade' } })
            const opened = await until('opened')
            if (probed.coverBase64) probed.coverBase64 = `${probed.coverBase64.length} 字符`
            if (opened.type !== 'opened') return { probed, opened }
            const toc = opened.toc.length
            msgs.length = 0
            bridge.handle({ type: 'goTo', fraction: .5 })
            // 打开时的那次定位通知可能晚到，不能当成跳转结果：等进度真的到了中间
            let middle
            for (let n = 0; n < 300 && !middle; n++) {
                middle = msgs.find(m => m.type === 'error' || (m.type === 'relocate' && m.fraction > .3 && m.fraction < .7))
                if (!middle) await new Promise(r => setTimeout(r, 100))
            }
            middle ??= { type: 'timeout' }
            const view = document.querySelector('foliate-view')
            const text = view.renderer.getContents()[0]?.doc.body.textContent.trim().slice(0, 30)
            const errors = msgs.filter(m => m.type === 'error').map(m => m.message)
            msgs.length = 0
            const word = text?.replace(/\s+/g, ' ').slice(0, 4)
            bridge.handle({ type: 'search', query: word })
            let hits = 0
            for (let n = 0; n < 300 && !msgs.some(m => m.type === 'error' || (m.type === 'search' && m.done)); n++) await new Promise(r => setTimeout(r, 100))
            for (const m of msgs) if (m.type === 'search') hits += m.items.length
            errors.push(...msgs.filter(m => m.type === 'error').map(m => m.message))
            return {
                search: { word, hits },
                probed,
                opened: { type: opened.type, title: opened.title, toc, sections: view.book.sections.length },
                middle: { type: middle.type, fraction: middle.fraction, tocLabel: middle.tocLabel }, text,
                errors,
            }
        }, `${origin}/book/${i}${extname(path)}`)
        check('读书名作者封面（导入时用）', b.probed?.type === 'probed', JSON.stringify(b.probed, null, 1))
        check('打开', b.opened?.type === 'opened', JSON.stringify(b.opened, null, 1))
        check('跳到中间有正文', b.middle?.type === 'relocate' && !!b.text && !b.errors.length, JSON.stringify({ middle: b.middle, text: b.text, errors: b.errors, threw: b.threw }, null, 1))
        check('全书搜索这一页开头的字', b.search?.hits > 0, JSON.stringify(b.search))
    }
    ws.close()
} finally {
    const gone = new Promise(r => chrome.exitCode === null ? chrome.once('exit', r) : r())
    chrome.kill()
    await gone
    server.close()
    await rm(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 })
}
console.log(failures ? `\n${failures} 项失败` : '\n全部通过')
process.exit(failures ? 1 : 0)
