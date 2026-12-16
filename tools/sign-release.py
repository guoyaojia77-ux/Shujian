#!/usr/bin/env python3
"""书笺 · 发版签名：给 release 包补上「旧密钥 → 正式密钥」的传承证明（APK 签名方案 v3 密钥轮换）。

为什么要这一步：0.1.0、0.1.1 用调试密钥签名。安卓只让「签名相同」或「新签名带着旧签名的传承证明」的包覆盖安装。
Gradle 签不了传承证明，所以发给用户的包必须过这个脚本，不然老用户的软件内更新会装不上。

用法：python tools/sign-release.py <flutter 打出的 app-release.apk> <输出 apk>
密钥、密码、传承文件的位置都在 android/key.properties（不进仓库）：
  storeFile / storePassword / keyAlias / keyPassword   正式密钥
  oldStoreFile / oldStorePassword                      旧的调试密钥
  lineageFile                                          apksigner rotate 生成的传承文件
签完立刻核对：旧证书、新证书都在传承链里，主签名是正式密钥；对不上就删掉输出并以非零退出。
"""
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def die(msg: str) -> None:
    print(f"停下：{msg}", file=sys.stderr)
    sys.exit(1)


def load_props() -> dict:
    f = ROOT / "android" / "key.properties"
    if not f.exists():
        die(f"没有 {f}，签不了正式包")
    props = {}
    for line in f.read_text(encoding="utf-8").splitlines():
        if "=" in line and not line.lstrip().startswith("#"):
            k, v = line.split("=", 1)
            props[k.strip()] = v.strip()
    need = ["storeFile", "storePassword", "keyAlias", "keyPassword", "oldStoreFile", "oldStorePassword", "lineageFile"]
    missing = [k for k in need if not props.get(k)]
    if missing:
        die(f"key.properties 缺少 {', '.join(missing)}")
    return props


def find_apksigner() -> str:
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    if not sdk:
        die("没有 ANDROID_HOME，找不到 apksigner")
    tools = sorted((Path(sdk) / "build-tools").glob("*/apksigner*"))
    tools = [t for t in tools if t.suffix in ("", ".bat")]
    if not tools:
        die(f"{sdk}/build-tools 下没有 apksigner")
    return str(tools[-1])


def cert_digest(store: str, pw_env: str, alias: str | None, env: dict) -> str:
    """从密钥库取证书 SHA-256（keytool），用来核对签好的包。"""
    args = ["keytool", "-list", "-v", "-keystore", store, "-storepass:env", pw_env]
    if alias:
        args += ["-alias", alias]
    out = subprocess.run(args, capture_output=True, text=True, env=env, encoding="utf-8", errors="replace").stdout
    m = re.search(r"SHA256:\s*([0-9A-F:]+)", out)
    if not m:
        die(f"读不到 {store} 的证书摘要：{out[-300:]}")
    return m.group(1).replace(":", "").lower()


def check_version(src: str) -> None:
    """包的版本必须等于 pubspec.yaml 的版本：防止把上一次构建剩下的旧包签了发出去。"""
    m = re.search(r"^version:\s*([0-9.]+)\+(\d+)", (ROOT / "pubspec.yaml").read_text(encoding="utf-8"), re.M)
    if not m:
        die("pubspec.yaml 里读不到 version")
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or ""
    aapts = sorted((Path(sdk) / "build-tools").glob("*/aapt*"))
    aapts = [a for a in aapts if a.name in ("aapt", "aapt.exe")]
    if not aapts:
        die("找不到 aapt，没法核对包的版本")
    out = subprocess.run([str(aapts[-1]), "dump", "badging", src], capture_output=True, text=True,
                         encoding="utf-8", errors="replace").stdout
    b = re.search(r"versionCode='(\d+)' versionName='([^']+)'", out)
    if not b:
        die(f"读不到 {src} 的版本：{out[:300]}")
    if (b.group(2), b.group(1)) != (m.group(1), m.group(2)):
        die(f"包的版本是 {b.group(2)}+{b.group(1)}，pubspec.yaml 是 {m.group(1)}+{m.group(2)}：这多半是上次构建剩下的旧包，先重新 flutter build apk --release")


def main() -> None:
    if len(sys.argv) != 3:
        die("用法：python tools/sign-release.py <app-release.apk> <输出.apk>")
    src, out = sys.argv[1], sys.argv[2]
    p = load_props()
    check_version(src)
    apksigner = find_apksigner()
    env = dict(os.environ, SJ_NEW_PW=p["storePassword"], SJ_NEW_KEY_PW=p["keyPassword"], SJ_OLD_PW=p["oldStorePassword"])

    cmd = [
        apksigner, "sign",
        "--ks", p["oldStoreFile"], "--ks-pass", "env:SJ_OLD_PW",
        "--next-signer",
        "--ks", p["storeFile"], "--ks-key-alias", p["keyAlias"],
        "--ks-pass", "env:SJ_NEW_PW", "--key-pass", "env:SJ_NEW_KEY_PW",
        "--lineage", p["lineageFile"],
        "--out", out, src,
    ]
    r = subprocess.run(cmd, capture_output=True, text=True, env=env, encoding="utf-8", errors="replace")
    if r.returncode != 0:
        die(f"apksigner sign 失败：{r.stdout}{r.stderr}")

    v = subprocess.run([apksigner, "verify", "-v", "--print-certs", out], capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    text = v.stdout + v.stderr
    old = cert_digest(p["oldStoreFile"], "SJ_OLD_PW", None, env)
    new = cert_digest(p["storeFile"], "SJ_NEW_PW", p["keyAlias"], env)
    lin = subprocess.run([apksigner, "lineage", "--in", out, "--print-certs"], capture_output=True, text=True,
                         encoding="utf-8", errors="replace")
    lin_text = lin.stdout + lin.stderr
    problems = []
    if v.returncode != 0:
        problems.append(f"apksigner verify 不通过：{text[-500:]}")
    if old not in lin_text or new not in lin_text:
        problems.append(f"包里的传承链不含新旧两张证书：{lin_text[-500:]}")
    if new not in text:
        problems.append("包的签名里没有正式密钥")
    if problems:
        Path(out).unlink(missing_ok=True)
        die("；".join(problems))
    print(f"签好了：{out}")
    print(f"  旧证书（调试）SHA-256 {old}")
    print(f"  正式证书       SHA-256 {new}")
    print("  传承链：旧 → 正式（老用户可以覆盖安装）")


if __name__ == "__main__":
    main()
