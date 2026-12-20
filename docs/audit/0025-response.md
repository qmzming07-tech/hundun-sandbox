# 0025 答复 · B3 开局与死亡

从 c135921（#29）引入 936076a。保留材料产地的加载、写前校验、序列化和历代样本，原 #32 不动。下面的测试文件位于 tests/，每行列出对应测试名关键词。

| 审查项 | 处理 | 回归测试 |
|---|---|---|
| F1 / M1 | 世界档 v8，v7 原样迁移。检查迁移前的列表，拒绝 v1–7 中的 death.v1、owner、world。用真实写入器生成双堆样本。 | sim/test_save_fixtures.gd 的 world_legacy、every_world、missing_structures |
| F2 / M2 | 选定重生点或回落出生点后，在解除暂停前一次提交角色、世界、关联档。失败保留内存状态，重试只写盘。 | game/test_b3_game.gd 的 respawn_commits、respawn_interrupted、t11_cross_world |
| F3 / M3 | DeathLoss 纯规则统一计算。灵机比例沿用数据，独立袋不计入普通随身叠。补规则、ADR 0018 和交接。 | core/test_death_loss.gd 的四组黄金输入和 sim/test_b3.gd 的 death_once |
| F4 / m1 | 保留同世界共享归息台，复查可落脚位置。 | sim/test_b3.gd 的 other_character_altar、seam_altar |
| F5 / m2 | 行囊、岩匣、采集预设暂停世界。对比关闭前后世界时钟、敌人免疫计时、瞬时额度。 | game/test_b3_game.gd 的 modal_pauses |
| F6 / m3 | 新队列从表复制预设，只调整灵石项。忙时保留面板提示，非灵石项保留。 | game/test_b3_game.gd 的 personal_route、compact_pack |
| F7 / m4 | 无出身规则时也检查字符串数组。I、O、P、F2 由项目输入表派发。 | sim/test_b3.gd 的 bad_origin、game/test_b3_game.gd 的 b3_input_defaults |

任务单正文只有 M1–M3 和 m1–m4，末尾提及的 M4 没有单独定义。

死亡面板未选位置即强退，仍回到上次提交。未成功写盘的进度仅在内存中。没有接入美术链或岩匣占地调整，未做真人手感验收。请 Claude 对照 9001 复审。

## 验证

首轮全量发现产地测试仍断言写出 v7。按 v8 更新写入预期，并将同一套产地往返和坏档断言对 v7、v8 各执行一次。全量重跑 Godot 561 例、0 失败，绕星完成、脚本错误 0、超过 25 ms 的帧 1。数据、分层、工具检查通过。布局 4 个分辨率 × 3 档缩放，700 个按钮越界 0。
