// 书笺 · 阅读引擎的兼容层（12-19：华为等手机系统 WebView 较旧，打开书报「Object.groupBy is not a function」）。
//
// 根因：foliate-js 按最新的 Chromium 写，用到了较新的内置函数；没有谷歌服务、WebView 不随商店更新的手机
// （华为 / 鸿蒙等）上这些函数不存在，开书和读元数据一上来就抛错。
// 做法：在引擎加载前，把引擎代码实际用到、而较旧 WebView 缺的内置函数按规范补上（已有的一律不动）。
// 引擎代码用到哪些、最低要多老的 WebView，由 test/reader/engine_baseline_test.dart 扫描守住：
// 引擎里新用到这里没补、又超过基线的函数，测试就会失败。
// pdf.js 不走这里：它用官方的 legacy 构建（自带 core-js，主线程和 worker 都补齐）。
//
// 只写标准语义，不做「差不多」的替身；每一项注明规范和需要它的最低 Chrome 版本。
(() => {
    'use strict'
    const define = (obj, name, value) => {
        if (name in obj) return
        Object.defineProperty(obj, name, { value, writable: true, configurable: true, enumerable: false })
    }
    const toLength = n => {
        const len = Math.trunc(Number(n)) || 0
        return Math.min(Math.max(len, 0), Number.MAX_SAFE_INTEGER)
    }
    const toIntegerOrInfinity = n => {
        const x = Number(n)
        if (Number.isNaN(x) || x === 0) return 0
        return Number.isFinite(x) ? Math.trunc(x) : x
    }
    const toObject = v => {
        if (v == null) throw new TypeError('Cannot convert undefined or null to object')
        return Object(v)
    }
    const requireCallable = fn => {
        if (typeof fn !== 'function') throw new TypeError(`${String(fn)} is not a function`)
        return fn
    }

    // Object.groupBy / Map.groupBy — ES2024，Chrome 117
    define(Object, 'groupBy', function groupBy(items, callback) {
        requireCallable(callback)
        const out = Object.create(null)
        let k = 0
        for (const value of items) {
            const key = callback(value, k++)
            const prop = typeof key === 'symbol' ? key : String(key)
            if (Object.prototype.hasOwnProperty.call(out, prop)) out[prop].push(value)
            else out[prop] = [value]
        }
        return out
    })
    define(Map, 'groupBy', function groupBy(items, callback) {
        requireCallable(callback)
        const out = new Map()
        let k = 0
        for (const value of items) {
            let key = callback(value, k++)
            if (key === 0) key = 0 // -0 → +0（规范 CanonicalizeKeyedCollectionKey）
            const group = out.get(key)
            if (group) group.push(value)
            else out.set(key, [value])
        }
        return out
    })

    // Array / TypedArray / String .at — ES2022，Chrome 92
    function at(index) {
        const o = toObject(this)
        const len = toLength(o.length)
        const rel = toIntegerOrInfinity(index)
        const k = rel >= 0 ? rel : len + rel
        return k < 0 || k >= len ? undefined : o[k]
    }
    define(Array.prototype, 'at', at)
    define(String.prototype, 'at', function (index) {
        const s = String(toObject(this))
        const rel = toIntegerOrInfinity(index)
        const k = rel >= 0 ? rel : s.length + rel
        return k < 0 || k >= s.length ? undefined : s[k]
    })
    const TypedArray = Object.getPrototypeOf(Uint8Array)
    if (TypedArray?.prototype) define(TypedArray.prototype, 'at', at)

    // Array .findLast / .findLastIndex — ES2023，Chrome 97
    define(Array.prototype, 'findLast', function findLast(predicate, thisArg) {
        requireCallable(predicate)
        const o = toObject(this)
        for (let i = toLength(o.length) - 1; i >= 0; i--) {
            const v = o[i]
            if (predicate.call(thisArg, v, i, o)) return v
        }
        return undefined
    })
    define(Array.prototype, 'findLastIndex', function findLastIndex(predicate, thisArg) {
        requireCallable(predicate)
        const o = toObject(this)
        for (let i = toLength(o.length) - 1; i >= 0; i--) {
            if (predicate.call(thisArg, o[i], i, o)) return i
        }
        return -1
    })

    // Object.hasOwn — ES2022，Chrome 93
    define(Object, 'hasOwn', function hasOwn(obj, key) {
        if (obj == null) throw new TypeError('Cannot convert undefined or null to object')
        return Object.prototype.hasOwnProperty.call(Object(obj), key)
    })

    // String .replaceAll — ES2021，Chrome 85
    define(String.prototype, 'replaceAll', function replaceAll(search, replacement) {
        if (this == null) throw new TypeError('String.prototype.replaceAll called on null or undefined')
        if (search instanceof RegExp) {
            if (!search.flags.includes('g')) throw new TypeError('replaceAll must be called with a global RegExp')
            return String(this).replace(search, replacement)
        }
        // 普通字符串当作字面量：转义后用全局正则交给原生 replace，
        // 替换串里的 $ 模式（$$、$&、$`、$'）和替换函数的参数 (匹配, 位置, 原串) 都与规范一致；空串匹配每个位置，也与规范一致
        const escaped = String(search).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
        return String(this).replace(new RegExp(escaped, 'g'), replacement)
    })
})()
