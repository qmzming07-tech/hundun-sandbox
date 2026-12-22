#!/usr/bin/env python3
"""程序绘制主角“月白”衣装的全部动作（18 个动作 93 帧）及其分层图。

以红绫（char.player.<动作>）同一帧为底：脸、头发、手、脚一个像素不动，只换衣装——
月白宽袖长袍、深蓝腰封配金扣、腰间金饰、发间金簪，去掉红飘带与红发带。
下裳用一小块布的模拟画出（ROBE 表给风和衣长），宽袖按关键点（SLEEVE 表）画，再加描边；盘坐另按 SEATED_* 轮廓画。
规格见 docs/art/yuebai-spec.md，说明见 docs/art/yuebai/README.md。

用法：python3 tools/gen_player_yuebai.py [--out 目录]     # 默认写 assets/source/，再跑 check_assets.py --apply
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "assets/source"
PREFIX = "char.player."
OUT_PREFIX = "char.player_yuebai."
SIZE = 56

Color = tuple[int, int, int]
Point = tuple[float, float]


def rgb(text: str) -> Color:
    return tuple(int(text[i:i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


# 红绫用色 -> 明度档
CLOTH_IN = {rgb(c): t for t, cs in enumerate(["80675e", "b89a81", "e7ceb3 ffdfb1", "fff1db ffead1 fff1cb fff7db"]) for c in cs.split()}
SKIN = {rgb(c) for c in "b7634d e0996b ffb780 ffc488 ffcf97 ac6750 b97452 e68c62".split()}
RED = {rgb(c) for c in "62202a a82f27 ad3129 e3502d ed9436 f0b35b ffd36e 542e29 302333 6c3940 754139 836040".split()}
GOLD = {rgb(c) for c in "ed9436 f0b35b ffd36e".split()}
BRIGHT_RED = {rgb(c) for c in "a82f27 ad3129 e3502d".split()}
BUCKLE = rgb("ffd36e")
OUTLINE = rgb("0c0c18")
HAIR_DARK, HAIR_MID, HAIR_LIGHT = rgb("171929"), rgb("242838"), rgb("383e51")

# 月白用色
FROST = [rgb("49648f"), rgb("7d9bc4"), rgb("b4cbe8"), rgb("e4eefb")]
SASH = [rgb("1c2a4c"), rgb("2b4272")]
GOLD_OUT = [rgb("836040"), rgb("ed9436"), rgb("ffd36e")]

# 分层图的五种纯色
PART = {"hair": (255, 0, 0), "skin": (0, 255, 0), "cloth": (0, 0, 255), "trim": (255, 255, 0), "fixed": (0, 0, 0)}


def wave(n: int, i: int, phase: float = 0.0) -> float:
    return math.sin(2 * math.pi * (i / n + phase))


# 下裳是一块布：挂在腰线上，受重力、迎面风和腿的推挤，逐帧模拟（见 simulate）。
# 每个动作的 (迎面风速 像素/秒，向左为正；向下风速；衣长；飘动幅度)
ROBE: dict[str, tuple[float, float, float, float]] = {
    "idle": (14, 0, 15.5, 10), "walk": (55, 0, 15.5, 14), "run": (105, -10, 17, 60), "turn": (34, 0, 15.5, 0),
    "jump": (30, 30, 16, 20), "fall": (45, -60, 16, 40), "land": (24, -8, 15.5, 10),
    "fly": (105, -6, 19, 70), "fly_fast": (230, -20, 21, 80), "cast": (60, 0, 15.5, 20), "lift": (70, -30, 15.5, 24),
    "absorb": (24, 0, 15.5, 16), "condense": (30, 0, 15.5, 20), "meditate_in": (10, -20, 15, 0), "meditate": (0, 0, 15, 0),
    "guard": (60, 0, 15.5, 10), "hurt": (110, 0, 15.5, 10), "hurt_heavy": (80, -20, 15.5, 10),
}
# 腰线看不见或倾斜的帧：((后腰 x, y), (前腰 x, y))。其余由金扣位置推出
WAIST: dict[str, list] = {
    "turn": [((22, 34), (34, 34)), None],
    "fly": [((24, by + 3), (36, by + 2)) for by in (25, 25, 24, 24, 24, 25, 25, 25)],
    "fly_fast": [((23, 25), (33, 29))] * 6,
    "lift": [((23, 36), (34, 36))] * 4,
    "absorb": [((21.5, 34), (33, 34))] * 4,
    "condense": [((21.5, 34), (33, 34))] * 5 + [None],
    "meditate_in": [((21.5, 38), (34, 38)), ((21.5, 43), (34, 43)), ((20, 47), (34, 46))],
    "meditate": [((20, 47), (34, 46)), ((20, 47), (34, 46)), ((20, 46), (34, 45)), ((20, 47), (34, 46))],
}
# 盘坐单独画（见 draw_seated）：每块布给轮廓和几道褶 (折线, 明度档)。
# 上身各块随头部平移，腿和衣摆贴地不动；坐标以头部 face_y == SEATED_FACE_Y 的一帧为准。
SEATED_FACE_Y = 28
SEATED_TRAIN = ([(20, 47), (14, 50), (9, 53), (8, 55), (24, 55), (28, 50)], [([(14, 52), (10, 54)], 2), ([(18, 54), (13, 54)], 0)])   # 身后拖地的后襟
SEATED_FAR_LEG = ([(21, 45), (16, 45.6), (12.6, 47.6), (11.6, 50), (13, 52.4), (17, 53.6), (24, 54), (33, 53.5), (32, 46)],   # 左膝
                  [([(14, 48), (17, 47), (21, 47)], 3), ([(13, 49), (13, 50)], 3), ([(13, 51), (17, 52), (22, 52), (28, 52)], 1),
                   ([(17, 50), (22, 51), (28, 51)], 1), ([(18, 53), (28, 53)], 0)])
SEATED_NEAR_LEG = ([(30, 46), (37, 45), (42, 45.8), (45.6, 48.4), (46, 51), (44, 53.2), (39, 54.2), (31, 54.4), (24, 54), (22.6, 52.4), (30, 50.5)],  # 右膝与压在前面的小腿
                   [([(37, 47), (41, 47), (44, 49)], 3), ([(43, 48), (44, 50)], 3), ([(44, 52), (39, 53), (30, 53), (24, 53)], 1),
                    ([(41, 51), (37, 50), (34, 50)], 1), ([(42, 52), (38, 51)], 1), ([(29, 51), (25, 52)], 3)])
SEATED_FLAP = ([(29.6, 46), (34, 46), (34.6, 50), (36, 53), (36.6, 55), (28, 55), (29, 52), (29.6, 49)],     # 垂在两腿之间的前襟
               [([(30, 47), (30, 51), (29, 54)], 3), ([(34, 48), (34, 51), (35, 54)], 0), ([(33, 48), (33, 51), (34, 54)], 1)])
SEATED_TOES = ((20, 53), (21, 53), (22, 53), (23, 53), (19, 54), (20, 54), (21, 54), (22, 54), (23, 54), (24, 54))   # 从衣摆下露出的靴尖
# 入定第二帧：屈膝正往下坐，袍子先落地堆开
KNEELING = ([(21, 42), (17, 46), (13.6, 50.6), (10, 53.4), (9, 55), (42, 55), (43.6, 52), (42.4, 48.4), (39, 45.4), (35, 42)],
            [([(20, 46), (17, 50), (13, 54)], 3), ([(23, 48), (21, 51), (18, 54)], 1), ([(22, 48), (19, 52)], 1), ([(26, 49), (25, 54)], 3),
             ([(29, 48), (28, 54)], 1), ([(37, 46), (40, 48), (41, 51)], 3), ([(36, 48), (38, 51), (38, 54)], 1), ([(41, 53), (39, 54)], 1),
             ([(32, 48), (32, 54)], 3), ([(34, 48), (35, 54)], 0), ([(11, 54), (17, 54)], 1)])
SEATED_BODY = ([(25, 34.5), (34, 34.5), (36, 38), (35, 46.5), (24, 46.5)],
               [([(26, 36), (27, 44)], 1), ([(34, 37), (34, 44)], 1)])
SEATED_FAR_SLEEVE = ([(33, 36), (36, 36.6), (38.4, 39), (40.4, 43), (41, 47.6), (38.6, 49.4), (35, 48), (33.4, 46), (34.6, 42)],
                     [([(35, 37), (37, 40), (38, 43)], 3), ([(36, 42), (37, 46)], 1), ([(39, 44), (39, 48)], 1), ([(37, 42), (38, 46)], 1)],
                     [(34, 46), (35, 47), (38, 48)])
SEATED_NEAR_SLEEVE = ([(24.6, 34.6), (27.6, 35), (29, 38.5), (30.4, 42.5), (32, 45.4), (31.4, 48), (28, 50.4), (22.6, 50.2), (19.6, 47.6), (20.6, 42), (22, 37.4)],
                      [([(25, 36), (24, 40), (23, 44)], 3), ([(26, 36), (25, 40), (25, 43)], 3), ([(28, 40), (27, 44), (25, 49)], 1), ([(27, 45), (26, 49)], 1), ([(21, 48), (28, 49)], 1),
                       ([(22, 43), (21, 47)], 1), ([(29, 44), (28, 47)], 3), ([(23, 47), (23, 49)], 1)],
                      [(31, 45), (31, 47), (28, 49)])
ENDS_IDLE = ("cast", "condense", "hurt_heavy")
LOOPS = ("idle", "walk", "run", "fly", "fly_fast", "fall", "lift", "absorb", "meditate")

# 宽袖：每个动作首帧的 (肘, 腕, 袖口垂向)。其余帧随最近的袖口（没有露出袖口时随头部）平移。
SLEEVE: dict[str, list] = {
    "idle": [((25, 25), (17, 30), (-1.5, 9))],
    "walk": [((25, 25), (17, 30), (-3, 8))],
    "run": [((27, 25), (20, 27), (-6, 5)), ((35, 28), (41, 22), (-5, 8))],
    "turn": [((32, 25), (39, 30), (2, 9))],
    "jump": [((25, 19), (36, 17), (-2, 9)), ((37, 19), (41, 13), (-2, 11))],
    "fall": [((25, 23), (14, 10), (-6, 7)), ((34, 22), (44, 10), (1, 13))],
    "land": [((29, 32), (18, 34), (-2, 8)), ((36, 31), (43, 38), (-7, 3))],
    "fly": [((31, 18), (14, 21), (-7, 4))],
    "fly_fast": [((38, 21), (22, 23), (-8, 3)), ((41, 26), (51, 24), (-6, 6))],
    "cast": [((26, 25), (18, 29), (-2, 8))],
    "lift": [((36, 21), (41, 9), (-2, 12))],
    "absorb": [((34, 24), (36, 21), (0, 7)), ((28, 32), (35, 32), (-1, 10))],
    "condense": [((34, 23), (42, 17), (-1, 9)), ((29, 33), (41, 35), (-2, 10))],
    "guard": [((25, 24), (21, 29), (-3, 8)), ((34, 25), (38, 27), (-1, 9))],
    "hurt": [((23, 24), (15, 30), (-4, 8))],
    "hurt_heavy": [((21, 22), (22, 31), (-4, 7)), ((31, 24), (36, 27), (-3, 9))],
}
# 姿势变化大的帧单独写（绝对坐标，不再平移）
SLEEVE_AT: dict[tuple[str, int], list] = {
    ("turn", 1): [((25, 25), (17, 30), (-4, 8))],
    ("run", 2): [((30, 26), (34, 28), (-7, 8))],
    ("run", 3): [((30, 25), (34, 27), (-7, 8))],
    ("run", 8): [((30, 26), (34, 28), (-7, 8))],
    ("run", 9): [((30, 25), (34, 27), (-7, 8))],
    ("jump", 1): [((29, 17), (17, 23), (-1, 9)), ((35, 16), (41, 10), (-2, 12))],
    ("jump", 2): [((29, 17), (17, 24), (-1, 9)), ((35, 16), (41, 10), (-2, 12))],
    ("jump", 3): [((29, 17), (17, 24), (-2, 9)), ((35, 16), (41, 10), (-3, 12))],
    ("cast", 1): [((22, 23), (18, 28), (-4, 7))],
    ("cast", 2): [((21, 22), (17, 28), (-5, 6))],
    ("cast", 3): [((29, 24), (20, 29), (-6, 5)), ((37, 23), (47, 24), (-5, 10))],
    ("cast", 4): [((29, 24), (20, 29), (-5, 7)), ((37, 23), (47, 24), (-3, 11))],
    ("cast", 5): [((28, 24), (22, 30), (-4, 7)), ((35, 23), (42, 25), (-1, 10))],
    ("cast", 6): [((26, 24), (20, 30), (-3, 8)), ((33, 24), (35, 26), (0, 8))],
    ("cast", 7): [((25, 25), (17, 30), (-1.5, 9))],
    ("condense", 4): [((34, 24), (36, 24), (0, 8)), ((28, 33), (35, 34), (-1, 10))],
    ("condense", 5): [((25, 25), (17, 30), (-1.5, 9))],
    ("hurt_heavy", 1): [((22, 26), (21, 34), (-4, 8)), ((33, 28), (41, 38), (-7, 3))],
    ("hurt_heavy", 2): [((30, 36), (21, 41), (-3, 7)), ((37, 37), (43, 51), (-7, 1))],
    ("hurt_heavy", 3): [((30, 35), (21, 40), (-3, 7)), ((37, 36), (43, 51), (-7, 1))],
    ("hurt_heavy", 4): [((26, 26), (20, 34), (-3, 8)), ((35, 28), (41, 38), (-7, 3))],
    ("hurt_heavy", 5): [((25, 25), (17, 30), (-1.5, 9))],
}


def around(p, diagonal: bool = False):
    x, y = p
    steps = [(1, 0), (-1, 0), (0, 1), (0, -1)] + ([(1, 1), (1, -1), (-1, 1), (-1, -1)] if diagonal else [])
    return [(x + a, y + b) for a, b in steps if 0 <= x + a < SIZE and 0 <= y + b < SIZE]


def groups(points: set) -> list[set]:
    left, out = set(points), []
    while left:
        stack = [left.pop()]
        group = set(stack)
        while stack:
            for q in around(stack.pop(), True):
                if q in left:
                    left.remove(q)
                    group.add(q)
                    stack.append(q)
        out.append(group)
    return out


class Base:
    """红绫一帧的拆解：脸、发、手、袖口、腰带、飘带、腿。"""

    def __init__(self, image: Image.Image):
        px = image.load()
        self.px = {(x, y): px[x, y][:3] for y in range(SIZE) for x in range(SIZE) if px[x, y][3]}
        skin = {p for p, c in self.px.items() if c in SKIN}
        self.face = max(groups(skin), key=len)
        self.face_x = min(x for x, _ in self.face)
        self.face_y = min(y for _, y in self.face)
        self.face_bottom = max(y for _, y in self.face)
        self.hands = {p for g in groups(skin) for p in g if g is not self.face and len(g) >= 3}
        red = {p for p, c in self.px.items() if c in RED}
        golds = [p for p in red if self.px[p] == BUCKLE]
        self.knot = min((p for p in golds if p[1] < self.face_y + 1), key=lambda p: p[1], default=None)
        buckles = [p for p in golds if p != self.knot and p[1] > self.face_bottom]
        self.buckle = min(buckles, key=lambda p: (p[1], p[0]), default=None)
        if self.buckle and self.buckle[0] == 30:      # 金扣被手臂挡住，只露出垂饰：按垂饰反推
            self.buckle = (31, self.buckle[1] - 5)
        self.hair_band, self.cuffs, self.waist, self.wraps = set(), [], set(), set()
        for g in groups(red):
            xs, ys = [p[0] for p in g], [p[1] for p in g]
            width, height = max(xs) - min(xs) + 1, max(ys) - min(ys) + 1
            dark = all(self.px[p] not in BRIGHT_RED | GOLD for p in g)
            if dark and 3 <= len(g) <= 5 and min(width, height) == 1 and max(width, height) >= 4:
                self.cuffs.append(g)
            elif self.knot in g or max(ys) <= self.face_bottom or min(ys) < self.face_y:
                self.hair_band |= g
            elif len(g) > 13:
                self.waist |= g
            elif dark and min(xs) < self.face_x - 12 and any(self.px.get(q) in (HAIR_DARK, HAIR_MID) for p in g for q in around(p)):
                self.hair_band |= g
            else:
                self.wraps |= g

        # 头发与裤靴共用深色：按连通块分，挨着头或腰线以上的是头发
        dark_fill = {p for p, c in self.px.items() if c != OUTLINE and c not in CLOTH_IN and c not in SKIN and c not in RED} | self.hair_band
        self.hair = set()
        for g in groups(dark_fill):
            top, bottom = min(y for _, y in g), max(y for _, y in g)
            if top <= self.face_bottom or (top < self.belt_y() + 2 and bottom < self.belt_y() + 9 and max(x for x, _ in g) < self.face_x - 8):
                self.hair |= g

    def belt_y(self) -> int:
        return self.buckle[1] if self.buckle else self.face_bottom + 12

    def cuff_centers(self) -> list[Point]:
        return [(sum(p[0] for p in g) / len(g), sum(p[1] for p in g) / len(g)) for g in self.cuffs]


def bezier(a: Point, b: Point, bulge: float, t: float) -> Point:
    """a→b 的二次曲线，中点沿左法线方向鼓出 bulge 像素。"""
    dx, dy = b[0] - a[0], b[1] - a[1]
    length = math.hypot(dx, dy) or 1.0
    cx, cy = (a[0] + b[0]) / 2 - dy / length * bulge * 2, (a[1] + b[1]) / 2 + dx / length * bulge * 2
    k = 1 - t
    return k * k * a[0] + 2 * k * t * cx + t * t * b[0], k * k * a[1] + 2 * k * t * cy + t * t * b[1]


def surface(fn, nu: int = 160, nv: int = 160) -> dict:
    """把 (u,v)→点 的曲面落到像素格，返回每个像素的平均 (u,v)。"""
    acc: dict = {}
    for i in range(nu + 1):
        for j in range(nv + 1):
            u, v = i / nu, j / nv
            x, y = fn(u, v)
            q = (math.floor(x), math.floor(y))
            if 1 <= q[0] < SIZE - 1 and 1 <= q[1] < SIZE - 1:
                s = acc.setdefault(q, [0.0, 0.0, 0])
                s[0] += u
                s[1] += v
                s[2] += 1
    return {q: (s[0] / s[2], s[1] / s[2]) for q, s in acc.items() if s[2] >= 12}


class Canvas:
    def __init__(self):
        self.color: dict = {}
        self.part: dict = {}

    def put(self, p, color: Color, part: str) -> None:
        self.color[p] = color
        self.part[p] = part

    def drop(self, p) -> None:
        self.color.pop(p, None)
        self.part.pop(p, None)

    def outline(self, shape, keep=frozenset()) -> None:
        for p in shape:
            for q in around(p):
                if q not in shape and q not in keep:
                    self.put(q, OUTLINE, "fixed")


def waist_of(name: str, index: int, base: Base) -> tuple[Point, Point]:
    given = WAIST.get(name, [])
    if index < len(given) and given[index]:
        return given[index]
    bx, by = base.buckle
    return (bx - 9.5, by + 2.5), (bx + 2, by + 2.5)


BACK_COLS, FRONT_COLS, ROWS = 6, 5, 9      # 后襟、前襟各几条经线，每条几节
COLS = BACK_COLS + FRONT_COLS
SEAM = (.60, .50)                          # 后襟止于、前襟起于腰线的哪里，重叠处就是开衩


def column_u(col: int) -> float:
    if col < BACK_COLS:
        return SEAM[0] * col / (BACK_COLS - 1)
    return SEAM[1] + (1 - SEAM[1]) * (col - BACK_COLS) / (FRONT_COLS - 1)


def leg_edges(base: Base, waist: tuple[Point, Point]) -> dict[int, tuple[float, float]]:
    """腿在每一行的后缘与前缘，布不能陷进去。"""
    top = max(waist[0][1], waist[1][1])
    dark = {p for p, c in base.px.items() if p[1] > top and p not in base.hair and c != OUTLINE and c not in CLOTH_IN and c not in SKIN and c not in RED}
    rows: dict[int, list[int]] = {}
    for g in groups(dark):
        if max(y for _, y in g) >= top + 9:      # 够到小腿的才是腿，其余是发梢
            for x, y in g:
                rows.setdefault(y, []).append(x)
    return {y: (min(xs) - 1.0, max(xs) + 2.0) for y, xs in rows.items()}


def simulate(name: str, bases: list[Base]) -> list[list[list[Point]]]:
    """逐帧模拟下裳，返回每帧 [经线][节] 的位置。循环动作先空跑几圈，取稳定后的一圈，首尾自然相接。"""
    wind_x, wind_y, length, flutter = ROBE[name]
    count = len(bases)
    fps, holds = clip_of(name)
    looped = name in LOOPS
    waists = [waist_of(name, i, b) for i, b in enumerate(bases)]
    edges = [leg_edges(b, w) for b, w in zip(bases, waists)]
    segment = [length * (1.12 - .16 * column_u(c)) / ROWS for c in range(COLS)]      # 后襟略长
    pos, prev = [], []
    for c in range(COLS):
        u = column_u(c)
        x, y = [waists[0][0][k] + (waists[0][1][k] - waists[0][0][k]) * u for k in (0, 1)]
        pos.append([[x + (u - .5) * j * .8, y + segment[c] * j] for j in range(ROWS + 1)])
        prev.append([list(p) for p in pos[-1]])
    steps = 10
    out: list = [None] * count
    cycles = 7 if looped else 1
    order = [i for _ in range(cycles) for i in range(count)]
    if not looped:
        order = [0] * 14 + order       # 先在首帧静置
    clock = 0.0
    period = sum(holds) / fps
    for n, i in enumerate(order):
        before = order[n - 1] if n else i
        dt = holds[i] / fps / steps
        for k in range(steps):
            t = (k + 1) / steps
            clock += dt
            waist = [[waists[before][e][a] * (1 - t) + waists[i][e][a] * t for a in (0, 1)] for e in (0, 1)]
            for c in range(COLS):
                u = column_u(c)
                for j in range(1, ROWS + 1):
                    p, q = pos[c][j], prev[c][j]
                    ripple = math.sin(2 * math.pi * clock / period - .75 * j + 1.6 * u) * flutter * j / ROWS
                    vx, vy = (p[0] - q[0]) / dt, (p[1] - q[1]) / dt
                    gust = wind_x if name != "turn" or i else -wind_x      # 转身首帧还朝着另一边
                    shield = 1.0 if c < BACK_COLS else .85 if name.startswith("fly") else .3      # 前襟贴着腿，少受风
                    drag = 5.0 if c < BACK_COLS else 8.0
                    ax = -5.0 * gust * shield - drag * vx + ripple
                    ay = 420 + 5.0 * (wind_y - vy) + ripple * (2 if wind_x > 90 else 1)
                    q[0], q[1] = p[0], p[1]
                    p[0] += vx * dt + ax * dt * dt
                    p[1] += vy * dt + ay * dt * dt
            for _ in range(8):
                for c in range(COLS):
                    u = column_u(c)
                    pos[c][0][:] = [waist[0][a] + (waist[1][a] - waist[0][a]) * u for a in (0, 1)]
                    for j in range(ROWS):
                        link(pos[c][j], pos[c][j + 1], segment[c], j == 0)
                    for span in (2, 3):         # 布有一点筋骨，不会揉成一团
                        for j in range(ROWS + 1 - span):
                            rest = segment[c] * span * .94
                            if math.dist(pos[c][j], pos[c][j + span]) < rest:
                                link(pos[c][j], pos[c][j + span], rest, j == 0, .7)
                for c in range(COLS - 1):
                    if c == BACK_COLS - 1:
                        continue       # 开衩：前后襟不相连
                    for j in range(1, ROWS + 1):
                        gap = 13 * (column_u(c + 1) - column_u(c)) * (1 + (.95 if name == "run" else .55) * j / ROWS)
                        link(pos[c][j], pos[c + 1][j], gap, False, .35)
                for j in range(1, ROWS + 1):        # 腿把前后缘撑开
                    for c, side in ((0, 0), (1, 0), (COLS - 1, 1), (COLS - 2, 1)):
                        p = pos[c][j]
                        a, b = edges[before].get(round(p[1])), edges[i].get(round(p[1]))
                        if a and b:
                            edge = a[side] * (1 - t) + b[side] * t
                            reach = segment[c] * j * .8         # 布就这么长，推不到更远
                            edge = max(edge, pos[c][0][0] - reach) if side == 0 else min(edge, pos[c][0][0] + reach)
                            inner = 0 if c in (0, COLS - 1) else 2.5
                            was = p[0]
                            p[0] = min(p[0], edge + inner) if side == 0 else max(p[0], edge - inner)
                            prev[c][j][0] += (p[0] - was) * (.9 if side == 0 else 1.0)      # 腿推布，但不把布弹出去
                    for c in range(COLS):
                        pos[c][j][1] = min(pos[c][j][1], 51.6)      # 衣摆不拖地，靴底始终露出
        out[i] = [[(p[0], p[1]) for p in col] for col in pos]
    return out


def link(p, q, rest: float, pinned: bool, stiff: float = 1.0) -> None:
    dx, dy = q[0] - p[0], q[1] - p[1]
    dist = math.hypot(dx, dy) or 1e-6
    k = (dist - rest) / dist * stiff
    if pinned:
        q[0] -= dx * k
        q[1] -= dy * k
    else:
        p[0] += dx * k / 2
        p[1] += dy * k / 2
        q[0] -= dx * k / 2
        q[1] -= dy * k / 2


def clip_of(name: str) -> tuple[float, list[int]]:
    spec = json.loads((ROOT / "art/manifest.json").read_text(encoding="utf-8"))["assets"][PREFIX + name]
    return spec["fps"], spec.get("frame_hold", [1] * spec["count"])


def sample(cols: list, s: float, v: float) -> Point:
    """经线组上的点：经线之间线性、沿经线按节插值。"""
    c = min(len(cols) - 2, int(s * (len(cols) - 1)))
    j = min(ROWS - 1, int(v * ROWS))
    a, b = s * (len(cols) - 1) - c, v * ROWS - j
    def at(col):
        p, q = col[j], col[j + 1]
        return p[0] + (q[0] - p[0]) * b, p[1] + (q[1] - p[1]) * b
    p, q = at(cols[c]), at(cols[c + 1])
    return p[0] + (q[0] - p[0]) * a, p[1] + (q[1] - p[1]) * a


def draw_panel(canvas: Canvas, at, folds: float, offset: float, front: bool) -> dict:
    """画一片衣襟：褶从腰间散开，越往下越深；褶谷处底边略短，露出一点背面。"""
    def hem(s: float, v: float) -> Point:
        return at(s, min(1.0, v * (.955 + .045 * math.cos(2 * math.pi * (s * folds + offset)))))

    shape = surface(hem)
    for p, (s, v) in shape.items():
        f = (s * folds + offset) % 1.0            # 0 为褶脊
        ridge = math.cos(2 * math.pi * f)
        level = 2.05 + ridge * (.35 + .95 * v) - (.35 if f > .5 else 0) - (.0 if front else .35)
        if v > .92:
            level -= .8
        canvas.put(p, FROST[max(0, min(3, round(level)))], "cloth")
    return shape


def draw_skirt(canvas: Canvas, cloth: list) -> None:
    back_cols, front_cols = cloth[:BACK_COLS], cloth[BACK_COLS:]
    panels = [(lambda s, v: sample(back_cols, s, v), 2.0, .15, False), (lambda s, v: sample(front_cols, s, v), 1.5, .95, True)]
    shapes = []
    for at, folds, offset, is_front in panels:
        shape = draw_panel(canvas, at, folds, offset, is_front)
        canvas.outline(shape)
        shapes.append((shape, at))
    # 前后襟相叠处不用黑线，用深一档的布色，看起来是同一件袍子
    both = set(shapes[0][0]) | set(shapes[1][0])
    for p in set(shapes[0][0]) - set(shapes[1][0]):
        if canvas.color[p] == OUTLINE:
            canvas.put(p, FROST[0], "cloth")
    for p in shapes[1][0]:
        if canvas.color.get(p) == OUTLINE:
            canvas.put(p, FROST[0], "cloth")
    # 腰封垂下的深蓝绦带与金饰，随前襟摆动
    shape, at = shapes[1]
    for i in range(41):
        t = i / 40
        x, y = at(.30, .03 + .60 * t)
        p = (math.floor(x), math.floor(y))
        if p in shape:
            canvas.put(p, SASH[1] if t < .55 else GOLD_OUT[2] if t < .72 else GOLD_OUT[1] if t < .9 else GOLD_OUT[0], "trim")
        q = (p[0] - 1, p[1])
        if t < .55 and q in both:
            canvas.put(q, SASH[0], "trim")


def draw_trousers(canvas: Canvas, base: Base, waist, hidden: set) -> None:
    """原来被红绫下摆挡住的大腿：腰线到露出的裤腿之间补成裤色，袍子掀开时不露空。"""
    points = [waist[0], waist[1]] + [p for p, c in base.px.items() if waist[0][1] < p[1] < waist[0][1] + 22
                                    and canvas.part.get(p) == "fixed" and c != OUTLINE and p not in base.hair]
    hull = convex(points)
    fill = {p for p in hidden if inside(hull, p)}
    for p in fill:
        canvas.put(p, HAIR_DARK, "fixed")
    for _ in range(3):      # 裤子里零星的小洞
        for p in [q for q in hidden if q not in canvas.color and sum(n in canvas.color for n in around(q)) >= 3]:
            canvas.put(p, HAIR_DARK, "fixed")


def convex(points: list) -> list:
    pts = sorted(set(points))
    def half(seq):
        out: list = []
        for p in seq:
            while len(out) > 1 and (out[-1][0] - out[-2][0]) * (p[1] - out[-2][1]) - (out[-1][1] - out[-2][1]) * (p[0] - out[-2][0]) <= 0:
                out.pop()
            out.append(p)
        return out[:-1]
    return half(pts) + half(pts[::-1])


def inside(hull: list, p) -> bool:
    return all((b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]) >= 0 for a, b in zip(hull, hull[1:] + hull[:1]))


def draw_sleeve(canvas: Canvas, elbow: Point, wrist: Point, drape: Point) -> None:
    dx, dy = wrist[0] - elbow[0], wrist[1] - elbow[1]
    length = math.hypot(dx, dy) or 1.0
    nx, ny = -dy / length, dx / length
    if nx * drape[0] + ny * drape[1] < 0:
        nx, ny = -nx, -ny

    def at(u: float, w: float) -> Point:
        grow = u ** 1.9                                          # 上臂窄，到腕口才放开
        cap = math.sqrt(1 - (1 - min(1.0, u / .22)) ** 2)        # 肩肘一端收圆
        top = (2.4 - .4 * u) * (.25 + .75 * cap)
        back = 2.6 * u * w ** 2.2                                # 袖口下角往回收，不成直角
        belly = .7 * math.sin(math.pi * u) * w + .5 * math.sin(2 * math.pi * (1.5 * u + .2)) * w ** 3
        x = elbow[0] + .5 + dx * u - nx * top * (1 - w) + (nx * 2.2 * cap * (1 - grow) + drape[0] * grow) * w
        y = elbow[1] + .5 + dy * u - ny * top * (1 - w) + (ny * 2.2 * cap * (1 - grow) + drape[1] * grow) * w
        return x - dx / length * back + nx * belly, y - dy / length * back + ny * belly

    shape = surface(at)
    for p, (u, w) in shape.items():
        # 褶从肘弯散向袖口
        ridge = math.cos(2 * math.pi * (w * 1.7 - .1)) * (.35 + .65 * u)
        tone = 3 if w < .2 else max(1, min(3, round(1.9 + ridge * .8 - .4 * w)))
        if w > .86:
            tone = 1 if u < .7 else 0
        part, color = "cloth", FROST[tone]
        if u > .92:
            part, color = "trim", SASH[1] if w < .55 else SASH[0]    # 袖口深蓝镶边
        canvas.put(p, color, part)
    canvas.outline(shape)


def fill_of(outline: list, dy: float) -> set:
    """多边形盖住中心的像素。"""
    out = set()
    for x in range(1, SIZE - 1):
        for y in range(1, SIZE - 1):
            px, py, odd = x + .5, y + .5 - dy, False
            for (ax, ay), (bx, by) in zip(outline, outline[1:] + outline[:1]):
                if (ay > py) != (by > py) and px < ax + (py - ay) * (bx - ax) / (by - ay):
                    odd = not odd
            if odd:
                out.add((x, y))
    return out


def stroke(path: list, dy: float) -> set:
    out = set()
    for (ax, ay), (bx, by) in zip(path, path[1:]):
        n = max(1, round(max(abs(bx - ax), abs(by - ay))))
        out |= {(round(ax + (bx - ax) * i / n), round(ay + (by - ay) * i / n + dy)) for i in range(n + 1)}
    return out


def draw_piece(canvas: Canvas, piece: tuple, dy: float, tone: int = 2, soft: bool = False) -> set:
    """盘坐的一块布：底色、褶、镶边、描边。soft 时压在别的布上的边用深布色，不用黑线。"""
    shape = fill_of(piece[0], dy)
    under = {p for p in canvas.color if canvas.part[p] == "cloth"}
    for p in shape:
        canvas.put(p, FROST[tone], "cloth")
    for path, level in piece[1]:
        for p in stroke(path, dy) & shape:
            canvas.put(p, FROST[level], "cloth")
    if len(piece) > 2:
        for p in stroke(piece[2], dy) & shape:
            canvas.put(p, SASH[1], "trim")
    for p in {q for p in shape for q in around(p)} - shape:
        if soft and p in under:
            canvas.put(p, FROST[0], "cloth")
        else:
            canvas.put(p, OUTLINE, "fixed")
    return shape


def draw_seated(canvas: Canvas, base: Base, sitting: bool, kneeling: bool) -> None:
    dy = base.face_y - SEATED_FACE_Y
    hair = {p for p in canvas.color if canvas.part[p] == "hair"}
    hair |= {p for p, c in base.px.items() if c == OUTLINE and any(q in hair for q in around(p))}
    keep = {p: (canvas.color[p], canvas.part[p]) for p in hair if p in canvas.color and p[0] < 22}
    if sitting or kneeling:
        for p in [p for p in canvas.color if p[1] > base.face_bottom + 1 and p not in hair]:
            canvas.drop(p)
    if kneeling:
        draw_piece(canvas, KNEELING, 0, 2)
    if sitting:
        draw_piece(canvas, SEATED_TRAIN, 0, 1)
        draw_piece(canvas, SEATED_FAR_LEG, 0, 2, True)
        draw_piece(canvas, SEATED_NEAR_LEG, 0, 2, True)
        for p in SEATED_TOES:
            canvas.put(p, HAIR_MID if p[1] == 53 and p[0] < 23 else HAIR_DARK, "fixed")
        draw_piece(canvas, SEATED_FLAP, 0, 2, True)
    body = draw_piece(canvas, SEATED_BODY, dy, 2)
    # 交领与腰封
    for path in ([(29, 35), (31, 39), (33, 42)], [(33, 35), (32, 38), (31, 40)]):
        for p in stroke(path, dy) & body:
            canvas.put(p, SASH[1], "trim")
    for x in range(24, 36):
        for y, c in ((43, SASH[1]), (44, SASH[0])):
            if (x, y + dy) in body:
                canvas.put((x, y + dy), c, "trim")
    draw_piece(canvas, SEATED_FAR_SLEEVE, dy, 2)
    draw_piece(canvas, SEATED_NEAR_SLEEVE, dy, 2)
    for p, (color, part) in keep.items():       # 长发垂在袖子后侧，不被盖掉
        canvas.put(p, color, part)
    if sitting or kneeling:                     # 金饰垂在前襟上
        for y, c in ((50, SASH[1]), (51, GOLD_OUT[2]), (52, GOLD_OUT[1]), (53, GOLD_OUT[0])):
            canvas.put((32, y), c, "trim")


def draw_pin(canvas: Canvas, base: Base) -> None:
    """金簪横穿发髻，簪尾露在发外。"""
    if base.knot is None:   # 正面：发髻在头顶正中
        top = min(y for _, y in base.hair_band)
        cx = sum(x for x, y in base.hair_band if y == top) // max(1, sum(1 for _, y in base.hair_band if y == top))
        x, y = cx, top
    else:
        x, y = base.knot
    # 压在发髻根部，左端簪尾略翘出发外，右端是两格高的簪头
    for dx in range(-6, 4):
        q = (x + dx, y - (1 if dx < -2 else 0))
        if 0 <= q[0] < SIZE and 0 <= q[1] < SIZE:
            canvas.put(q, GOLD_OUT[0 if dx == -6 else 2 if dx in (-1, 0) else 1], "trim")
    for q in ((x + 3, y), (x + 3, y - 1)):
        canvas.put(q, GOLD_OUT[2], "trim")


def render(name: str, index: int, count: int, base: Base, first: Base, cloth: list) -> Canvas:
    canvas = Canvas()
    waist = waist_of(name, index, base)
    waist_y = waist[0][1]
    old_skirt = set()
    # 1. 头发、脸、上身、腿
    for p, c in base.px.items():
        x, y = p
        if c in CLOTH_IN:
            if (y > waist_y or (name == "fly_fast" and x < 18)) and p not in base.wraps:
                old_skirt.add(p)
            canvas.put(p, FROST[CLOTH_IN[c]], "cloth")
        elif c in SKIN:
            canvas.put(p, c, "skin")
        elif p in base.hair_band:
            canvas.put(p, HAIR_LIGHT if c in GOLD else HAIR_MID if c in BRIGHT_RED or (x + y) % 3 else HAIR_DARK, "hair")
        elif c in RED:
            canvas.put(p, SASH[1] if c in BRIGHT_RED else SASH[0], "trim")
        elif c == OUTLINE:
            canvas.put(p, c, "fixed")
        else:
            canvas.put(p, c, "hair" if p in base.hair else "fixed")
    # 2. 去掉飘带，留下腰封
    if base.buckle:
        bx, by = base.buckle
        left, right = (bx - 9, bx + 2) if name != "turn" or index else (bx - 1, bx + 9)
        belt = {p for p in base.waist if left <= p[0] <= right and by - 1 <= p[1] <= by + 2}
    else:
        wy = waist_y
        belt = {p for p in base.waist if p[0] >= 21 and wy - 4 <= p[1] <= wy}
    ribbon = base.waist - belt
    for p in ribbon:
        if not (p[0] > 32 and p[1] < waist_y):     # 前手的袖口与腰带连在一起，保留
            canvas.drop(p)
    # 3. 旧下摆擦掉，只剩描边的孤立像素一并清理
    for p in old_skirt:
        canvas.drop(p)
    for _ in range(2):
        for p in [p for p, c in canvas.color.items() if c == OUTLINE and p[1] > base.face_bottom + 6]:
            if base.px.get(p) == OUTLINE and any(q in old_skirt or q in ribbon for q in around(p, True)):
                if not any(q in canvas.color and canvas.color[q] != OUTLINE for q in around(p)):
                    canvas.drop(p)
    # 4. 下裳盖住腿的上半，再把腰封放回最上面
    draw_trousers(canvas, base, waist, old_skirt | ribbon)
    draw_skirt(canvas, cloth)
    for p in belt:
        c = base.px[p]
        if c in GOLD:
            canvas.put(p, GOLD_OUT[2] if c == BUCKLE else GOLD_OUT[1], "trim")
        else:
            canvas.put(p, SASH[1] if c in BRIGHT_RED else SASH[0], "trim")
    # 5. 宽袖
    if (name, index) in SLEEVE_AT:
        arms = SLEEVE_AT[name, index]
    else:
        arms = []
        move = (base.face_x - first.face_x, base.face_y - first.face_y)
        cuffs = base.cuff_centers()
        for elbow, wrist, drape in SLEEVE.get(name, []):
            d = move
            near = min(cuffs, key=lambda c: math.dist(c, wrist), default=None)
            if near is not None and math.dist(near, wrist) < 6:
                d = (near[0] - wrist[0], near[1] - wrist[1])
            swing = .8 * wave(count, index, .15) if count > 2 else 0.0
            arms.append(((elbow[0] + move[0], elbow[1] + move[1]), (wrist[0] + d[0], wrist[1] + d[1]), (drape[0] + swing, drape[1])))
    if name.startswith("meditate"):
        draw_seated(canvas, base, waist_y > 44.5, name == "meditate_in" and index == 1)
    for arm in arms:
        draw_sleeve(canvas, *arm)
    # 6. 手与脸、头发始终在最上层
    for p in base.hands:
        canvas.put(p, base.px[p], "skin")
        for q in around(p):
            if base.px.get(q) == OUTLINE:
                canvas.put(q, OUTLINE, "fixed")
    for p in base.face:
        canvas.put(p, base.px[p], "skin")
    draw_pin(canvas, base)
    # 7. 旧下摆擦掉后伸在外面的描边、飘带擦掉后剩下的零星描边
    near_skirt = {(x + a, y + b) for x, y in old_skirt for a in range(-2, 3) for b in range(-2, 3)}
    for p in [p for p, c in canvas.color.items() if c == OUTLINE and p in near_skirt and base.px.get(p) == OUTLINE]:
        if all(canvas.color.get(q, OUTLINE) == OUTLINE for q in around(p)):
            canvas.drop(p)
    for g in groups(set(canvas.color)):
        if len(g) <= 8 and any(abs(p[0] - q[0]) <= 3 and abs(p[1] - q[1]) <= 3 for p in g for q in ribbon | old_skirt):
            for p in g:
                canvas.drop(p)
    return canvas


def build(name: str) -> tuple[Image.Image, Image.Image]:
    sheet = Image.open(SOURCE / f"{PREFIX}{name}.png").convert("RGBA")
    count = sheet.width // SIZE
    bases = [Base(sheet.crop((i * SIZE, 0, (i + 1) * SIZE, SIZE))) for i in range(count)]
    cloth = simulate(name, bases)
    if name in ENDS_IDLE:      # 收势回到站立：末帧直接用待机首帧的下裳，接上待机时不跳
        idle = Image.open(SOURCE / f"{PREFIX}idle.png").convert("RGBA")
        cloth[-1] = simulate("idle", [Base(idle.crop((i * SIZE, 0, (i + 1) * SIZE, SIZE))) for i in range(idle.width // SIZE)])[0]
    art, parts = Image.new("RGBA", sheet.size), Image.new("RGBA", sheet.size)
    for i, base in enumerate(bases):
        canvas = render(name, i, count, base, bases[0], cloth[i])
        for (x, y), color in canvas.color.items():
            art.putpixel((i * SIZE + x, y), (*color, 255))
            parts.putpixel((i * SIZE + x, y), (*PART[canvas.part[x, y]], 255))
    return art, parts


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=SOURCE)
    parser.add_argument("names", nargs="*", default=[])
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for name in args.names or ROBE:
        art, parts = build(name)
        art.save(args.out / f"{OUT_PREFIX}{name}.png")
        parts.save(args.out / f"{OUT_PREFIX}{name}@parts.png")


if __name__ == "__main__":
    main()
