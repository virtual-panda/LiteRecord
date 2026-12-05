#!/usr/bin/env python3
"""画布尺寸 / 录制方向的真机验证工具。

为什么要有这个脚本
------------------
「分辨率 = 长边 + 比例」「方向 = 画布怎么摆」这套语义光看代码验不出来，
必须上真机：界面显示的宽高与实际 mp4 的宽高是否一致、转屏后画布有没有互换，
都只能靠录一段再量。手工点一遍要开三次相册、抄三次数字，很容易抄错，
所以把「抓界面 / 点按钮 / 截图 / 拉最新 mp4 / 量宽高」固化成命令。

为什么不用 bash + hdc
--------------------
Git Bash 会把 `/data/local/tmp/x` 这类参数当成路径做 MSYS 转换，
`hdc file recv` 的本地路径又会被拼上 cwd，结果远近两端都不对。
这里直接用 subprocess 传 argv，绕开 shell 的引号与路径转换。

用法
----
    python tools/verify-canvas.py dump              # 打印当前界面文本与坐标
    python tools/verify-canvas.py click 分辨率       # 点包含该文本的第一个节点
    python tools/verify-canvas.py shot 01_sheet     # 截图到 build/verify/01_sheet.jpeg
    python tools/verify-canvas.py mp4               # 列出下载目录里的 mp4
    python tools/verify-canvas.py mp4 --pull        # 拉最新一个并量宽高
    python tools/verify-canvas.py probe <本地文件>   # 量本地 mp4 宽高

前置条件
--------
- 设备已连上（`hdc list targets` 有输出）；
- 应用已安装（装包只能在 DevEco 里 Run，命令行没有调试证书口令）；
- 应用里「保存位置」选的是**下载目录**——相册目录 shell 无读权限，
  脚本拉不到（`/storage/media/100/local/files/` 会 Permission denied）。
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time

HDC = r"C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
FFPROBE = "ffprobe"
BUNDLE = "virtualpanda.screenrecorder.hmos"
ABILITY = "EntryAbility"

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "build", "verify")
REMOTE_TMP = "/data/local/tmp"
# 保存位置选「下载目录」时录屏落在这里；相册目录 shell 读不到，不要用
DOWNLOAD_DIR = "/storage/media/100/local/files/Docs/Download"


def run(argv: list[str], check: bool = True) -> str:
    """跑一条命令并返回 stdout（stderr 并入，hdc 的报错常走 stdout）。"""
    proc = subprocess.run(argv, capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = (proc.stdout or "") + (proc.stderr or "")
    if check and proc.returncode != 0:
        raise SystemExit(f"命令失败（exit {proc.returncode}）：{' '.join(argv)}\n{out.strip()}")
    return out


def hdc(*args: str, check: bool = True) -> str:
    return run([HDC, *args], check=check)


def win_path(path: str) -> str:
    """hdc 在 Windows 上对正斜杠的绝对路径处理不稳定，统一换成反斜杠。"""
    return os.path.abspath(path).replace("/", "\\")


def ensure_device() -> None:
    targets = hdc("list", "targets").strip().splitlines()
    # 第一行是 [Empty] 时不代表有设备
    live = [t for t in targets if t.strip() and not t.startswith("[")]
    if not live:
        raise SystemExit("没有连上设备：先 `hdc list targets` 确认，再重试。")


def pull(remote: str, local: str) -> str:
    os.makedirs(os.path.dirname(local) or ".", exist_ok=True)
    hdc("file", "recv", remote, win_path(local))
    if not os.path.exists(local):
        raise SystemExit(f"拉取失败：{remote} → {local}")
    return local


# ----------------------------------------------------------------------
# UI 树
# ----------------------------------------------------------------------

BOUNDS_RE = re.compile(r"\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]")


def dump_layout() -> str:
    """抓一次布局，返回本地 json 路径。"""
    remote = f"{REMOTE_TMP}/layout.json"
    hdc("shell", "uitest", "dumpLayout", "-p", remote)
    return pull(remote, os.path.join(OUT_DIR, "layout.json"))


def iter_nodes(path: str):
    """遍历布局树，产出 (text, type, bounds, depth)。

    用正则抠属性而不是 ElementTree：hdc 导出的 json 里 attributes 是
    字符串化的键值对，用 ET 反而要绕两层。
    """
    with open(path, encoding="utf-8") as fh:
        doc = json.load(fh)

    def walk(node, depth):
        attrs = node.get("attributes") or {}
        text = (attrs.get("text") or "").strip()
        ntype = (attrs.get("type") or "").strip()
        bounds = (attrs.get("bounds") or "").strip()
        if text or ntype in ("Button", "Toggle", "TextInput"):
            yield text, ntype, bounds, depth
        for child in node.get("children") or []:
            yield from walk(child, depth + 1)

    yield from walk(doc, 0)


def center_of(bounds: str) -> tuple[int, int] | None:
    m = BOUNDS_RE.search(bounds or "")
    if not m:
        return None
    x1, y1, x2, y2 = (int(g) for g in m.groups())
    if x2 <= x1 or y2 <= y1:
        return None
    return (x1 + x2) // 2, (y1 + y2) // 2


def cmd_dump(_args) -> None:
    path = dump_layout()
    rows = list(iter_nodes(path))
    if not rows:
        print("布局里没有可读文本——应用可能还没启动：")
        print(f"  hdc shell aa start -a {ABILITY} -b {BUNDLE}")
        return
    for text, ntype, bounds, depth in rows:
        pt = center_of(bounds)
        where = f"({pt[0]},{pt[1]})" if pt else "-"
        print(f"{'  ' * depth}{text!r:<44} {ntype:<10} {where}")


def cmd_click(args) -> None:
    path = dump_layout()
    for text, _ntype, bounds, _depth in iter_nodes(path):
        if args.text in text:
            pt = center_of(bounds)
            if not pt:
                continue
            hdc("shell", "uitest", "uiInput", "click", str(pt[0]), str(pt[1]))
            print(f"点击 {text!r} @ {pt}")
            return
    raise SystemExit(f"界面上找不到包含 {args.text!r} 的节点；先跑 dump 看看当前是什么界面。")


def cmd_shot(args) -> None:
    remote = f"{REMOTE_TMP}/verify_shot.jpeg"
    hdc("shell", "snapshot_display", "-f", remote)
    local = pull(remote, os.path.join(OUT_DIR, f"{args.name}.jpeg"))
    print(local)


# ----------------------------------------------------------------------
# 录屏产物
# ----------------------------------------------------------------------

def list_mp4() -> list[tuple[str, str]]:
    """下载目录内（含子目录）的 mp4，按修改时间倒序，返回 (时间, 路径)。

    注意要递归：应用会把文件放进 `Download/<bundleName>/` 子目录，
    只扫 Download 根层会永远显示「没有 mp4」。
    """
    out = hdc("shell", f"find {DOWNLOAD_DIR} -name '*.mp4' 2>/dev/null", check=False)
    paths = [line.strip() for line in out.splitlines() if line.strip().endswith(".mp4")]
    if not paths:
        return []

    # 一次 stat 全部，避免逐个文件发起 shell；toybox 的 stat 支持 -c
    quoted = " ".join(f"'{p}'" for p in paths)
    stat = hdc("shell", f"stat -c '%Y|%n' {quoted}", check=False)
    rows: list[tuple[int, str]] = []
    for line in stat.splitlines():
        stamp, sep, path = line.partition("|")
        if not sep or not stamp.strip().isdigit():
            continue
        rows.append((int(stamp.strip()), path.strip()))
    if not rows:
        return [(p, p) for p in paths]

    rows.sort(key=lambda item: item[0], reverse=True)
    return [(time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(ts)), path) for ts, path in rows]


def probe(path: str) -> dict:
    out = run([FFPROBE, "-v", "error", "-select_streams", "v:0",
               "-show_entries", "stream=width,height,avg_frame_rate",
               "-show_entries", "format=duration", "-of", "json", path])
    doc = json.loads(out)
    stream = (doc.get("streams") or [{}])[0]
    return {
        "width": stream.get("width"),
        "height": stream.get("height"),
        "fps": stream.get("avg_frame_rate"),
        "duration": (doc.get("format") or {}).get("duration"),
    }


def report(path: str) -> None:
    info = probe(path)
    print(f"文件   : {os.path.basename(path)}")
    print(f"宽高   : {info['width']} × {info['height']}")
    print(f"帧率   : {info['fps']}")
    print(f"时长   : {info['duration']} s")


def cmd_mp4(args) -> None:
    rows = list_mp4()
    if not rows:
        print(f"{DOWNLOAD_DIR} 里没有 mp4。先确认应用「保存位置」选了下载目录，并录一段。")
        return
    for stamp, remote in rows[: args.limit]:
        print(f"{stamp:<22} {os.path.basename(remote)}")
    if not args.pull:
        return
    latest = rows[0][1]
    local = pull(latest, os.path.join(OUT_DIR, os.path.basename(latest)))
    print()
    report(local)


def cmd_probe(args) -> None:
    report(args.file)


def main() -> None:
    parser = argparse.ArgumentParser(description="画布尺寸 / 录制方向的真机验证工具")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("dump", help="打印当前界面的文本与坐标").set_defaults(func=cmd_dump)

    p_click = sub.add_parser("click", help="点击包含指定文本的节点")
    p_click.add_argument("text")
    p_click.set_defaults(func=cmd_click)

    p_shot = sub.add_parser("shot", help="截图到 build/verify/")
    p_shot.add_argument("name")
    p_shot.set_defaults(func=cmd_shot)

    p_mp4 = sub.add_parser("mp4", help="列出下载目录里的 mp4")
    p_mp4.add_argument("--pull", action="store_true", help="拉最新一个并量宽高")
    p_mp4.add_argument("--limit", type=int, default=8)
    p_mp4.set_defaults(func=cmd_mp4)

    p_probe = sub.add_parser("probe", help="量本地 mp4 的宽高")
    p_probe.add_argument("file")
    p_probe.set_defaults(func=cmd_probe)

    args = parser.parse_args()
    ensure_device()
    args.func(args)


if __name__ == "__main__":
    sys.exit(main())
