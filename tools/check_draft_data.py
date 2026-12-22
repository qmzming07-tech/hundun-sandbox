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


def check_encounter(e: dict) -> list[str]:
    if e.get("habitat") in ("surface", "vein_cave") and "encounter" not in e:
        return []
    bad = [f"{e.get('id')}：生灵行动参数错误"]
    cfg = e.get("encounter")
    if e.get("habitat") not in ("nest", "air", "pool", "wall") or not isinstance(cfg, dict):
        return bad
    size = e.get("size")
    if not isinstance(size, list) or len(size) != 2 or not all(_num(x) and 0 < x <= 3 for x in size):
        return bad
    for k in ("cap", "water_radius"):
        if type(cfg.get(k)) is not int or not 1 <= cfg[k] <= 12:
            return bad
    for obj, keys in [(cfg, ("windup", "recovery", "speed", "leash", "respawn", "patrol", "wake")),
                      (e, ("max_hp", "attack_damage", "aggro_range", "attack_range", "attack_cooldown", "walk_speed"))]:
        if any(not _num(obj.get(k)) or not 0 < obj[k] < 10000 for k in keys):
            return bad
    limits = {"safe_radius": (1, 500), "zone_width": (16, 512), "zone_chance": (1, 100),
              "disengage": (1, 5), "return_margin": (0, 5), "pullup_mult": (1, 10),
              "provoke": (1, 60)}
    limits.update({
        "nest": {"max_depth": (0, 10), "relief": (1, 20)},
        "air": {"altitude": (4, 50)},
        "pool": {"min_depth": (4, 200), "emit_x": (0, 3), "emit_y": (-3, 3),
                 "ripple_above": (0, 3), "ripple_below": (0, 3)},
        "wall": {"min_depth": (4, 200), "vein_radius": (1, 20), "emit_x": (0, 3),
                 "emit_y": (-3, 3), "fan": (0.01, 1.57), "tremor": (0.1, 8), "detach_delay": (0.1, 10)}
    }[e["habitat"]])
    for key, (lo, hi) in limits.items():
        if not _num(cfg.get(key)) or not lo <= cfg[key] <= hi:
            return bad
        if key in ("zone_width", "zone_chance", "vein_radius", "altitude", "relief") and type(cfg[key]) is not int:
            return bad
    return [] if cfg["leash"] >= e["aggro_range"] and e.get("rank") else bad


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

    for entry in load(draft / manifest["tables"]["creatures"])["entries"]:
        errors.extend(check_encounter(entry))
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
    errors += check_b1(manifest, draft, ids, lore_ids)
    errors += check_b2(manifest, draft, ids, lore_ids)
    errors += check_sources(manifest, draft, ids, lore_ids)
    return errors


SOURCE_PLACEMENTS = {"surface", "ceiling", "cliff"}


def check_sources(manifest: dict, draft: Path, ids: dict, lore_ids: set) -> list[str]:
    """B2c2 材料产地表（ADR 0017）。"""
    errors: list[str] = []
    rel = manifest.get("tables", {}).get("material_sources")
    if not rel:
        return errors
    items = {e.get("id") for e in load(draft / manifest["tables"]["items"]).get("entries", [])}
    for e in load(draft / rel).get("entries", []):
        eid = e.get("id", "")
        if not eid.startswith("source."):
            errors.append(f"{eid}：产地 id 必须以 source. 开头")
        if e.get("item") not in items:
            errors.append(f"{eid}：产出物品 {e.get('item')} 不存在")
        for k in ("stock_max", "spacing"):
            v = e.get(k)
            if not (isinstance(v, int) and not isinstance(v, bool) and v >= 1):
                errors.append(f"{eid}：{k} 必须是正整数")
        if not (_num(e.get("regen_seconds")) and e["regen_seconds"] > 0):
            errors.append(f"{eid}：regen_seconds 必须大于 0")
        if not (_num(e.get("chance")) and 0 <= e["chance"] <= 1):
            errors.append(f"{eid}：chance 必须在 [0, 1]")
        if e.get("placement") not in SOURCE_PLACEMENTS:
            errors.append(f"{eid}：placement 必须是 {sorted(SOURCE_PLACEMENTS)} 之一")
        if not (isinstance(e.get("min_relief", 0), int) and not isinstance(e.get("min_relief", 0), bool) and e.get("min_relief", 0) >= 0):
            errors.append(f"{eid}：min_relief 必须是非负整数")
        for t in e.get("on_tiles", []):
            if t not in lore_ids:
                errors.append(f"{eid}：on_tiles 里的方块 {t} 不存在")
        if e.get("placement") == "ceiling" and not (0 < e.get("min_depth", 3) < e.get("max_depth", 40)):
            errors.append(f"{eid}：min_depth 必须小于 max_depth 且大于 0")
    return errors


def _num(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def stage_errors(eid: str, e: dict) -> list[str]:
    """突破成长（ADR 0022）：境界条目不重复，三项上限逐条变大、段内不回落，每次进入新条目灵机上限跳变；
    没到 stage_cap 的条目要有价钱与投入速度；自行恢复比主动纳灵慢。"""
    errors: list[str] = []
    seen: set = set()
    prev = None
    stages = e.get("stages", [])
    if not stages:
        errors.append(f"{eid}：缺少 stages")
    for s in stages:
        name = f"{eid}：stages {s.get('realm')}/{s.get('sub_rank')}"
        key = (s.get("realm"), s.get("sub_rank"))
        if key in seen:
            errors.append(f"{name} 重复")
        seen.add(key)
        cap = s.get("capacity")
        if not (isinstance(cap, list) and len(cap) == 2 and all(_num(v) and v > 0 for v in cap) and cap[0] <= cap[1]):
            errors.append(f"{name} 的 capacity 必须是 [段首, 段尾] 两个正数且不回落")
            continue
        if not all(_num(s.get(k)) and s[k] > 0 for k in ("vitality_max", "guard_max")):
            errors.append(f"{name} 的 vitality_max、guard_max 必须是正数")
            continue
        if prev and not (cap[0] > prev["capacity"][1] and s["vitality_max"] > prev["vitality_max"] and s["guard_max"] > prev["guard_max"]):
            errors.append(f"{name} 三项上限都必须高于上一条（突破要跳变增长）")
        prev = s
        if "cost_per_percent" in s or "convert_per_s" in s:
            c = s.get("cost_per_percent")
            if not (isinstance(c, list) and len(c) == 2 and all(_num(v) and v > 0 for v in c)) or not (_num(s.get("convert_per_s")) and s["convert_per_s"] > 0):
                errors.append(f"{name} 的 cost_per_percent 与 convert_per_s 要么都写成正数，要么都不写")
    r = e.get("recover", {})
    idle, absorb = r.get("idle_full_s"), r.get("absorb_full_s")
    if not (_num(idle) and _num(absorb) and 0 < absorb < idle):
        errors.append(f"{eid}：recover 需要 0 < absorb_full_s < idle_full_s（主动纳灵要更快）")
    if not (_num(r.get("vein_bonus")) and r["vein_bonus"] >= 0):
        errors.append(f"{eid}：recover.vein_bonus 必须是非负数")
    return errors


def check_b1(manifest: dict, draft: Path, ids: dict, lore_ids: set) -> list[str]:
    """B1 飞行与采集：凝聚花费不低于炼回上限、采集预设合法、灵气浓度不低于最低浓度、常速在最低浓度下净零。"""
    errors: list[str] = []
    tables = manifest.get("tables", {})
    for eid, e in ids.items():
        if "refine_cap" in e and (not _num(e["refine_cap"]) or e["refine_cap"] < 0):
            errors.append(f"{eid}：refine_cap 必须是非负数")
        if "condense" in e:
            c = e["condense"]
            if not isinstance(c, dict) or not _num(c.get("cost")) or c["cost"] <= 0 or not _num(c.get("seconds")) or c["seconds"] <= 0:
                errors.append(f"{eid}：condense 需要正数 cost 与 seconds")
            elif not _num(e.get("refine_cap")) or e["refine_cap"] > c["cost"]:
                errors.append(f"{eid}：可凝聚的物品必须写 refine_cap，且不超过 condense.cost（防复制）")
    if "gather_presets" in tables:
        tiers: set[str] = set()
        for e in load(draft / tables["gather_presets"]).get("entries", []):
            eid = e.get("id", "")
            if e.get("mode") not in ("gather", "destroy"):
                errors.append(f"{eid}：mode 必须是 gather 或 destroy")
            tier = e.get("tier")
            if tier in tiers:
                errors.append(f"{eid}：档位 {tier} 已有预设")
            tiers.add(tier)
            for k in ("refine", "discard"):
                for ref in e.get(k, []):
                    if not (isinstance(ref, str) and (ref in ids or ref.startswith("category:") and ref[9:] in ITEM_CATEGORIES)):
                        errors.append(f"{eid}：{k} 中的 {ref} 不是已知物品或类别")
    lowest = None
    if "aura" in tables:
        for e in load(draft / tables["aura"]).get("entries", []):
            eid = e.get("id", "")
            b = e.get("base_scale")
            if not _num(b) or b < 1.0:
                errors.append(f"{eid}：base_scale 必须 >= 1（1 为最低浓度）")
            else:
                lowest = b if lowest is None else min(lowest, b)
            for tid in e.get("sources", []):
                if tid not in lore_ids:
                    errors.append(f"{eid}：浓度来源方块 {tid} 不存在")
    if "cultivation" in tables:
        for e in load(draft / tables["cultivation"]).get("entries", []):
            eid = e.get("id", "")
            f = e.get("flight", {})
            for k in ("cruise_speed", "boost_speed", "accel", "boost_accel_mult", "cruise_cost_per_s", "boost_cost_per_s"):
                if not _num(f.get(k)) or f[k] < 0:
                    errors.append(f"{eid}：flight.{k} 必须是非负数")
            errors.extend(stage_errors(eid, e))
            q = e.get("gather_quota", {})
            for k in ("max", "regen_per_s", "sustain_per_s"):
                if not _num(q.get(k)) or q[k] <= 0:
                    errors.append(f"{eid}：gather_quota.{k} 必须是正数")
            base = e.get("absorb", {}).get("base_per_s")
            if lowest is not None and _num(base) and _num(f.get("cruise_cost_per_s")) and f["cruise_cost_per_s"] > base * lowest + 1e-9:
                errors.append(f"{eid}：常速消耗 {f['cruise_cost_per_s']} 高于最低浓度纳灵 {base * lowest}，常速飞行会净亏")
    return errors


def check_b2(manifest: dict, draft: Path, ids: dict, lore_ids: set) -> list[str]:
    """B2 制作与放置（ADR 0014）：配方引用的物品存在、数量为正整数、材料不重复且不含成品、位格合法、用时为正；
    place_tile 方块存在、一种方块只对应一种物品，且该方块化尘的产物（from_tile）正是这种物品（放下再拆得回原物）。"""
    errors: list[str] = []
    tables = manifest.get("tables", {})
    items = {eid: e for eid, e in ids.items() if e.get("category") in ITEM_CATEGORIES}
    # 一种方块只能有一种产物：先逐条查重复声明，报出方块与两个物品，与条目顺序无关（审查 0016 F4）
    from_tile: dict[str, str] = {}
    for eid, e in items.items():
        if "from_tile" not in e:
            continue
        t = e["from_tile"]
        if t in from_tile:
            errors.append(f"{eid}：方块 {t} 已是 {from_tile[t]} 的化尘产物来源，一种方块只能有一种产物")
            continue
        from_tile[t] = eid
    placed: dict[str, str] = {}
    for eid, e in items.items():
        if "place_tile" not in e:
            continue
        t = e["place_tile"]
        if t not in lore_ids:
            errors.append(f"{eid}：place_tile {t} 不存在")
        elif t in placed:
            errors.append(f"{eid}：方块 {t} 已是 {placed[t]} 的放置结果")
        elif from_tile.get(t) != eid:
            errors.append(f"{eid}：放置成 {t}，但该方块化尘的产物是 {from_tile.get(t)}，必须是它自己")
        placed[t] = eid
    if "recipes" not in tables:
        return errors
    codes: set[str] = set()
    for e in load(draft / tables["recipes"]).get("entries", []):
        eid = e.get("id", "")
        code = e.get("code")
        if not isinstance(code, str) or not code or code in codes:
            errors.append(f"{eid}：code 缺失或重复：{code}")
        codes.add(code)
        out = e.get("output", {})
        if out.get("item") not in items:
            errors.append(f"{eid}：成品 {out.get('item')} 不是已知物品")
        elif items[out["item"]].get("retired"):
            errors.append(f"{eid}：成品 {out['item']} 已停产")
        cnt = out.get("count", 1)
        if not isinstance(cnt, int) or cnt < 1 or (out.get("item") in items and cnt > items[out["item"]].get("stack", 1)):
            errors.append(f"{eid}：成品数量必须是正整数且不超过一格堆叠")
        seen: set[str] = set()
        ins = e.get("inputs", [])
        if not ins:
            errors.append(f"{eid}：没有材料")
        for i in ins:
            item = i.get("item")
            if item not in items:
                errors.append(f"{eid}：材料 {item} 不是已知物品")
            if item in seen:
                errors.append(f"{eid}：材料 {item} 重复列出")
            if item == out.get("item"):
                errors.append(f"{eid}：成品不能同时是材料")
            seen.add(item)
            if not isinstance(i.get("count"), int) or i["count"] < 1:
                errors.append(f"{eid}：材料 {item} 数量必须是正整数")
        r = e.get("requires", {}).get("rank")
        if r is None or rank_error(r):
            errors.append(f"{eid}：requires.rank {rank_error(r) if r is not None else '缺失'}")
        if not _num(e.get("seconds")) or e["seconds"] <= 0:
            errors.append(f"{eid}：seconds 必须是正数")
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
        special = [k for k in ("equip", "container") if k in e]
        if e.get("places", {}).get("kind") == "world_container":
            special.append("places.world_container")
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
            if pl.get("support", "floor") not in ("floor", "none"):
                errors.append(f"{eid}：places.support 只能是 floor 或 none")
            if pl.get("kind") in ("world_container", "facility"):
                size = pl.get("size", [1, 1])
                if not (isinstance(size, list) and len(size) == 2
                        and all(isinstance(v, int) and not isinstance(v, bool) and 1 <= v <= 8 for v in size)):
                    errors.append(f"{eid}：places.size 必须是两个 1–8 的整数")
            if pl.get("kind") == "world_container":
                err = _slots_error(pl.get("container"))
                if err:
                    errors.append(f"{eid}：places.container {err}")
            elif pl.get("kind") == "facility":
                light = pl.get("light")
                if light is not None and not (isinstance(light, dict) and isinstance(light.get("radius"), (int, float))
                                              and not isinstance(light.get("radius"), bool) and 0 < light["radius"] <= 32):
                    errors.append(f"{eid}：places.light.radius 必须在 (0, 32] 内")
                if "respawn" in pl and not isinstance(pl["respawn"], bool):
                    errors.append(f"{eid}：places.respawn 必须是布尔值")
                if "place_tile" in e:
                    errors.append(f"{eid}：设施物品不能同时有 place_tile")
            else:
                errors.append(f"{eid}：places.kind 只能是 world_container 或 facility")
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
