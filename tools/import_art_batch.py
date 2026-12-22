#!/usr/bin/env python3
"""把一批美术交付的清单并入项目的美术登记表 art/manifest.json。

用法：
    python3 tools/import_art_batch.py docs/art/batch-01/manifest.json
    python3 tools/import_art_batch.py docs/art/batch-01/manifest.json --adopt-colors

交付清单的格式见 docs/art/batch-01/manifest.json（键为素材 id，值含 size/frame/cols/count/fps/loop 等）。
本脚本只登记版式与播放参数（尺寸、帧、锚点、九宫格切片等），不复制图片；复制由 check_assets.py --apply 完成。
v1.2 起保留全部扩展字段（逐帧时长、分段循环、挂点、受击盒、分行、变体等，见 check_assets.KNOWN_KEYS），
遇到未知字段直接报错不登记；增量合并，不在本批里的已有登记项原样保留；写完后回读逐项比对。

--adopt-colors：把这批素材实际用到、但色板里还没有的颜色加进 art/palette.json 的对应色组
（方块与墙进 terrain，主角进 character，背景进 backdrop）。扩色需要项目负责人同意，所以默认不做。
超凡色标记：只出现在非凡俗方块里、且饱和度与亮度都不太低的颜色，记为超凡色，凡俗素材不得使用。
"""
from __future__ import annotations

import argparse
import colorsys
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from artlib import MANIFEST, PALETTE, ROOT, group_for, hex_to_rgb, load_palette_doc, parent_id, world_entries  # noqa: E402

from check_assets import KNOWN_KEYS  # noqa: E402

## 交付清单里只用于说明、不进登记表的字段（素材颜色由验收时从图里读）
IGNORED_KEYS = {"colors"}


def load_manifest(path: Path = MANIFEST) -> dict:
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return {"version": 1, "note": "美术登记表：素材 id → 版式与播放参数。由 tools/import_art_batch.py 维护。", "assets": {}}


def unknown_keys(batch: dict) -> dict[str, list[str]]:
    return {aid: sorted(set(spec) - KNOWN_KEYS - IGNORED_KEYS) for aid, spec in batch.items()
            if set(spec) - KNOWN_KEYS - IGNORED_KEYS}


def entry_of(spec: dict) -> dict:
    return {k: spec[k] for k in sorted(KNOWN_KEYS) if k in spec}


def merge(batch: dict, manifest: dict) -> list[str]:
    changed = []
    for aid, spec in sorted(batch.items()):
        entry = entry_of(spec)
        if manifest["assets"].get(aid) != entry:
            manifest["assets"][aid] = entry
            changed.append(aid)
    return changed


def verify(batch: dict, path: Path = MANIFEST) -> list[str]:
    """回读登记表，返回参数与交付清单不一致（含遗漏字段）的素材 id。"""
    assets = json.loads(path.read_text(encoding="utf-8"))["assets"]
    return [aid for aid, spec in sorted(batch.items()) if assets.get(aid) != entry_of(spec)]


def is_supernatural_hex(h: str) -> bool:
    r, g, b = (c / 255 for c in hex_to_rgb(h))
    _, s, v = colorsys.rgb_to_hsv(r, g, b)
    return s >= 0.3 and v >= 0.2


def adopt_colors(batch: dict, doc: dict) -> dict[str, int]:
    """返回每个色组新增的颜色数。"""
    entries = world_entries()
    core = {c["hex"].lower() for c in doc["colors"]}
    mundane_tile_colors: set[str] = set()
    super_tile_colors: set[str] = set()
    for aid, spec in batch.items():
        if aid.startswith("tile."):
            e = entries.get(parent_id(aid), {})
            (mundane_tile_colors if e.get("is_mundane") else super_tile_colors).update(c.lower() for c in spec["colors"])
    added: dict[str, int] = {}
    groups = doc.setdefault("groups", {})
    for aid, spec in sorted(batch.items()):
        g = group_for(aid)
        if g == "core":
            continue
        group = groups.setdefault(g, {"note": "", "colors": []})
        have = {c["hex"] for c in group["colors"]}
        for h in sorted(c.lower() for c in spec["colors"]):
            if h in have or h in core:
                continue
            sup = g == "terrain" and h in super_tile_colors and h not in mundane_tile_colors and is_supernatural_hex(h)
            group["colors"].append({"hex": h, "supernatural": sup})
            have.add(h)
            added[g] = added.get(g, 0) + 1
    for group in groups.values():
        group["colors"].sort(key=lambda c: c["hex"])
    return added


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("batch", type=Path)
    ap.add_argument("--adopt-colors", action="store_true")
    ap.add_argument("--manifest", type=Path, default=MANIFEST, help="登记表路径（测试用）")
    args = ap.parse_args(argv)
    target: Path = args.manifest
    batch = json.loads(args.batch.read_text(encoding="utf-8"))
    bad = unknown_keys(batch)
    if bad:
        for aid, keys in sorted(bad.items()):
            print(f"未知字段 {aid}: {keys}", file=sys.stderr)
        print("有未知字段，未登记。先在 tools/check_assets.py 与 art/STYLE.md 里补上这些字段的规则。", file=sys.stderr)
        return 1
    manifest = load_manifest(target)
    before = set(manifest["assets"])
    changed = merge(batch, manifest)
    manifest["assets"] = dict(sorted(manifest["assets"].items()))
    target.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    added = [a for a in changed if a not in before]
    print(f"登记 {len(changed)} 条到 {target.name}（新增 {len(added)}、更新 {len(changed) - len(added)}，"
          f"保留未变 {len(manifest['assets']) - len(changed)}）")
    mismatch = verify(batch, target)
    if mismatch:
        print(f"回读不一致：{mismatch}", file=sys.stderr)
        return 1
    print(f"回读核对：{len(batch)} 条参数与交付清单逐项一致")
    if args.adopt_colors:
        doc = load_palette_doc()
        added = adopt_colors(batch, doc)
        PALETTE.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print("色组新增：" + ("、".join(f"{g} {n} 色" for g, n in sorted(added.items())) or "无"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
