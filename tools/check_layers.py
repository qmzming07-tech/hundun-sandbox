#!/usr/bin/env python3
"""分层依赖检查：依赖只能从上往下（game → sim → core → world-data）。

规则：
  1. core/ 中的脚本必须继承 RefCounted 或 Resource（规则层不依赖任何节点）。
  2. core/ 不得引用 res://sim/、res://game/，也不得使用 sim/、game/ 中声明的 class_name。
  3. sim/ 不得引用 res://game/，也不得使用 game/ 中声明的 class_name。
  4. core/ 不得调用场景树相关 API（get_tree、get_node、Engine.get_main_loop 等）。

用法：python3 tools/check_layers.py [--root 项目根目录]
有违规时退出码为 1。
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

LAYERS = ["core", "sim", "game"]  # 从下到上
CORE_ALLOWED_BASES = {"RefCounted", "Resource", "Object"}
CORE_FORBIDDEN_API = re.compile(r"\b(get_tree|get_node|get_parent|add_child|Engine\.get_main_loop|SceneTree)\b|\$[A-Za-z_\"]")

RE_EXTENDS = re.compile(r"^\s*extends\s+([A-Za-z_][A-Za-z0-9_\.]*)", re.M)
RE_CLASS_NAME = re.compile(r"^\s*class_name\s+([A-Za-z_][A-Za-z0-9_]*)", re.M)
RE_RES_PATH = re.compile(r"res://([a-z_]+)/")
RE_STRING = re.compile(r'"(?:[^"\\]|\\.)*"')


def strip_comments(src: str) -> str:
    # 去掉注释（保留字符串中的 res:// 路径用于引用检查）
    out = []
    for line in src.splitlines():
        in_str = False
        for i, ch in enumerate(line):
            if ch == '"':
                in_str = not in_str
            elif ch == "#" and not in_str:
                line = line[:i]
                break
        out.append(line)
    return "\n".join(out)


def check(root: Path) -> list[str]:
    scripts: dict[str, list[Path]] = {layer: sorted((root / layer).rglob("*.gd")) for layer in LAYERS}
    class_layer: dict[str, str] = {}
    for layer, files in scripts.items():
        for f in files:
            m = RE_CLASS_NAME.search(f.read_text(encoding="utf-8"))
            if m:
                class_layer[m.group(1)] = layer

    problems: list[str] = []
    for li, layer in enumerate(LAYERS):
        higher = set(LAYERS[li + 1:])
        for f in scripts[layer]:
            rel = f.relative_to(root)
            code = strip_comments(f.read_text(encoding="utf-8"))
            if layer == "core":
                m = RE_EXTENDS.search(code)
                base = m.group(1) if m else "RefCounted"
                if base not in CORE_ALLOWED_BASES:
                    problems.append(f"{rel}: 规则层脚本继承了 {base}，只允许 {sorted(CORE_ALLOWED_BASES)}")
                for no, line in enumerate(code.splitlines(), 1):
                    if CORE_FORBIDDEN_API.search(line):
                        problems.append(f"{rel}:{no}: 规则层不得使用场景树 API：{line.strip()}")
            for no, line in enumerate(code.splitlines(), 1):
                for m in RE_RES_PATH.finditer(line):
                    if m.group(1) in higher:
                        problems.append(f"{rel}:{no}: {layer}/ 不得引用上层 {m.group(1)}/：{line.strip()}")
                bare = RE_STRING.sub('""', line)
                for name, owner in class_layer.items():
                    if owner in higher and re.search(rf"\b{name}\b", bare):
                        problems.append(f"{rel}:{no}: {layer}/ 不得使用上层 {owner}/ 的类 {name}")
    return problems


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent)
    args = ap.parse_args(argv)
    problems = check(args.root)
    for p in problems:
        print(p)
    print(f"分层检查：{len(problems)} 处违规")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
