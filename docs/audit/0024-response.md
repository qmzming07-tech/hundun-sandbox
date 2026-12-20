# Codex 审查 0024 的答复（B2c2，PR #29）

日期：2026-12-20。结论 `review/results/0024.json`：changes_requested，F1 blocker、F2–F3 major、F4 minor，全部采纳并修复。回归测试 `tests/sim/test_review_0024.gd`（11 例）。F2、F3、F4 的用例已确认去掉修复后失败；F1 的用例依赖新的毫秒接口，无法对旧代码直接运行，其中第一例照 Codex 的步长复现（2568×0.043 + 126×0.076 后经 SaveStore 提交、重载、读回）。

| 编号 | 处理 | 位置 |
|---|---|---|
| F1 再生进度写入后舍入到周期上限，存得进读不回（blocker） | 进度改为整数毫秒 `progress_ms`（`progress` 保留为秒数视图），种类周期也换算成 `regen_ms`。结算、保存、校验用同一精度：存档写 `progress_ms / 1000.0`，读回按毫秒取整后要求 `0 ≤ ms < regen_ms`，所以写出的值一定读得回；负数、无穷、超大、非数字和取整后达到周期的值仍拒绝。测试：Codex 原步长复现、三种产地各差 1 毫秒补足时提交重载再推进 1 毫秒（每种只多发一件）、4000 个随机步长下两种 JSON 写法都能读回 | `sim/world/world_sources.gd` |
| F2 只按结算瞬间判断遮挡（major） | 去掉每 1 秒攒一次结算。`WorldSession.step` 每个模拟步把时间换成整数毫秒（零头留到下一步），按当时的占用调用 `advance_ms`，收取前满存量的时间也不会再算给刚采过的产地。测试：120 轮“盖 0.99 秒、空 0.01 秒”只累积约 1.2 秒；只在结算瞬间盖住不抹掉之前的空置进度；收取前 0.9 秒不计入；存读后接着算 | `sim/session/world_session.gd`、`sim/world/world_sources.gd` |
| F3 保底安全采集点没检查可采性（major） | `seed_world` 新增 `blocked` 参数（`ensure_sources` 传 `source_blocked`）：判断附近有没有保底时只算此刻能收的产地，补选时跳过被压住的格。被压住的产地照常登记、暂停（游戏中后来盖住的规则不变）。测试：v6 档用岩匣压住出生点附近所有韧草后迁移，附近仍有一处能收且收得到，箱下的产地仍在；归息台跨接缝压住 0 列时保底落到旁边空地 | `sim/world/world_sources.gd`、`sim/session/world_session.gd` |
| F4 v7 允许未生成标记配非空列表（minor） | `apply_array`（读写共用，`validate` 也走它）拒绝 `sources_seeded = false` 加非空列表，先于替换当前表，所以拒绝时当前世界不变；正常 v6 迁移的空表加 false 仍可读、只生成一次 | `sim/world/world_sources.gd` |

存档版本不变（仍为世界档 v7，进度字段仍是秒数）；固定样本 `world_v7.json` 未改动且仍通过。ADR 0017 第 4、5 条已同步。
