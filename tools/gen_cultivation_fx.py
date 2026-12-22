#!/usr/bin/env python3
"""用程序绘制修行与突破特效的帧条（同样的参数永远得到同样的像素）。

用法：python3 tools/gen_cultivation_fx.py [输出目录，默认 assets/source]
只用核心 32 色、全透明或全不透明。流动的气丝、光屑由 game/fx/cultivation_fx.gd 逐像素画，这里只画：
- fx.qi_wave   突破时向外推开的气浪：两层毛笔弧，收笔出飞白，散掉前断开
- fx.qi_burst  爆发瞬间的核心：一点金 → 一团亮 → 卷出去的几笔弧
- fx.dust_roll 气浪贴地掀起的尘卷（灰褐四阶，运行时按脚下方块换色）
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

W, L, M, D = "#e8ddcc", "#8ce0c8", "#3fa596", "#2c6f6a"
GOLD = "#ffe6a0"
DUST = ["#6e5e55", "#8a786b", "#a8978a", "#c9bba9"]
BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16 + 1 / 32


def rgb(h):
    return [int(h[i:i + 2], 16) for i in (1, 3, 5)]


def noise(rng, u, v, nu, nv):
    """值噪声：u 方向 nu 格首尾相接（用于角度），v 方向 nv 格。u、v 取 0–1。"""
    g = rng.random((nv + 2, nu))
    x, y = (u % 1) * nu, np.clip(v, 0, 1) * nv
    i, j = x.astype(int) % nu, y.astype(int)
    fx, fy = x - np.floor(x), y - j
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a = g[j, i] * (1 - fx) + g[j, (i + 1) % nu] * fx
    b = g[j + 1, i] * (1 - fx) + g[j + 1, (i + 1) % nu] * fx
    return a * (1 - fy) + b * fy


def polar(n):
    y, x = np.mgrid[0:n, 0:n] + 0.5 - n / 2
    return x, y, np.hypot(x, y), np.arctan2(y, x) / (2 * np.pi) % 1, np.tile(BAYER, (n // 4 + 1, n // 4 + 1))[:n, :n]


def paint(out, mask, color):
    out[mask] = rgb(color) + [255]


def strokes(im, n, rng_seed, count, radius, thick, life, colors, sweep=0.0, squash=1.0):
    """沿圆周的一组毛笔弧：两头收尖，笔肚厚；life 变小时顺着笔势出飞白、断开，最后散掉。"""
    x, y, r, a, bay = polar(n)
    r = np.hypot(x, y / squash)
    a = np.arctan2(y / squash, x) / (2 * np.pi) % 1
    rng = np.random.default_rng(rng_seed)
    for s in range(count):
        a0 = (s + rng.uniform(-0.3, 0.3)) / count
        span = rng.uniform(0.9, 2.1) / count
        off, w = rng.uniform(-0.17, 0.05), thick * rng.uniform(0.35, 1.2)
        tilt = rng.uniform(0.05, 0.17)                       # 笔画略带旋出的势
        hair = rng.random(64)                                 # 每根“笔毫”的墨量
        u = ((a - a0 - sweep * (1 + off * 3)) % 1) / span     # 0 起笔 → 1 收笔
        inside = u < 1
        taper = np.sin(np.pi * np.clip(u, 0, 1) ** 0.7) ** 0.8
        edge = radius * (1 + off + tilt * (u - 0.5))
        k = (edge - r) / np.maximum(w * taper, 0.6)           # 0 外沿 → 1 内沿
        ink = hair[(np.clip(k, 0, 1) * max(2, w)).astype(int) % 64]
        # 飞白：收笔处、内沿、以及整体变干时，墨少的笔毫先断
        dry = np.clip(u, 0, 1) * 0.55 + np.clip(k, 0, 1) * 0.35 + (1 - life) * 1.05
        on = inside & (k >= 0) & (k < 1) & (0.55 + 0.75 * ink + 0.18 * (bay - 0.5) > dry)
        heat = (1 - np.clip(k, 0, 1)) * 0.6 + ink * 0.35 + life * 0.55 - np.clip(u, 0, 1) * 0.35
        for c, th in zip(colors, (-9, 0.52, 0.82, 1.12)):
            paint(im, on & (heat > th), c)


def qi_wave(n=320, frames=10):
    """两层弧：外层疏而快，内层短而慢，错开角度，合起来像一圈被推开的气而不是一个罩子。"""
    out = []
    for i in range(frames):
        t = (i + 0.6) / frames
        go = 1 - (1 - t) ** 2.3
        im = np.zeros((n, n, 4), np.uint8)
        life = 1 - max(0.0, t - 0.25) / 0.75
        strokes(im, n, 11, 7, 100 * go, 5 + 6 * go, life * 0.85, (D, D, M, L), sweep=0.10 * go + 0.06)
        strokes(im, n, 9, 8, 146 * go, 6 + 22 * go * (1.12 - go), min(1.0, life * 1.12), (D, M, L, W), sweep=0.05 * go)
        out.append(im)
    return out


def qi_burst(n=128, frames=6):
    """爆发核心：一点真火 → 一团亮 → 从中间空开，化成几笔卷出去的弧。"""
    x, y, r, a, bay = polar(n)
    out = []
    for i in range(frames):
        im = np.zeros((n, n, 4), np.uint8)
        q = np.hypot(x / 1.25, y)                             # 略扁，横向铺开
        if i == 0:
            paint(im, q < 14, L)
            paint(im, q < 11, W)
            paint(im, q < 5, GOLD)
        elif i == 1:
            paint(im, (q < 39) & (bay < 0.55), L)
            paint(im, q < 34, W)
            paint(im, q < 15, GOLD)
        elif i == 2:
            strokes(im, n, 3, 6, 44, 24, 1.0, (M, L, W, W), sweep=0.05, squash=0.85)
        else:
            t = (i - 2) / 3
            strokes(im, n, 3, 6, 44 + 14 * t, 20 - 13 * t, 0.95 - 0.55 * t, (D, M, L, W), sweep=0.05 + 0.07 * t, squash=0.85)
        out.append(im)
    return out


def dust_roll(w=40, h=28, frames=9):
    """向右翻卷的尘浪：几团尘沿地面推进，前沿卷起，随后从里往外散成颗粒。"""
    y, x = np.mgrid[0:h, 0:w] + 0.5
    bay = np.tile(BAYER, (h // 4 + 1, w // 4 + 1))[:h, :w]
    rng = np.random.default_rng(31)
    n1 = noise(rng, x / w, y / h, 11, 8)
    out = []
    for i in range(frames):
        t = (i + 1) / frames
        grow = 1 - (1 - t) ** 2
        im = np.zeros((h, w, 4), np.uint8)
        blobs = [(8 + 6 * grow, 2.2 + 3.2 * grow, 0.0), (15 + 8 * grow, 3.0 + 4.8 * grow, 1.5 * grow),
                 (22 + 9 * grow, 2.6 + 4.6 * grow, 6.5 * grow), (18 + 7 * grow, 1.0 + 4.0 * grow, 11 * grow)]
        shade = np.full((h, w), -9.0)
        for cx, rad, up in blobs:
            cy = h - rad * 0.75 - up
            d = np.hypot((x - cx) * 0.9, y - cy) / rad
            s = 1 - d + 0.5 * (n1 - 0.5)
            lit = ((cx - x) * 0.45 + (cy - y) * 0.9) / rad      # 光从左上来
            m = s > 0
            shade[m] = np.maximum(shade[m], (lit + 0.55 * s)[m])
        erode = 0.86 * np.clip((t - 0.38) / 0.62, 0, 1)
        on = (shade > -9) & (n1 * 0.55 + bay * 0.45 > erode * 0.95)
        v = shade + (bay - 0.5) * 0.3
        for c, th in zip(DUST, (-9, -0.12, 0.38, 0.85)):
            paint(im, on & (v > th), c)
        out.append(im)
    return out


def main():
    dst = Path(sys.argv[1] if len(sys.argv) > 1 else "assets/source")
    dst.mkdir(parents=True, exist_ok=True)
    for name, fr in (("fx.qi_wave", qi_wave()), ("fx.qi_burst", qi_burst()), ("fx.dust_roll", dust_roll())):
        Image.fromarray(np.concatenate(fr, 1)).save(dst / f"{name}.png")
        print(name, fr[0].shape[1], "x", fr[0].shape[0], "×", len(fr))


if __name__ == "__main__":
    main()
