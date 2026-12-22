#!/usr/bin/env python3
"""美术资源验收：检查 assets/source/ 下的 PNG 是否符合 art/STYLE.md。

检查项：
- 命名：方块、物品、敌人的文件名对应 world-data id（背景墙为 `<方块 id>@wall`）；
  主角、背景、特效、界面（char/bg/fx/ui）必须登记在 art/manifest.json。
- 尺寸与版式：登记过的按登记的整图尺寸、帧尺寸、列数与帧数检查；没登记的按 STYLE.md 默认尺寸。
- RGBA；只有全透明或全不透明。
- 用色：核心 32 色 + 该类别的扩展色组（art/palette.json 的 groups）；凡俗素材不得用超凡色。
- 方块图集：同类相连的一侧必须能无缝衔接，内部变体两两可拼；每帧不能是空白。

用法：
    python3 tools/check_assets.py            # 只检查，写报告
    python3 tools/check_assets.py --apply    # 检查并把通过的素材复制到 assets/game/，同时写 assets/game/manifest.json
退出码：全部通过为 0，有不合格素材为 1。
"""
from __future__ import annotations

import argparse
import json
import shutil
import sys
from dataclasses import dataclass, field
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from artlib import (ART_PREFIXES, MACRO_SUFFIXES, MANIFEST, OVERLAY_SIZES, PALETTE, PART_COLORS, PARTS_SUFFIX, ROOT, TILE_ATLAS, WALL_ATLAS, hex_to_rgb,  # noqa: E402
                    WALL_SUFFIX, WORLD_PREFIXES, allowed_colors, load_art_manifest, parent_id, pending_ids,
                    size_ok, suffix_of, world_entries)

MAX_LISTED_PIXELS = 5
TILE_PX = 16
## 方块图集中参与拼接检查的边缘区段（避开四角，四角允许有风化缺口）
EDGE_SPAN = (3, 13)

## 登记表允许的全部字段（v1.2）。未知字段算不合格，免得拼错的参数被悄悄丢掉。
## 帧号从 0 数，区间含首尾；frame_hold 为时长倍数；slice_px 顺序为上右下左；hurtbox_px 为 [x, y, 宽, 高]。
BASE_KEYS = {"size", "frame", "cols", "count", "fps", "loop", "note"}
RANGE_KEYS = {"loop_range", "finish_range", "release_range"}
## 帧内坐标点（必须落在帧内，含边界）；attach_px 是挂到别的素材上的点（如主角掌心），不限于本帧
POINT_KEYS = {"anchor_px", "body_center_px", "hands_px", "hit_px", "hotspot", "emit_px"}
EXTENDED_KEYS = RANGE_KEYS | POINT_KEYS | {
    "event_frame", "frame_hold", "hold_last", "direction", "slice_px", "attach_px", "hurtbox_px",
    "rows", "frames_per_row", "row_order", "variants", "frames_per_variant", "order", "scrape_frames"}
KNOWN_KEYS = BASE_KEYS | EXTENDED_KEYS
## 有意留空的帧（交付说明里写明的），其余空白帧仍算不合格
INTENTIONAL_EMPTY = {
    "ui.realm_ring_fill": {0},   # 第 0 帧是零进度状态（第三批 README）
}


@dataclass
class AssetReport:
    file: str
    problems: list[str] = field(default_factory=list)

    @property
    def ok(self) -> bool:
        return not self.problems


def _frames(img: Image.Image, spec: dict) -> list[Image.Image]:
    fw, fh = spec["frame"]
    cols = spec["cols"]
    return [img.crop((i % cols * fw, i // cols * fh, i % cols * fw + fw, i // cols * fh + fh)) for i in range(spec["count"])]


def _check_layout(asset_id: str, w: int, h: int, spec: dict | None) -> list[str]:
    if spec is None:
        if size_ok(asset_id, w, h):
            return []
        return [f"尺寸 {w}×{h} 不符合 {asset_id.split('.')[0]} 类的规范（见 art/STYLE.md）"]
    out = []
    if [w, h] != list(spec["size"]):
        out.append(f"尺寸 {w}×{h} 与登记的 {spec['size'][0]}×{spec['size'][1]} 不符")
    fw, fh = spec["frame"]
    cols, count = spec["cols"], spec["count"]
    rows = -(-count // cols)
    if fw * cols != spec["size"][0] or fh * rows != spec["size"][1]:
        out.append(f"登记的版式自相矛盾：帧 {fw}×{fh}、{cols} 列、{count} 帧，与整图 {spec['size']} 对不上")
    if asset_id.startswith("tile."):
        suf = suffix_of(asset_id)
        if suf in MACRO_SUFFIXES:
            n = MACRO_SUFFIXES[suf] * TILE_PX
            if (fw, fh) != (n, n) or rows != 1:
                out.append(f"{suf} 大图案应为每帧 {n}×{n}、横排一行")
        elif suf in OVERLAY_SIZES:
            want = OVERLAY_SIZES[suf]
            if (fw, fh) != (TILE_PX, TILE_PX) or tuple(spec["size"]) != want:
                out.append(f"{suf} 贴片应为 {want[0]}×{want[1]}、每格 16×16")
        elif suf == WALL_SUFFIX or (fw, fh) == (TILE_PX, TILE_PX):
            want = WALL_ATLAS if suf == WALL_SUFFIX else TILE_ATLAS
            if (fw, fh) != (TILE_PX, TILE_PX) or tuple(spec["size"]) not in {(TILE_PX, TILE_PX), want}:
                out.append(f"方块图集应为 {want[0]}×{want[1]}、每格 16×16")
        elif fw % TILE_PX or fh % TILE_PX:
            # 世界物件（如岩匣 32×16）：占整数格，帧宽高都是 16 的倍数，不做四邻拼接检查
            out.append(f"世界物件的帧 {fw}×{fh} 应为 16 的整数倍")
    out += _check_extended(spec)
    return out


def _is_int(v) -> bool:
    return isinstance(v, int) and not isinstance(v, bool)


def _check_extended(spec: dict) -> list[str]:
    """扩展播放参数自洽：帧号在范围内、点在帧内、分行分组与帧数对得上。"""
    out = []
    unknown = sorted(set(spec) - KNOWN_KEYS)
    if unknown:
        out.append(f"未知的登记字段 {unknown}（见 art/STYLE.md v1.2）")
    count = spec["count"]
    fw, fh = spec["frame"]

    def frame_ok(i) -> bool:
        return _is_int(i) and 0 <= i < count

    ranges_ok = True
    for k in sorted(RANGE_KEYS & set(spec)):
        r = spec[k]
        if not (isinstance(r, list) and len(r) == 2 and frame_ok(r[0]) and frame_ok(r[1]) and r[0] <= r[1]):
            out.append(f"{k} {r} 应为 [起, 止]，0 ≤ 起 ≤ 止 < {count}")
            ranges_ok = False
    # 区间本身不合法时不再比较前后（审查 0030 F1：否则空数组会下标越界崩溃）
    if ranges_ok and "loop_range" in spec and "finish_range" in spec and spec["finish_range"][0] <= spec["loop_range"][1]:
        out.append("finish_range 应在 loop_range 之后")
    if "event_frame" in spec:
        ev = spec["event_frame"]
        evs = ev if isinstance(ev, list) else [ev]
        if not evs or not all(frame_ok(i) for i in evs):
            out.append(f"event_frame {ev} 超出帧范围 0–{count - 1}")
    if "frame_hold" in spec:
        fh_ = spec["frame_hold"]
        if not (isinstance(fh_, list) and len(fh_) == count and all(_is_int(x) and x >= 1 for x in fh_)):
            out.append(f"frame_hold 应为 {count} 个 ≥1 的整数")
    if "hold_last" in spec and not isinstance(spec["hold_last"], bool):
        out.append("hold_last 应为 true/false")
    for k in sorted(POINT_KEYS & set(spec)):
        pt = spec[k]
        if not (isinstance(pt, list) and len(pt) == 2 and all(_is_int(x) for x in pt)
                and 0 <= pt[0] <= fw and 0 <= pt[1] <= fh):
            out.append(f"{k} {pt} 应为帧内坐标（帧 {fw}×{fh}）")
    if "attach_px" in spec:
        pt = spec["attach_px"]
        if not (isinstance(pt, list) and len(pt) == 2 and all(_is_int(x) for x in pt)):
            out.append(f"attach_px {pt} 应为两个整数")
    if "hurtbox_px" in spec and spec["hurtbox_px"] != [0, 0, 0, 0]:   # 全 0 表示该动作没有受击盒（如化尘）
        b = spec["hurtbox_px"]
        if not (isinstance(b, list) and len(b) == 4 and all(_is_int(x) for x in b) and b[0] >= 0 and b[1] >= 0
                and b[2] > 0 and b[3] > 0 and b[0] + b[2] <= fw and b[1] + b[3] <= fh):
            out.append(f"hurtbox_px {b} 应为帧内的 [x, y, 宽, 高]（帧 {fw}×{fh}）")
    if "slice_px" in spec:
        sl = spec["slice_px"]
        if not (isinstance(sl, list) and len(sl) == 4 and all(_is_int(x) and x >= 0 for x in sl)
                and sl[0] + sl[2] < fh and sl[1] + sl[3] < fw):
            out.append(f"slice_px {sl} 应为上右下左四个边宽，且两两相加小于帧尺寸 {fw}×{fh}")
    if "rows" in spec or "frames_per_row" in spec or "row_order" in spec:
        rows, fpr = spec.get("rows"), spec.get("frames_per_row", spec["cols"])
        if not (_is_int(rows) and _is_int(fpr) and rows * fpr == count and fpr == spec["cols"]):
            out.append(f"rows×frames_per_row 应等于帧数 {count}，且每行帧数等于列数 {spec['cols']}")
        ro = spec.get("row_order")
        if ro is not None and not (isinstance(ro, list) and len(ro) == rows and len(set(ro)) == len(ro)):
            out.append(f"row_order 应列出 {rows} 个互不相同的行名")
    if "variants" in spec or "frames_per_variant" in spec:
        v, fpv = spec.get("variants"), spec.get("frames_per_variant", 1)
        if not (isinstance(v, list) and len(set(v)) == len(v) and _is_int(fpv) and len(v) * fpv == count):
            out.append(f"variants（{len(v) if isinstance(v, list) else v} 个）× frames_per_variant 应等于帧数 {count}")
    if "order" in spec:
        o = spec["order"]
        if not (isinstance(o, list) and len(o) == count and len(set(o)) == len(o)):
            out.append(f"order 应为 {count} 个互不相同的名字，与帧一一对应")
    if "scrape_frames" in spec:
        sf = spec["scrape_frames"]
        if not (isinstance(sf, list) and sf and all(frame_ok(i) for i in sf)):
            out.append(f"scrape_frames {sf} 超出帧范围")
    if "direction" in spec and not isinstance(spec["direction"], str):
        out.append("direction 应为字符串")
    return out


def _tile_seams(frames: list[Image.Image], wall: bool) -> list[str]:
    """同类相连的一侧必须衔接：掩码含“右”的格的右边缘 = 掩码含“左”的格的左边缘，上下同理。"""
    a, b = EDGE_SPAN
    out = []
    n = len(frames)
    if n < 16:
        return out
    bad_x, bad_y = [], []
    for i in range(n):
        for j in range(n):
            mi, mj = min(i, 15), min(j, 15)
            if mi & 2 and mj & 8 and frames[i].crop((15, a, 16, b)).tobytes() != frames[j].crop((0, a, 1, b)).tobytes():
                bad_x.append((i, j))
            if mi & 4 and mj & 1 and frames[i].crop((a, 15, b, 16)).tobytes() != frames[j].crop((a, 0, b, 1)).tobytes():
                bad_y.append((i, j))
    if bad_x:
        out.append(f"{len(bad_x)} 对左右相连的格子接不上，如（左格, 右格）{bad_x[:MAX_LISTED_PIXELS]}")
    if bad_y:
        out.append(f"{len(bad_y)} 对上下相连的格子接不上，如（上格, 下格）{bad_y[:MAX_LISTED_PIXELS]}")
    if not wall and n > 16:
        inner = frames[15:]
        broken = [(i + 15, j + 15) for i, f in enumerate(inner) for j, g in enumerate(inner)
                  if f.crop((15, 0, 16, 16)).tobytes() != g.crop((0, 0, 1, 16)).tobytes()
                  or f.crop((0, 15, 16, 16)).tobytes() != g.crop((0, 0, 16, 1)).tobytes()]
        if broken:
            out.append(f"内部变体之间有 {len(broken)} 对不能无缝拼接，如 {broken[:MAX_LISTED_PIXELS]}")
    return out


def _macro_seams(asset_id: str, frames: list[Image.Image], n: int, source_dir: Path) -> list[str]:
    """大图案四边必须与同名方块图集的每张内部变体（掩码 15 及第 5–6 行）无缝相接。"""
    base_path = source_dir / (parent_id(asset_id) + ".png")
    if not base_path.exists():
        return [f"找不到同名基础图集 {base_path.name}，大图案无从核对接缝"]
    base = Image.open(base_path).convert("RGBA")
    if base.size != TILE_ATLAS:
        return [f"基础图集 {base_path.name} 不是 64×96，大图案无从核对接缝"]
    inner = [base.crop((i % 4 * 16, i // 4 * 16, i % 4 * 16 + 16, i // 4 * 16 + 16)) for i in range(15, 24)]
    s = n * TILE_PX
    bad = []
    for v, m in enumerate(frames):
        for k in range(n):
            o = k * TILE_PX
            for t in inner:
                if (m.crop((s - 1, o, s, o + 16)).tobytes() != t.crop((0, 0, 1, 16)).tobytes()
                        or m.crop((0, o, 1, o + 16)).tobytes() != t.crop((15, 0, 16, 16)).tobytes()
                        or m.crop((o, s - 1, o + 16, s)).tobytes() != t.crop((0, 0, 16, 1)).tobytes()
                        or m.crop((o, 0, o + 16, 1)).tobytes() != t.crop((0, 15, 16, 16)).tobytes()):
                    bad.append(v)
                    break
    if bad:
        return [f"第 {sorted(set(bad))} 个大图案的边缘与基础图集的内部变体接不上"]
    return []


def _blend_seams(frames: list[Image.Image]) -> list[str]:
    """过渡贴片：上沿必须铺满（与本方块相接），下沿必须透明，左右两端边缘一致（任意两种可以横向相接）。"""
    out = []
    alpha = [f.getchannel("A") for f in frames]
    if any(a.crop((0, 0, 16, 1)).getextrema()[0] != 255 for a in alpha):
        out.append("过渡贴片的上沿没有铺满")
    if any(a.crop((0, 15, 16, 16)).getextrema()[1] != 0 for a in alpha):
        out.append("过渡贴片伸到了格子下沿")
    ends = {a.crop((x, 0, x + 1, 16)).tobytes() for a in alpha for x in (0, 15)}
    if len(ends) > 1:
        out.append("过渡贴片左右两端的深度不一致，横向接不上")
    return out


RAMPS = ROOT / "art" / "player_ramps.json"
PART_NAMES = {(255, 0, 0): "hair", (0, 255, 0): "skin", (0, 0, 255): "cloth"}
RESERVED = [hex_to_rgb(c) for c in ("#3fa596", "#8ce0c8", "#7d4d93", "#c49be0", "#ffe6a0")]      # 灵机青、封岩紫、超凡金


def _check_parts(path: Path) -> AssetReport:
    """换色分层图：对应的动作图必须存在，尺寸与不透明区域逐像素相同，只用五种部位色。"""
    rep = AssetReport(path.name)
    art_path = path.with_name(path.name.replace(PARTS_SUFFIX, ""))
    if not path.name.startswith("char.") or not art_path.exists():
        rep.problems.append(f"找不到对应的动作图 {art_path.name}（只有 char 类动作图才有分层图）")
        return rep
    try:
        parts, art = Image.open(path), Image.open(art_path).convert("RGBA")
        parts.load()
    except Exception as e:  # noqa: BLE001
        rep.problems.append(f"无法读取图片：{e}")
        return rep
    if parts.mode != "RGBA":
        rep.problems.append(f"颜色模式为 {parts.mode}，必须是 RGBA")
        parts = parts.convert("RGBA")
    if parts.size != art.size:
        rep.problems.append(f"尺寸 {parts.size} 与动作图 {art.size} 不同")
        return rep
    if parts.getchannel("A").tobytes() != art.getchannel("A").tobytes():
        rep.problems.append("不透明区域与动作图不一致")
    stray = sorted({c[:3] for _, c in parts.getcolors(parts.width * parts.height) if c[3]} - set(PART_COLORS))
    if stray:
        rep.problems.append(f"用了五种部位色以外的颜色 {stray[:MAX_LISTED_PIXELS]}")
    elif path.name.startswith("char.player") and RAMPS.exists():
        known = base_colors(path.name.split(".")[1])
        lost: dict[str, set] = {}
        apx, ppx = art.load(), parts.load()
        for y in range(art.height):
            for x in range(art.width):
                part = PART_NAMES.get(ppx[x, y][:3]) if ppx[x, y][3] else None
                if part and apx[x, y][:3] not in known[part]:
                    lost.setdefault(part, set()).add("#%02x%02x%02x" % apx[x, y][:3])
        for part, colors in lost.items():
            rep.problems.append(f"{part} 部位有换色表里没有的颜色 {sorted(colors)[:MAX_LISTED_PIXELS]}")
    return rep


def base_colors(char: str) -> dict[str, set]:
    """换色表里某套衣装各部位的基准色。char 是素材名第二段：player 或 player_<衣装>。"""
    base = json.loads(RAMPS.read_text(encoding="utf-8"))["base"]
    outfit = char.removeprefix("player_") if char != "player" else "hongling"
    groups = {"hair": base["hair"], "skin": base["skin"], "cloth": base["cloth"][outfit]}
    return {k: {hex_to_rgb(c) for step in v for c in step} for k, v in groups.items()}


def check_ramps(doc: dict) -> list[str]:
    """换色表：每个选项档数与基准相同、由暗到亮、不与超凡色撞色；青瓷、松石离超凡色至少 40。"""
    out = []
    def dist(a, b):
        return sum((p - q) ** 2 for p, q in zip(a, b)) ** 0.5
    for part, options in doc["ramps"].items():
        steps = {len(v) for v in doc["base"]["cloth"].values()} if part == "cloth" else {len(doc["base"][part])}
        for name, colors in options.items():
            rgb = [hex_to_rgb(c) for c in colors]
            light = [0.2126 * r + 0.7152 * g + 0.0722 * b for r, g, b in rgb]
            near = min(dist(c, s) for c in rgb for s in RESERVED)
            if {len(colors)} != steps:
                out.append(f"{part}.{name} 有 {len(colors)} 档，应为 {steps}")
            if any(a >= b for a, b in zip(light, light[1:])):
                out.append(f"{part}.{name} 没有由暗到亮排")
            if near == 0 or (name in ("celadon", "turquoise") and near < 40):
                out.append(f"{part}.{name} 离超凡色太近（{near:.0f}）")
    return out


def check_file(path: Path, entries: dict[str, dict], manifest: dict[str, dict] | None = None,
               palette_path: Path = PALETTE, pending: dict[str, dict] | None = None) -> AssetReport:
    manifest = {} if manifest is None else manifest
    pending = {} if pending is None else pending
    rep = AssetReport(path.name)
    asset_id = path.name[:-4] if path.name.endswith(".png") else path.name
    if not path.name.endswith(".png"):
        rep.problems.append("不是 .png 文件")
        return rep
    if asset_id.endswith(PARTS_SUFFIX):
        return _check_parts(path)
    prefix = asset_id.split(".", 1)[0]
    base = parent_id(asset_id)
    entry = entries.get(base, pending.get(base))
    suf = suffix_of(asset_id)
    if entry is None and prefix == "tile" and not suf:
        # 世界物件（岩匣等）：没有同名方块时，借同名可放置物品的条目（物品表里有 places）
        item = entries.get("item." + base.split(".", 1)[1])
        if item is not None and "places" in item:
            entry = item
    spec = manifest.get(asset_id)
    if suf and prefix != "tile":
        rep.problems.append(f"只有方块才有 {suf} 后缀")
    if prefix in WORLD_PREFIXES:
        if entry is None:
            rep.problems.append(f"文件名 {base} 不是 world-data 中的 id")
        if (prefix == "creature" or suf in MACRO_SUFFIXES or suf in OVERLAY_SIZES or (prefix == "tile" and base not in entries)) and spec is None:
            rep.problems.append(f"{asset_id} 没有登记在 art/manifest.json")
    elif prefix in ART_PREFIXES:
        if spec is None:
            rep.problems.append(f"{asset_id} 没有登记在 art/manifest.json")
    else:
        rep.problems.append(f"未知的素材类别 {prefix}（见 art/STYLE.md）")
    try:
        img = Image.open(path)
        img.load()
    except Exception as e:  # noqa: BLE001
        rep.problems.append(f"无法读取图片：{e}")
        return rep
    if img.mode != "RGBA":
        rep.problems.append(f"颜色模式为 {img.mode}，必须是 RGBA")
        img = img.convert("RGBA")
    w, h = img.size
    if prefix == "tile" and (w, h) == (TILE_PX, TILE_PX):
        spec = None   # 单格方块（含灰盒占位图）不按图集版式检查
    layout = _check_layout(asset_id, w, h, spec)
    rep.problems += layout

    colors = allowed_colors(asset_id, palette_path)
    semi, off_palette, super_px = [], [], []
    px = img.load()
    for xy in ((x, y) for y in range(h) for x in range(w)):
        r, g, b, a = px[xy]
        if a == 0:
            continue
        if a != 255:
            semi.append(xy)
            continue
        c = colors.get((r, g, b))
        if c is None:
            off_palette.append((xy, f"#{r:02x}{g:02x}{b:02x}"))
        elif c[1]:
            super_px.append(xy)
    if semi:
        rep.problems.append(f"{len(semi)} 个半透明像素，如 {semi[:MAX_LISTED_PIXELS]}")
    if off_palette:
        sample = ", ".join(f"{xy}{c}" for xy, c in off_palette[:MAX_LISTED_PIXELS])
        rep.problems.append(f"{len(off_palette)} 个像素不在调色板内（核心色与该类别色组都没有），如 {sample}")
    if entry is not None and entry.get("is_mundane") and super_px:
        rep.problems.append(f"凡俗材质使用了超凡色（{len(super_px)} 个像素），会误导玩家")

    if spec is not None and not layout:
        frames = _frames(img, spec)
        empty = [i for i, f in enumerate(frames) if f.getchannel("A").getbbox() is None
                 and i not in INTENTIONAL_EMPTY.get(asset_id, set())]
        if empty:
            rep.problems.append(f"第 {empty} 帧（从 0 数）是空白")
        if suf == "@blend":
            rep.problems += _blend_seams(frames)
        elif prefix == "tile" and suf not in OVERLAY_SIZES and tuple(spec["frame"]) == (TILE_PX, TILE_PX):
            rep.problems += _tile_seams(frames, asset_id.endswith(WALL_SUFFIX))
        if suf in MACRO_SUFFIXES:
            rep.problems += _macro_seams(asset_id, frames, MACRO_SUFFIXES[suf], path.parent)
    return rep


def write_report(reports: list[AssetReport], out: Path) -> None:
    lines = ["# 素材验收报告", "", "由 tools/check_assets.py 生成。不合格的素材请按问题修改后重新放入 assets/source/。", ""]
    bad = [r for r in reports if not r.ok]
    lines.append(f"共 {len(reports)} 个文件，{len(reports) - len(bad)} 个通过，{len(bad)} 个不合格。")
    lines.append("")
    for r in bad:
        lines.append(f"## {r.file}")
        lines += [f"- {p}" for p in r.problems]
        lines.append("")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(lines), encoding="utf-8")


def write_game_manifest(dest: Path, manifest: dict[str, dict]) -> None:
    """assets/game/manifest.json：只含 assets/game 中实际存在的素材，供 Godot 读取版式与播放参数。"""
    present = {p.stem for p in dest.glob("*.png")}
    doc = {"note": "由 tools/check_assets.py --apply 生成，勿手改。", "assets": {k: v for k, v in sorted(manifest.items()) if k in present}}
    (dest / "manifest.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", type=Path, default=ROOT / "assets" / "source")
    ap.add_argument("--dest", type=Path, default=ROOT / "assets" / "game")
    ap.add_argument("--report", type=Path, default=ROOT / "art" / "reports" / "check_assets.md")
    ap.add_argument("--manifest", type=Path, default=MANIFEST)
    ap.add_argument("--apply", action="store_true", help="把通过的素材复制到 --dest")
    args = ap.parse_args(argv)

    entries = world_entries()
    manifest = load_art_manifest(args.manifest)
    pending = pending_ids(args.manifest)
    files = sorted(p for p in args.source.rglob("*") if p.is_file() and not p.name.startswith("."))
    reports = [check_file(p, entries, manifest, pending=pending) for p in files]
    for r in reports:
        print(("通过  " if r.ok else "不合格 ") + r.file)
        for p in r.problems:
            print("        - " + p)
    write_report(reports, args.report)
    if args.apply:
        args.dest.mkdir(parents=True, exist_ok=True)
        for p, r in zip(files, reports):
            if r.ok:
                shutil.copy2(p, args.dest / p.name)
        write_game_manifest(args.dest, manifest)
    ramp_problems = check_ramps(json.loads(RAMPS.read_text(encoding="utf-8")))
    for p in ramp_problems:
        print("不合格 player_ramps.json\n        - " + p)
    if args.apply and not ramp_problems and args.dest == ROOT / "assets" / "game":
        shutil.copy2(RAMPS, args.dest / RAMPS.name)
    bad = sum(not r.ok for r in reports) + bool(ramp_problems)
    print(f"素材验收：{len(reports)} 个文件，{bad} 个不合格；报告见 {args.report}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
