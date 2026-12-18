# 规则草案：力量作用于方块（化尘、力场托举）

- 状态：草案 v2（2026-12-18；v2 加了被挡下的出手消耗 `blocked_cost`，见 ADR 0008），实现 `core/power/power_rule.gd`，黄金用例 `tests/core/golden/power_action.json`
- 迁移：出力参数经试玩定下后，连同本说明与黄金用例迁到设定仓库 `rules/`，届时需要发新的 data 标签（见 ADR 0007 第 4 条）。

## 输入

| 字段 | 含义 |
|------|------|
| actor | 出手者位格 `{rank, sub_rank}` |
| target | 方块位格 |
| tier | 出力档位：`restrained`（收敛）或 `full`（全力） |
| action | `dissolve`（化尘，默认）或 `lift`（力场托举） |

## 判定顺序

1. 先按 `rules/rank_check.md` 判定位格。结果为 `invalid` 或 `nullified` 时作用无效，不按格消耗，档位不改变这一结果。
   `nullified` 且出手者不是凡人时，这一次出手照样消耗该档位的 `blocked_cost`，**每次出手只扣一次**，不按格扣。v3（规格书 v0.9 第 2 章）：`blocked_cost` = 该动作一次最低出手成本，即 `supra_cost`（收敛 1、全力 3，原为 6），与这次出手已付的基础费取高（只补差额）。收敛档逐格化尘时每格就是一次出手。
2. 档位或动作不认识：`invalid`，原因码 `bad_tier` / `bad_action`（位格值本身不合法时优先报位格的原因码）。
3. 目标是凡俗材质：生效，消耗 0。依据：用户 2026-12-17 确认“蜕凡挖凡俗零消耗”；总档“蜕凡初期即可一击削平数千米山峦”。
4. 目标是超凡材质且判定生效（`overwhelm` 或 `contest`）：生效，每格消耗该档位的 `supra_cost`（暂定收敛 1、全力 3）。

## 输出

`{"outcome": 位格判定结果, "effective": 是否生效, "cost": 每格灵机消耗, "blocked_cost": 被挡下时这一次出手的消耗}`；`contest` 另带 `sub_rank_delta`，`invalid` 另带 `reason`。

## 待定

- ~~无效的出手是否也消耗灵机~~：已定（v2），每次出手扣一次 `blocked_cost`。
- 同阶（`contest`）按小境界差结算的数值层：阶段 3。
