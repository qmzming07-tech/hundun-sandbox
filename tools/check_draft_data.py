#!/usr/bin/env python3
"""草稿数据（draft-data/）的最低限度检查，迁入设定仓库前用（见 docs/adr/0008-stage3-cultivation-creatures.md）。

检查：manifest 列出的文件都在；表名与设定仓库不重名；id 唯一且不与设定仓库重复；条目一律标 game_only；
name_key 都有本地化文本；位格值合法（凡俗 sub_rank 为 0，一至八阶 sub_rank 为 1–3）；
引用的方块、物品 id 存在。

用法：python3 tools/check_draft_data.py [--root 项目根目录]，有错误时退出码为 1。
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def load(p: Path):
    return json.loads(p.read_text(encoding="utf-8"))


def rank_error(r) -> str:
    if not isinstance(r, dict) or not isinstance(r.get("rank"), int) or not isinstance(r.get("sub_rank"), int):
        return "位格格式错误"
    rank, sub = r["rank"], r["sub_rank"]
    if not 0 <= rank <= 9 or not 0 <= sub <= 3:
        return "位格越界"
    if rank in (0, 9) and sub != 0:
        return "凡俗与九阶 sub_rank 必须为 0"
    if 0 < rank < 9 and sub == 0:
        return "一至八阶必须有 sub_rank"
    return ""


def check(root: Path) -> list[str]:
    errors: list[str] = []
    lore = root / "world-data"
    draft = root / "draft-data"
    lore_manifest = load(lore / "data" / "manifest.json")
    lore_ids: set[str] = set()
    for rel in lore_manifest.get("tables", {}).values():
        for e in load(lore / rel).get("entries", []):
            lore_ids.add(e.get("id", ""))
    lore_strings: dict = {}
    for rel in lore_manifest.get("locales", {}).values():
        lore_strings.update(load(lore / rel).get("strings", {}))

    manifest = load(draft / "manifest.json")
    strings: dict = dict(lore_strings)
    for rel in manifest.get("locales", {}).values():
        p = draft / rel
        if not p.exists():
            errors.append(f"找不到本地化文件 {rel}")
            continue
        for k, v in load(p).get("strings", {}).items():
            if k in lore_strings:
                errors.append(f"本地化键与设定仓库重复：{k}")
            strings[k] = v

    ids: dict[str, dict] = {}
    for table, rel in manifest.get("tables", {}).items():
        if table in lore_manifest.get("tables", {}):
            errors.append(f"草稿表 {table} 与设定仓库的表重名")
        p = draft / rel
        if not p.exists():
            errors.append(f"找不到草稿表 {rel}")
            continue
        doc = load(p)
        if doc.get("table") != table:
            errors.append(f"{rel} 的 table 字段应为 {table}")
        for e in doc.get("entries", []):
            eid = e.get("id", "")
            if not eid:
                errors.append(f"{rel} 有条目缺少 id")
                continue
            if eid in ids or eid in lore_ids:
                errors.append(f"id 重复：{eid}")
            ids[eid] = e
            if e.get("canon") != "game_only":
                errors.append(f"{eid}：草稿条目一律标 game_only")
            if e.get("name_key") not in strings:
                errors.append(f"{eid}：name_key {e.get('name_key')} 没有本地化文本")
            if "rank" in e and rank_error(e["rank"]):
                errors.append(f"{eid}：{rank_error(e['rank'])}")
            if "rank" in e and e.get("is_mundane") is not None and e["is_mundane"] != (e["rank"].get("rank") == 0):
                errors.append(f"{eid}：is_mundane 与位格不一致")

    known = lore_ids | set(ids)
    for eid, e in ids.items():
        if "from_tile" in e and e["from_tile"] not in lore_ids:
            errors.append(f"{eid}：from_tile {e['from_tile']} 不存在")
        if "realm" in e and e["realm"] not in lore_ids:
            errors.append(f"{eid}：realm {e['realm']} 不存在")
        for d in e.get("drops", []):
            if d.get("item") not in known:
                errors.append(f"{eid}：掉落物 {d.get('item')} 不存在")
    errors += check_items(manifest, draft, ids)
    return errors


ITEM_CATEGORIES = {"lingshi", "material", "block", "equipment", "container", "placeable", "consumable"}


def _slots_error(spec) -> str:
    if not isinstance(spec, dict) or not isinstance(spec.get("slots"), int) or spec["slots"] < 1:
        return "储物空间 slots 必须是正整数"
    if not isinstance(spec.get("holds_containers", False), bool):
        return "holds_containers 必须是布尔值"
    return ""


def check_items(manifest: dict, draft: Path, ids: dict) -> list[str]:
    """物品与随身布局（A2，ADR 0012）：字段齐全、堆叠合法、装备位种类存在、容器里不许再装容器。"""
    errors: list[str] = []
    tables = manifest.get("tables", {})
    slot_kinds: set[str] = set()
    if "inventory_layouts" in tables:
        for e in load(draft / tables["inventory_layouts"]).get("entries", []):
            eid = e.get("id", "")
            err = _slots_error(e.get("carry"))
            if err:
                errors.append(f"{eid}：carry {err}")
            seen: set[str] = set()
            for s in e.get("equip", []):
                kind = s.get("slot")
                if not isinstance(kind, str) or not kind or kind in seen:
                    errors.append(f"{eid}：装备位种类缺失或重复：{kind}")
                seen.add(kind)
                if not isinstance(s.get("count"), int) or s["count"] < 1:
                    errors.append(f"{eid}：装备位 {kind} 的 count 必须是正整数")
            slot_kinds |= seen
    if "items" not in tables:
        return errors
    for e in load(draft / tables["items"]).get("entries", []):
        eid = e.get("id", "")
        if e.get("category") not in ITEM_CATEGORIES:
            errors.append(f"{eid}：category {e.get('category')} 不在 {sorted(ITEM_CATEGORIES)} 中")
        stack = e.get("stack")
        if not isinstance(stack, int) or stack < 1:
            errors.append(f"{eid}：stack 必须是正整数")
        special = [k for k in ("equip", "container", "places") if k in e]
        if special and stack != 1:
            errors.append(f"{eid}：带 {'/'.join(special)} 的物品 stack 必须为 1")
        if "equip" in e and e["equip"].get("slot") not in slot_kinds:
            errors.append(f"{eid}：装备位 {e['equip'].get('slot')} 不在任何随身布局中")
        if "container" in e:
            err = _slots_error(e["container"])
            if err:
                errors.append(f"{eid}：container {err}")
            elif e["container"].get("holds_containers", False):
                errors.append(f"{eid}：物品自带的空间不能再装容器（禁止递归储物）")
        if "places" in e:
            pl = e["places"]
            if pl.get("kind") != "world_container":
                errors.append(f"{eid}：places.kind 目前只支持 world_container")
            else:
                err = _slots_error(pl.get("container"))
                if err:
                    errors.append(f"{eid}：places.container {err}")
        if "retired" in e and not isinstance(e["retired"], bool):
            errors.append(f"{eid}：retired 必须是布尔值")
    return errors


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=str(Path(__file__).resolve().parent.parent))
    errors = check(Path(ap.parse_args().root))
    for e in errors:
        print("error:", e)
    print(f"草稿数据检查：{len(errors)} 个错误")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
