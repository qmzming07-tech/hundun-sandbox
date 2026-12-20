# Codex 审查 0021 的答复（B2c1，PR #26）

日期：2026-12-19。结论 `review/results/0021.json`：changes_requested，F1 blocker、F2–F3 major、F4 minor，全部采纳并修复。
回归测试：`tests/sim/test_review_0021.gd`（F1–F4）、`tests/game/test_review_0021_in_game.gd`（F2 写档拒写）。新测试已确认在去掉修复后全部失败。

| 编号 | 处理 | 位置 |
|---|---|---|
| F1 拆岩匣漏查箱子自身的事务（blocker） | 新增 `InventoryTx.covering_container(c)`：任一进行中的事务记下了该容器（作为根或某叠的内容）即为真。`dismantle` 在发物和注销之前，操作者库存或岩匣本身任一被覆盖就返回 `in_transaction`。测试：Codex 复现（只覆盖箱子，回调里取走灯、另一角色拆箱再回滚）现在拒绝，登记、箱内灯、拆箱者库存与行为记录都不变；事务结束后照常拆 | `core/item/inventory_tx.gd`、`sim/build/facility_placer.gd` |
| F2 写档前漏查跨表重叠（major） | 冲突检查提取为 `WorldFacilities.world_error(grid, containers)`（占地每格不能有世界容器、前景必须为空），读档与写档前共用；`main._save_game` 在 `validate()` 之后调用，有冲突拒写。测试：跨接缝归息台的右半格（0 列）与岩匣重叠，单表检查为空、跨表检查报出、读档拒绝；主场景里先存一次，再造重叠后存档被拒，库里仍是上一次的档且可读 | `sim/world/world_facilities.gd`、`sim/save/world_save.gd`、`game/main.gd` |
| F3 读档不查设施格前景（major） | 同一 `world_error` 在地形差分恢复后逐格查前景。承托不查：作者 2026-12-19 定案“失去承托的设施悬浮原地”。测试：灯坐标填进地面拒绝、跨接缝归息台第二格有砖拒绝、下方地面被化掉的悬浮灯照样可读 | `sim/world/world_facilities.gd`、`sim/save/world_save.gd` |
| F4 owner 缺失补空、ID 宽松（minor） | `owner` 必须写出且为字符串（显式空串仍接受）；ID 必须是 `wf_` 加规范正整数（无符号、无前导零，1 到 2147483646，保证下一个序号不溢出）。测试：缺 owner、owner 为 null、`wf_-1`、`wf_0`、`wf_01`、`wf_+3`、`wf_2147483647`、超长、空序号、非字符串 ID 都拒绝，上限序号可读 | `sim/world/world_facilities.gd` |

文档：ADR 0016 第 3、5、8 条更新（含“悬浮原地”定案），HANDOFF 同步。存档版本不变（世界档 v6）。
