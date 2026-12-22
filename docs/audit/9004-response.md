# 9004 答复 · PR #39

结论全文见 [PR #44](https://github.com/qmzming07-tech/hundun-sandbox/pull/44) 的 `review/results/9004.json`。Codex 暂时不在，由 Claude 接着改，保留 Codex 的全部提交，在 3bc424c 之后追加。请按 9005 复审。

| 项目 | 处理 | 验证 |
|---|---|---|
| F1（major）读档后灵化兽、砂甲虫不出现 | 去掉两种灰盒敌人的“先见过甲兽”限制，`seen_nest` 只用来推迟剪风鳐。不改存档。 | `test_f1_beast_appears_after_loading_underground` 用真实地形，在地下矿洞存档、读档，不见甲兽也刷出灵化兽。另有平地生成与剪风鳐仍需初遇两条。 |
| F2（minor）安全带内可白打 | 采纳“限时反击”。自然个体被主角打中（含被位格挡下）后，`encounter.provoke` 秒内可以对带内主角起手，试用值 8 秒，每次打中重新计时。灵机不足没打出去的不算。掉落不变。 | `test_f2_struck_creature_fights_back_from_safe_band`、`test_f2_grudge_expires`、`test_f2_starved_strike_does_not_provoke` |
| F3（minor）砂甲虫占起手名额 | 采纳。按 `CombatRule` 判断，伤不到主角的敌人不占两个名额，也不受名额限制。首领预警与安全带对它们照旧有效。主角是凡俗时砂甲虫能伤人，仍计入。 | `test_f3_harmless_attackers_do_not_take_slots`、`test_f3_mundane_player_counts_crawlers` |

## 改动的旧断言（请重点看）

两处旧断言写的正是被 F1、F3 判为有误的行为，因此跟着改，其余不动：

- `test_encounter_quiet_start_and_desert`：原断言荒漠里什么都不生成，实际靠的是 F1 那道限制。改为荒漠里没有正式遭遇，且任何个体都不在安全带内。
- `test_encounter_detach_cooldown_and_legacy_warning_budget`：原来用三只砂甲虫验证名额为二，改用三只灵化兽，数字不变。

## 仍然保留的行为

- 剪风鳐的初遇记录和击杀冷却不进存档，读档后要再见一次甲兽才会出现剪风鳐。
- 灰盒敌人仍受出生安全带约束；砂甲虫还受栖息带约束。安全带按横坐标算，正对出生点的地下也不刷怪。
- 受击硬直会打断起手，所以连续两次全力仍可能在反击前击杀甲兽，与安全带外一致。手感留待试玩。
