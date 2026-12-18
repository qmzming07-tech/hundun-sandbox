# sim/：模拟层

世界数据与物理，不含渲染，全部可在 headless 下测试。可以依赖 core/，不得依赖 game/。设计决定见 [ADR 0005](../docs/adr/0005-world-model.md)。

| 模块 | 文件 | 说明 |
|------|------|------|
| 几何 | `world/world_shape.gd` | 尺寸、X 轴环绕取模、chunk 换算、最短距离、幽灵副本位置 |
| 单格 | `world/cell.gd` | int32 位压缩：前景、背景墙、标记位 |
| chunk | `world/chunk.gd` | 32×32 格的 PackedInt32Array，记录是否改动 |
| 生成 | `world/chunk_generator.gd`、`world/terrain_generator.gd` | 生成器接口；荒星分层地形（圆柱面噪声，接缝天然连续） |
| 网格 | `world/world_grid.gd` | 按需生成、卸载、环形读写、位格判定后的破坏与放置 |
| 流式加载 | `world/chunk_streamer.gd` | 按主角位置维持活跃窗口，近处同步、远处分帧 |
| 调度 | `sched/frame_budget_scheduler.gd` | 每帧毫秒预算的统一任务队列 |
| 化尘 | `power/dissolve_queue.gd` | 所有破坏都走这里：按时刻登记、经帧预算调度器分帧执行、逐格过位格判定（ADR 0007） |
| 托举 | `power/terrain_lift.gd` | 力场托举：整片取出前景方块、整体放下、撞上的格子碾碎 |
| 实体 | `entity/body.gd`、`entity/body_physics.gd`、`entity/player_motor.gd` | 矩形碰撞（子步防穿墙、自动迈台阶）、行走与飞行 |
| 敌人 | `entity/creature.gd`、`entity/creature_field.gd` | 敌人的身体与简单行为；主角周围的生成、移除与攻击结算（先过 CombatRule，ADR 0008） |
| 修士 | `entity/actor.gd` | 一位可操控的修士：身体、运动、位格、修行状态与修行动作；输入意图进、事件码出（ADR 0010） |
| 世界会话 | `session/world_session.gd` | 模拟统一推进、重伤、地形放置入口、世界时钟；可容纳多个 Actor（ADR 0010） |
| 世界容器 | `world/world_containers.gd` | 留在世界的岩匣等：按格登记、稳定 ID、随世界档保存（ADR 0012） |
| 存档 | `save/world_save.gd`、`save/character_save.gd`、`save/link_save.gd`、`save/save_store.gd`、`save/save_migrator.gd` | 世界档 v3（chunk 差分 + 世界容器）、角色档 v5（修为基点 + 随身储物）、关联档；版本号与迁移；存档库原子提交（ADR 0011、0012） |

测试在 `tests/sim/`，接缝、存读档往返、绕星一圈都有用例。
