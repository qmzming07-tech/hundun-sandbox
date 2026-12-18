# 规则草案：蜕凡的修行与灵机经济

- 状态：草案 v2（2026-12-18，A2 起转化率为整数基点；v1 为小数），实现 `core/cultivation/cultivation.gd`，参数 `draft-data/cultivation.json`（`cultivation.tuifan`），黄金用例 `tests/core/golden/cultivation.json`
- 依据：总档三.1（入蜕凡约五成转化，九成为中期，九成九为后期；蜕凡能有限炼化外物）；评审文档“资源焦虑来自荒星纳灵速度极慢”；ADR 0008。
- 迁移：参数经试玩定下后，连同本说明、黄金用例与 `cultivation.json` 迁到设定仓库。

## 状态

| 字段 | 含义 |
|------|------|
| conversion | 超凡微元转化率，开局 `start_conversion`（50%），上限 `stage_cap`（阶段 3 为 90%）。**内部为整数基点 `conversion_bp`（10000 = 100%）**：修炼只按整基点扣灵机（每基点价钱 = 该基点中点的每百分点价钱 ÷ 100），小境界门槛换成基点后整数比较，显示截断到 0.01%（9899 → 98.99%，不进位）。旧档小数 ×10000 截断（只容忍 1e-6 基点的浮点误差）|
| lingji | 灵机，0 到容量之间 |
| vitality | 体魄，0 到 `vitality.max` |
| items | 随身物品 id 与数量（目前只有下品灵石） |

小境界由 `realms.json` 中 `realm.tuifan` 各小境界的 `progress_min` 决定：转化率不低于某档的 `progress_min` 即入该档（50% 初期，90% 中期）。

## 灵机的来源

1. **纳灵**：每秒 `absorb.base_per_s`，附近（半径 `absorb.radius` 格）每格灵石脉再加 `absorb.per_vein_per_s`，最多计 `absorb.max_veins` 格。只在站定或悬停时进行。
2. **有限炼化**：一块物品耗时 `refine.seconds`，得到 `refine_yield × refine.efficiency`。灵机已满时不开始。
3. 灵机不会超过容量；容量 = `capacity` 曲线在当前转化率处的值（分段线性，两端外取端点）。

## 灵机的去处

1. **修炼**：每秒最多投入 `convert.lingji_per_s`。转化率在 c 时，每提升 1 个百分点要 `cost_per_percent(c)`（分段线性）。从 a 推进到 b 的总价是对每百分点价钱的积分。到上限时只扣到上限所需。
2. **出手**：见 `power_action.md`（方块）与 `combat.md`（敌人）。凡俗目标零消耗；超凡目标按格（按只）扣；被更高位格挡下的出手每次扣一次 `blocked_cost`。
3. **支付规则**：按格（按只）的消耗是“全额支付”：不够就这一格不生效，一点不扣。被挡下的消耗是“尽量支付”：不够时扣到 0 为止。

## 体魄

- 同阶敌人的伤害扣体魄；被位格挡下的攻击不扣体魄、不扣灵机。
- 受击后 `vitality.regen_delay` 秒内不恢复，之后每秒恢复 `vitality.regen_per_s`。
- 归零即重伤：保留 `knockout.lingji_keep` 比例的灵机，体魄回满（日常死亡的正式处理随难度模式在阶段 4 做）。

## 待定

- 90% 以后到 99% 的价钱曲线、一点真：阶段 4。
- 资质“质”影响开局转化率（约 48%–55%）与纳灵速度：阶段 4 角色创建。
- 闭关（以岁月换转化）：3c。
