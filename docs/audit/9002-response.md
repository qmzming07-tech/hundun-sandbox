# 9002 答复 · PR #39

基于原送审头 526cd54 合入 #31 的 1949aac 后修改。请按 9004 复审。正式参数、默认键位和边界见 [K/L](../art/batch-03/ingame/KL.md)。

| 项目 | 处理与验证 |
|---|---|
| F1 | 统一出生保护和种子分区，按地表地势、初遇、地下连续底床、附着与矿脉过滤。test_encounter_quiet_start_and_desert 覆盖出生点、接缝、荒漠、底床破坏。test_encounter_spawn_never_on_player 改为分阶段搭建适配地形，保留四种必须能生成和出生距离断言。 |
| F2 | 改为 H。test_conceal_input_with_boost_and_jump 验证输入映射与 Shift 修饰、空格动作。未实测实体键盘及系统输入法。 |
| F3 | 非击杀退出、拆附着、远离移除均记冷却，退出不结算掉落。test_encounter_detach_cooldown_and_legacy_warning_budget。 |
| F4 | 发射偏移、震动与水波阈值、扇角、拉升、脱离、归巢和离壁计时进入 encounter。tools/tests/test_encounter.py 逐项注入非法值。 |
| F5 | 灰盒起手也查 boss_warning，攻击态计入两个名额。测试三只同时贴身，首领预警时零起手，解除后两只。 |
| F6 | 标记绘制移至正式与灰盒分支之后，不依赖贴图和帧率。 |
| F7 | 修正文档，放大镜头时允许边缘预警起手，不在模拟层读取镜头。 |
| F8 | test_encounter_boost_pass_does_not_hit_from_behind 以 30 和 100 格每秒分别横穿甲兽与飞鳐感知范围，断言只预警一次、零命中。 |

首次全量测试暴露出生保护影响手动战斗场景，已将自然生成和手动放置分开，保留原三项战斗断言。另用种子 20261217 的 32×12 区块世界逐段采样，四种生灵均有有效生成位置。未合并 PR，未加入首领或修改存档。
