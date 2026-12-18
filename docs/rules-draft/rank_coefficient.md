# 规则草案：位格有效系数（rank_coefficient）

- 状态：草案 v1（2026-12-18），实现 `core/rank/rank_coefficient.gd`，黄金用例 `tests/core/golden/rank_coefficient.json`
- 依据：设计总纲 `docs/GAME_DESIGN.md` 第 2 节；Codex 审查 0004 F1、F2。
- 设定标注：**百分比为 `game_only`**。总档一.4 只支持“跨大阶有壁垒、数量不叠加位格”，十一.5 等处只支持“同阶之间有抗衡空间”，不能推出具体数值。
- 与 `world-data/rules/rank_check.md` 的关系：`rank_check` v1 不改，本规则只把它的输出映射成系数。参数稳定后迁入设定仓库。

## 输入与输出

输入同 `rank_check`（`source`、`target`）。输出为 `rank_check` 的输出加 `coefficient`；`invalid` 时没有 `coefficient`。

| `rank_check` 结果 | 系数 |
|---|---:|
| `invalid` | 无 |
| `nullified`（大位格低于目标，或凡俗对超凡） | 0 |
| `mundane`（超凡对凡俗） | 1 |
| `overwhelm`（高至少一个大境界） | 1 |
| `contest`，`sub_rank_delta ≥ 0` | 1 |
| `contest`，`sub_rank_delta = -1` | 0.9 |
| `contest`，`sub_rank_delta = -2` | 0.5 |

高位格没有额外倍率。圆满与后期同一小位格，用 `sub_rank 3` 表示，不单独处理。

## 用法

1. 先判定位格，再取系数，再算数值。斗法、控制、操纵、破坏、炼化共用同一个系数，各自映射到伤害、可控规模、效率等。
2. **只在末端取整一次**（`RankCoefficient.scale()`）：结果为正时至少 1；基础量为 0、系数为 0、被完全吸收时为 0，不保底。
3. 同一力量穿过多层同位格防御只应用一次系数，各层分别扣减。不同位格连续穿透的结算顺序待定。
4. 方块：按可作用的总量或规模缩减，整格阈值另测，不加随机失效（审查 0004 F1）。目前第一版里玩家对所有超凡方块都不低于其小境界（下品灵石脉是蜕凡初期），方块暂不接入系数，等出现同大境界更高小境界的方块时再接。
