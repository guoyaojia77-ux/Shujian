"""书笺 · 版本号的唯一来源：pubspec.yaml。

版本是四段：前三段和构建号写在 `version: 0.2.6+11`，第四段（小号更新）写在 `shujian_patch: 1`，合起来是 0.2.6.1。
分开写是因为 Dart 的 pub 只接受三段版本号。第四段为 0 时不显示。
安卓构建（android/app/build.gradle.kts）读的是同样两行，改这里要一起改。
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def app_version() -> tuple[str, str]:
    """返回（版本名, 构建号），例如 ("0.2.6.1", "11")。读不到就抛错。"""
    text = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    m = re.search(r"^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$", text, re.M)
    p = re.search(r"^shujian_patch:\s*(\d+)\s*$", text, re.M)
    if not m or not p:
        raise ValueError("pubspec.yaml 里读不到 version 或 shujian_patch")
    patch = int(p.group(1))
    return m.group(1) + (f".{patch}" if patch else ""), m.group(2)
