#!/usr/bin/env python3
"""把 art/palette.json 导出成绘图软件可导入的 GIMP 色板（.gpl）：核心 32 色一份，每个扩展色组一份。

用法：python3 tools/export_palettes.py [输出目录，默认 art/palettes]
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from artlib import ROOT, hex_to_rgb, load_palette_doc  # noqa: E402


def gpl(name: str, rows: list[tuple[str, str]]) -> str:
    lines = ["GIMP Palette", f"Name: {name}", "Columns: 8", "#"]
    for h, label in rows:
        r, g, b = hex_to_rgb(h)
        lines.append(f"{r:3d} {g:3d} {b:3d}\t{label}")
    return "\n".join(lines) + "\n"


def main(argv: list[str]) -> int:
    out = Path(argv[1]) if len(argv) > 1 else ROOT / "art" / "palettes"
    out.mkdir(parents=True, exist_ok=True)
    doc = load_palette_doc()
    (out / "core.gpl").write_text(gpl("荒星 核心 32 色", [(c["hex"], c["name"]) for c in doc["colors"]]), encoding="utf-8")
    for g, v in doc.get("groups", {}).items():
        rows = [(c["hex"], c["hex"] + (" 超凡色" if c.get("supernatural") else "")) for c in v["colors"]]
        (out / f"{g}.gpl").write_text(gpl(f"荒星 {g} 色组", rows), encoding="utf-8")
    print(f"导出到 {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
