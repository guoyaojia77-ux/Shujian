// [书笺补丁 P15] 引擎里所有「必须按 XML 解析」的内容都走这里（container / opf / ncx / FB2 / SVG 等）。
//
// XML 规范不许注释里出现 `--`，也不许注释以 `-` 结尾，DOMParser 遇到就判整份文件无效；
// 而转换工具常把书名之类的原文直接抄进注释（如「（精）--中华经典名著」），于是一条没人读的注释让整本书打不开。
// 注释不承载书的内容，所以先把注释里不合规的连字符换成空格再解析。长度不变，别处真有错时浏览器报的行列号仍然准确。
// 只动注释：CDATA 和处理指令先整段匹配跳过。其他不合规之处不猜、不修，照旧报错。
const TOKENS = /<!\[CDATA\[[\s\S]*?\]\]>|<\?[\s\S]*?\?>|<!--([\s\S]*?)-->/g

export const fixComments = str => str.replace(TOKENS, (token, comment) =>
    comment === undefined ? token : `<!--${comment.replace(/-(?=-|$)/g, ' ')}-->`)

export const parseXML = (str, type = 'application/xml') =>
    new DOMParser().parseFromString(fixComments(str), type)
