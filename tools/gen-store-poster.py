#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
轻录屏 · 应用市场宣传图生成器

把真机截图做成 1080x1920 的宣传图（标题 + 手机外框 + 截图内容），供 AGC
「应用介绍截图」使用。三张一套，文案固定，顺序固定。

做图前的两件必做事（2026-11-15 定）：
  1. 统一裁掉状态栏（时间/信号/电量）。裁切线由浅色截图自动探测，
     不必手写常数，换机型重新跑一遍即可。
  2. 同一页面的深色/浅色两张，拼成左右各半的「黑白对比切分图」。
     两张必须是同一滚动位置，否则接缝处的文字对不上——脚本会按应用标题的
     位置自动对齐，并对齐失败给出提示。

用法：
    python tools/gen-store-poster.py \\
        --shots dark.jpg light.jpg mid.jpg sheet.jpg \\
        --out design/store/2026-11-15

    # 只裁状态栏、不做版式（看裁切线对不对）
    python tools/gen-store-poster.py --shots a.jpg b.jpg --crop-only

--shots 的顺序就是上传到 AGC 的顺序：
    第 1 张（深色）+ 第 2 张（浅色）→ 「深浅色适配」
    第 3 张                        → 「自定义参数」
    第 4 张                        → 「隐私安全」
"""

import argparse
import os
import sys

from PIL import Image, ImageDraw, ImageFont, ImageFilter

CANVAS = (1080, 1920)

# 版式参数（与 design/store/2026-11-15 那一版一致）
TITLE_COLOR = (10, 35, 64)
SUB_COLOR = (60, 88, 120)
BG_TOP = (237, 243, 254)
BG_BOTTOM = (199, 215, 238)
FRAME_COLOR = (174, 205, 242)
FRAME = dict(x0=196, y0=372, x1=884, y1=1852, r=54, bw=11)
TITLE_SIZE = 92
SUB_SIZE = 42
TITLE_TRACKING = 8
SUB_TRACKING = 1

COPY = [
    ("深浅色适配", "始终一致的界面体验"),
    ("自定义参数", "自定义分辨率、帧率、码率、视频编码等参数"),
    ("隐私安全", "数据仅存储在本地，不上传、不收集"),
]

FONT_CANDIDATES_BOLD = [
    r"C:\Windows\Fonts\msyhbd.ttc",
    "/System/Library/Fonts/PingFang.ttc",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc",
]
FONT_CANDIDATES_REG = [
    r"C:\Windows\Fonts\msyh.ttc",
    "/System/Library/Fonts/PingFang.ttc",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
]


def pick_font(candidates):
    for p in candidates:
        if os.path.exists(p):
            return p
    raise SystemExit("找不到中文字体，请在脚本里补一条字体路径：" + str(candidates))


def detect_status_bottom(im):
    """在一张浅色截图上找状态栏文字的最低行；返回裁切线。"""
    w, h = im.size
    px = im.load()
    blocks, cur = [], []
    for y in range(0, min(260, h)):
        dark = sum(1 for x in range(0, w, 3) if sum(px[x, y]) < 560)
        if dark / max(1, (w / 3)) > 0.005:
            cur.append(y)
        elif cur:
            blocks.append((cur[0], cur[-1]))
            cur = []
    if cur:
        blocks.append((cur[0], cur[-1]))
    if not blocks:
        return 0
    # 第一块是状态栏，第二块是应用自己的标题，取第一块底边 + 留白
    return blocks[0][1] + 26


def title_block(im):
    """应用标题（屏幕录制）所在行的纵向区间，用于两张图的对齐。"""
    w, h = im.size
    px = im.load()
    bg = px[10, min(400, h - 1)]
    ys = []
    for y in range(0, min(180, h)):
        n = 0
        for x in range(w // 3, w * 2 // 3, 2):
            r, g, b = px[x, y]
            if abs(r - bg[0]) + abs(g - bg[1]) + abs(b - bg[2]) > 90:
                n += 1
        if n > 6:
            ys.append(y)
    return (ys[0], ys[-1]) if ys else None


def gradient_bg():
    bg = Image.new("RGB", CANVAS)
    d = ImageDraw.Draw(bg)
    for y in range(CANVAS[1]):
        t = y / (CANVAS[1] - 1)
        d.line([(0, y), (CANVAS[0], y)],
               fill=tuple(round(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t) for i in range(3)))
    glow = Image.new("L", CANVAS, 0)
    ImageDraw.Draw(glow).ellipse([-260, -420, 1340, 700], fill=90)
    glow = glow.filter(ImageFilter.GaussianBlur(160))
    bg.paste(Image.new("RGB", CANVAS, (255, 255, 255)), (0, 0), glow)
    return bg


def draw_tracked(draw, text, font, center_x, y, fill, tracking):
    widths = [draw.textlength(ch, font=font) for ch in text]
    total = sum(widths) + tracking * (len(text) - 1)
    x = center_x - total / 2
    for ch, wd in zip(text, widths):
        draw.text((x, y), ch, font=font, fill=fill)
        x += wd + tracking


def fit_cover(screen, iw, ih):
    sw, sh = screen.size
    scale = max(iw / sw, ih / sh)
    nw, nh = round(sw * scale), round(sh * scale)
    resized = screen.resize((nw, nh), Image.LANCZOS)
    left, top = (nw - iw) // 2, (nh - ih) // 2
    return resized.crop((left, top, left + iw, top + ih))


def fit_top(screen, iw, ih, fill):
    """按宽度缩放、顶部对齐，下方用同一片纯色延展（只用于底色本来就是纯色的画面）。"""
    sw, sh = screen.size
    scale = iw / sw
    nw, nh = round(sw * scale), round(sh * scale)
    resized = screen.resize((nw, min(nh, ih)), Image.LANCZOS)
    canvas = Image.new("RGB", (iw, ih), fill)
    canvas.paste(resized, (0, 0))
    return canvas


def poster(screen, title, subtitle, path, bold, reg, mode="cover", fill=None):
    img = gradient_bg()
    d = ImageDraw.Draw(img)
    draw_tracked(d, title, ImageFont.truetype(bold, TITLE_SIZE), 540, 96, TITLE_COLOR, TITLE_TRACKING)
    draw_tracked(d, subtitle, ImageFont.truetype(reg, SUB_SIZE), 540, 232, SUB_COLOR, SUB_TRACKING)

    x0, y0, x1, y1, r, bw = (FRAME[k] for k in ("x0", "y0", "x1", "y1", "r", "bw"))

    shadow = Image.new("L", CANVAS, 0)
    ImageDraw.Draw(shadow).rounded_rectangle([x0, y0 + 16, x1, y1 + 26], radius=r, fill=120)
    img.paste(Image.new("RGB", CANVAS, (48, 74, 110)), (0, 0), shadow.filter(ImageFilter.GaussianBlur(38)))

    d = ImageDraw.Draw(img)
    d.rounded_rectangle([x0, y0, x1, y1], radius=r, fill=FRAME_COLOR)

    ix0, iy0 = x0 + bw, y0 + bw
    iw, ih = (x1 - bw) - ix0, (y1 - bw) - iy0
    shown = fit_cover(screen, iw, ih) if mode == "cover" else fit_top(screen, iw, ih, fill)

    mask = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, iw - 1, ih - 1], radius=r - bw, fill=255)
    img.paste(shown, (ix0, iy0), mask)

    img.save(path, quality=94, subsampling=0)
    print("  ->", path)


def build_split(dark, light):
    """同一页面的深色/浅色，左右各半拼成对比图。"""
    t1, t2 = title_block(dark), title_block(light)
    dy = (t1[0] - t2[0]) if (t1 and t2) else 0
    if dy:
        if dy > 0:
            light = light.crop((0, dy, light.width, light.height))
        else:
            dark = dark.crop((0, -dy, dark.width, dark.height))
    hh = min(dark.height, light.height)
    dark, light = dark.crop((0, 0, dark.width, hh)), light.crop((0, 0, light.width, hh))
    mid = dark.width // 2
    out = Image.new("RGB", (dark.width, hh))
    out.paste(dark.crop((0, 0, mid, hh)), (0, 0))
    out.paste(light.crop((mid, 0, light.width, hh)), (mid, 0))
    return out


def main():
    ap = argparse.ArgumentParser(description="轻录屏 · 应用市场宣传图生成器")
    ap.add_argument("--shots", nargs=4, required=True,
                    metavar=("DARK", "LIGHT", "MID", "SHEET"),
                    help="四张真机截图，顺序即上传顺序")
    ap.add_argument("--out", required=True, help="输出目录")
    ap.add_argument("--crop-only", action="store_true", help="只裁状态栏")
    args = ap.parse_args()

    imgs = [Image.open(p).convert("RGB") for p in args.shots]
    if len({im.size for im in imgs}) != 1:
        print("[!] 四张截图尺寸不一致，版式可能对不齐：", [im.size for im in imgs], file=sys.stderr)

    cut = detect_status_bottom(imgs[1])
    print(f"状态栏裁切线 y = {cut}")
    crops = [im.crop((0, cut, im.width, im.height)) for im in imgs]

    os.makedirs(args.out, exist_ok=True)
    if args.crop_only:
        for i, c in enumerate(crops, 1):
            p = os.path.join(args.out, f"crop-{i}.jpg")
            c.save(p, quality=95)
            print("  ->", p)
        return

    bold, reg = pick_font(FONT_CANDIDATES_BOLD), pick_font(FONT_CANDIDATES_REG)

    split = build_split(crops[0], crops[1])
    if title_block(crops[0]) and title_block(crops[1]) and \
            title_block(crops[0])[0] != title_block(crops[1])[0]:
        print("[!] 深浅两张的滚动位置不完全一致，接缝处可能有错位", file=sys.stderr)

    names = ["01-深浅色适配", "02-自定义参数", "03-隐私安全"]
    poster(split, *COPY[0], os.path.join(args.out, names[0] + ".jpg"), bold, reg)

    poster(crops[2], *COPY[1], os.path.join(args.out, names[1] + ".jpg"), bold, reg)

    # 弹层那张：顶部的页面行会被弹层横切，先裁掉；主体下方是弹层纯色底，
    # 按宽度缩放后顶部对齐、余下用同一片底色延展。
    sheet = crops[3]
    px = sheet.load()
    top = 0
    for y in range(0, min(400, sheet.height)):
        if px[sheet.width // 2, y][0] > 236 and px[sheet.width // 2, y][1] > 236:
            top = y + 14
            break
    sheet = sheet.crop((0, top, sheet.width, sheet.height))
    fill = sheet.getpixel((40, sheet.height - 40))
    poster(sheet, *COPY[2], os.path.join(args.out, names[2] + ".jpg"), bold, reg,
           mode="top", fill=fill)

    print("完成。上传顺序：", " → ".join(names))


if __name__ == "__main__":
    main()
