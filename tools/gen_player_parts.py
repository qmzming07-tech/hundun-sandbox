#!/usr/bin/env python3
"""给红绫的 18 张动作图生成换色分层图（char.player.<动作>@parts.png）。只读动作图，不改一个像素。

头发与裤靴共用深色，靠颜色分不开；这里复用 gen_player_yuebai.Base 按连通块认头发的办法。
脸前沿与下巴下面的一圈深色是轮廓，归“固定”，否则换浅发色时像戴了兜帽。
作者认可的待机样张在 docs/art/batch-04/M0-r2/，本工具的待机结果须与它一致（tools/tests 会查）。

用法：python3 tools/gen_player_parts.py [--out assets/source]
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_player_yuebai import CLOTH_IN, OUTLINE, PART, RED, SIZE, SKIN, Base, rgb  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
ANIMS = ("idle walk run turn jump fall land fly fly_fast cast lift absorb condense meditate_in meditate guard hurt hurt_heavy").split()
FACE_EDGE = rgb("100f1d")
# 逐帧看过后的更正：(动作, 帧) → (归属, 范围 x0, y0, x1, y1)。范围里原来误判的深色填色改成该归属
FIXES = {
    ("walk", 3): ("hair", 14, 31, 16, 34), ("walk", 4): ("hair", 13, 33, 16, 35),        # 搭在腰后的马尾发梢
    ("turn", 0): ("hair", 38, 32, 42, 35),
    ("jump", 2): ("hair", 6, 25, 18, 35), ("jump", 3): ("hair", 6, 25, 18, 35),
    ("hurt_heavy", 4): ("hair", 10, 39, 13, 41),
    **{("fly_fast", i): ("fixed", 8, 27, 12, 30) for i in range(6)},                      # 飘带间的裤腿暗部，不是头发
}


def parts_of(frame: Image.Image, key: tuple[str, int]) -> dict:
    base = Base(frame)
    right: dict[int, int] = {}
    for x, y in base.face:
        right[y] = max(x, right.get(y, 0))
    chin = min(x for x, y in base.face if y == base.face_bottom)
    out = {}
    for p, c in base.px.items():
        x, y = p
        if c == OUTLINE:
            part = "fixed"
        elif c in RED:
            part = "trim"
        elif c in SKIN:
            part = "skin"
        elif c in CLOTH_IN:
            part = "cloth"
        elif p in base.hair:
            before_face = y in right and right[y] < x <= right[y] + 2
            under_chin = y == base.face_bottom + 1 and chin <= x <= right[base.face_bottom] + 2
            part = "fixed" if c == FACE_EDGE and (before_face or under_chin) else "hair"
        else:
            part = "fixed"
        out[p] = part
    if key in FIXES:
        part, x0, y0, x1, y1 = FIXES[key]
        for (x, y), old in out.items():
            if x0 <= x <= x1 and y0 <= y <= y1 and old in ("hair", "fixed") and base.px[x, y] != OUTLINE:
                out[x, y] = part
    return out


def build(name: str, sheet: Image.Image) -> Image.Image:
    sheet = sheet.convert("RGBA")
    out = Image.new("RGBA", sheet.size)
    for i in range(sheet.width // SIZE):
        for (x, y), part in parts_of(sheet.crop((i * SIZE, 0, (i + 1) * SIZE, SIZE)), (name, i)).items():
            out.putpixel((i * SIZE + x, y), (*PART[part], 255))
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, default=ROOT / "assets" / "source")
    args = ap.parse_args()
    for name in ANIMS:
        build(name, Image.open(ROOT / "assets" / "source" / f"char.player.{name}.png")).save(args.out / f"char.player.{name}@parts.png")
    print(f"{len(ANIMS)} 张分层图 → {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
