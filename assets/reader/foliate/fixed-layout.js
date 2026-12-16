const parseViewport = str => str
    ?.split(/[,;\s]/) // NOTE: technically, only the comma is valid
    ?.filter(x => x)
    ?.map(x => x.split('=').map(x => x.trim()))

const getViewport = (doc, viewport) => {
    // use `viewBox` for SVG
    if (doc.documentElement.localName === 'svg') {
        const [, , width, height] = doc.documentElement
            .getAttribute('viewBox')?.split(/\s/) ?? []
        return { width, height }
    }

    // get `viewport` `meta` element
    const meta = parseViewport(doc.querySelector('meta[name="viewport"]')
        ?.getAttribute('content'))
    if (meta) return Object.fromEntries(meta)

    // fallback to book's viewport
    if (typeof viewport === 'string') return parseViewport(viewport)
    if (viewport?.width && viewport.height) return viewport

    // if no viewport (possibly with image directly in spine), get image size
    const img = doc.querySelector('img')
    if (img) return { width: img.naturalWidth, height: img.naturalHeight }

    // just show *something*, i guess...
    console.warn(new Error('Missing viewport properties'))
    return { width: 1000, height: 2000 }
}

export class FixedLayout extends HTMLElement {
    static observedAttributes = ['zoom']
    #root = this.attachShadow({ mode: 'closed' })
    #observer = new ResizeObserver(() => this.#render())
    #spreads
    #index = -1
    defaultViewport
    spread
    #portrait = false
    #left
    #right
    #center
    #side
    #zoom
    // [书笺补丁 P4] 封面陈列：第一张跨页缩到画面中间，四周留白、圆角投影，下面排书名与作者。
    // 由 bridge 传入 { title, author, color }；为 null 时与上游行为一致。
    #plate = null
    #caption = null
    set plateCaption(v) { this.#plate = v; this.#render() }
    constructor() {
        super()

        const sheet = new CSSStyleSheet()
        this.#root.adoptedStyleSheets = [sheet]
        sheet.replaceSync(`:host {
            width: 100%;
            height: 100%;
            display: flex;
            justify-content: center;
            align-items: center;
            overflow: auto;
        }`)

        this.#observer.observe(this)
    }
    attributeChangedCallback(name, _, value) {
        switch (name) {
            case 'zoom':
                this.#zoom = value !== 'fit-width' && value !== 'fit-page'
                    ? parseFloat(value) : value
                this.#render()
                break
        }
    }
    async #createFrame({ index, src: srcOption }) {
        const srcOptionIsString = typeof srcOption === 'string'
        const src = srcOptionIsString ? srcOption : srcOption?.src
        const onZoom = srcOptionIsString ? null : srcOption?.onZoom
        const element = document.createElement('div')
        element.setAttribute('dir', 'ltr')
        const iframe = document.createElement('iframe')
        element.append(iframe)
        Object.assign(iframe.style, {
            border: '0',
            display: 'none',
            overflow: 'hidden',
        })
        // `allow-scripts` is needed for events because of WebKit bug
        // https://bugs.webkit.org/show_bug.cgi?id=218086
        iframe.setAttribute('sandbox', 'allow-same-origin allow-scripts')
        iframe.setAttribute('scrolling', 'no')
        iframe.setAttribute('part', 'filter')
        this.#root.append(element)
        // [书笺补丁 P2] 覆盖层要绝对定位在 iframe 上方
        element.style.position = 'relative'
        if (!src) return { blank: true, element, iframe }
        return new Promise(resolve => {
            iframe.addEventListener('load', () => {
                const doc = iframe.contentDocument
                this.dispatchEvent(new CustomEvent('load', { detail: { doc, index } }))
                const { width, height } = getViewport(doc, this.defaultViewport)
                const frame = {
                    element, iframe, index,
                    width: parseFloat(width),
                    height: parseFloat(height),
                    onZoom,
                }
                // 没有 onZoom（图片页、固定版式 EPUB）时内容已经就绪，立刻挂覆盖层
                if (!onZoom) this.#attachOverlayer(frame)
                resolve(frame)
            }, { once: true })
            iframe.src = src
        })
    }
    #render(side = this.#side) {
        if (!side) return
        const left = this.#left ?? {}
        const right = this.#center ?? this.#right ?? {}
        const target = side === 'left' ? left : right
        const { width, height } = this.getBoundingClientRect()
        const portrait = this.spread !== 'both' && this.spread !== 'portrait'
            && height > width
        this.#portrait = portrait
        const blankWidth = left.width ?? right.width ?? 0
        const blankHeight = left.height ?? right.height ?? 0

        // [书笺补丁 P4] 封面页：可用区域收窄到 76% 宽、62% 高，给四周和下方的题名留出呼吸
        const plate = !!this.#plate && this.#index === 0 && typeof this.#zoom !== 'number'
        const boxW = width * .76, boxH = height * .62
        const scale = plate ? (portrait || this.#center
                ? Math.min(boxW / (target.width ?? blankWidth), boxH / (target.height ?? blankHeight))
                : Math.min(boxW / ((left.width ?? blankWidth) + (right.width ?? blankWidth)),
                    boxH / Math.max(left.height ?? blankHeight, right.height ?? blankHeight))) || 1
            : typeof this.#zoom === 'number' && !isNaN(this.#zoom)
            ? this.#zoom
            : (this.#zoom === 'fit-width'
                ? (portrait || this.#center
                    ? width / (target.width ?? blankWidth)
                    : width / ((left.width ?? blankWidth) + (right.width ?? blankWidth)))
                : (portrait || this.#center
                    ? Math.min(
                        width / (target.width ?? blankWidth),
                        height / (target.height ?? blankHeight))
                    : Math.min(
                        width / ((left.width ?? blankWidth) + (right.width ?? blankWidth)),
                        height / Math.max(
                            left.height ?? blankHeight,
                            right.height ?? blankHeight)))
            ) || 1

        const transform = frame => {
            let { element, iframe, width, height, blank, onZoom } = frame
            if (!iframe) return
            // [书笺补丁 P2] PDF 的文字层在 onZoom 渲染完成后才存在、且每次重渲染都会换掉节点，
            // 所以渲染完成后重新挂一个覆盖层（视图会在 create-overlay 里把所有高亮重新画上）
            if (onZoom) Promise.resolve(onZoom({ doc: frame.iframe.contentDocument, scale }))
                .then(() => this.#attachOverlayer(frame))
                .catch(e => console.error(e))
            const iframeScale = onZoom ? scale : 1
            Object.assign(iframe.style, {
                width: `${width * iframeScale}px`,
                height: `${height * iframeScale}px`,
                transform: onZoom ? 'none' : `scale(${scale})`,
                transformOrigin: 'top left',
                display: blank ? 'none' : 'block',
            })
            if (frame.overlayer) Object.assign(frame.overlayer.element.style, {
                width: iframe.style.width, height: iframe.style.height,
                transform: iframe.style.transform, transformOrigin: 'top left',
            })
            Object.assign(element.style, {
                width: `${(width ?? blankWidth) * scale}px`,
                height: `${(height ?? blankHeight) * scale}px`,
                overflow: 'hidden',
                display: 'block',
                flexShrink: '0',
                marginBlock: plate ? '0' : 'auto',
                borderRadius: plate ? '6px' : '',
                boxShadow: plate ? '0 1px 2px rgba(0,0,0,.18), 0 16px 38px rgba(0,0,0,.24)' : '',
            })
            if (portrait && frame !== target) {
                element.style.display = 'none'
            }
        }
        if (this.#center) {
            transform(this.#center)
        } else {
            transform(left)
            transform(right)
        }
        this.#renderCaption(plate)
    }
    // [书笺补丁 P4] 封面下方的书名与作者
    #renderCaption(plate) {
        this.style.flexDirection = plate ? 'column' : ''
        this.#caption?.remove()
        this.#caption = null
        if (!plate || !this.#plate?.title) return
        const { title, author, color } = this.#plate
        const cap = document.createElement('div')
        Object.assign(cap.style, {
            marginTop: '5.5vh', maxWidth: '80%', textAlign: 'center', color: color ?? 'inherit',
            userSelect: 'none', pointerEvents: 'none', flexShrink: '0',
        })
        const t = document.createElement('div')
        t.textContent = title
        Object.assign(t.style, {
            fontFamily: '"Noto Serif CJK SC", "Source Han Serif SC", serif', fontSize: '21px',
            fontWeight: '600', letterSpacing: '.06em', lineHeight: '1.4',
        })
        cap.append(t)
        if (author) {
            const rule = document.createElement('div')
            Object.assign(rule.style, { width: '28px', height: '1px', margin: '14px auto 0', background: 'currentColor', opacity: '.3' })
            const a = document.createElement('div')
            a.textContent = author
            Object.assign(a.style, { marginTop: '10px', fontSize: '13px', letterSpacing: '.12em', opacity: '.55' })
            cap.append(rule, a)
        }
        this.#root.append(cap)
        this.#caption = cap
    }
    async #showSpread({ left, right, center, side }) {
        this.#root.replaceChildren()
        this.#left = null
        this.#right = null
        this.#center = null
        if (center) {
            this.#center = await this.#createFrame(center)
            this.#side = 'center'
            this.#render()
        } else {
            this.#left = await this.#createFrame(left)
            this.#right = await this.#createFrame(right)
            this.#side = this.#left.blank ? 'right'
                : this.#right.blank ? 'left' : side
            this.#render()
        }
    }
    #goLeft() {
        if (this.#center || this.#left?.blank) return
        if (this.#portrait && this.#left?.element?.style?.display === 'none') {
            this.#side = 'left'
            this.#render()
            this.#reportLocation('page')
            return true
        }
    }
    #goRight() {
        if (this.#center || this.#right?.blank) return
        if (this.#portrait && this.#right?.element?.style?.display === 'none') {
            this.#side = 'right'
            this.#render()
            this.#reportLocation('page')
            return true
        }
    }
    open(book) {
        this.book = book
        const { rendition } = book
        this.spread = rendition?.spread
        this.defaultViewport = rendition?.viewport

        const rtl = book.dir === 'rtl'
        const ltr = !rtl
        this.rtl = rtl

        if (rendition?.spread === 'none')
            this.#spreads = book.sections.map(section => ({ center: section }))
        else this.#spreads = book.sections.reduce((arr, section, i) => {
            const last = arr[arr.length - 1]
            const { pageSpread } = section
            const newSpread = () => {
                const spread = {}
                arr.push(spread)
                return spread
            }
            if (pageSpread === 'center') {
                const spread = last.left || last.right ? newSpread() : last
                spread.center = section
            }
            else if (pageSpread === 'left') {
                const spread = last.center || last.left || ltr && i ? newSpread() : last
                spread.left = section
            }
            else if (pageSpread === 'right') {
                const spread = last.center || last.right || rtl && i ? newSpread() : last
                spread.right = section
            }
            else if (ltr) {
                if (last.center || last.right) newSpread().left = section
                else if (last.left || !i) last.right = section
                else last.left = section
            }
            else {
                if (last.center || last.left) newSpread().right = section
                else if (last.right || !i) last.left = section
                else last.right = section
            }
            return arr
        }, [{}])
    }
    get index() {
        const spread = this.#spreads[this.#index]
        const section = spread?.center ?? (this.#side === 'left'
            ? spread.left ?? spread.right : spread.right ?? spread.left)
        return this.book.sections.indexOf(section)
    }
    #reportLocation(reason) {
        this.dispatchEvent(new CustomEvent('relocate', { detail:
            { reason, range: null, index: this.index, fraction: 0, size: 1 } }))
    }
    getSpreadOf(section) {
        const spreads = this.#spreads
        for (let index = 0; index < spreads.length; index++) {
            const { left, right, center } = spreads[index]
            if (left === section) return { index, side: 'left' }
            if (right === section) return { index, side: 'right' }
            if (center === section) return { index, side: 'center' }
        }
    }
    async goToSpread(index, side, reason) {
        if (index < 0 || index > this.#spreads.length - 1) return
        if (index === this.#index) {
            this.#render(side)
            return
        }
        this.#index = index
        const spread = this.#spreads[index]
        if (spread.center) {
            const index = this.book.sections.indexOf(spread.center)
            const src = await spread.center?.load?.()
            await this.#showSpread({ center: { index, src } })
        } else {
            const indexL = this.book.sections.indexOf(spread.left)
            const indexR = this.book.sections.indexOf(spread.right)
            const srcL = await spread.left?.load?.()
            const srcR = await spread.right?.load?.()
            const left = { index: indexL, src: srcL }
            const right = { index: indexR, src: srcR }
            await this.#showSpread({ left, right, side })
        }
        this.#reportLocation(reason)
    }
    async select(target) {
        await this.goTo(target)
        // TODO
    }
    async goTo(target) {
        const { book } = this
        const resolved = await target
        const section = book.sections[resolved.index]
        if (!section) return
        const { index, side } = this.getSpreadOf(section)
        await this.goToSpread(index, side)
    }
    async next() {
        const s = this.rtl ? this.#goLeft() : this.#goRight()
        if (!s) return this.goToSpread(this.#index + 1, this.rtl ? 'right' : 'left', 'page')
    }
    async prev() {
        const s = this.rtl ? this.#goRight() : this.#goLeft()
        if (!s) return this.goToSpread(this.#index - 1, this.rtl ? 'left' : 'right', 'page')
    }
    // [书笺补丁 P2] 固定版式也挂覆盖层（上游没有实现，高亮画不出来；DeepSeek/反重力盲审第 1 条）
    #attachOverlayer(frame) {
        if (!frame?.iframe || frame.blank) return
        const doc = frame.iframe.contentDocument
        if (!doc) return
        frame.overlayer?.element.remove()
        frame.overlayer = null
        this.dispatchEvent(new CustomEvent('create-overlayer', {
            detail: {
                doc, index: frame.index,
                attach: overlayer => {
                    frame.overlayer = overlayer
                    const { iframe } = frame
                    Object.assign(overlayer.element.style, {
                        width: iframe.style.width, height: iframe.style.height,
                        transform: iframe.style.transform, transformOrigin: 'top left',
                    })
                    frame.element.append(overlayer.element)
                },
            },
        }))
    }
    getContents() {
        return [this.#left, this.#right, this.#center]
            .filter(f => f?.iframe && !f.blank)
            .map(f => ({ doc: f.iframe.contentDocument, index: f.index, overlayer: f.overlayer }))
    }
    destroy() {
        this.#observer.unobserve(this)
    }
}

customElements.define('foliate-fxl', FixedLayout)
