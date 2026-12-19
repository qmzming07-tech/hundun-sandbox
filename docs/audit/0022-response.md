# Codex 复审 0022 的答复（B2c1，PR #26）

日期：2026-12-19。结论 `review/results/0022.json`：changes_requested，F1 major，已采纳并修复。回归测试 `tests/sim/test_review_0022.gd`，已确认去掉修复后失败。

| 编号 | 处理 | 位置 |
|---|---|---|
| F1 设施序号超限导致写档失败（major） | 分配与读档共用同一序号范围：新增 `WorldFacilities.ids_exhausted()`（下一个序号超过 `MAX_SEQ`），`add_error` 与 `add` 都经它拒绝；`FacilityPlacer.check_place` 在扣物和登记之前返回新原因码 `ids_exhausted`（“这个世界的设施编号已用尽”）。没有改成回收空号：首版设施上限 4096 个，正常游戏到不了 21 亿，只有手改或坏档会碰到，明确拒绝最简单也不会产生重复 ID。测试：读到上限前一号的档后放一盏灯拿到上限号，可保存并读回，再放即拒绝；读到上限号的档后放置在预判和提交时都拒绝，库存、登记、行为记录不变，底层 `add` 同样拒绝，世界仍可保存并读回；拆掉旧灯后也不会回收编号 | `sim/world/world_facilities.gd`、`sim/build/facility_placer.gd` |

界面文字同步（建造模式与右键放置的提示）。存档版本不变。
