#!/usr/bin/env python3
"""书笺 · 一次打出发版要的全部安装包（按机型分包 + 通用包），全部过正式签名。

为什么不用 flutter 的 --split-per-abi：它会把版本号改成「架构×1000+构建号」（arm64 变 2003、通用包是 3），
装过 arm64 包的人以后再装通用包会被系统当成「降级」拒绝。这里每种架构单独构建（--target-platform），
所有包的版本号完全一样，互相覆盖安装都没问题。

输出到 build/dist/：
  shujian-<版本>-all.apk             通用包（所有手机都能装；0.1.2 及更早的软件内更新只认发布里的第一个 .apk）
  shujian-<版本>-arm64-v8a.apk       绝大多数手机
  shujian-<版本>-armeabi-v7a.apk     老的 32 位手机
  shujian-<版本>-x86_64.apk          模拟器、少数平板
GitHub 接口按文件名排序列出附件（不是上传顺序），「-all」排在「-arm64」前面，所以老版本拿到的是通用包。
0.2.0 发布时实测过这一点。通用包的名字别改成会排到后面的样子。

用法：python tools/build-release.py      （先 source tools/env.sh，让 flutter 和 ANDROID_HOME 可用）
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "build" / "dist"
BUILT = ROOT / "build" / "app" / "outputs" / "flutter-apk" / "app-release.apk"
DEFAULT_REPO = "guoyaojia77-ux/Shujian"

# (flutter --target-platform, 安卓 ABI 名)；None = 通用包
TARGETS = [
    (None, None),
    ("android-arm64", "arm64-v8a"),
    ("android-arm", "armeabi-v7a"),
    ("android-x64", "x86_64"),
]


def die(msg: str) -> None:
    print(f"停下：{msg}", file=sys.stderr)
    sys.exit(1)


def run(cmd: list[str]) -> None:
    print("  $ " + " ".join(cmd), flush=True)
    r = subprocess.run(cmd, cwd=ROOT, shell=(os.name == "nt"))
    if r.returncode != 0:
        die(f"命令失败（退出码 {r.returncode}）：{' '.join(cmd)}")


def aapt() -> str:
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or ""
    found = [a for a in sorted((Path(sdk) / "build-tools").glob("*/aapt*")) if a.name in ("aapt", "aapt.exe")]
    if not found:
        die("找不到 aapt（ANDROID_HOME 没设？先 source tools/env.sh）")
    return str(found[-1])


def badging(apk: Path) -> str:
    return subprocess.run([aapt(), "dump", "badging", str(apk)], capture_output=True, text=True,
                          encoding="utf-8", errors="replace").stdout


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest().lower()


def write_latest_json(version: str, outputs: list[Path], repo: str, notes: str) -> Path:
    tag = f"v{version}"
    assets = []
    for apk in sorted(outputs, key=lambda p: p.name):
        assets.append({
            "name": apk.name,
            "size": apk.stat().st_size,
            "digest": f"sha256:{sha256_file(apk)}",
            "browser_download_url": f"https://github.com/{repo}/releases/download/{tag}/{apk.name}",
        })
    payload = {
        "tag_name": tag,
        "html_url": f"https://github.com/{repo}/releases/tag/{tag}",
        "body": notes.strip(),
        "assets": assets,
    }
    dest = ROOT / "site" / "latest.json"
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return dest


def main() -> None:
    parser = argparse.ArgumentParser(description="构建并签发全架构安装包，同时生成国内更新清单 site/latest.json")
    parser.add_argument("--repo", default=DEFAULT_REPO, help="GitHub 仓库 slug（默认 guoyaojia77-ux/Shujian）")
    parser.add_argument("--notes-file", default="", help="可选：更新说明文件路径，会写入 site/latest.json")
    args = parser.parse_args()
    notes = Path(args.notes_file).read_text(encoding="utf-8") if args.notes_file else ""
    m = re.search(r"^version:\s*([0-9.]+)\+(\d+)", (ROOT / "pubspec.yaml").read_text(encoding="utf-8"), re.M)
    if not m:
        die("pubspec.yaml 里读不到 version")
    version, code = m.group(1), m.group(2)
    if DIST.exists():
        shutil.rmtree(DIST)
    DIST.mkdir(parents=True)

    outputs: list[Path] = []
    for platform, abi in TARGETS:
        label = abi or "通用"
        print(f"\n== {label} ==", flush=True)
        if BUILT.exists():
            BUILT.unlink()  # 防止构建失败时拿到上一次的包
        cmd = ["flutter", "build", "apk", "--release"]
        if platform:
            cmd += ["--target-platform", platform]
        run(cmd)
        if not BUILT.exists():
            die(f"{label}：构建说成功了，但没有 {BUILT}")

        info = badging(BUILT)
        vc = re.search(r"versionCode='(\d+)'", info)
        if not vc or vc.group(1) != code:
            die(f"{label}：版本号是 {vc.group(1) if vc else '读不到'}，应为 {code}（所有包必须一样，才能互相覆盖安装）")
        native = re.search(r"native-code:(.*)", info)
        abis = re.findall(r"'([^']+)'", native.group(1)) if native else []
        if abi and abis != [abi]:
            die(f"{label}：包里的原生库架构是 {abis}，应只有 {abi}")
        if not abi and not set(t[1] for t in TARGETS if t[1]) <= set(abis):
            die(f"通用包缺架构：包里只有 {abis}")

        name = f"shujian-{version}-{abi or 'all'}.apk"
        out = DIST / name
        run([sys.executable, str(ROOT / "tools" / "sign-release.py"), str(BUILT), str(out)])
        outputs.append(out)

    latest_json = write_latest_json(version, outputs, args.repo, notes)
    print(f"\n已生成国内更新回退清单：{latest_json.relative_to(ROOT)}（导出公开仓后自动发布到 docs/latest.json）")

    print("\n== 完成 ==")
    for f in outputs:
        print(f"  {f.stat().st_size / 1024 / 1024:6.1f} MB  {f.relative_to(ROOT)}")
    universal, rest = outputs[0], outputs[1:]
    print("\n发布（GitHub 按文件名排序列附件，-all 排第一；老版本的软件内更新只认第一个 .apk）：")
    print(f'  gh release create v{version} "{universal.relative_to(ROOT).as_posix()}" --title ... --notes-file ...')
    print("  gh release upload v" + version + " " + " ".join(f'"{f.relative_to(ROOT).as_posix()}"' for f in rest))


if __name__ == "__main__":
    main()
