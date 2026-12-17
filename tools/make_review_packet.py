#!/usr/bin/env python3
"""生成审查包：把一次改动的完整上下文写进一个 Markdown 文件，交给审查者（如 GPT-6.3 Astra）。

用法：
    python3 tools/make_review_packet.py --base main --goal "实现位格判定"
    python3 tools/make_review_packet.py --base HEAD~3 --head HEAD --goal "..." --tests-log out.txt
    python3 tools/make_review_packet.py --base main --goal "..." --skip-tests

输出 review/packets/<编号>.md，编号自动递增，也可用 --id 指定。
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORLD = ROOT / "world-data"
sys.path.insert(0, str(WORLD / "tools"))

ID_RE = re.compile(r"\b(?:tile|item|realm|term|recipe|creature|path|element|map|tribulation)\.[a-z0-9_]+(?:\.[a-z0-9_]+)*")
MAX_SECTION_CHARS = 2500


def git(*args: str, cwd: Path = ROOT) -> str:
    res = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True)
    if res.returncode != 0:
        raise SystemExit(f"git {' '.join(args)} 失败：{res.stderr.strip()}")
    return res.stdout


def next_id(packets: Path) -> str:
    nums = [int(p.stem) for p in packets.glob("[0-9][0-9][0-9][0-9].md")]
    return f"{(max(nums) + 1) if nums else 1:04d}"


def submodule_diff(base: str, head: str) -> str:
    """若 world-data 子模块指针变化，返回子模块内的 diff。"""
    def pointer(rev: str) -> str | None:
        out = subprocess.run(["git", "ls-tree", rev, "world-data"], cwd=ROOT, capture_output=True, text=True).stdout
        parts = out.split()
        return parts[2] if len(parts) >= 3 else None

    old, new = pointer(base), pointer(head)
    if not old or not new or old == new:
        return ""
    return git("diff", f"{old}..{new}", "--", "data", "rules", cwd=WORLD)


def touched_entries(diff_text: str) -> str:
    try:
        from lorelib import find_entry, section_text  # type: ignore
    except ImportError:
        return "_world-data 子模块不可用，未能列出设定条目。_\n"
    changed = [l for l in diff_text.splitlines() if l.startswith(("+", "-")) and not l.startswith(("+++", "---"))]
    ids = sorted(set(ID_RE.findall("\n".join(changed))))
    if not ids:
        return "_本次改动未涉及 world-data 条目。_\n"
    out: list[str] = []
    seen_refs: set[str] = set()
    for eid in ids:
        e = find_entry(WORLD, eid)
        if e is None:
            out.append(f"### {eid}\n\n_world-data 中找不到该 id（可能是新增未发布或拼写错误）。_\n")
            continue
        out.append(f"### {eid}（{e.file}）\n\n```json\n{json.dumps(e.data, ensure_ascii=False, indent=2)}\n```\n")
        ref = e.data.get("canon_ref")
        if ref and ref not in seen_refs:
            seen_refs.add(ref)
            text = section_text(WORLD, ref)
            if len(text) > MAX_SECTION_CHARS:
                text = text[:MAX_SECTION_CHARS] + "\n……（已截断，全文见 world-data/lore/zongdang.md）"
            out.append(f"**总档 {ref} 原文：**\n\n{text}\n")
    return "\n".join(out)


def run_tests() -> str:
    res = subprocess.run(["bash", "tools/run_tests.sh"], cwd=ROOT, capture_output=True, text=True)
    status = "通过" if res.returncode == 0 else f"失败（退出码 {res.returncode}）"
    log = (res.stdout + res.stderr).strip()
    return f"结果：**{status}**\n\n```text\n{log[-6000:]}\n```\n"


def read(rel: str) -> str:
    p = ROOT / rel
    return p.read_text(encoding="utf-8").strip() if p.exists() else f"_缺少 {rel}_"


def build(base: str, head: str, goal: str, packet_id: str, tests: str) -> str:
    stat = git("diff", "--stat", f"{base}..{head}")
    diff = git("diff", f"{base}..{head}", "--", ".", ":(exclude)assets/source", ":(exclude)assets/game")
    sub = submodule_diff(base, head)
    commits = git("log", "--oneline", f"{base}..{head}") or "（无提交，可能是工作区改动）"
    schema = read("review/result.schema.json")
    example = {
        "packet": packet_id, "reviewer": "gpt-6.3-astra", "verdict": "changes_requested",
        "summary": "一句话总结",
        "findings": [{"id": "F1", "severity": "blocker", "category": "canon", "file": "core/rank/rank_check.gd",
                      "line": 42, "issue": "低位格化尘对高位格方块仍按比例扣血，违反禁止越阶",
                      "suggestion": "位格低于目标时直接返回 NULLIFIED", "redline": 1}],
    }
    parts = [
        f"# 审查包 {packet_id}",
        "",
        "你是本项目的审查者，只审不改。请对照下面的约定、清单与设定红线审查本次改动，"
        "最后**只输出一段符合格式的 JSON**（见末尾）。没有问题也要输出 verdict 为 approve、findings 为空数组的 JSON。",
        "",
        "## 1. 改动目标", "", goal.strip(), "",
        f"范围：`{base}..{head}`", "", "```text", commits.strip(), "```", "",
        "## 2. 改动统计", "", "```text", stat.strip() or "（无改动）", "```", "",
        "## 3. 完整 diff", "", "```diff", diff.strip() or "（无改动）", "```", "",
    ]
    if sub:
        parts += ["### world-data 子模块内的改动", "", "```diff", sub.strip(), "```", ""]
    parts += [
        "## 4. 涉及的设定条目与总档原文", "", touched_entries(diff + "\n" + sub), "",
        "## 5. 项目约定（AGENTS.md）", "", read("AGENTS.md"), "",
        "## 6. 审查清单", "", read("review/CHECKLIST.md"), "",
        "## 7. 设定红线", "", read("review/REDLINES.md"), "",
        "## 8. 测试结果", "", tests, "",
        "## 9. 输出格式", "",
        "保存为 `review/results/%s.json`。severity：blocker 必须修复才能合并；major 应当修复；minor 可选。"
        "违反设定红线时填写 redline 编号，且 severity 一律为 blocker。" % packet_id, "",
        "示例：", "", "```json", json.dumps(example, ensure_ascii=False, indent=2), "```", "",
        "JSON Schema：", "", "```json", schema, "```", "",
    ]
    return "\n".join(parts)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="生成审查包")
    ap.add_argument("--base", required=True, help="对比基准，如 main 或某个提交")
    ap.add_argument("--head", default="HEAD")
    ap.add_argument("--goal", required=True, help="本次改动的目标（一两句话）")
    ap.add_argument("--id", help="审查包编号，默认自动递增")
    group = ap.add_mutually_exclusive_group()
    group.add_argument("--tests-log", type=Path, help="使用已有的测试输出，不重新运行")
    group.add_argument("--skip-tests", action="store_true", help="不附测试结果")
    ap.add_argument("--out-dir", type=Path, default=ROOT / "review" / "packets")
    args = ap.parse_args(argv)

    args.out_dir.mkdir(parents=True, exist_ok=True)
    packet_id = args.id or next_id(args.out_dir)
    if args.skip_tests:
        tests = "_本次未附测试结果（--skip-tests）。审查者应将此视为风险。_"
    elif args.tests_log:
        tests = "```text\n" + args.tests_log.read_text(encoding="utf-8")[-6000:] + "\n```"
    else:
        tests = run_tests()
    out = args.out_dir / f"{packet_id}.md"
    out.write_text(build(args.base, args.head, args.goal, packet_id, tests), encoding="utf-8")
    print(f"已生成 {out.relative_to(ROOT) if out.is_relative_to(ROOT) else out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
