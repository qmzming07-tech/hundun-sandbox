# Codex 审查 0014（B1 飞行与采集）答复

结论文件 `review/results/0014.json`（changes_requested，5 条：F1–F4 major，F5 minor，无 blocker）。全部采纳并修复，续推在 PR #22 的分支（`claude/project-thread-uw3m5d`），复审包 `review/packets/0015.md`（基准 66a5ec3，只含本次修复）。PR #22 暂不合并，等复审结论。作者已确认的炼化数值（下品 80、中品 340、上品 1440）未改。

| 编号 | 级别 | 处理 | 位置 | 回归测试 |
|---|---|---|---|---|
| F1 | major | 角色档改为**按源版本**校验，不再用“是否经过迁移”笼统判断。`CharacterSave.required_cultivation_keys(源版本)`：v6 要求 `Cultivation.SAVE_KEYS` 全部九项；v5 要求它当时就有的八项（realm、conversion_bp、lingji、guard、vitality、三项计时），只有 `gather_quota` 允许缺，读档时补角色配置上限；v4 及更早维持原有宽松迁移规则。`cultivation`/`inventory` 两个顶层结构从 v5 起必填（`STRICT_STRUCTURE_SINCE`）。`Cultivation.apply_dict` 的第二个参数从布尔改为必填字段表。以后升版本时在这张表里加一行 | `sim/save/character_save.gd`、`core/cultivation/cultivation.gd` | `tests/sim/test_review_0014.gd`：v5 逐项删八个字段、删 `cultivation`/`inventory`、空修行，全部拒绝，且角色修行、储物、炼化计时、`load_epoch` 不变、不发信号；v5 删 `conversion_bp` 不会默认成 5000；v6 逐项删九个字段拒绝；合法 v5 升级后补满 24 格，消耗 5 格再存再读仍是 19；v1、v2、v3、v4、v5 各自的旧规则逐一核对 |
| F2 | major | 存档前不再 `queue.flush()`。改为 `DissolveQueue.process_due()`：只处理世界时间已到的格子，未到时的留在队列里照常等待。存档写的是“这些作业没发生”的状态：原块仍在网格里，瞬时额度按退还已扣未执行作业写入（`PowerController.save_quota_refund()` → `CharacterSave.serialize(..., quota_refund)`），活着的对象不被改动，所以反复存档、存档失败都不影响队列；读档后作业不存在，不会凭空完成。`flush()` 只留给测试 | `sim/power/dissolve_queue.gd`、`game/power/power_controller.gd`、`sim/save/character_save.gd`、`game/main.gd` | 模拟层：额度 0 时登记 8 格，反复 `process_due()` 后仍 8 格待处理、灵石 0、灵机不变；推进世界时间后按持续速度完成；已到时的照常结算；慢波作业已扣额度未到时，存档后读档额度精确退还、执行过的照扣。主场景（`tests/game/test_review_0014_in_game.gd`）：同一复现走 `_save_game()` 三次再 `_load_game()`，待处理、灵石、灵机、原块、额度都正确；世界掉落校验失败的存档不改队列和额度，库里的档没被覆盖 |
| F3 | major | 两层修复。① 顺序：`_enter`、`_load_character_only` 在目标角色、世界、关联档全部校验通过后，先 `power.discard_pending()`（取消旧队列、额度退给还在的旧角色），再覆盖当前角色；新建角色 `reset()` 前也先丢弃。② 归属：`Cultivation.load_epoch` 在每次读档提交与重置时加一，化尘作业登记时记下它，退额度、取消出手账前核对，旧角色的作业不会退到新角色身上 | `game/main.gd`、`game/power/power_controller.gd`、`sim/power/dissolve_queue.gd`、`core/cultivation/cultivation.gd` | 模拟层：同一 `cultivation` 读入额度 0.25 的角色后清旧队列，额度仍为 0.25；没换角色时取消照常退还。主场景：存档额度 0.25，之后登记已扣额度的作业再读档，额度精确等于 0.25；读不存在的世界失败时队列与额度都不变 |
| F4 | major | 预览与出手共用下一击种子：`PowerController.next_strike_seed(档位)` 只读（全力档 = 当前 + 1，收敛档固定 0），`preview()`/`preview_text()` 和 `fire_full()` 都用它，真正出手后才推进 | `game/power/power_controller.gd` | 主场景：挑一个“两个种子格数不同”的位置，三次预览、开始蓄力后换档取消，种子与预览都不变；连续两击，预览范围与队列实际登记的格逐格相等、格数相等，出手后种子才推进。把预览改回旧种子时该测试失败（预期 189 实际 190、313 对 319） |
| F5 | minor | 预览花费按实际去向累计：没有产物的格照扣；有产物的格把每格花费交给 `GatherRule.preview(..., costs)`，只累计会化掉原块的去向，`KEEP_BLOCK`（包满、灵机接不住）不计，返回 `product_cost` | `core/gather/gather_rule.gd`、`sim/power/dissolve_queue.gd` | 满包 3960 枚下品灵石时预览单格矿脉：保留原块、花费 0，实际结算也不扣；炼化预设灵机满时同样为 0；正常采集一格矿脉一格砂岩，预览花费合计等于实际花费且大于 0 |

修复验证：把五处修复逐一还原（存档改回 `flush`、预览改回旧种子、去掉 `discard_pending`、校验改回“是否经过迁移”、去掉归属核对）后跑新测试，F1、F2、F3、F4 对应的用例都失败；F5 用例断言保留原块花费为 0，修复前为 1。

## 格式说明

存档版本号不变（角色档 v6、世界档 v4），字段不增不减。行为变化：v5 残缺档从“按默认值读入”变成“拒绝读档、原档不动”；存档时排队中的采集不再被提前完成，而是按没发生写盘。

## 没做的

- 没有把未到时的作业持久化进世界档（审查建议的另一种做法）。化尘波通常在一秒内结束，按“未发生”写盘更简单，也不需要升世界档版本；读档后玩家重新出手即可。
- 预览的“预计耗灵机”仍不模拟中途灵机不足（`cell_starved`），只排除保留原块的格。

## 测试结果

`tools/run_tests.sh` 全过：Godot 409 例 0 失败（新增 21 例），绕星一圈冒烟通过（3119 帧，脚本错误 0）。
