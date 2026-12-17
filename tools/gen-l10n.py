#!/usr/bin/env python3
"""书笺 · 界面文字生成器：lib/l10n/strings.jsonl → lib/l10n/l10n_gen.dart。

文字表每行一句：{"k": 键, "p": "count:int,name:String"(可省), "zh": 中文, "en": 英文, "ja": 日文}
- 占位符写 {name}；英文单复数写 {count|book|books}（count 为 1 用前者，否则用后者）。
- 三种语言必须都写、占位符必须都对得上，否则直接报错停下（漏翻不许混过去）。
生成一个抽象类 L10n（每句一个成员）和三个实现 L10nZh / L10nEn / L10nJa；缺一句 Dart 编译就过不了。
用法：python tools/gen-l10n.py（改完文字表就跑一次，生成的文件要一起提交）
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "lib" / "l10n" / "strings.jsonl"
OUT = ROOT / "lib" / "l10n" / "l10n_gen.dart"
LANGS = [("zh", "L10nZh"), ("en", "L10nEn"), ("ja", "L10nJa")]
PH = re.compile(r"\{(\w+)(?:\|([^|{}]*)\|([^|{}]*))?\}")


def fail(msg: str) -> None:
    print(f"停下：{msg}", file=sys.stderr)
    sys.exit(1)


def dart_str(text: str, params: dict) -> str:
    out, pos = [], 0
    for m in PH.finditer(text):
        lit = text[pos:m.start()]
        out.append(lit.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$").replace("\n", "\\n"))
        name, one, other = m.group(1), m.group(2), m.group(3)
        if name not in params:
            fail(f"占位符 {{{name}}} 没在 p 里声明：{text}")
        if one is not None:
            esc = lambda s: s.replace("'", "\\'")
            out.append(f"${{{name} == 1 ? '{esc(one)}' : '{esc(other)}'}}")
        else:
            out.append(f"${{{name}}}")
        pos = m.end()
    lit = text[pos:]
    out.append(lit.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$").replace("\n", "\\n"))
    return "'" + "".join(out) + "'"


def main() -> None:
    entries, seen = [], set()
    for n, line in enumerate(SRC.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        try:
            e = json.loads(line)
        except json.JSONDecodeError as ex:
            fail(f"第 {n} 行不是合法 JSON：{ex}")
        k = e.get("k", "")
        if not re.fullmatch(r"[a-z][A-Za-z0-9]*", k):
            fail(f"第 {n} 行键名不合格：{k!r}")
        if k in seen:
            fail(f"第 {n} 行键名重复：{k}")
        seen.add(k)
        params = {}
        for part in filter(None, (x.strip() for x in e.get("p", "").split(","))):
            name, typ = part.split(":")
            params[name] = typ
        for lang, _ in LANGS:
            if not e.get(lang):
                fail(f"第 {n} 行 {k} 缺 {lang}")
            used = {m.group(1) for m in PH.finditer(e[lang])}
            if used != set(params):
                fail(f"第 {n} 行 {k} 的 {lang} 占位符 {sorted(used)} 和声明 {sorted(params)} 不一致")
        entries.append((k, params, e))

    lines = [
        "// 由 tools/gen-l10n.py 根据 lib/l10n/strings.jsonl 生成，不要手改。",
        "// ignore_for_file: lines_longer_than_80_chars",
        "",
        "abstract class L10n {",
        "  const L10n();",
        "  /// 语言代码：zh / en / ja。",
        "  String get code;",
    ]
    for k, params, _ in entries:
        if params:
            sig = ", ".join(f"{t} {p}" for p, t in params.items())
            lines.append(f"  String {k}({sig});")
        else:
            lines.append(f"  String get {k};")
    lines.append("}")
    for lang, cls in LANGS:
        lines += ["", f"class {cls} extends L10n {{", f"  const {cls}();", "  @override", f"  String get code => '{lang}';"]
        for k, params, e in entries:
            lines.append("  @override")
            body = dart_str(e[lang], params)
            if params:
                sig = ", ".join(f"{t} {p}" for p, t in params.items())
                lines.append(f"  String {k}({sig}) => {body};")
            else:
                lines.append(f"  String get {k} => {body};")
        lines.append("}")
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"生成 {len(entries)} 句 × 3 种语言 → {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
