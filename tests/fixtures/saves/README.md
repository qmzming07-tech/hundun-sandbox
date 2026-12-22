# 历代存档回归样本（只增不改）

每次升角色档或世界档版本，都在这里加一份**新版本**的样本；已有文件一律不改、不重新生成（审查 0018 要求）。
`tests/sim/test_save_fixtures.gd` 逐个读入，核对关键数值，并对严格版本逐项删除必填字段、确认拒绝且目标不变。

| 文件 | 版本 | 来源 |
|---|---|---|
| character_v5.json | 角色档 v5（A2） | 由 v7 样本去掉 blueprints 与 cultivation.gather_quota（v5 当时没有这两项） |
| character_v6.json | 角色档 v6（B1–B2a） | 由 v7 样本去掉 blueprints |
| character_v7.json | 角色档 v7（B2b） | 2026-12-19 用 B2b 代码写出：修为 8200 基点、灵机 37.5、额度 0.25、砂岩 12、岩砖 5、下品灵石 3、一张蓝图“门洞” |
| character_v8.json | 角色档 v8（B3） | 用 B3 读取 v7 样本再序列化，默认散修，默认不炼化采矿所得 |
| world_v3.json | 世界档 v3（A2） | 由 v5 样本去掉 zones、drops |
| world_v4.json | 世界档 v4（B1–B2a） | 由 v5 样本去掉 zones |
| world_v5.json | 世界档 v5（B2b） | 2026-12-19 用 B2b 代码写出：种子 424242、8×6 chunk，改过两格；岩匣（7 岩砖）、世界掉落（9 砂岩，跨接缝）、一块跨接缝保护区 |
| world_v6.json | 世界档 v6（B2c1） | 2026-12-19 用 B2c1 代码写出：与 v5 样本同一世界，另有引灵灯一盏（22, 52）、跨接缝归息台一座（255, 51，2×1） |
| world_v7.json | 世界档 v7（B2c2） | 2026-12-19 用 B2c2 代码写出：与 v6 样本同一世界，另有韧草产地一处（40, 70，存量 1、进度 30.5 秒）、跨接缝风翎一处（254, 53），已生成过产地 |

更早的版本（角色档 v1–v4、世界档 v1–v2）由 `test_save_migrator.gd`、`test_item_saves.gd` 等用手写文档覆盖。

- world_v8.json：沿用 v7 的产地和普通掉落，另用 leave_stones 写入 c_fixture 的 death.v1 下品灵石 3 枚。
- world_v9.json：2026-12-22 用 v9 代码读入 v8 样本，再放一个跨接缝的 2×1 岩匣（255, 40，4 砂岩）后写出；原岩匣（20, 52）迁移为一格。
