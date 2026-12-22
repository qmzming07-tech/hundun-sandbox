#!/usr/bin/env python3
"""N0 修订样张：自画题字与小数字，正文用缝合像素 12px（原样 / 刀刻改版）。
用法：gen_n0_r2.py <缝合像素 ttf> <创角页空底图 1920x1080> <输出目录>
题字笔画沿用 codex/titles.txt（每对字符是 24 进制的 x、y），titles_r2.txt 里的改字覆盖同名字。"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
OUT = Path(sys.argv[3])
BODY = ImageFont.truetype(sys.argv[1], 12)
PAPER, SAND, GOLD, DIM, BLUE = "#ede5d0", "#ffe1a9", "#edc58c", "#a0b8bb", "#172a37"
THIN = set("蜕貌凝赋期混")          # 笔画密，竖画收到 2 像素，留出字怀

strokes = {}
for name in ("codex/titles.txt", "titles_r2.txt"):
    for line in (HERE / name).read_text(encoding="utf-8").splitlines():
        k, *v = line.split() or [""]
        if k:
            strokes[k] = v


def title(ch):
    px = set()
    for t in strokes[ch]:
        v = [int(c, 24) for c in t]
        for i in range(2, len(v) - 1, 2):
            x, y, u, w = v[i - 2:i + 2]
            n = max(1, abs(u - x), abs(w - y))
            wide = 3 if u == x and abs(w - y) > 13 and ch not in THIN else 2
            for j in range(n + 1):
                a, b = int(x + (u - x) * j / n + .5), int(y + (w - y) * j / n + .5)
                px |= {(a + p, b + q) for p in range(wide) for q in range(2)}
    # 刀口：外露的横画起笔、竖画起笔各切去一角，收笔反向切
    cut = set()
    for x, y in px:
        run = 0
        while (x + run, y) in px:
            run += 1
        if run >= 6 and all((x + d, y + 1) in px for d in range(4)):
            if not {(x - 1, y), (x - 1, y + 1), (x, y + 2), (x, y - 1), (x - 1, y + 2), (x + 1, y + 2)} & px:
                cut.add((x, y + 1))
            e = x + run - 1
            if not {(e + 1, y + 1), (e, y - 1), (e, y + 2), (e - 1, y - 1), (e + 1, y + 2)} & px and (e, y + 1) in px:
                cut.add((e, y))
        if (x - 1, y) not in px and (x, y - 1) not in px and run in (2, 3) and all((x + r, y + d) in px for d in range(5) for r in range(run)) \
                and not any((x + r, y - 1) in px for r in range(-1, run + 1)):
            cut |= {(x + run - 1, y)} | ({(x + run - 2, y), (x + run - 1, y + 1)} if run == 3 else set())
    im = Image.new("L", (24, 24))
    for p in px - cut:
        if 0 <= p[0] < 24 and 0 <= p[1] < 24:
            im.putpixel(p, 255)
    return im


def carve(im):
    """刀刻改版：外露的长横起笔下压一点、长竖起笔左侧挑一点，不碰别的笔画。"""
    w, h = im.size
    g = im.load()
    on = lambda x, y: 0 <= x < w and 0 <= y < h and g[x, y] > 0
    add = []
    for y in range(h):
        for x in range(w):
            if not on(x, y):
                continue
            if not on(x - 1, y) and all(on(x + d, y) for d in range(5)) and not any(on(x + a, y + b) for a in (-1, 0, 1) for b in (-1, 1, 2)) and not on(x - 2, y + 1):
                add.append((x, y + 1)) if y < 11 else None
            if not on(x, y - 1) and all(on(x, y + d) for d in range(4)) and not any(on(x + a, y + b) for a in (-1, 1) for b in (-1, 0, 1)) and not on(x - 2, y) and x:
                add.append((x - 1, y))
    for p in add:
        if p[1] < h:
            g[p] = 255
    return im


def body(ch, cut):
    w = int(BODY.getlength(ch))
    im = Image.new("L", (max(1, w), 16))
    d = ImageDraw.Draw(im)
    d.fontmode = "1"
    d.text((0, 0), ch, font=BODY, fill=255)
    return carve(im) if cut and ord(ch) > 0x2E7F else im


DIGIT = {  # 5×7，自画
    "0": "01110/10001/10001/10001/10001/10001/01110", "1": "00100/01100/00100/00100/00100/00100/01110",
    "2": "01110/10001/00001/00110/01000/10000/11111", "3": "11110/00001/00001/01110/00001/00001/11110",
    "4": "00010/00110/01010/10010/11111/00010/00010", "5": "11111/10000/11110/00001/00001/10001/01110",
    "6": "00110/01000/10000/11110/10001/10001/01110", "7": "11111/00001/00010/00100/00100/01000/01000",
    "8": "01110/10001/10001/01110/10001/10001/01110", "9": "01110/10001/10001/01111/00001/00010/01100",
    ".": "00000/00000/00000/00000/00000/01100/01100", "/": "00001/00001/00010/00100/01000/10000/10000",
    "%": "11001/11001/00010/00100/01000/10011/10011", "+": "00000/00100/00100/11111/00100/00100/00000",
    "-": "00000/00000/00000/11111/00000/00000/00000"}


def digit(ch):
    im = Image.new("L", (6, 8))
    for y, row in enumerate(DIGIT[ch].split("/")):
        for x, c in enumerate(row):
            if c == "1":
                im.putpixel((x, y), 255)
    return im


def text(dst, kind, s, x, y, color=PAPER, align=0.0, gap=0, z=2, outline=None):
    cut = kind == "carve"
    gl = []
    for ch in s:
        if ch == " ":
            gl.append((None, {"title": 10, "digit": 3}.get(kind, 4)))
        elif kind == "title":
            gl.append((title(ch), 24))
        elif kind == "digit":
            gl.append((digit(ch), 6))
        else:
            g = body(ch, cut)
            gl.append((g, g.width))
    total = sum(w * z + gap for _, w in gl) - gap
    x = round(x - total * align)
    mask = Image.new("L", dst.size)
    for g, w in gl:
        if g:
            mask.paste(g.resize((g.width * z, g.height * z), 0), (x, y))
        x += w * z + gap
    if outline:
        for dx in (-z, 0, z):
            for dy in (-z, 0, z):
                o = Image.new("L", dst.size)
                o.paste(mask, (dx, dy))
                dst.paste(outline, (0, 0), o)
    dst.paste(color, (0, 0), mask)
    return total


def sample():
    im = Image.new("RGB", (1920, 1080), BLUE)
    d = ImageDraw.Draw(im)
    rule = lambda y: d.line((76, y, 1844, y), fill="#64716b")
    for x, s in ((100, "混沌七天"), (780, "创建角色"), (1330, "突破"), (1500, "蜕凡中期")):
        text(im, "title", s, x, 60, SAND, gap=5)
    rule(140)
    ring = Image.open(ROOT / "assets/game/ui.realm_ring.png").convert("RGBA").crop((0, 0, 48, 48)).resize((96, 96), 0)
    for i, (g, s) in enumerate((("蜕", "蜕凡初期    蜕凡中期    蜕凡后期"), ("凝", "凝真"), ("至", "至人"))):
        x = (100, 780, 1150)[i]
        im.paste(ring, (x, 160), ring)
        text(im, "title", g, x + 49, 185, SAND, .5)
        text(im, "plain", s, x + 130, 194)
    bar = Image.open(ROOT / "assets/game/ui.bar_frame.png").convert("RGBA")
    bar = bar.crop((0, 0, 112, 10)).resize((224, 20), 0) if bar.width >= 112 else bar.resize((224, 20), 0)
    for i, (n, v, w, c) in enumerate((("护体", "80 / 80", 208, "#34506b"), ("体魄", "100 / 100", 208, "#7a3f2a"), ("灵机", "240 / 600", 84, "#2c6f6a"))):
        y = 160 + i * 34
        text(im, "plain", n, 1500, y - 6)
        im.paste(bar, (1570, y), bar)
        d.rectangle((1578, y + 6, 1578 + w - 1, y + 13), fill=c)
        text(im, "digit", v, 1682, y + 3, "#fff1db", .5, outline="#0c0c18")
    rule(284)
    para = ["荒星之上，灵机稀薄。", "无名散修独行于赤脊之间，拾灵石，纳灵机，一日一寸。", "转化率已至九成，可入蜕凡中期。", "灵石收入随身包，包满则留原块。",
            "禀赋 厚生 敏行 薄身 筑者 剩余 缺点 暖玉", "转化率 89.99%    灵机 600 → 1800    Shift + F9"]
    for i, (k, t) in enumerate((("plain", "一  开源字体原样"), ("carve", "二  加刀口的改版"))):
        x = 100 + i * 930
        text(im, k, t, x, 304, GOLD)
        for j, s in enumerate(para):
            text(im, k, s, x, 354 + j * 40)
        text(im, k, "荒星灵机薄", x, 620, z=8)
        text(im, k, "转化率已成", x, 770, z=8)
        text(im, k, "上面两行放大 8 倍，看笔画差别", x, 920, DIM)
    d.line((960, 300, 960, 950), fill="#546367")
    rule(970)
    text(im, "digit", "0123456789  .  /  %  +  -", 100, 1000, SAND, z=4)
    text(im, "plain", "小数字，放大 4 倍", 960, 1000, DIM)
    im.save(OUT / "n0-sample.png")


def page(kind, blank, name):
    im = Image.open(blank).convert("RGB")
    t = lambda s, x, y, c=PAPER, k=kind, gap=0, a=.5: text(im, k, s, x, y - (22 if k == "title" else 17), c, a, gap)
    sh = lambda s, x, y, gap: (t(s, x, y + 4, "#100f1d", "title", gap), t(s, x, y, SAND, "title", gap))
    sh("创建角色", 960, 98, 16)
    sh("形貌", 237, 257, 4)
    sh("天赋", 1410, 257, 4)
    t("随机外观", 547, 258, "#b4d8d1")
    t("剩余点数", 1597, 258, DIM)
    t("6 / 6", 1729, 258, "#a6e6db")
    for x, y, s in ((170, 332, "姓名"), (170, 445, "衣装"), (170, 592, "发色"), (170, 697, "肤色"), (170, 802, "衣色"),
                    (1342, 332, "资质"), (1342, 445, "禀赋与缺点"), (1342, 626, "过往")):
        ImageDraw.Draw(im).polygon([(x - 25, y), (x - 19, y - 6), (x - 13, y), (x - 19, y + 6)], fill=GOLD)
        t(s, x, y, GOLD, a=0)
    t("无名散修", 164, 382, DIM, a=0)
    t("红绫", 274, 512)
    t("月白", 511, 512)
    for i, y in enumerate((592, 697, 802)):
        t(("墨黑", "暖玉", "素白")[i], 604, y, DIM, a=1)
    for i, s in enumerate(("平常 0", "澄明 +3", "迟悟 -2", "灵觉 +2", "厚生 +2", "敏行 +2")):
        t(s, 1388 + i % 3 * 158, 382 if i < 3 else 494, "#c2f9df" if i == 0 else PAPER)
    for i, s in enumerate(("迟滞 -1", "薄身 -1", "无名 0", "筑者 +1", "行脚 +1", "习剑 +1")):
        t(s, 1427 + i % 2 * 238, (563, 677, 746)[i >> 1], "#c2f9df" if i == 2 else PAPER)
    t("轻装入世，不额外携带物品。", 1316, 825, "#c1d4d6", a=0)
    sh("无名散修", 960, 784, 5)
    t("蜕凡初期  ·  50.00%", 960, 832, "#bbdad5")
    t("返回", 240, 982)
    d = ImageDraw.Draw(im)
    for x, k in ((188, 1), (1722, -1)):           # ‹ › 开源字体里没有，自画
        for i in range(-3, 4):
            d.rectangle((x + k * abs(i) * 2, 981 + i * 2, x + k * abs(i) * 2 + 1, 982 + i * 2), fill=PAPER)
    t("默认散修", 1351, 982)
    t("选择世界", 1635, 982, "#fff0c7")
    for s, x, c in (("角色", 830, GOLD), ("世界", 973, DIM), ("启程", 1115, DIM)):
        t(s, x, 982, c)
    im.save(OUT / name)


OUT.mkdir(parents=True, exist_ok=True)
sample()
page("plain", sys.argv[2], "n0-page-1.png")
page("carve", sys.argv[2], "n0-page-2.png")
(OUT / "title").mkdir(exist_ok=True)
for c in strokes:
    title(c).save(OUT / "title" / f"U+{ord(c):04X}.png")
