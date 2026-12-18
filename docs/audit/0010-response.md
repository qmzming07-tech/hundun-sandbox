# Codex 审查 0010（A2 物品与容器、修为基点）答复

结论文件 `review/results/0010.json`（changes_requested，6 条：F1、F2 blocker，F3–F5 major，F6 minor）。六条全部采纳，修复进 PR #20 的分支（经 PR #21 合入），复审包 `review/packets/0011.md`。PR #20 暂不合并，等复审结论。

| 编号 | 级别 | 处理 | 位置 | 回归测试 |
|---|---|---|---|---|
| F1 | blocker | `WorldContainers.cell_error()` 一条坐标规则（纵向 [0, height_cells)，横向按环绕规整）同时用于 `create`、`apply_array` 与新的 `validate()`；非法创建返回 null、不登记、不消耗 ID；读档的坐标分量必须是有限整数值（允许 1.0，拒绝 1.9、INF、NaN、字符串、超 32 位）；`main._save_game` 提交前先 `validate()`，读不回来的状态不会成为最新提交 | `sim/world/world_containers.gd`、`game/main.gd` | `test_item_conservation`：y=-1/0/height-1/height、接缝重复、ID 不被消耗；小数/越界/非有限/接缝重叠读档拒绝；改坏位置被 `validate` 拦下；真实 `SaveStore` 提交后重开读回 7 枚 |
| F2 | blocker | 化尘：会出物品的格子在真正执行时先查随身包空间，放不下则保留原块、不扣费、按“落空”结账，发 `cell_bag_full`（表现层提示“随身包满了”），`item_collected` 只在实际入包后发；击杀：`Cultivation.receive_item` 入包，放不下的进 `Inventory.pending`（待领取，随角色档保存，计入 `tally`），`Hit.drops` 只报实际入包量、`Hit.stashed` 报进待领取的量；`WorldSession.step` 有空位时自动 `claim_pending`，收回的从待领取里减掉，只能领一次 | `sim/power/dissolve_queue.gd`、`core/cultivation/cultivation.gd`、`core/item/inventory.gd`、`sim/entity/creature_field.gd`、`sim/session/world_session.gd`、`game/main.gd`、`game/power/power_controller.gd` | 满包化尘（原块在、灵机 100 不变、无收取信号、账已结清）；仅剩一枚空间时同帧五格竞争只化一格、总数守恒；剩一枚空间击杀：提示 1、其余进待领取、总数守恒，存读档后待领取还在，腾空后只领一次；部分空位按空位领取 |
| F3 | major | 当前版本角色档（未经迁移）必须带 `cultivation` 与 `inventory`；`Inventory.apply_dict` 当前格式必须有 `version`/`carry`/`equip`/`pending`，`ItemContainer.apply_dict` 必须有 `slots`/`stacks`；`legacy_counts` 只在从 v4 迁移来时接受，与新字段混用一律拒绝；世界档 v3 缺 `containers` 或类型错拒绝（v2 迁移补的是明确空表）；`CharacterSave.apply` 先把储物与行为日志读进临时对象，修行状态失败时还原，失败不改传入对象 | `sim/save/character_save.gd`、`sim/save/world_save.gd`、`core/item/inventory.gd`、`core/item/item_container.gd` | 八种坏档（缺 inventory、缺 carry、缺 stacks、新旧混用、当前版本带旧格式、缺 cultivation、版本 5.5、修行状态读到一半失败）全部拒绝且现用储物与修行状态不变；合法空包可读；v1–v4 迁移仍可读且旧计数进包；世界 v3 缺 containers / 类型错拒绝、v2 迁移补空表 |
| F4 | major | 格位号先按存档时的格数校验：在 [0, slots) 内、互不重复（越界的也查）；存档格数须为 0–4096 的整数，叠数不得多于格数；合法的越界条目按原格位顺序挪进空格，放不下才拒绝 | `core/item/item_container.gd` | 同一越界格重复、超出原始格数（含格数越界、负数、小数格位、缺 slots）、合法缩容按序挪入、容量不足四组，失败时原库存不变 |
| F5 | major | `exchange` 先整体校验 take 与 give：id 是字符串且存在，数量为有限的严格正整数（允许 1.0，上限 2^30）；任何一项不合法返回具体物品与原因，不动库存 | `core/item/inventory.gd` | 小数、负数、零、字符串、INF、NaN、不存在的 id、非字符串 id、超上限共 13 例，均不改库存；1.0 可用；满包整叠交换 |
| F6 | minor | `InventoryTx` 快照扩到每叠的 id、数量、`extra`（深拷贝，原位恢复为同一个字典）与 `contents` 引用，自带空间递归；文档写明退回范围与“不在 roots 里的空间要一并传入” | `core/item/inventory_tx.gd` | 回调里改嵌套 extra、id、数量、换掉 contents、换掉格子后失败：存档字典一致、物品引用与 extra 字典身份不变 |

## 格式说明

- `Inventory.to_dict()` 新增必需字段 `pending`（物品 id → 数量）。角色档版本仍为 v5：v5 是本 PR 新引入、尚未合并的格式，没有已发布的 v5 档需要迁移。
- 新增 `WorldContainers.validate()`、`Inventory.stash/claim_pending/assign_from/valid_count`、`Cultivation.item_space/stash_item/receive_item`、信号 `DissolveQueue.cell_bag_full`、`WorldSession.pending_claimed`。

## 没做的（留给 B1）

- 规格书的“保留/世界掉落/明确消散”三路分流仍在 B1：本次化尘走“保留原块”，击杀走“待领取”兜底。B1 接世界掉落时，待领取可以改成在原处生成掉落物，并为 `pending` 写迁移。
- 待领取暂无界面，只在收回时提示一行；B3 做背包界面时显示。

## 扩展接口

坐标规则只有 `cell_error` 一处，以后加保护区、地形占用等放置约束都加在这里，创建、读档、存档自动一致。物品入包统一走 `receive_item`（入包 + 兜底），以后新的采集来源（B1 采集、制作产物溢出）照此接入即可守恒。事务快照覆盖实例数据，后续重铸、词缀等改动可以放心在 `InventoryTx` 里做。
