# Codex 审查 0016 的答复（B2a，PR #24）

日期：2026-12-19。结论 `review/results/0016.json`：changes_requested，F1–F2 major、F3–F5 minor，全部采纳并修复。回归测试：
`tests/core/test_review_0016.gd`、`tests/sim/test_review_0016.gd`、`tests/game/test_review_0016_in_game.gd`、
`tools/tests/test_tools.py::test_duplicate_from_tile_reported_in_either_order`。F1、F2 的回归测试已确认在去掉修复后失败。

| 编号 | 处理 | 位置 |
|---|---|---|
| F2 物品复制（major） | 地形与行为记录不在库存事务里，外层事务取消会留下方块。`InventoryTx.covering(inv)` 判断是否有进行中的事务覆盖该角色的随身包或待领取；`place_item` 在任何写入之前检查，被包裹时返回新原因码 `in_transaction`，世界、库存、行为记录都不动。跨库存与地形的原子提交留给 B2b 的多格建造统一设计。测试：Codex 复现（外层取消后总量不变）、首格成功次格失败后取消、跨接缝同一格、别的角色的事务不受影响 | `core/item/inventory_tx.gd`、`sim/session/world_session.gd` |
| F1 制作误触（major） | 面板开着仍可移动跳跃，所以输入归属定为“按钮只接受鼠标”：配方、取料、取消按钮都设 `FOCUS_NONE`，点过也不留键盘焦点，空格（跳跃 / ui_accept）不会再触发。测试：按钮全部不取焦点；点击做完一件后按下并松开空格，只产生一次请求、材料不多耗 | `game/ui/craft_panel.gd` |
| F3 实例叠口径（minor） | 新增 `ItemContainer.consumable_count` / `Inventory.consumable_count`，与 `remove` 同一口径只数普通叠。缺料、袋中可取、取料与放置判定全部改用它。测试：随身实例叠＋袋中普通叠（Codex 复现）、袋中只有实例叠、混放部分可取、随身满时取料整批退回、放置判定与扣除一致 | `core/item/item_container.gd`、`core/item/inventory.gd`、`core/craft/craft_rule.gd`、`sim/session/world_session.gd` |
| F4 重复 from_tile（minor） | 运行时与离线检查都先逐条查重复，报出方块与两个物品 id，不再按条目顺序覆盖；重复的条目不登记。测试：重复声明在砂岩之前或之后都报错 | `sim/session/world_session.gd`、`tools/check_draft_data.py` |
| F5 位格要求缺失（minor） | 运行时也要求 `requires` 是字典且明确含合法 `rank`，缺失、类型错、位格非法都拒绝登记并报出配方 id；明确写凡俗仍合法 | `core/craft/recipe_book.gd` |

未改动：配方数据、存档版本、制作与放置的其余规则。
