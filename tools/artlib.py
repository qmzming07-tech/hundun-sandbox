"""美术管线共用：调色板与色组、美术登记表、尺寸规范、world-data id 列表。"""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORLD = ROOT / "world-data"
PALETTE = ROOT / "art" / "palette.json"
MANIFEST = ROOT / "art" / "manifest.json"
## 核心 32 色里的超凡色（按名字）；扩展色组里的超凡色在 palette.json 中逐色标记 supernatural
SUPERNATURAL_COLORS = {"灵石青", "灵光", "封岩紫", "封纹", "超凡金光"}
## world-data 中有条目的类别；其余类别（char/bg/fx/ui）登记在 art/manifest.json
WORLD_PREFIXES = {"tile", "item", "creature"}
ART_PREFIXES = {"char", "bg", "fx", "ui"}
WALL_SUFFIX = "@wall"
## 地脉等大图案（v1.2）：@macro2 = 2×2 格（32×32），@macro3 = 3×3 格（48×48），每张若干个静态变体横排
MACRO_SUFFIXES = {"@macro2": 2, "@macro3": 3}
## 叠加贴片（v1.3）：@blend = 本方块伸入相邻岩层的过渡（64×32，4×2，从上沿进入）；@corner = 内角（64×16，左上、右上、右下、左下）
OVERLAY_SIZES = {"@blend": (64, 32), "@corner": (64, 16)}
## 换色分层图（v1.4）：char.<角色>.<动作>@parts，与动作图同尺寸、同不透明区域，只用下面五种纯色标出部位；版式沿用动作图，不单独登记
PARTS_SUFFIX = "@parts"
PART_COLORS = {(255, 0, 0): "发", (0, 255, 0): "肤", (0, 0, 255): "衣", (255, 255, 0): "饰", (0, 0, 0): "固定"}
## 各类别可用的扩展色组（核心色永远可用）。creature 只开放 palette.json 里 creature 组列出的既有凡俗地形色（v1.2）
PREFIX_GROUP = {"tile": "terrain", "char": "character", "bg": "backdrop", "creature": "creature"}
## 游戏自有数据表（draft-data/）：物品与生灵的 id 在这里，不在设定仓库
DRAFT = ROOT / "draft-data"
DRAFT_TABLES = ("items.json", "creatures.json")

sys.path.insert(0, str(WORLD / "tools"))


def load_palette_doc(path: Path = PALETTE) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def load_palette(path: Path = PALETTE) -> list[dict]:
    """核心 32 色。"""
    return load_palette_doc(path)["colors"]


def hex_to_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def palette_rgb(path: Path = PALETTE) -> dict[tuple[int, int, int], str]:
    """核心 32 色：RGB → 名字。"""
    return {hex_to_rgb(c["hex"]): c["name"] for c in load_palette(path)}


def suffix_of(asset_id: str) -> str:
    """方块素材的后缀（@wall、@macro2、@macro3、@blend、@corner），没有返回空串。"""
    for suf in (WALL_SUFFIX, *MACRO_SUFFIXES, *OVERLAY_SIZES):
        if asset_id.endswith(suf):
            return suf
    return ""


def parent_id(asset_id: str) -> str:
    """素材对应的数据 id：方块去掉后缀；生灵动画 creature.<id>.<动作> 取前两段。"""
    suf = suffix_of(asset_id)
    if suf:
        return asset_id[: -len(suf)]
    if asset_id.startswith("creature."):
        return ".".join(asset_id.split(".")[:2])
    return asset_id


def group_for(asset_id: str) -> str:
    return PREFIX_GROUP.get(asset_id.split(".", 1)[0], "core")


def allowed_colors(asset_id: str, path: Path = PALETTE) -> dict[tuple[int, int, int], tuple[str, bool]]:
    """该素材可用的颜色：RGB → (名字或色组, 是否超凡色)。核心 32 色 + 所属类别的扩展色组。"""
    doc = load_palette_doc(path)
    out = {hex_to_rgb(c["hex"]): (c["name"], c["name"] in SUPERNATURAL_COLORS) for c in doc["colors"]}
    g = group_for(asset_id)
    for c in doc.get("groups", {}).get(g, {}).get("colors", []):
        out.setdefault(hex_to_rgb(c["hex"]), (f"{g} 色组", bool(c.get("supernatural"))))
    return out


def load_art_manifest(path: Path = MANIFEST) -> dict[str, dict]:
    if not path.exists():
        return {}
    return json.loads(path.read_text(encoding="utf-8"))["assets"]


def allowed_sizes(asset_id: str) -> str | None:
    """返回尺寸规则的描述；None 表示该前缀没有规范。"""
    prefix = asset_id.split(".", 1)[0]
    return {"tile": "tile", "item": "icon", "creature": "creature"}.get(prefix)


## 方块图集：64×96（16 种四邻掩码 + 8 张内部变体）；背景墙 64×64（只有 16 种掩码）
TILE_ATLAS = (64, 96)
WALL_ATLAS = (64, 64)
## 物品图标：v1.2 起正式规格 24×24（28×28 格内四周各留 2）；16、32 为旧规格，仍接受
ICON_SIZES = {(16, 16), (24, 24), (32, 32)}


def size_ok(asset_id: str, w: int, h: int) -> bool:
    """没有登记版式时的默认尺寸规则（见 art/STYLE.md v1）。"""
    if asset_id.endswith(WALL_SUFFIX):
        return asset_id.startswith("tile.") and (w, h) in {(16, 16), WALL_ATLAS}
    kind = allowed_sizes(asset_id)
    if kind == "tile":
        return (w, h) in {(16, 16), TILE_ATLAS}
    if kind == "icon":
        return (w, h) in ICON_SIZES
    if kind == "creature":
        return w > 0 and h > 0 and w % 16 == 0 and h % 16 == 0
    return False


def world_entries(world: Path = WORLD, draft: Path | None = DRAFT) -> dict[str, dict]:
    """设定仓库条目 + 游戏自有数据表（物品、生灵）。同 id 以设定仓库为准。"""
    from lorelib import iter_entries  # type: ignore
    out: dict[str, dict] = {}
    if draft is not None:
        for name in DRAFT_TABLES:
            f = draft / name
            if f.exists():
                for e in json.loads(f.read_text(encoding="utf-8")).get("entries", []):
                    if "id" in e:
                        out[e["id"]] = e
    out.update({e.data["id"]: e.data for e in iter_entries(world) if "id" in e.data})
    return out


def pending_ids(path: Path = MANIFEST) -> dict[str, dict]:
    """art/manifest.json 的 pending_ids：数据表还没建、但美术已定稿的 id（如 C1 前的生灵），
    值至少含 is_mundane，用于超凡色检查。数据表建好后应删除对应条目。"""
    if not path.exists():
        return {}
    return json.loads(path.read_text(encoding="utf-8")).get("pending_ids", {})
