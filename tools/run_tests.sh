#!/usr/bin/env bash
# 一键跑完全部检查：数据校验（设定数据 + 草稿数据）→ 分层检查 → Python 工具测试 → Godot 测试 → 绕星一圈冒烟测试。
# 用法：tools/run_tests.sh [--filter=关键字]（带 --filter 时跳过冒烟测试）
# 环境变量 GODOT 指定 Godot 可执行文件（默认 godot，需 4.8 或兼容版本）。
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"

if [ ! -f world-data/data/manifest.json ]; then
  echo "world-data 子模块为空：请先执行 git submodule update --init" >&2
  exit 2
fi

echo "== 1/5 数据校验 =="
python3 world-data/tools/validate.py --root world-data
python3 tools/check_draft_data.py
# 界面用字清单要跟得上文案；字体是否画齐由 tests/game/test_game_font.gd 查
python3 tools/font_charset.py

echo "== 2/5 分层依赖检查 =="
python3 tools/check_layers.py

echo "== 3/5 工具测试 =="
python3 -m unittest discover -s tools/tests -t . 2>&1 | tail -n 3

echo "== 4/5 Godot 测试（规则层、模拟层、表现层逻辑） =="
# 首次运行需要导入一次，生成 class_name 全局类缓存。
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
"$GODOT" --headless --path . -s res://tests/run_tests.gd -- "$@"

if [ "$#" -gt 0 ]; then
  exit 0
fi
echo "== 5/5 绕星一圈冒烟测试（无窗口，只测逻辑与 CPU 耗时） =="
# 真实游戏主场景、真实地形，自动加速飞行一整圈；脚本出错、位置跳变或卡住都会失败。
# 脚本有语法错误时 Godot 不会自行退出，所以加超时。
log="$(mktemp)"
if ! timeout 300 "$GODOT" --headless --path . --fixed-fps 60 -- --autopilot --quit >"$log" 2>&1; then
  cat "$log"
  echo "冒烟测试失败" >&2
  exit 1
fi
grep '^AUTOPILOT' "$log"
rm -f "$log"
