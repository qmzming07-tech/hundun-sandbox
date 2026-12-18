# ADR 0009：设计总纲 v1.0 的位格系数、跨大阶不秒杀与“完全挡下”扣费

- 状态：已采纳（2026-12-18，设计总纲落地第 1a 步）
- 背景：作者与 Codex 定下设计总纲 `docs/GAME_DESIGN.md` v1.0。Claude 的对照清单（`docs/audit/2026-12-18-gdd-v1-gap.md`）经 Codex 审查（`review/results/0004.json`），A1–A4 / F1–F4、F22 指出现有斗法与扣费规则和总纲冲突。作者 2026-12-18 确认“超凡打凡俗秒杀”。本 ADR 记录这一步的选择，取代 ADR 0008 决定 4、5 中与之冲突的部分。

## 决定

1. **系数是独立的游戏侧规则**（Codex F1 选 a）。`world-data/rules/rank_check.md` v1 不动；新增 `core/rank/rank_coefficient.gd`（`RankCoefficient`）把判定结果映射成系数：大位格低于目标 0，同大境界低一、两个小境界 0.9、0.5，其余 1。说明 `docs/rules-draft/rank_coefficient.md`，黄金用例 `tests/core/golden/rank_coefficient.json`。百分比标 `game_only`，参数稳定后迁设定仓库。
2. **`CombatRule` 升到 v2。** 超凡对凡俗（`mundane`）仍直接击杀；跨大阶（`overwhelm`）与同阶（`contest`）都是“基础伤害 × 系数”，高位格没有额外倍率，跨大阶不再秒杀。只在末端取整一次（`RankCoefficient.scale()`）：正数保底 1，0 不保底。
3. **被挡下的消耗按整次出手结算**（Codex F4）。新增 `core/power/action_ledger.gd`（`ActionLedger`），由 `Cultivation.actions` 持有：化尘队列、托举、打敌人都按出手序号报告每个目标的结果（生效 / 被挡 / 灵机不足 / 已不存在），出手登记完（seal）且待处理目标都有结果后才结算。所有有效目标都被挡下才扣一次 `blocked_cost`；部分成功只付实际生效的成本；空挥、取消（清空队列）、灵机不足另判，都不扣。结算后从账上移除，不再按固定长度淘汰。`DissolveQueue.blocked_spent`、`TerrainLift.blocked_spent` 去掉，统一记在 `Cultivation.blocked_spent_total`。
4. **措辞**：`AGENTS.md`、`review/REDLINES.md` 第 1 条、`RankCheck` 文件头改为“**大位格**低于目标无效”。设定仓库里的同类措辞（`AGENTS.md` 红线 3、`rules/rank_check.md` 开头）另开设定仓库 PR，只改文字，不改 `rule_version`；合并并打标签后再更新子模块指针（Codex F2）。

## 可见变化

- 主角升到蜕凡中期后打灵化兽：v1 是 1.5 倍，现在是 1 倍。同为初期时（3a 试玩的情形）不变。
- 灵化兽打中期主角：v1 是 0.5 倍（9 → 5），现在是 0.9 倍（9 → 8）。
- 全力一击打在封岩与可化尘方块交界：不再多扣 6 灵机。
- 托举范围里混有封岩：不再扣 `blocked_cost`。

## 暂未做

- 方块接入系数（按可作用总量或规模缩减）：第一版没有比玩家同大境界更高小境界的方块，等出现时再接。
- 多层防御管线（护体、屏障）：随第 2a 步护体一起做（Codex F5）。
- “待扣”预判显示：现在只在结算时扣，界面不显示待扣量。
