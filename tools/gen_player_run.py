#!/usr/bin/env python3
"""程序绘制主角跑步循环（大步跑，12 帧）：沿用第三批跑步定稿的上身，重画双腿。

第三批的跑步着地脚每帧只后移 6 像素，满速（14 格/秒 = 224 像素/秒）要 3 倍速播放才不滑步，每秒约 9 步，腿显得过快。
这里把着地脚的每帧位移改为 8 像素，并在两步之间加 2 帧腾空：一步 6 帧 48 像素，满速 28 帧/秒，每秒约 4.7 步。
作者 2026-12-22 从三个方案中选定。

用法：python3 tools/gen_player_run.py        # 写 assets/source/char.player.run.png，再跑 check_assets.py --apply
"""
from __future__ import annotations

import math
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "docs/art/run-v2/batch-03-run.png"
TARGET = ROOT / "assets/source/char.player.run.png"

SIZE = 56
STEP_FRAMES = 6     # 一步的帧数，一个循环两步
STRIDE_PX = 8       # 着地脚每帧后移的像素，与 PlayerView.RUN_STRIDE_PX 一致
GROUND_ANKLE = 52   # 踩平时脚踝的 y
HIP_X = 29
THIGH, SHIN = 10.0, 10.5

# 颜色全部取自原图
OUTLINE = (12, 12, 24, 255)
SHADE = (16, 15, 29, 255)
NAVY = (23, 25, 41, 255)
CLOTH = (36, 40, 56, 255)
LIGHT = (56, 62, 81, 255)
WRAP, WRAP_FAR = (184, 154, 129, 255), (128, 103, 94, 255)
RED, RED_FAR = (173, 49, 41, 255), (98, 32, 42, 255)
DARK = {OUTLINE, SHADE, NAVY, CLOTH, LIGHT, (37, 40, 55, 255), (23, 25, 40, 255), (56, 59, 73, 255)}

# 原图四种上身（后四帧只换手臂与绑腿明暗）：腰线以上全留，腰线到袍底只留袍子及其描边；最后一项是要排除的膝部
TORSO_CUT = [(35, 41, None), (37, 43, None), (35, 41, None), (32, 39, (34, 37, 60, 40))]
BELT_Y = [32, 34, 32, 30]

# 着地段：脚踝相对髋部的 x、离地高度、脚掌角度（度，正为脚尖朝下）
STANCE = [(12, 0, -12), (4, 0, 0), (-4, 0, 0), (-12, 2.5, 38)]
# 摆动段：进度、x、离地高度、脚掌角度
SWING = [(0, -12, 2.5, 38), (.2, -16, 8, 62), (.42, -10, 13, 70), (.62, 1, 11, 30), (.82, 11, 7, 0), (1, 12, 0, -12)]
HIP_Y = [36.4, 37.4, 36.4, 35, 33.8, 34.8]
TORSO = [0, 1, 2, 2, 3, 3]


def _neighbours(x: int, y: int) -> list[tuple[int, int]]:
    around = [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
    return [(a, b) for a, b in around if 0 <= a < SIZE and 0 <= b < SIZE]


def torso(sheet: Image.Image, index: int) -> Image.Image:
    """取出第 index 帧的上身与袍子，去掉腿。"""
    kind = index % 4
    waist, hem, knee = TORSO_CUT[kind]
    src = sheet.crop((index * SIZE, 0, (index + 1) * SIZE, SIZE)).load()
    keep = set()
    for y in range(SIZE):
        for x in range(SIZE):
            if src[x, y][3] == 0:
                continue
            if y <= waist:
                if not (kind == 3 and x >= 37 and y >= 33):   # 腾空帧抬起的前膝高过腰线
                    keep.add((x, y))
            elif y <= hem and src[x, y] not in DARK:
                if knee is None or not (knee[0] <= x <= knee[2] and knee[1] <= y <= knee[3]):
                    keep.add((x, y))
    light = {q for q in keep if q[1] >= waist - 1 and src[q] not in DARK}
    for q in light:
        keep.update(n for n in _neighbours(*q) if n[1] <= hem + 1)
    out = Image.new("RGBA", (SIZE, SIZE))
    px = out.load()
    for q in keep:
        px[q] = src[q] if src[q][3] and (q in light or q[1] <= waist) else OUTLINE
    return out


def _capsule(p, a, b, ra: float, rb: float) -> tuple[float, float, float]:
    """点到锥形线段的（有符号距离、沿线进度、侧向偏移）。"""
    dx, dy = b[0] - a[0], b[1] - a[1]
    length2 = dx * dx + dy * dy or 1e-6
    px, py = p[0] - a[0], p[1] - a[1]
    t = max(0.0, min(1.0, (px * dx + py * dy) / length2))
    return math.hypot(px - dx * t, py - dy * t) - (ra + (rb - ra) * t), t, (px * dy - py * dx) / math.sqrt(length2)


def _knee(hip, ankle):
    """两段腿的反解，膝盖朝前；够不到时把脚踝拉回腿长以内。"""
    dx, dy = ankle[0] - hip[0], ankle[1] - hip[1]
    dist, reach = math.hypot(dx, dy), THIGH + SHIN - 0.05
    if dist > reach:
        dx, dy, dist = dx * reach / dist, dy * reach / dist, reach
        ankle = (hip[0] + dx, hip[1] + dy)
    cos = (THIGH ** 2 + dist ** 2 - SHIN ** 2) / (2 * THIGH * dist)
    angle = math.atan2(dy, dx) - math.acos(max(-1.0, min(1.0, cos)))
    return (hip[0] + THIGH * math.cos(angle), hip[1] + THIGH * math.sin(angle)), ankle


def leg(hip, ankle, foot_deg: float, near: bool) -> Image.Image:
    knee, ankle = _knee(hip, ankle)
    foot = math.radians(foot_deg)
    heel = (ankle[0] - 0.4, ankle[1] + 1.3)
    toe = (ankle[0] + 4.6 * math.cos(foot), ankle[1] + 1.3 + 4.6 * math.sin(foot))
    lit, dim = (CLOTH, NAVY) if near else (NAVY, SHADE)
    flat = abs(foot_deg) < 8
    fill: dict[tuple[int, int], tuple] = {}
    for y in range(SIZE):
        for x in range(SIZE):
            p = (x + 0.5, y + 0.5)
            d, t, side = _capsule(p, hip, knee, 3.1, 2.4)
            if d <= 0:
                fill[x, y] = LIGHT if near and side > 1.3 and .25 < t < .8 else lit if side > -.6 else dim
            d, t, side = _capsule(p, knee, ankle, 2.2, 1.5)
            if d <= 0:
                fill[x, y] = lit if side > .2 else dim
                if .10 <= t < .21:
                    fill[x, y] = WRAP if near else WRAP_FAR
                elif .21 <= t < .36:
                    fill[x, y] = RED if near else RED_FAR
            if not flat and y < SIZE - 1:
                d, t, _ = _capsule(p, heel, toe, 1.45, 1.0)
                if d <= 0:
                    fill[x, y] = lit if t > .45 else dim
    if flat:   # 踏平的靴子：平底、鞋头低
        ix, iy = round(ankle[0]), round(ankle[1])
        for row, end in enumerate((1, 3, 5)):
            for x in range(ix - 2, ix + end):
                fill[x, iy + row] = lit if x > ix - 1 else dim
    out = Image.new("RGBA", (SIZE, SIZE))
    px = out.load()
    for q in fill:
        for n in _neighbours(*q):
            if n not in fill:
                px[n] = OUTLINE
    for q, color in fill.items():
        px[q] = color
    return out


def _swing(s: float) -> list[float]:
    """摆动段关键点之间按 Catmull-Rom 插值。"""
    i = max(j for j in range(len(SWING) - 1) if SWING[j][0] <= s + 1e-9)
    p0, p1, p2, p3 = SWING[max(0, i - 1)], SWING[i], SWING[i + 1], SWING[min(len(SWING) - 1, i + 2)]
    span = p2[0] - p1[0]
    u = (s - p1[0]) / span
    out = []
    for c in (1, 2, 3):
        m1 = (p2[c] - p0[c]) / (p2[0] - p0[0]) * span
        m2 = (p3[c] - p1[c]) / (p3[0] - p1[0]) * span
        out.append((2 * u ** 3 - 3 * u * u + 1) * p1[c] + (u ** 3 - 2 * u * u + u) * m1
                   + (3 * u * u - 2 * u ** 3) * p2[c] + (u ** 3 - u * u) * m2)
    return out


def foot_pose(phase: int) -> tuple[tuple[float, float], float]:
    cycle = STEP_FRAMES * 2
    phase %= cycle
    if phase < len(STANCE):
        x, lift, angle = STANCE[phase]
    else:
        x, lift, angle = _swing((phase - len(STANCE) + 1) / (cycle - len(STANCE) + 1))
    return (HIP_X + x, GROUND_ANKLE - lift), angle


def build() -> Image.Image:
    source = Image.open(SOURCE).convert("RGBA")
    torsos = [torso(source, i) for i in range(8)]
    out = Image.new("RGBA", (SIZE * STEP_FRAMES * 2, SIZE))
    for f in range(STEP_FRAMES * 2):
        hip = HIP_Y[f % STEP_FRAMES]
        frame = Image.new("RGBA", (SIZE, SIZE))
        ankle, angle = foot_pose(f + STEP_FRAMES)
        frame.alpha_composite(leg((HIP_X + .5, hip), ankle, angle, False))
        ankle, angle = foot_pose(f)
        frame.alpha_composite(leg((HIP_X - .5, hip), ankle, angle, True))
        kind = TORSO[f % STEP_FRAMES]
        body = Image.new("RGBA", (SIZE, SIZE))
        body.paste(torsos[kind + 4 * (f // STEP_FRAMES)], (0, round(hip - 4.2) - BELT_Y[kind]))
        frame.alpha_composite(body)
        out.paste(frame, (f * SIZE, 0))
    return out


if __name__ == "__main__":
    build().save(TARGET)
    print(f"已写 {TARGET.relative_to(ROOT)}")
