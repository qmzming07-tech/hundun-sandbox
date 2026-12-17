#!/usr/bin/env bash
# 一键跑完阶段 0 的全部检查：数据校验 → 分层检查 → Python 工具测试 → Godot 规则测试。
# 用法：tools/run_tests.sh [--filter=关键字]
# 环境变量 GODOT 指定 Godot 可执行文件（默认 godot，需 4.8 或兼容版本）。
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"

if [ ! -f world-data/data/manifest.json ]; then
  echo "world-data 子模块为空：请先执行 git submodule update --init" >&2
  exit 2
fi

echo "== 1/4 数据校验 =="
python3 world-data/tools/validate.py --root world-data

echo "== 2/4 分层依赖检查 =="
python3 tools/check_layers.py

echo "== 3/4 工具测试 =="
python3 -m unittest discover -s tools/tests -t . 2>&1 | tail -n 3

echo "== 4/4 Godot 规则测试 =="
# 首次运行需要导入一次，生成 class_name 全局类缓存。
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
"$GODOT" --headless --path . -s res://tests/run_tests.gd -- "$@"
