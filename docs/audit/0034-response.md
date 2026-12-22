# Codex 审查 0034 的答复（岩匣 2×1，原 PR #35）

日期：2026-12-22。结论 `review/results/0034.json`：approve，F1 minor，采纳。同时把 PR #35 合进当前 main（世界档已是 v8），处理合并后失败的两项测试。

| 项 | 处理 | 位置 |
|---|---|---|
| F1 旧客户端读入 2×1 岩匣再写回会丢 `size`，占地缩小（minor） | 按建议升世界档：v8 → v9，容器条目 `size` 必填。迁移给旧岩匣写 `[1, 1]`，保持一格。v9 缺 `size` 拒绝，v8 及更早的文档带 `size` 也拒绝（与 v8 处理死亡堆字段的做法一致）。旧客户端遇到 v9 会提示更新，不再有降级写回的问题 | `sim/save/world_save.gd`、`sim/world/world_containers.gd` |
| 合并失败 1：`test_world_legacy_rejects_death_fields_and_v7_roundtrip` | 真问题：#35 没升版本却多写了字段，v7 → v8 重存不再逐字相同。升 v9 后，预期改为版本 9 且旧岩匣 `size` 为 `[1, 1]`，其余仍逐字比较 | `tests/sim/test_save_fixtures.gd` |
| 合并失败 2：`test_f3_v6_chest_over_safe_grass_seeds_another` | 用例前提过时，不是代码错误：它用当前的放置代码摆“v6 旧岩匣”，而 2×1 的右半格正好撞上 (242, 38) 的山壁，被正确拒绝。改为按 v6 格式直接写入一格岩匣，迁移后的断言全部保留（“放置成功”一条随放置步骤去掉），另加“迁移后仍占一格” | `tests/sim/test_review_0024.gd` |

新增测试：历代样本 `world_v9.json`（含跨接缝 2×1 岩匣）读入与逐字重存；v9 缺 `size`、v3–v8 带 `size` 均拒绝且传入文档不变；右半格压住产地时暂停再生、拆除后恢复。坏档用例补上 `size`，确保仍因原来的理由被拒。

只有右半格够得着时存取被拒的问题：本 PR 最初没改。main 上的审查 0039 F2 修复已改为按占地内最近的一格量距离（`InventoryOps._in_reach`），合并 main 后双格岩匣两侧一样远（此前这里写“#42 按点击的格子量”，与当时代码不符，审查 0040 F1）。

审查 0040（独立 Claude，approve，2 minor）：F1 即上一条，已更正；F2 `world_save.gd` 结构注释里的版本号改为 9。

第二次合并 main（2026-12-22，含四种矿材 ADR 0020）：两处文本冲突按两边都保留处理。样本 `world_v9.json` 尚未进过 main，用生成器版本 3 的当前代码重新写出；存档逻辑没有改动。交叉审核包 0043。
