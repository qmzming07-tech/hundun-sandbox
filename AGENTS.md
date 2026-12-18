# AGENTS.md：游戏仓库（hundun-sandbox）协作约定

本文件是所有 AI 协作者（Claude Code、GPT-6.3 Astra 等）与人类的唯一约定文件。CLAUDE.md 只指向这里。
设定相关的约定见 `world-data/AGENTS.md`。

## 项目一句话

《混沌七天》平行宇宙中的 2D 横版沙盒修仙游戏。Godot 4.8，Compatibility 渲染器，GDScript。首发只做一阶“蜕凡”，先把框架做扎实。

## 克隆后第一件事

```bash
git submodule update --init      # 拉取设定仓库到 world-data/，否则数据目录是空的
tools/run_tests.sh               # 数据校验 + 分层检查 + 工具测试 + Godot 测试，必须全过
```

需要 Python 3.10+（`pip install jsonschema pillow`）与 Godot 4.8（可执行文件路径用环境变量 `GODOT` 指定）。

## 四层结构（依赖只能从上往下）

| 层 | 目录 | 内容 | 规定 |
|----|------|------|------|
| 表现层 | `game/` | 场景、TileMapLayer 渲染、镜头、粒子、UI、输入 | 只读下层结果，不写规则 |
| 模拟层 | `sim/` | 世界网格、chunk、光照、破坏队列、实体、存档 | 不依赖 game/ |
| 规则层 | `core/` | 位格判定、灵机经济、修行进度等纯规则 | 只继承 RefCounted/Resource，不碰场景树，可单元测试 |
| 数据层 | `world-data/` | 设定仓库子模块：JSON 数据、Schema、规则说明与黄金用例 | 只读；要改去设定仓库改 |

`tools/check_layers.py` 会自动检查前三条。

## 规则怎么写

1. 先看 `world-data/rules/<rule>.md`。没有说明的规则先写说明和黄金用例（在设定仓库），再写实现。
2. 实现放 `core/`，提供与黄金用例同格式的 `resolve_dict()` 入口，并在 `tests/core/` 加黄金用例测试。
3. 任何作用先过 `RankCheck.resolve()`。**大位格**（阶）低于目标时结果是无效，不是打折；同大境界内的小境界差按位格有效系数结算（`RankCoefficient`，`docs/rules-draft/rank_coefficient.md`，百分比为 `game_only`）。

## 测试

- 测试放 `tests/**/test_*.gd`，继承 `TestCase`，方法名以 `test_` 开头。
- 运行：`tools/run_tests.sh`，或只跑 Godot 部分：`godot --headless --path . -s res://tests/run_tests.gd -- --filter=rank`。
- 运行期脚本错误与脚本编译失败都算测试失败。
- `run_tests.sh` 最后一步是绕星一圈冒烟测试：无窗口运行主场景，自动飞完一圈，脚本出错、位置跳变或卡住都算失败。
- 不得为了通过而跳过、删除或放宽测试。

## 代码风格

- GDScript 一律写静态类型；类名 PascalCase，文件名 snake_case，一个文件一个 `class_name`。
- 代码只通过 id 引用数据（如 `tile.lingshi_vein.low`），不硬编码中文名或数值。
- 注释与文档用中文。

## 多模型协作

- **一写一审。** 同一模块同一时间只由一个模型改动。代码由 Claude Code 主写，美术由 Astra 主绘，在对方领域只审不改。
- **审查接口**：见 `review/README.md`。`tools/make_review_packet.py` 生成审查包，审查结论放 `review/results/`，`tools/check_review_result.py` 校验；有 blocker 不合并。
- **美术接口**：见 `art/STYLE.md` 与 ADR 0006。`tools/make_art_requests.py` 生成需求单，`tools/import_art_batch.py` 把交付清单并入登记表 `art/manifest.json`，`tools/check_assets.py` 验收（`--apply` 发布到 `assets/game/`）。
- **分歧写成 ADR**（`docs/adr/`），由项目负责人拍板。重大技术选择也写 ADR，后续会话不再重新讨论。
- **设定只有作者能定。** 新增设定一律标 `game_only` 或 `suggested`。设定红线见 `review/REDLINES.md`。

## 每次会话

只动一个模块；结束前跑 `tools/run_tests.sh`；在提交说明里写清做了什么、没做什么。

## 更新设定数据

```bash
cd world-data && git fetch --tags && git checkout data-vX.Y.Z && cd ..
tools/run_tests.sh               # 全过才提交子模块指针
git add world-data && git commit -m "world-data 升级到 data-vX.Y.Z"
```
