# ADR 0012：物品与容器底座、修为整数基点

- 状态：已采纳（2026-12-18，规格书 v0.9 计划 A2；对应验收 T05、T09、T12、T13 与差异 K3）
- 背景：规格书第 3 章要求 40 随身格、40 格独立储物袋、4 衣装 3 法器 1 储物位，岩匣留在世界；转移与制作“先模拟扣料后空间，整批成功才提交”；禁止自包含与递归储物。此前物品只是 `Cultivation.items`（id → 数量）。修为是浮点小数，98.99% 可能被四舍五入。作者要求首版为后续境界、地图、系统预留扩展接口：内容数据驱动，系统可挂接，存档带版本可迁移。

## 决定

1. **数据驱动**。物品定义在 `draft-data/items.json`（`category`、`stack`、可选 `equip.slot`、`container`、`places`、`retired`），随身布局在 `draft-data/inventory.json`（表 `inventory_layouts`：随身格数、装备位种类与数量）。代码只按字段办事，不认具体物品；未知字段忽略，以后加品质、词缀、承载不改读取代码。`tools/check_draft_data.py` 校验字段。物品 id 一经发布不删，停产标 `retired`。
2. **规则层 `core/item/`**：`ItemCatalog`（定义表）、`ItemStack`（一叠，容器类物品带 `contents`，实例数据预留 `extra`）、`ItemContainer`（固定格数的空间，`holds_containers`、`accept_slot` 两条接收规则）、`Inventory`（随身包 + 装备位，`exchange` 制作底座、`move` 存取互换、`equip_from` / `unequip`）、`InventoryTx`（整批改动的快照与回退，保持对象身份）。
3. **防递归**：容器类物品（随身带着时有自己空间的，如储物袋）只能放进 `holds_containers` 的空间；物品自带的空间一律不能装容器类物品（数据检查与运行期双重保证），另查“装进自己”。所以最多一层，不需要递归检测。岩匣带在身上时是空的普通物品，放下后才成为世界容器。
4. **世界容器 `sim/world/WorldContainers`**：按格登记（横向环绕规整），稳定 ID `wc_N`，随世界档保存。只拆空箱；有东西时的去向、放置耗材与保护区在 B2。
5. **修为整数基点**（K3）：`Cultivation.conversion_bp`（10000 = 100%），`conversion` 只作小数视图。修炼按整基点买入（每基点价钱 = 该基点中点的每百分点价钱 ÷ 100，积分与 `lingji_between` 一致），灵机不够下一个基点时不扣不进；门槛 `progress_min` 换成基点整数比较；显示 `format_bp` 截断到 0.01%。规则版本升 2，黄金用例 cult-015～020。
6. **存档**：角色档 v5 把随身储物写成顶层 `inventory`（`Inventory.to_dict`，自身带 `version` 与 `layout`），`cultivation` 只存 `conversion_bp`；v4→v5 迁移把小数截断成基点（只容忍 1e-6 基点误差），把 `items` 移到 `inventory.legacy_counts`，读档时按堆叠放进随身包。世界档 v3 加 `containers`。读档一律先读进临时对象、全部合法才替换；未知物品、超堆叠、非整数、坐标重叠、袋中袋、布局里没有却装着东西的装备位都拒绝读档并报出具体原因，原档不动。布局格数变少时多出的物品挪进空格，挪不下才拒绝。

## 扩展点（给后续步骤）

- 新物品、新装备位、新随身空间、新世界容器：只改数据。
- 采集三路去向（B1）：`Inventory.add` 返回放不下的个数，调用方必须处理。审查 0010 F2 后已有守恒兜底：化尘放不下产物时保留原块、不扣费；击杀掉落放不下的进待领取 `Inventory.pending`（随角色档保存，有空位自动收回、只领一次）。B1 按规格书补“世界掉落/明确消散”。
- 制作（B2）：配方 = `Inventory.exchange(take, give)`；缺料从袋中取回可用 `Inventory.move`。
- 死亡掉落（B3）：随身包与袋内分开，`bags()` 不参与掉落。
- 承载（E）：装备与储物都不占承载，装备位独立于随身格。

## 测试

`tests/core/test_inventory.gd`（T09：堆叠、整理、存取、互换、替换装备、卸下有内容的袋子、禁止递归与自包含、满包用掉最后一叠制作、整批回退、存档往返与 12 种坏档拒绝、布局缩小），`tests/sim/test_item_saves.gd`（T05 两角色同名两世界、世界容器、v4→v5 与世界 v2→v3 迁移、T13 迁移失败三例、T12 逐点中断下物品总数守恒），`tests/core/test_cultivation.gd`（基点购买、89.99% 不突破）。
