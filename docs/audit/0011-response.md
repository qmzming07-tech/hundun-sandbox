# Codex 复审 0011（A2 审查 0010 修复）答复

结论文件 `review/results/0011.json`（changes_requested，5 条：F1、F2、F4 major，F3、F5 minor，无 blocker）。五条全部采纳，修复继续推在 PR #21 的分支（`claude/project-thread-x7lliy`，目标分支仍是 PR #20），复审包 `review/packets/0012.md`。PR #20、#21 暂不合并，等复审结论。

| 编号 | 级别 | 处理 | 位置 | 回归测试（`tests/core/test_review_0011.gd`） |
|---|---|---|---|---|
| F1 | major | 容器类物品（储物袋、岩匣）的存档条目必须带 `contents`（空袋写空表），缺失拒绝；容器物品从 A2 才有，不存在不带 contents 的旧格式。`Inventory.apply_dict` 当前格式要求布局里的每个装备位都在 `equip` 中（明确为空写空表），缺失拒绝；以后布局新增装备位，由角色档版本迁移补空表。档里有、布局里没有的空装备位仍忽略 | `core/item/item_stack.gd`、`core/item/inventory.gd` | 装备袋装 17 枚灵石后删 `contents`、删 `equip.storage`、删空的 `equip.apparel`、随身包里的袋子删 `contents`：四种都拒绝且现用储物与修行不变；带物品的袋与合法空袋读回正常；v1–v4 迁移（原有测试）仍通过 |
| F2 | major | 空 `cultivation` 字典只在迁移链经过 v1（`mig.applied.has(1)`，阶段 1–2 还没有修行）时按开局状态处理；当前版本文档（未经迁移）调用 `Cultivation.apply_dict(cd, require_all = true)`，必须带齐 `SAVE_KEYS`（realm、conversion_bp、lingji、guard、vitality、三项计时），缺任一项拒绝；迁移来的文档仍按默认值补缺 | `sim/save/character_save.gd`、`core/cultivation/cultivation.gd` | 8200 基点的角色读 v5 空修行字典被拒、仍是 8200；逐项删 `SAVE_KEYS` 都拒绝；v1 迁移仍按开局状态 |
| F3 | minor | `Cultivation.apply_dict` 改成先在局部变量与临时 `Vitals` 中完成全部解析和校验（含数值类型、有限性、计时），全部合法才一次性提交并最后 `_update_rank()`；失败时不改任何字段、不发 `sub_rank_changed`、`refine_left` 保持原值。`CharacterSave.apply` 去掉了失败后用 `to_dict` 重放还原的做法 | `core/cultivation/cultivation.gd`、`sim/save/character_save.gd` | `refine_left = 0.75` 的角色应用 `conversion_bp = 9000` + `rebuild_left = "bad"`：直接调用与经角色档两条路都返回错误、信号计数 0、`refine_left` 仍 0.75、状态不变；合法时成功并发信号 |
| F4 | major | `InventoryTx` 的 roots 可以直接传 `Inventory`，连同随身包、装备位与 `pending` 一起快照（`exchange` 改用 `[self]`）。只传了容器（如 `inv.roots()`）时，`Inventory` 在 `stash` / `claim_pending` / `reset` / `assign_from` 改 `pending` 之前调用 `InventoryTx.note_pending_change`，覆盖了该随身包的进行中事务当场补记 pending，回滚同样退回（原引用原位恢复） | `core/item/inventory_tx.gd`、`core/item/inventory.gd` | 先 stash 7 枚，roots 为 `inv.roots()` 与 `[inv]` 两种，回调里领取后取消：总量 7、待领 {灵石: 7}、随身包 0；回调里 stash 后取消被撤销；成功提交时只结算一次（同一事务内二次领取为空） |
| F5 | minor | 快照每叠同时保存 `extra` 原字典引用与深拷贝；回滚先把所有叠的引用换回原字典，再逐个原位恢复内容，跨叠共用引用不会互相覆盖 | `core/item/inventory_tx.gd` | `{x:1}`、`{y:2}` 两叠，回调里 `a.extra = b.extra` 并修改后取消：两叠分别恢复且 `is_same` 原字典；换成全新字典、清空另一叠后取消同样恢复 |

## 测试夹具调整

`tests/core/test_inventory.gd`、`test_inventory_strict.gd` 里手写的当前格式储物文档原来写 `"equip": {}`，按 F1 的新要求改为写齐三个空装备位（`EMPTY_EQUIP`）。这是让夹具符合更严格的格式，没有放宽任何断言；原本应拒绝的文档仍全部拒绝。

## 格式说明

- 存档格式与版本号不变（角色档 v5、储物 v1）：`serialize` 一直写出全部装备位与容器的 `contents`，所以正常存出的档都满足新的校验。
- 新增 `Cultivation.SAVE_KEYS`、`Cultivation.apply_dict(d, require_all)`、`InventoryTx.note_pending_change`；`InventoryTx.run` 的 roots 接受 `Inventory`。

## 测试结果

`tools/run_tests.sh` 全过：Godot 340 例 0 失败（新增 11 例），绕星一圈冒烟通过。
