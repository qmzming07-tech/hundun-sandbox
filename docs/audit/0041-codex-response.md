# Codex 交叉审核的答复：0041（正式背包）与 9005（四种生灵）

> 后续：本页的修法已被 `0046-response.md` 的统一守卫取代，保留作记录。

日期：2026-12-22。报告在 PR #50：`review/results/0041-codex.json`（1 条 blocker）、`review/results/9005-codex.json`（1 条 minor）、`review/results/0042-codex.json`（通过，0 条，无需改动）。两条都采纳并修复，复审包 0044，结论放 `review/results/0044.json`，复审通过前不合并。

| 编号 | 级别 | 处理 |
|---|---|---|
| 0041 F1 | blocker | 已修复，没有只在穿脱两处补检查。根源是 `InventoryTx.covering(inv)` 只认随身包和待领取，外层事务只记下装备位或储物袋内时会漏判。现在外层记下角色库存的**任何一部分**（随身包、任一装备位、任一叠的自带空间、待领取）都算覆盖，所有用它把关的入口一起生效。 |
| 9005 F1 | minor | 已修复。`_spawn_vein_cave` 按实际脚底中心 `x + 0.5` 判断安全带。另两个生成入口（地表成群、正式遭遇）本来就按中心判断。 |

## 同类入口排查

判断标准：在库存各部分之间搬物品，或同时改库存与事务以外的状态（灵机、作业、世界）。

| 入口 | 原来的情况 | 处理 |
|---|---|---|
| `InventoryOps` 移动、穿、卸、服药、整理、全部取回 | 只记下装备位或袋内时漏判 | 随 `covering` 修复，返回 `ERR_IN_TX` |
| `CraftRule.fetch_from_bags` 一键取料 | 没有检查。外层只记下袋内时复制，只记下随身包时丢失 | 拒绝，新原因码 `in_transaction` |
| `Cultivation.refine_step` / `condense_step` | 没有检查。灵石退回而灵机留下；凝聚相反 | 原地等待，不推进、不改库存 |
| `Cultivation.receive_item`（化尘、击杀产物） | 没有检查。方块或敌人已经没了，入包被退回就丢 | 整份落地，不入包；落不了地时等事务结束后再入包（复审 0044 补，见 `0044-response.md`） |
| `WorldSession._step_crafts` 制作完成 | 没有检查。成品退回，作业已清、行为已记 | 作业停在原处，事务结束后再完成 |
| 放置、拆除、建造、产地收取、拾取、死亡结算 | 已用 `covering` 把关 | 检查范围随之变宽，代码不动 |
| `CraftRule.commit`、`Inventory.exchange`、`claim_pending` | 只动随身包（与待领取），事务内嵌套可完整退回 | 不改 |
| `Inventory.move` / `equip_from` / `unequip`、`Cultivation.take_pill` | core 底层步骤，按约定由调用方把涉及的空间都传进事务；游戏代码只经 `InventoryOps` 调用 | 不改 |
| 读档 | 先读进临时对象，再整体换入；没有在事务里读档的调用 | 不改 |

目前游戏里没有代码会在外层事务的回调里调用这些入口，所以正常游玩碰不到这个问题，也不涉及已有存档。存档格式与版本不变。

## 回归测试

都先在未修复的代码上确认失败，再修复。

- `tests/sim/test_review_0041.gd`（8 例）：腰带、法衣、储物袋三种装备位的穿与卸，岩匣直接穿戴，取料，炼化与凝聚，产物落地，制作作业，`covering` 的范围。穿脱两例核对物品、位置与护体、体魄上限。
- `tests/sim/test_review_9004.gd::test_9005_vein_cave_respects_half_cell_safe_edge`：出生点 250.5（Codex 的例子，修复前同样在 154.5 生成）、整数出生点、跨世界接缝两侧。
