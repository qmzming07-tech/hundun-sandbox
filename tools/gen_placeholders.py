#!/usr/bin/env python3
"""生成灰盒占位图（assets/placeholder/<id>.png）并导出 art/palette.gpl。

占位图规则：凡俗方块为按地层选取的纯色；超凡方块加 1 像素超凡色描边，位格越高描边越亮，
让灰盒期也能一眼区分位格。只用调色板颜色，因此占位图本身也能通过 check_assets。
"""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from artlib import PALETTE, ROOT, hex_to_rgb, load_palette, world_entries  # noqa: E402

LAYER_FILL = {"sky": "夜空蓝", "surface": "砂岩", "crust": "玄岩", "deep": "暗岩"}
TILE_FILL = {"tile.red_shale": "赤褐页岩", "tile.ruin_brick": "古砖浅", "tile.weathered_sand": "浅砂",
             "tile.lingshi_vein.low": "灵石青暗", "tile.dimai_seal_rock": "封岩紫暗"}
RANK_BORDER = {1: "灵石青", 2: "封纹", 3: "超凡金光"}


def export_gpl(colors: list[dict], out: Path) -> None:
    lines = ["GIMP Palette", "Name: 荒星灰盒调色板 v0", "Columns: 8", "#"]
    for c in colors:
        r, g, b = hex_to_rgb(c["hex"])
        lines.append(f"{r:3d} {g:3d} {b:3d}\t{c['name']}")
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> int:
    colors = load_palette()
    by_name = {c["name"]: hex_to_rgb(c["hex"]) + (255,) for c in colors}
    out_dir = ROOT / "assets" / "placeholder"
    out_dir.mkdir(parents=True, exist_ok=True)
    n = 0
    for eid, e in sorted(world_entries(draft=None).items()):
        if not eid.startswith("tile."):
            continue
        fill = by_name[TILE_FILL.get(eid, LAYER_FILL.get(e.get("layer"), "砂岩"))]
        img = Image.new("RGBA", (16, 16), fill)
        rank = e.get("rank", {}).get("rank", 0)
        if rank in RANK_BORDER:
            border = by_name[RANK_BORDER[rank]]
            px = img.load()
            for i in range(16):
                for xy in ((i, 0), (i, 15), (0, i), (15, i)):
                    px[xy] = border
        img.save(out_dir / f"{eid}.png")
        n += 1
    export_gpl(colors, PALETTE.with_suffix(".gpl"))
    print(f"生成 {n} 张占位图；已导出 {PALETTE.with_suffix('.gpl').relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
