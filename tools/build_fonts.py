#!/usr/bin/env python3
"""生成游戏用的三个字体文件（assets/fonts/）。需要 fonttools。

- hundun_title.ttf  标题与境界字，自画，笔画在 art/fonts/src/title-strokes.txt。一格 24 像素，字号只用 24 的倍数（通常 48）
- hundun_digit.ttf  状态条与物品格的小数字，自画，5×7。一格 8 像素，字号只用 8 的倍数（通常 16）
- hundun_body.ttf   正文：缝合像素字体 12px 比例简体版，字形原样，只补了 ‹ › − ✗ 四个符号，所以按 OFL 改名。字号只用 12 的倍数（通常 24）

用法：python3 tools/build_fonts.py [--fusion <缝合像素 ttf>]   # 不给 --fusion 时只重做标题和小数字
缝合像素下载：https://github.com/TakWolf/fusion-pixel-font/releases/tag/2026.11.10 （12px-proportional-ttf，zh_hans）
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "fonts"
STROKES = ROOT / "art" / "fonts" / "src" / "title-strokes.txt"
UNIT = 100      # 一个像素的字体单位
THIN = set("魄蜕貌凝赋期混囊确程集重息真造选得限率转备装图星炼归初界")      # 笔画密，竖画收到 2 像素
DIGITS = {
    "0": "01110/10001/10001/10001/10001/10001/01110", "1": "00100/01100/00100/00100/00100/00100/01110",
    "2": "01110/10001/00001/00110/01000/10000/11111", "3": "11110/00001/00001/01110/00001/00001/11110",
    "4": "00010/00110/01010/10010/11111/00010/00010", "5": "11111/10000/11110/00001/00001/10001/01110",
    "6": "00110/01000/10000/11110/10001/10001/01110", "7": "11111/00001/00010/00100/00100/01000/01000",
    "8": "01110/10001/10001/01110/10001/10001/01110", "9": "01110/10001/10001/01111/00001/00010/01100",
    ".": "00000/00000/00000/00000/00000/01100/01100", "/": "00001/00001/00010/00100/01000/10000/10000",
    "%": "11001/11001/00010/00100/01000/10011/10011", "+": "00000/00100/00100/11111/00100/00100/00000",
    "-": "00000/00000/00000/11111/00000/00000/00000",
    # 快捷栏上的按键字母
    "C": "01110/10001/10000/10000/10000/10001/01110", "E": "11111/10000/10000/11110/10000/10000/11111",
    "V": "10001/10001/10001/10001/01010/01010/00100", "Z": "11111/00001/00010/00100/01000/10000/11111"}


def read_strokes() -> dict[str, list[str]]:
    out = {}
    for line in STROKES.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("# "):
            k, *v = line.split()
            out[k] = v
    return out


def title_pixels(ch: str, strokes: list[str]) -> set[tuple[int, int]]:
    px = set()
    for t in strokes:
        v = [int(c, 24) for c in t]
        for i in range(2, len(v) - 1, 2):
            x, y, u, w = v[i - 2:i + 2]
            n = max(1, abs(u - x), abs(w - y))
            wide = 3 if u == x and abs(w - y) > 13 and ch not in THIN and ord(ch) > 0x2E7F else 2
            for j in range(n + 1):
                a, b = int(x + (u - x) * j / n + .5), int(y + (w - y) * j / n + .5)
                px |= {(a + p, b + q) for p in range(wide) for q in range(2)}
    return px - _knife_cuts(px)


def _knife_cuts(px: set) -> set:
    """刀口：外露的横画起笔、竖画起笔各切去一角，横画收笔反向切。"""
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
        if (x - 1, y) not in px and run in (2, 3) and all((x + r, y + d) in px for d in range(5) for r in range(run)) \
                and not any((x + r, y - 1) in px for r in range(-1, run + 1)):
            cut |= {(x + run - 1, y)} | ({(x + run - 2, y), (x + run - 1, y + 1)} if run == 3 else set())
    return cut


def outline(px: set, baseline: int):
    """像素 → 按行合并的方块轮廓。baseline 是基线所在的行（该行上沿）。"""
    pen = TTGlyphPen(None)
    rows: dict[tuple[int, int], list[int]] = {}
    for y in sorted({p[1] for p in px}):
        xs = sorted(p[0] for p in px if p[1] == y)
        start = prev = xs[0]
        for x in xs[1:] + [10 ** 6]:
            if x != prev + 1:
                rows.setdefault((start, prev + 1), []).append(y)
                start = x
            prev = x
    for (a, b), ys in rows.items():       # 上下相邻、左右相同的行并成一块
        top = last = ys[0]
        for y in ys[1:] + [10 ** 6]:
            if y != last + 1:
                x0, x1, y0, y1 = a * UNIT, b * UNIT, (baseline - last - 1) * UNIT, (baseline - top) * UNIT
                pen.moveTo((x0, y0)); pen.lineTo((x0, y1)); pen.lineTo((x1, y1)); pen.lineTo((x1, y0)); pen.closePath()
                top = y
            last = y
    return pen.glyph()


def build(name: str, file: str, glyphs: dict[str, tuple[set, int]], em: int, baseline: int) -> None:
    order = [".notdef", "space"] + [f"u{ord(c):04X}" for c in glyphs]
    fb = FontBuilder(em * UNIT, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap({0x20: "space", **{ord(c): f"u{ord(c):04X}" for c in glyphs}})
    empty = TTGlyphPen(None).glyph()
    fb.setupGlyf({".notdef": empty, "space": empty, **{f"u{ord(c):04X}": outline(px, baseline) for c, (px, _) in glyphs.items()}})
    glyf = fb.font["glyf"]
    space = em // 2 if em > 8 else 3
    widths = {".notdef": em, "space": space, **{f"u{ord(c):04X}": w for c, (_, w) in glyphs.items()}}
    fb.setupHorizontalMetrics({g: (w * UNIT, getattr(glyf[g], "xMin", 0) or 0) for g, w in widths.items()})
    fb.setupHorizontalHeader(ascent=baseline * UNIT, descent=-(em - baseline) * UNIT)
    fb.setupNameTable({"familyName": name, "styleName": "Regular", "fullName": name, "psName": name.replace(" ", ""),
                       "copyright": "混沌七天·荒星 项目自绘"})
    fb.setupOS2(sTypoAscender=baseline * UNIT, sTypoDescender=-(em - baseline) * UNIT, usWinAscent=baseline * UNIT, usWinDescent=(em - baseline) * UNIT)
    fb.setupPost()
    fb.font["head"].created = fb.font["head"].modified = 3849120000      # 固定时间，重做时文件不变
    fb.font.recalcTimestamp = False
    fb.save(OUT / file)
    print(f"{file}：{len(glyphs)} 字")


def body(fusion: Path) -> None:
    font = TTFont(fusion, recalcTimestamp=False)
    cmap = font.getBestCmap()
    glyf, hmtx = font["glyf"], font["hmtx"]
    added = {0x2212: cmap[0x2013], 0x2717: cmap[0xD7]}      # − 借 –，✗ 借 ×
    order = font.getGlyphOrder()
    for code, flip in ((0x2039, False), (0x203A, True)):      # ‹ › 自画
        name = f"hundun{code:04X}"
        px = {((3 - abs(i)) if flip else abs(i), 5 + i) for i in range(-3, 4)}
        font.setGlyphOrder(order := order + [name])
        glyf.glyphs[name] = outline({(x + 1, y) for x, y in px}, 9)
        glyf.glyphOrder = order
        hmtx.metrics[name] = (6 * UNIT, 1 * UNIT)
        if "vmtx" in font:
            font["vmtx"].metrics[name] = (12 * UNIT, 0)
        added[code] = name
    for t in font["cmap"].tables:
        if t.isUnicode():
            t.cmap.update(added)
    for rec in list(font["name"].names):
        if rec.nameID in (1, 4, 16):
            rec.string = "Hundun Body"
        elif rec.nameID in (3, 6):
            rec.string = "HundunBody-Regular"
        elif rec.nameID == 10:
            rec.string = "Modified from Fusion Pixel Font 2026.11.10 by TakWolf: added four symbols."
    font.save(OUT / "hundun_body.ttf")
    print(f"hundun_body.ttf：{len(font.getBestCmap())} 字")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--fusion", type=Path)
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    titles = {}
    for c, s in read_strokes().items():
        px = title_pixels(c, s)
        titles[c] = (px, 24 if ord(c) > 0x2E7F else max(p[0] for p in px) + 3)
    for c in "0123456789":
        titles[c] = (titles[c][0], 13)
    build("Hundun Title", "hundun_title.ttf", titles, 24, 21)
    digits = {c: ({(x, y) for y, r in enumerate(g.split("/")) for x, v in enumerate(r) if v == "1"}, 6) for c, g in DIGITS.items()}
    build("Hundun Digit", "hundun_digit.ttf", digits, 8, 7)
    if args.fusion:
        body(args.fusion)
    return 0


if __name__ == "__main__":
    sys.exit(main())
