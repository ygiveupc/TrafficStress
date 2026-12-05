"""
生成「万维工坊」应用图标（512×512）与启动图标（216×216）。

设计 v2：暖橙渐变底 + 一口带双耳的奶白炖锅，锅口升起三道
由粗到细的弧线 —— 既是炖菜的热气，也是网络信号波，
双关「网络工具大杂烩」。

v2 相对 v1 的打磨：
  - 双耳：锅口两侧加把手，一眼认出是「锅」而不是「垃圾桶/杯子」
  - 弧线由粗到细（52/42/32）+ 透明度递减，热气有纵深不呆板
  - 锅底加同心反光弧，锅身更立体
  - 弧线锚定锅口中心，与锅的间距收得更紧

用 4 倍超采样绘制再缩小，边缘自然抗锯齿；不依赖任何在线素材。

用法：python tools/make_icon.py
"""

import math
import os

from PIL import Image, ImageDraw, ImageFilter

S = 2048                      # 超采样画布
OUT_DIR_APP = os.path.join("AppScope", "resources", "base", "media")
OUT_DIR_ENTRY = os.path.join("entry", "src", "main", "resources", "base", "media")

BG_TOP = (255, 176, 92)       # 顶部暖橙
BG_BOT = (218, 78, 8)         # 底部深橙
WHITE = (255, 255, 255)
POT = (255, 244, 232)         # 锅身奶白（比口沿稍暗，出层次）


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

    # 三道弧：锚定锅口中心，由内到外变细变淡，两端补圆头
    cx, cy = 1024, 1000
    for r, w, alpha in ((238, 52, 255), (404, 42, 205), (566, 32, 150)):
        od.arc([cx - r, cy - r, cx + r, cy + r], 206, 334,
               fill=(255, 255, 255, alpha), width=w)
        for deg in (206, 334):
            rad = math.radians(deg)
            ex, ey = cx + r * math.cos(rad), cy + r * math.sin(rad)
            od.ellipse([ex - w / 2, ey - w / 2, ex + w / 2, ey + w / 2],
                       fill=(255, 255, 255, alpha))

    # 双耳：锅口沿两侧的把手
    od.rounded_rectangle([318, 1016, 512, 1116], radius=50, fill=WHITE + (255,))
    od.rounded_rectangle([1536, 1016, 1730, 1116], radius=50, fill=WHITE + (255,))

    # 口沿：比锅身宽一圈，盖住锅身上缘
    od.rounded_rectangle([452, 986, 1596, 1120], radius=67, fill=WHITE + (255,))

    # 锅身：底部大圆角，做出锅的圆弧感
    od.rounded_rectangle([556, 1080, 1492, 1640], radius=230,
                         fill=POT + (255,), corners=(False, False, True, True))
    # 锅底两条反光弧，锅身更立体
    # 注意：ov 层上画半透明色是「替换像素」而非混合，会挖穿锅身露出背景，
    # 所以这里直接用不透明的微亮奶白。
    od.rounded_rectangle([700, 1480, 1348, 1530], radius=25,
                         fill=(255, 251, 245, 255))
    od.rounded_rectangle([800, 1560, 1248, 1596], radius=18,
                         fill=(252, 246, 236, 255))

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
