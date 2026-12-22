# 审查 0033 答复（PR #33，第三批美术第 5 步）

| 编号 | 级别 | 处理 |
|---|---|---|
| F1 | major | 已修复。`game/main.gd` 新增 `_modal_open()`：开始页、B3 的行囊 / 历程面板（`_journey`）与正式背包 / 岩匣界面（`bag_open()`）用同一条判定。打开正式背包时 `_physics_process` 不推进模拟（敌人、世界时间、采集额度、制作都停），`_process` 只刷新状态区、调试演示与截图；`_unhandled_input` 只认 B（开关）和 Esc（逐层返回），其余输入不透传给世界。关闭后恢复。 |

回归测试：`tests/game/test_bag_modal.gd`
- 正式背包与岩匣两种入口各测一遍：打开时世界时间、敌人免伤计时、采集额度都不变；按下出手、切换飞行不影响世界；Esc 逐层关闭后三者都恢复推进（与 B3 的 `test_modal_pauses_world_enemy_and_quota_until_closed` 同一口径）。
- 背包开着时 B 仍能关掉它。

同时把本链与最新 main（PR #26 设施、#37 创角、#38 B3）同步：`main.gd` 冲突已解；B3 的死亡掉落可见规则（只给主人在原世界看见）在正式掉落画法里沿用（`DropsView.visible_to_me`）。`tools/run_tests.sh` 全过（Godot 603 项）。

说明：B3 的文字版行囊（`toggle_pack`）和岩匣（O 键）仍保留，与正式背包（B 键、右键岩匣）并存，两套都按同一模态规则暂停世界。是否用正式背包取代文字版，等作者定。
