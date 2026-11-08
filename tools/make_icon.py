"""
生成「铁锅炖」应用图标（512×512）与启动图标（216×216）。

设计：暖橙渐变底 + 一口奶白色的锅，锅上升起三道弧线 ——
既是炖菜的热气，也是网络信号波，双关"网络工具大杂烩"。

用 4 倍超采样绘制再缩小，边缘自然抗锯齿；不依赖任何在线素材。

用法：python tools/make_icon.py
"""

import os
from PIL import Image, ImageDraw

# ---------- 基础参数 ----------
S = 2048                      # 超采样画布
OUT_DIR_APP = os.path.join("AppScope", "resources", "base", "media")
OUT_DIR_ENTRY = os.path.join("entry", "src", "main", "resources", "base", "media")

BG_TOP = (255, 172, 84)       # 顶部暖橙
BG_BOT = (222, 84, 10)        # 底部深橙
WHITE = (255, 255, 255)
POT = (255, 246, 236)         # 锅身奶白（比口沿稍暗，出层次）


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def draw_icon() -> Image.Image:
    img = Image.new("RGB", (S, S), BG_BOT)
    d = ImageDraw.Draw(img)

    # 垂直渐变底
    for y in range(S):
        d.line([(0, y), (S, y)], fill=lerp(BG_TOP, BG_BOT, y / (S - 1)))

    # 半透明层：热气 / 信号波 + 锅体
    ov = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)

    # 三道弧：从左上绕到右上，越外越淡
    cx, cy = 1024, 1010
    for r, alpha, w in ((228, 255, 46), (398, 198, 46), (566, 138, 46)):
        od.arc([cx - r, cy - r, cx + r, cy + r], 208, 332,
               fill=(255, 255, 255, alpha), width=w)
        # arc 没有圆头，手动在两端补圆点
        for deg in (208, 332):
            import math
            rad = math.radians(deg)
            ex, ey = cx + r * math.cos(rad), cy + r * math.sin(rad)
            od.ellipse([ex - w / 2, ey - w / 2, ex + w / 2, ey + w / 2],
                       fill=(255, 255, 255, alpha))

    # 锅身：底部大圆角，做出锅的圆弧感
    od.rounded_rectangle([566, 1080, 1482, 1626], radius=214,
                         fill=POT + (255,), corners=(False, False, True, True))
    # 口沿：比锅身宽一圈，盖住锅身上缘
    od.rounded_rectangle([470, 986, 1578, 1118], radius=66, fill=WHITE + (255,))
    # 锅底一条淡淡的反光
    od.rounded_rectangle([706, 1508, 1342, 1552], radius=22,
                         fill=(255, 255, 255, 70))

    img = Image.alpha_composite(img.convert("RGBA"), ov).convert("RGB")
    return img


def main():
    icon = draw_icon()
    big = icon.resize((512, 512), Image.LANCZOS)

    targets = [
        (os.path.join(OUT_DIR_APP, "app_icon.png"), 512),
        (os.path.join(OUT_DIR_ENTRY, "app_icon.png"), 512),
        (os.path.join(OUT_DIR_ENTRY, "startIcon.png"), 216),
    ]
    for path, size in targets:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        out = big if size == 512 else icon.resize((size, size), Image.LANCZOS)
        out.convert("RGBA").save(path, "PNG")
        print(f"wrote {path} {out.size}")

    # 预览图（带圆角，模拟桌面效果），仅用于人工检查
    preview = Image.new("RGBA", (640, 640), (241, 243, 245, 255))
    mask = Image.new("L", (512, 512), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, 511, 511], radius=118, fill=255)
    rounded = big.convert("RGBA")
    rounded.putalpha(mask)
    preview.paste(rounded, (64, 64), rounded)
    preview.save("icon_preview.png")
    print("wrote icon_preview.png")


if __name__ == "__main__":
    main()
