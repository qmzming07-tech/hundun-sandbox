# Codex 复审 0046 的答复（PR #51）

日期：2026-12-22。结论 `review/results/0046.json`（在 PR #50）：3 条 major、1 条 minor，全部采纳。复审包 0047，结论放 `review/results/0047.json`，复审通过前不合并。

## 选了哪种设计，为什么

**一条规则：有任何库存事务在进行时，凡是会动到库存以外状态的入口都什么也不做。** 判断只有一个 `InventoryTx.busy()`（有没有进行中的事务），取代了前几轮的三样东西：判断覆盖哪一部分的 `covering`、`covering_container`，以及等事务结束再入包的 `after_all`。三者都已删除。

前三轮反复出错，是因为允许世界在事务中途结算，再逐个补救：

- 0021、0041 错在“覆盖了哪一部分”判断不全。现在不判断哪一部分。
- 0044、0046 F1 / F2 错在产物已产生、还没有着落的中间状态。现在事务中不化尘、不出手，来源原样留着，这个状态不存在，也就没有它与存档、读档、换世界、重伤的先后问题。

可以这样做，是因为事务是同步的，只在一次函数调用里存在，下一步模拟时必然已经结束。所以拒绝不会让玩家等待，也不会漏掉操作。游戏代码的事务回调里只有库存操作和各自的登记，没有调用这些入口的。

## 逐条处理

| 编号 | 级别 | 处理 |
|---|---|---|
| F1 | major | `_save_game` 在事务中拒绝并返回 false，不动队列和托举。不再有待交付的产物，`after_all` 回调也不存在了。 |
| F2 | major | `_enter`、`_load_character_only`、`_new_world`、`knockout` 在事务中拒绝。 |
| F3 | major | 新增 `WorldGrid.open_cell_near`：从身体中心找最近的空格（自己是空格就用自己，否则向外找 64 格，只看已加载的 chunk）。击杀掉落与重伤遗落共用。附近没有空格时，击杀掉落进待领取，重伤不遗落、灵石留在包里。 |
| F4 | minor | `Inventory.stash` 返回记不下的个数。`receive_item` 返回 `bag / landed / pending / left` 四项，之和恒等于总数。化尘在没有任何去处时保留原块；击杀的 `left` 写进 `Hit.discarded` 并提示玩家已消散。 |

F4 说明：`left` 大于 0 需要同时满足包满、没有落点、待领取单种已到 2^30。游戏里世界掉落始终接通，所以只有附近 64 格都没有空格时才会用到待领取。没有为这个极值增加新的存档字段。

## 使用守卫的入口

| 入口 | 事务进行中 |
|---|---|
| `WorldSession.step`（制作完成、待领取收回、拾取、敌人） | 整步不推进 |
| `DissolveQueue.strike` / 处理队列 / `process_due` / `flush` | 不出手；已排队的格子留在队列，事务结束后处理 |
| `CreatureField.strike`、`WorldSession.knockout`、`WorldDrops.leave_stones` / `pickup` | 不结算 |
| `Cultivation.refine_step` / `condense_step` | 原地等待 |
| `InventoryOps` 全部操作、`CraftRule.fetch_from_bags`、`Builder.commit`、`FacilityPlacer` 放置与拆除、`harvest` | 拒绝，原因码不变 |
| `main` 存档、读档、读角色、新建世界 | 拒绝并提示 |

纯库存操作（`Inventory.exchange`、`CraftRule.commit` / `check`、`claim_pending`、`receive_item`）仍可嵌套，随外层一起提交或退回。

## 行为变化

守卫不区分是谁的事务。`test_review_0016.gd` 原有一例断言“别人的事务不影响放置”，现在改为“拒绝且什么都不动，事务结束后照常放下”。这是有意收紧，不是放宽：分辨是谁、是哪一部分，正是前几轮漏判的来源。

存档格式与版本不变。

## 回归测试

新增或改写的 11 例，在上一版实现（e2a887d，只补上测试需要的空接口）上全部失败，现在全部通过。

- `tests/sim/test_review_0044.gd`：化尘（收敛与全力，新出手与已排队）和击杀（世界顶端、正常位置、底端之外）各覆盖 96 种组合，核对事务内什么都不变、事务后恰好一份；待领取上限前后。
- `tests/sim/test_review_0046.gd`：种子 20261217 的真实地形，底部封岩（含接缝两侧）、顶部被封、合堆、没有空格、越底重伤，每种都存读一次再拾取。
- `tests/game/test_review_0046_in_game.gd`：主场景里在事务中存档、读档、换世界，提交与回滚都核对总量。
