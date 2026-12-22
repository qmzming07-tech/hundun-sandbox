#!/usr/bin/env python3
"""程序绘制主角“月白”衣装的全部动作（18 个动作 93 帧）及其分层图。

以红绫（char.player.<动作>）同一帧为底：脸、头发、手、脚一个像素不动，只换衣装——
月白宽袖长袍、深蓝腰封配金扣、腰间金饰、发间金簪，去掉红飘带与红发带。
下裳和宽袖按每帧的关键点（下面的 SKIRT / SLEEVE 表）用曲面取样画出，再加描边。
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


def loop(n: int, fn) -> list:
    return [fn(i) for i in range(n)]


# 下裳：每帧 (后襟底, 前襟底, 后缘外鼓, 前缘外鼓, 腰线覆盖或 None)。底点为帧内绝对坐标，腰线默认由金扣位置推出。
def _s(back, front, bulge_back=1.0, bulge_front=1.0, waist=None):
    return back, front, bulge_back, bulge_front, waist


STAND = _s((16, 50), (36, 50))
SKIRT: dict[str, list] = {
    "idle": loop(6, lambda i: _s((16 + .9 * wave(6, i), 50), (36, 50))),
    "walk": loop(8, lambda i: _s((13 + 1.2 * wave(4, i), 48 + .6 * wave(4, i, .25)), ((39, 38, 36, 37)[i % 4], 48))),
    "run": loop(12, lambda i: _s((4 + 1.2 * wave(6, i), 45 + 1.5 * wave(6, i, .25)),
                                 ((39, 38, 36, 38, 40, 40)[i % 6], (44, 46, 46, 44, 41, 42)[i % 6]), 1.5, 2.5)),
    "turn": [_s((20, 50), (41, 49), 1, 1, ((22, 34), (34, 34))), _s((10, 48), (36, 50))],
    "jump": [_s((15, 51), (37, 47)), _s((14, 47), (40, 37), 1, 4), _s((13, 45), (40, 37), 1, 4), _s((11, 43), (40, 37), 1, 4)],
    "fall": loop(4, lambda i: _s((6 + wave(4, i), 39 + 1.2 * wave(4, i, .25)), (36, 46), -1, 1)),
    "land": [_s((9, 52), (41, 50), 2, 2), _s((11, 50), (41, 49), 1, 2)],
    "fly": loop(8, lambda i: _s((2, 31 + 1.4 * wave(8, i)), (20 + .8 * wave(8, i, .3), 44), 2, 3)),
    "fly_fast": loop(6, lambda i: _s((2, 26 + 1.2 * wave(6, i)), (11, 37 + .6 * wave(6, i, .3)), 0, 1.5, ((23, 25), (34, 28)))),
    "cast": [_s((14, 50), (36, 49)), _s((13, 50), (37, 48)), _s((7, 46), (38, 48)), _s((6, 46), (40, 47), 1, 2),
             _s((9, 49), (40, 47), 1, 2), _s((11, 50), (40, 48), 1, 2), _s((13, 50), (38, 49)), STAND],
    "lift": loop(4, lambda i: _s((7 + .8 * wave(4, i), 45), (40, 48), 1, 2, ((23, 36), (34, 36)))),
    "absorb": loop(4, lambda i: _s((13 + wave(4, i), 50), (36, 50), 1, 1, ((21, 34), (33, 34)))),
    "condense": loop(4, lambda i: _s((13 + wave(4, i), 50), (36, 50), 1, 1, ((21, 34), (33, 34)))) +
                [_s((13, 50), (36, 50), 1, 1, ((21, 34), (33, 34))), STAND],
    "meditate_in": [_s((12, 50), (40, 49), 1, 2, ((21, 38), (34, 38))), _s((11, 53), (41, 52), 1, 2, ((21, 43), (34, 43))),
                    _s((8, 54), (45, 54), 3, 7, ((20, 47), (34, 46)))],
    "meditate": loop(4, lambda i: _s((8 + .6 * wave(4, i), 54), (45, 54), 3, 7, ((20, 47 - (i == 2)), (34, 46 - (i == 2))))),
    "guard": [_s((13, 50), (36, 50)), _s((8, 48), (36, 50)), _s((11, 49), (36, 50))],
    "hurt": [_s((11, 49), (36, 50)), _s((9, 49), (36, 50)), _s((12, 50), (36, 50))],
    "hurt_heavy": [_s((10, 50), (40, 49), 1, 2), _s((9, 51), (40, 50), 1, 2), _s((8, 54), (39, 54), 2, 2),
                   _s((8, 54), (39, 54), 2, 2), _s((9, 51), (40, 50), 1, 2), STAND],
}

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
    "meditate_in": [((24, 26), (26, 36), (-4, 5)), ((36, 28), (35, 36), (4, 4))],
    "meditate": [((24, 35), (26, 45), (-5, 5)), ((36, 37), (35, 45), (4, 4))],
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


def draw_skirt(canvas: Canvas, base: Base, spec, phase: float) -> None:
    back, front, bulge_back, bulge_front, waist = spec
    if waist is None:
        bx, by = base.buckle
        waist = ((bx - 9.5, by + 2.5), (bx + 2, by + 2.5))
    (wb, wf) = waist

    def at(u: float, v: float) -> Point:
        a = bezier(wb, back, bulge_back, v)
        b = bezier(wf, front, -bulge_front, v)
        sag = 1.3 * math.sin(math.pi * u) * v + .5 * v ** 3 * math.sin(2 * math.pi * (2.5 * u + phase))
        return a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u + sag

    shape = surface(at)
    for p, (u, v) in shape.items():
        fold = (u * 2.7 + .1 + .16 * math.sin(2.4 * v + 2 * math.pi * phase)) % 1.0
        if fold < .34:
            tone = 3
        elif fold < .82 or v < .3:
            tone = 2
        elif fold < .93 or v < .6:
            tone = 1
        else:
            tone = 0
        if u < .14:
            tone = min(tone, 1 if v > .25 else 2)      # 后襟翻出的背面
        if v > .93:
            tone = max(0, min(tone, 2) - 1)            # 底边压一道暗
        canvas.put(p, FROST[tone], "cloth")
    canvas.outline(shape)
    # 右衽前襟：从腰侧斜向后落到底边的一道深色襟边
    for i in range(81):
        t = i / 80
        x, y = at(.98 - .50 * t ** .8, .02 + .96 * t)
        p = (math.floor(x), math.floor(y))
        if p in shape:
            canvas.put(p, FROST[0], "cloth")
    # 腰封垂下的深蓝绦带与金饰
    for i in range(41):
        t = i / 40
        x, y = at(.52 - .06 * t, .04 + .60 * t)
        p = (math.floor(x), math.floor(y))
        if p in shape:
            canvas.put(p, SASH[1] if t < .55 else GOLD_OUT[2] if t < .72 else GOLD_OUT[1] if t < .9 else GOLD_OUT[0], "trim")
        q = (p[0] - 1, p[1])
        if t < .55 and q in shape:
            canvas.put(q, SASH[0], "trim")


def draw_sleeve(canvas: Canvas, elbow: Point, wrist: Point, drape: Point) -> None:
    dx, dy = wrist[0] - elbow[0], wrist[1] - elbow[1]
    length = math.hypot(dx, dy) or 1.0
    nx, ny = -dy / length, dx / length
    if nx * drape[0] + ny * drape[1] < 0:
        nx, ny = -nx, -ny

    def at(u: float, w: float) -> Point:
        grow = u ** 1.4
        cap = math.sqrt(1 - (1 - min(1.0, u / .22)) ** 2)       # 肩肘一端收圆
        top = (2.4 - .4 * u) * (.25 + .75 * cap)
        return (elbow[0] + .5 + dx * u - nx * top * (1 - w) + (nx * 2.2 * cap * (1 - grow) + drape[0] * grow) * w,
                elbow[1] + .5 + dy * u - ny * top * (1 - w) + (ny * 2.2 * cap * (1 - grow) + drape[1] * grow) * w)

    shape = surface(at)
    for p, (u, w) in shape.items():
        fold = (w * 1.9 + u * .7) % 1.0
        tone = 3 if w < .24 else 2 if fold < .62 else 1
        if w > .86:
            tone = 1 if u < .8 else 0
        part, color = "cloth", FROST[tone]
        if u > .9:
            part, color = "trim", SASH[1] if w < .55 else SASH[0]    # 袖口深蓝镶边
        canvas.put(p, color, part)
    canvas.outline(shape)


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


def render(name: str, index: int, count: int, base: Base, first: Base) -> Canvas:
    canvas = Canvas()
    spec = SKIRT[name][index]
    waist_y = spec[4][0][1] if spec[4] else base.buckle[1] + 2.5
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
    draw_skirt(canvas, base, spec, index / count)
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
        for elbow, wrist, drape in SLEEVE[name]:
            d = move
            near = min(cuffs, key=lambda c: math.dist(c, wrist), default=None)
            if near is not None and math.dist(near, wrist) < 6:
                d = (near[0] - wrist[0], near[1] - wrist[1])
            swing = .8 * wave(count, index, .15) if count > 2 else 0.0
            arms.append(((elbow[0] + move[0], elbow[1] + move[1]), (wrist[0] + d[0], wrist[1] + d[1]), (drape[0] + swing, drape[1])))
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
    art, parts = Image.new("RGBA", sheet.size), Image.new("RGBA", sheet.size)
    for i, base in enumerate(bases):
        canvas = render(name, i, count, base, bases[0])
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
    for name in args.names or SKIRT:
        art, parts = build(name)
        art.save(args.out / f"{OUT_PREFIX}{name}.png")
        parts.save(args.out / f"{OUT_PREFIX}{name}@parts.png")


if __name__ == "__main__":
    main()
