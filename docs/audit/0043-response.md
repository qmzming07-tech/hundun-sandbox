# Codex 交叉审核 0043 的答复（双格岩匣与世界档 v9，PR #43）

日期：2026-12-22。结论见 PR #50 的 `review/results/0043.json`：changes_requested，F1、F2 均为 major，全部采纳并修复。

| 编号 | 处理 | 位置 |
|---|---|---|
| F1 岩匣与实心地形重叠仍可读档 | 新增 `WorldContainers.world_error(grid)`：按每个岩匣自己的占地逐格检查（横向环绕），前景不为空就报错，与放置规则一致。读档在地形差分恢复后调用，主场景写档前调用同一个函数。旧的一格岩匣只查自己那一格；失去承托的岩匣照样可读 | `sim/world/world_containers.gd`、`sim/save/world_save.gd`、`game/main.gd` |
| F2 异常编号导致无法保存 | ID 必须是字符串 `wc_` 加规范十进制正整数，范围 1–2147483646，在转换和递增前限定；`wc_bad`、前导零、带符号、超范围都拒绝。分配与读档用同一范围，用尽时 `create` 返回空，放置在扣物前返回 `ids_exhausted`。规则与设施编号（审查 0022 F1）相同 | `sim/world/world_containers.gd`、`sim/build/facility_placer.gd` |

回归测试：`tests/sim/test_review_0043.gd`（锚点格、右格、跨接缝右格、生成地形各一种重叠；旧单格旁有方块仍可读；坏 ID 前后两种顺序；极值、乱序、读档后再建匣存读；用尽时不扣物）和 `tests/game/test_review_0043_in_game.gd`（主场景拒写，上一次存档不变）。

改动的旧测试：`test_item_conservation.gd`、`test_item_saves.gd` 把岩匣登记在地下实心格 (10, 80)，正是 F1 要拒绝的状态，改到空中的 (10, 10)，断言不变。

同类问题，未在本 PR 处理：`WorldDrops`（`wd_`）与 `ProtectZones`（`pz_`）读档时也没有限制序号上限，是 main 上原有的写法。正常游玩写不出这种编号，只有被改坏的存档会触发，建议另开一步统一。
