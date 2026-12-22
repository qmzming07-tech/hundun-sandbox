#!/usr/bin/env python3
"""从 world-data 生成素材需求单：列出还没有正式素材的条目，附设定原文、位格与尺寸要求。

用法：python3 tools/make_art_requests.py [--prefix tile]
输出 art/requests/<id>.md；已有素材（assets/source 或 assets/game 中存在同名 png）的条目跳过。
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from artlib import ROOT, WORLD, allowed_sizes, world_entries  # noqa: E402

SIZE_TEXT = {
    "tile": "64×96 拼接图集（16 种四邻掩码 + 8 张内部变体，布局见 art/STYLE.md v1）；另交 64×64 背景墙图集 <id>@wall.png（如适用）",
    "icon": "16×16 或 32×32",
    "creature": "宽高均为 16 的倍数",
}
RANK_TEXT = {
    0: "凡俗材质：朴素、低对比，不得使用超凡色",
    1: "一阶（蜕凡）材质：可带微弱灵光，与凡俗明显区分但不张扬",
    2: "二阶（凝真）材质：要有明显纹路或异质感，一眼看出蜕凡打不动",
    3: "三阶（至人）材质：意象强烈，带有规则层面的异样感",
}


def build(entry: dict) -> str:
    from lorelib import section_text  # type: ignore
    eid = entry["id"]
    rank = entry.get("rank", {}).get("rank") if isinstance(entry.get("rank"), dict) else None
    zh = json.loads((WORLD / "data/locale/zh_CN.json").read_text(encoding="utf-8"))["strings"]
    lines = [
        f"# 素材需求：{eid}",
        "",
        f"- 名称：{zh.get(entry.get('name_key', ''), '（缺本地化）')}",
        f"- 文件名：`{eid}.png`，放入 `assets/source/`",
        f"- 尺寸：{SIZE_TEXT.get(allowed_sizes(eid) or '', '未定义，先与 Claude 确认')}",
        "- 调色板：只用 `art/palette.json` 的 32 色，透明只能全透明",
    ]
    if isinstance(entry.get("rank"), dict):
        r = entry["rank"]
        lines.append(f"- 位格：{r['rank']} 阶 {r['sub_rank']}（{RANK_TEXT.get(r['rank'], '高阶')}）")
    for key, label in [("layer", "所在地层"), ("light_emit", "自发光等级"), ("canon", "设定来源标注"), ("note", "备注")]:
        if key in entry:
            lines.append(f"- {label}：{entry[key]}")
    ref = entry.get("canon_ref")
    if ref:
        text = section_text(WORLD, ref)[:1500]
        lines += ["", f"## 相关设定原文（总档 {ref}）", "", text]
    lines += ["", "## 参考风格", "", "见 `art/STYLE.md`。位格越高，意象越强。", ""]
    return "\n".join(lines)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--prefix", default="tile", help="只为该前缀的条目生成需求单")
    ap.add_argument("--out", type=Path, default=ROOT / "art" / "requests")
    args = ap.parse_args(argv)
    args.out.mkdir(parents=True, exist_ok=True)
    have = {p.stem for d in ("assets/source", "assets/game") for p in (ROOT / d).glob("*.png")}
    made = 0
    for eid, entry in sorted(world_entries(draft=None).items()):
        if not eid.startswith(args.prefix + ".") or eid in have:
            continue
        (args.out / f"{eid}.md").write_text(build(entry), encoding="utf-8")
        made += 1
    print(f"生成 {made} 份需求单到 {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
