"""美术管线共用：调色板、尺寸规范、world-data id 列表。"""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORLD = ROOT / "world-data"
PALETTE = ROOT / "art" / "palette.json"
SUPERNATURAL_COLORS = {"灵石青", "灵光", "封岩紫", "封纹", "超凡金光"}

sys.path.insert(0, str(WORLD / "tools"))


def load_palette(path: Path = PALETTE) -> list[dict]:
    return json.loads(path.read_text(encoding="utf-8"))["colors"]


def hex_to_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def palette_rgb(path: Path = PALETTE) -> dict[tuple[int, int, int], str]:
    return {hex_to_rgb(c["hex"]): c["name"] for c in load_palette(path)}


def allowed_sizes(asset_id: str) -> str | None:
    """返回尺寸规则的描述；None 表示该前缀没有规范。"""
    prefix = asset_id.split(".", 1)[0]
    return {"tile": "tile", "item": "icon", "creature": "creature"}.get(prefix)


def size_ok(asset_id: str, w: int, h: int) -> bool:
    kind = allowed_sizes(asset_id)
    if kind == "tile":
        return (w, h) in {(16, 16), (64, 64)}
    if kind == "icon":
        return (w, h) in {(16, 16), (32, 32)}
    if kind == "creature":
        return w > 0 and h > 0 and w % 16 == 0 and h % 16 == 0
    return False


def world_entries(world: Path = WORLD) -> dict[str, dict]:
    from lorelib import iter_entries  # type: ignore
    return {e.data["id"]: e.data for e in iter_entries(world) if "id" in e.data}
