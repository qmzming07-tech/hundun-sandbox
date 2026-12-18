# Codex 审查 0008（A1 斗法结算）答复

结论文件 `review/results/0008.json`（changes_requested，6 条）。六条全部采纳，修复在本 PR，复审包 `review/packets/0009.md`。

| 编号 | 级别 | 处理 | 位置 | 回归测试 |
|---|---|---|---|---|
| F1 | blocker | 只把体魄从正值降到零的那一下标为重伤；同一步首个致命命中后不再结算后续命中；会话层重伤后跳出，扣费、行为记录、重生只执行一次 | `sim/entity/creature_field.gd`、`sim/session/world_session.gd` | `test_world_session::test_two_beasts_same_step_knock_out_once`（灵机 75、信号一次、出生点、速度 0）；`test_creature_field::test_two_hits_same_step_knock_out_once`。去掉修复时复现审查的 56.25 |
| F2 | major | `DefensePath` 余量与本层可抵消量相对差 ≤ 1e-6 时按相等：本层打空、余量归零；`Vitals.apply` 护体 ≤ 1e-6 视为破碎 | `core/combat/defense_path.gd`、`core/combat/vitals.gd` | `test_vitals` 两例（79→140 步→承 9；350 步→承 30）+ 真实小额穿透 9.01 仍为 1 |
| F3 | major | 角色档升 v4，cultivation 存 `guard_slow_left` / `body_slow_left` / `rebuild_left`（有界剩余秒数）；类型错、非有限数拒绝，越界截断；v3→v4 迁移，旧档无护体按满护体 | `core/combat/vitals.gd`、`core/cultivation/cultivation.gd`、`sim/save/character_save.gd` | `test_cultivation::test_vitals_timers_survive_save`（正常受伤、破盾中、重构将结束：连续与存读一致）、`test_v3_save_without_timers_keeps_old_behavior`；`test_save_migrator::test_character_v3_with_guard_migrates_to_v4`；`test_vitals::test_timers_round_trip` |
| F4 | major | `Hit.affected`：凡俗秒杀或路径有实际作用才为真；`main.gd` 只看它决定受伤反馈与击退，位格免疫提示保留 | `sim/entity/creature_field.gd`、`game/main.gd` | 模拟层三例（零伤害、仅损护体、全免）+ 主场景三例 |
| F5 | minor | 跨过重构完成点时余下时间按常态恢复 | `core/combat/vitals.gd` | `test_rebuild_crossing_keeps_remaining_time`（5/5.1/6 秒 = 24/24.6/30，多种拆步）、单步与 1/60 拆步一致；旧用例的错误预期已改 |
| F6 | minor | 零系数层/本体终止时 `coefficient = 0`；余量吸尽即结束，后层补零、`stopped_at` 不变 | `core/combat/defense_path.gd` | 黄金用例 F6-a/b/c（`rule_version` 升 2） |

扩展接口：重伤判定只看“体魄跃迁”，以后多主角（`WorldSession.actors`）时每人各算；`Hit.affected` 是表现层唯一入口，以后敌人护盾层、首领战接 DefensePath 时只需在模拟层设它；计时存剩余秒数并带版本迁移，以后加新的状态计时照此加字段与迁移函数。
