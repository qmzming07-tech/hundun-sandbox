# core/：规则层

纯 GDScript 规则，继承 RefCounted，不依赖任何节点。输入数据与状态，输出结果。

| 模块 | 文件 | 规则说明 |
|------|------|----------|
| 位格 | `rank/rank_value.gd`、`rank/rank_check.gd` | `world-data/rules/rank_check.md` |
| 数据读取 | `data/world_data.gd` | 读取 world-data 子模块 |
| 方块登记 | `world/tile_registry.gd` | 方块 id 与运行期序号互相映射，附带实心与位格 |
| 出力档位 | `power/power_tier.gd` | 收敛 / 全力两档的暂定参数（ADR 0007） |
| 力量作用 | `power/power_rule.gd` | 化尘、托举的结算：先位格，凡俗零消耗（草案 `docs/rules-draft/power_action.md`） |
| 范围几何 | `power/blast_pattern.gd` | 圆盘覆盖、由近及远的生效时刻、边缘起伏 |

计划中（阶段 3）：灵机经济、修行进度。
