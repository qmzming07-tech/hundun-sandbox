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

| 斗法 | `combat/combat_rule.gd` | 一次攻击打在角色身上：先位格，同阶按小境界差（草案 `docs/rules-draft/combat.md`） |
| 物品与容器 | `item/item_catalog.gd`、`item/item_stack.gd`、`item/item_container.gd`、`item/inventory.gd`、`item/inventory_tx.gd` | 物品定义、堆叠、随身包与装备位、整批提交、禁止递归储物（ADR 0012，数据 `draft-data/items.json`、`inventory.json`） |
| 修行 | `cultivation/cultivation.gd` | 灵机池、纳灵、有限炼化、转化率与小境界、体魄（草案 `docs/rules-draft/cultivation.md`，参数 `draft-data/cultivation.json`） |

草稿数据（敌人、物品、修行参数）在 `draft-data/`，由 `WorldData.load_overlay()` 叠加，见 ADR 0008。
