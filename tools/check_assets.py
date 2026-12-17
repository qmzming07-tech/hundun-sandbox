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
from artlib import (ART_PREFIXES, MANIFEST, PALETTE, ROOT, TILE_ATLAS, WALL_ATLAS, WALL_SUFFIX,  # noqa: E402
                    WORLD_PREFIXES, allowed_colors, load_art_manifest, parent_id, size_ok, world_entries)

MAX_LISTED_PIXELS = 5
TILE_PX = 16
## 方块图集中参与拼接检查的边缘区段（避开四角，四角允许有风化缺口）
EDGE_SPAN = (3, 13)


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
        want = WALL_ATLAS if asset_id.endswith(WALL_SUFFIX) else TILE_ATLAS
        if (fw, fh) != (TILE_PX, TILE_PX) or tuple(spec["size"]) not in {(TILE_PX, TILE_PX), want}:
            out.append(f"方块图集应为 {want[0]}×{want[1]}、每格 16×16")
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


def check_file(path: Path, entries: dict[str, dict], manifest: dict[str, dict] | None = None,
               palette_path: Path = PALETTE) -> AssetReport:
    manifest = {} if manifest is None else manifest
    rep = AssetReport(path.name)
    asset_id = path.name[:-4] if path.name.endswith(".png") else path.name
    if not path.name.endswith(".png"):
        rep.problems.append("不是 .png 文件")
        return rep
    prefix = asset_id.split(".", 1)[0]
    base = parent_id(asset_id)
    entry = entries.get(base)
    spec = manifest.get(asset_id)
    if asset_id.endswith(WALL_SUFFIX) and prefix != "tile":
        rep.problems.append("只有方块才有 @wall 背景墙")
    if prefix in WORLD_PREFIXES:
        if entry is None:
            rep.problems.append(f"文件名 {base} 不是 world-data 中的 id")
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
        empty = [i for i, f in enumerate(frames) if f.getchannel("A").getbbox() is None]
        if empty:
            rep.problems.append(f"第 {empty} 帧（从 0 数）是空白")
        if prefix == "tile":
            rep.problems += _tile_seams(frames, asset_id.endswith(WALL_SUFFIX))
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
    files = sorted(p for p in args.source.rglob("*") if p.is_file() and not p.name.startswith("."))
    reports = [check_file(p, entries, manifest) for p in files]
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
    bad = sum(not r.ok for r in reports)
    print(f"素材验收：{len(reports)} 个文件，{bad} 个不合格；报告见 {args.report}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
