#!/usr/bin/env python3
"""校验审查结论（review/results/<编号>.json），并按严重级别决定能否合并。

退出码：0 可以合并；1 存在 blocker，不得合并；2 文件格式不合格，退回审查者。

用法：python3 tools/check_review_result.py review/results/0001.json
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from pathlib import Path

from jsonschema import Draft202012Validator

ROOT = Path(__file__).resolve().parent.parent
SCHEMA = ROOT / "review" / "result.schema.json"

EXIT_OK, EXIT_BLOCKED, EXIT_INVALID = 0, 1, 2


def check(path: Path, schema_path: Path = SCHEMA) -> tuple[int, list[str]]:
    msgs: list[str] = []
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return EXIT_INVALID, [f"找不到文件：{path}"]
    except json.JSONDecodeError as e:
        return EXIT_INVALID, [f"不是合法 JSON：第 {e.lineno} 行 {e.msg}"]

    schema = json.loads(schema_path.read_text(encoding="utf-8"))
    errors = sorted(Draft202012Validator(schema).iter_errors(doc), key=lambda e: list(e.absolute_path))
    if errors:
        for e in errors:
            msgs.append(f"格式错误 /{'/'.join(map(str, e.absolute_path))}：{e.message}")
        return EXIT_INVALID, msgs

    if path.stem != doc["packet"]:
        msgs.append(f"格式错误：文件名 {path.name} 与 packet={doc['packet']} 不一致")
        return EXIT_INVALID, msgs
    ids = [f["id"] for f in doc["findings"]]
    dup = [i for i, n in Counter(ids).items() if n > 1]
    if dup:
        return EXIT_INVALID, [f"格式错误：finding id 重复：{', '.join(dup)}"]
    for f in doc["findings"]:
        if "redline" in f and f["severity"] != "blocker":
            return EXIT_INVALID, [f"格式错误：{f['id']} 违反设定红线，severity 必须为 blocker"]
    if doc["verdict"] == "approve" and any(f["severity"] == "blocker" for f in doc["findings"]):
        return EXIT_INVALID, ["格式错误：verdict 为 approve 却含有 blocker"]

    counts = Counter(f["severity"] for f in doc["findings"])
    msgs.append(f"审查包 {doc['packet']}，审查者 {doc['reviewer']}，结论 {doc['verdict']}；"
                f"blocker {counts['blocker']}、major {counts['major']}、minor {counts['minor']}")
    for f in sorted(doc["findings"], key=lambda f: ["blocker", "major", "minor"].index(f["severity"])):
        where = f.get("file", "")
        if "line" in f:
            where += f":{f['line']}"
        msgs.append(f"  [{f['severity']}/{f['category']}] {f['id']} {where} {f['issue']}")
    if counts["blocker"]:
        msgs.append("存在 blocker：不得合并。逐条修改，或在 PR 中写明不改的理由，由项目负责人裁决。")
        return EXIT_BLOCKED, msgs
    return EXIT_OK, msgs


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("result", type=Path)
    args = ap.parse_args(argv)
    code, msgs = check(args.result)
    for m in msgs:
        print(m)
    return code


if __name__ == "__main__":
    sys.exit(main())
