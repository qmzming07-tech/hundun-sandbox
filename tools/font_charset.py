#!/usr/bin/env python3
"""统计界面用字，维护自制字体的用字清单（docs/art/astra-batch-04.md 任务 N）。

来源：
- game/、sim/、core/ 下 GDScript 的字符串字面量（跳过注释、game/debug/ 与 print / push_error / assert 等只进日志的行）；
- draft-data/*.json 的字符串值（跳过 note 等说明字段）；
- 两份本地化表 draft-data/locale、world-data/data/locale。
统计偏多不偏少：只在坏档时才出现的报错文字也算在内。

清单的字序就是字形图里的格子顺序，所以 --update 只在末尾追加新字，不重排、不删除。

用法：
    python3 tools/font_charset.py            # 报告字数与清单缺的字；有缺字时退出码 1
    python3 tools/font_charset.py --update   # 把缺的字追加到 art/fonts/charset-*.txt
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FONTS = ROOT / "art" / "fonts"
PER_LINE = 32
HAN = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff]")
LOG_ONLY = re.compile(r"\b(push_error|push_warning|assert|print|printerr|prints)\s*\(")
SKIP_KEYS = {"note", "notes", "comment", "description"}
ASCII = "".join(chr(c) for c in range(0x21, 0x7F))
## 清单里固定要有的符号（现有界面用到的，加上常用中文标点）
SYMBOLS = "，。、；：？！（）《》“”‘’【】…—–·×÷±％＋−→←↑↓‹›◆✗"


def gd_strings(src: str) -> list[str]:
    """GDScript 源码里的字符串字面量；跳过注释与只写日志的行。"""
    out: list[str] = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if c == "#":
            end = src.find("\n", i)
            i = n if end < 0 else end
        elif c in "\"'":
            quote = c * 3 if src.startswith(c * 3, i) else c
            start = i + len(quote)
            j = start
            while j < n and not src.startswith(quote, j):
                j += 2 if src[j] == "\\" else 1
            before = src[src.rfind("\n", 0, i) + 1:i]
            if not LOG_ONLY.search(before):
                out.append(src[start:j])
            i = j + len(quote)
        else:
            i += 1
    return out


def json_strings(node) -> list[str]:
    if isinstance(node, dict):
        return [s for k, v in node.items() if k not in SKIP_KEYS for s in json_strings(v)]
    if isinstance(node, list):
        return [s for v in node for s in json_strings(v)]
    return [node] if isinstance(node, str) else []


def han_of(texts: list[str]) -> set[str]:
    return set(HAN.findall("".join(texts)))


def collect(root: Path = ROOT) -> dict[str, set[str]]:
    """来源名 → 汉字集合。"""
    out: dict[str, set[str]] = {}
    for layer in ("game", "sim", "core"):
        texts: list[str] = []
        for p in sorted((root / layer).rglob("*.gd")):
            if (root / "game" / "debug") not in p.parents:
                texts += gd_strings(p.read_text(encoding="utf-8"))
        out[layer] = han_of(texts)
    data = sorted((root / "draft-data").glob("*.json"))
    data += [root / "draft-data" / "locale" / "zh_CN.json", root / "world-data" / "data" / "locale" / "zh_CN.json"]
    out["data"] = han_of([s for p in data for s in json_strings(json.loads(p.read_text(encoding="utf-8")))])
    return out


def read_list(path: Path) -> str:
    return "".join(path.read_text(encoding="utf-8").split()) if path.exists() else ""


def merged(old: str, wanted: list[str]) -> str:
    """保持旧顺序，缺的字追加在末尾。"""
    return old + "".join(dict.fromkeys(c for c in wanted if c not in old))


def write_list(path: Path, chars: str) -> None:
    rows = [chars[i:i + PER_LINE] for i in range(0, len(chars), PER_LINE)]
    path.write_text("\n".join(rows) + "\n", encoding="utf-8")


def wanted_lists(root: Path = ROOT) -> dict[str, list[str]]:
    """每份清单应有的字，按首次生成时的顺序：ASCII、符号、汉字（正文先排界面层与数据里的字，再排规则层与模拟层）。"""
    fonts = root / "art" / "fonts"
    base = list(ASCII + SYMBOLS)
    src = collect(root)
    title = read_list(fonts / "title-strings.txt")
    sample = read_list(fonts / "sample-strings.txt")
    first = src["game"] | src["data"] | han_of([title, sample])
    rest = (src["sim"] | src["core"]) - first
    return {
        "charset-title.txt": base + list(dict.fromkeys(HAN.findall(title))),
        "charset-ui.txt": base + sorted(first) + sorted(rest),
        "charset-sample.txt": list(dict.fromkeys(HAN.findall(sample))),
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--update", action="store_true", help="把缺的字追加到清单末尾")
    args = ap.parse_args()
    for name, chars in collect().items():
        print(f"{name}: {len(chars)} 个汉字")
    missing_any = False
    for name, wanted in wanted_lists().items():
        path = FONTS / name
        old = read_list(path)
        new = merged(old, wanted)
        added = new[len(old):]
        if added and args.update:
            write_list(path, new)
        elif added:
            missing_any = True
        shown = new if args.update else old
        print(f"{name}: 共 {len(shown)} 字，其中汉字 {len(HAN.findall(shown))}"
              + (f"；{'已追加' if args.update else '缺'} {len(added)}：{added[:60]}" if added else ""))
    return 1 if missing_any else 0


if __name__ == "__main__":
    sys.exit(main())
