"""生成应用图标的所有落地产物（release / beta / exp 三档）。

只处理**应用图标**，不涉及界面里的功能图标（icon_chip.svg 那些还在 resources/media 下）。

产物分两类：
    design/icon/layered/   分层资源，打包脚本用它替换进 AppScope / entry 的 media
    design/icon/png/<渠道>/ 单张成品图标，12 个尺寸，给上架、商店、文档、宣传用

参数全部来自 design/icon/icon_viewfinder_{beta,exp}.svg（Inkscape 里手工调过），
环境没有 cairosvg / inkscape CLI，所以 SVG 是设计真源、Python 是渲染器。
**改 SVG 后必须同步下面的 BADGES**。

各字段与 SVG 的对应关系：
    x / y / w / h      -> <rect x y width height>
    rx / ry            -> <rect rx ry>（PIL 只支持单一半径，取两者均值）
    color              -> <rect style="fill:...">
    text_x / baseline  -> <text x y>（SVG 的 y 是基线）
    font_size          -> <text style="font-size:...">
"""
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(ROOT, 'AppScope', 'resources', 'base', 'media')
SRC_FG = os.path.join(MEDIA, 'foreground.png')
SRC_BG = os.path.join(MEDIA, 'background.png')

ICON_DIR = os.path.join(ROOT, 'design', 'icon')
LAYERED_DIR = os.path.join(ICON_DIR, 'layered')
PNG_DIR = os.path.join(ICON_DIR, 'png')

# 与 design/icon/png/ 下已有的规格保持一致（16 用于极小场景，216 是 AGC 要求的小图）
SIZES = [16, 32, 48, 64, 96, 128, 192, 216, 256, 384, 512, 1024]

FONT_PATH = r'C:\Windows\Fonts\CascadiaCode.ttf'

# 与 SVG 一一对应；改 SVG 记得同步这里
BADGES = {
    'beta': {
        'x': 631.57361, 'y': 687.21234,
        'w': 344.50296, 'h': 173.81676,
        'rx': 26.376043, 'ry': 18.933928,
        'color': (0x4A, 0xD6, 0xED, 255),      # #4AD6ED
        'text': 'BETA',
        'text_x': 669.43054, 'baseline': 812.94885,
        'font_size': 112,
    },
    'exp': {
        'x': 631.57361, 'y': 687.21234,
        'w': 266.13562, 'h': 173.81676,
        'rx': 20.376036, 'ry': 18.933928,
        'color': (0xF9, 0xBE, 0x24, 255),      # #F9BE24
        'text': 'EXP',
        'text_x': 664.01642, 'baseline': 812.94885,
        'font_size': 112,
    },
}

TEXT_COLOR = (0, 0, 0, 255)


def build_foreground(spec):
    """在原前景图上叠加渠道徽标。"""
    base = Image.open(SRC_FG).convert('RGBA')
    layer = Image.new('RGBA', base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)

    # SVG 用椭圆圆角（rx != ry），PIL 只有单一半径，取均值——1024 画布上肉眼无差
    radius = round((spec['rx'] + spec['ry']) / 2)

    draw.rounded_rectangle(
        [spec['x'], spec['y'], spec['x'] + spec['w'], spec['y'] + spec['h']],
        radius=radius,
        fill=spec['color']
    )

    font = ImageFont.truetype(FONT_PATH, spec['font_size'])
    # anchor='ls' = 左对齐 + 基线对齐，直接对应 SVG 的 <text x y>
    draw.text((spec['text_x'], spec['baseline']), spec['text'],
              font=font, fill=TEXT_COLOR, anchor='ls')

    return Image.alpha_composite(base, layer)


def compose(foreground, background):
    """前景 + 背景合成单张成品图标（RGB，去掉 alpha）。"""
    return Image.alpha_composite(background, foreground).convert('RGB')


def main():
    os.makedirs(LAYERED_DIR, exist_ok=True)
    background = Image.open(SRC_BG).convert('RGBA')

    # ---------------------------------------------- 分层资源
    background.save(os.path.join(LAYERED_DIR, 'background.png'))
    print(f'{"layered/background.png":36s} -> 1024x1024')

    foregrounds = {}
    for key in ['release', 'beta', 'exp']:
        if key == 'release':
            fg = Image.open(SRC_FG).convert('RGBA')
        else:
            fg = build_foreground(BADGES[key])
        foregrounds[key] = fg
        path = os.path.join(LAYERED_DIR, f'foreground-{key}.png')
        fg.save(path)
        print(f'{f"layered/foreground-{key}.png":36s} -> 1024x1024')

    # ---------------------------------------------- 单张成品（三套 × 12 尺寸）
    for key in ['release', 'beta', 'exp']:
        comp = compose(foregrounds[key], background)
        out_dir = os.path.join(PNG_DIR, key)
        os.makedirs(out_dir, exist_ok=True)
        for size in SIZES:
            img = comp if size == comp.width else comp.resize((size, size), Image.LANCZOS)
            img.save(os.path.join(out_dir, f'icon_{size}.png'), optimize=True)
        print(f'png/{key}/{"icon_*.png":24s} -> {len(SIZES)} 个尺寸 {SIZES[0]}~{SIZES[-1]}')


if __name__ == '__main__':
    main()
