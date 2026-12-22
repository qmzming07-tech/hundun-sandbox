class_name CraftRule
extends RefCounted
## 制作结算（B2，规格书 v0.9 第 3 章“制作表”“采集、炼化与防复制”，验收 T07）。纯规则，不碰场景树。
##
## 规格书：“原型制作只查随身包，试行沿用，缺料提示可一键从袋中取回。转移与制作先模拟扣料后空间，整批成功才提交。”
## 规则：
## 1. 位格：修士位格不低于配方的最早位格（初/中/后 = 一阶 sub_rank 1/2/3）才可制作；这只限制制作动作。
## 2. 材料：只数随身包里的普通叠（装着东西的袋子、带实例数据的叠不当材料）。缺料、袋中可取、取料与扣料
##    全部用同一口径 consumable_count（审查 0016 F3）。
## 3. 提交：同一个事务里先扣全部材料、再放成品；任何一步不成整体退回（InventoryTx），不会多扣也不会多出成品。
##    “先扣料后空间”：扣料腾出的格子可以放成品，所以满包用掉最后一叠材料也能制作。
## 4. 预览与提交走同一段代码：预览在事务里试做一遍再强制退回，结论与真正提交一致。
## 5. 取料：缺的材料可以一键从已装备的储物袋取回随身包，同样整批成功才提交；袋里也不够时能取多少取多少
##    并不会出错——是否够做由第 2 条再判断。
## 结论原因码见 Reason；界面按原因分开提示（缺料、位格不足、放不下）。

const RULE_VERSION := 1

## 结论原因码："" 表示可以制作
const OK := ""
const UNKNOWN := "unknown"     # 配方不存在或已停用
const RANK := "rank"           # 位格不足
const MISSING := "missing"     # 随身包材料不足
const SPACE := "space"         # 扣料后成品仍放不下
const NO_INVENTORY := "no_inventory"
const IN_TX := "in_transaction"   # 取料时角色库存被外层事务记下（可能只记下随身包或袋内一头，审查 0041 F1）

## 事务里试做时用来强制退回的内部标记（不会作为结论返回）
const _DRY := "__dry_run"


## 修士位格 actor 是否达到 need：先比大位格（阶），同阶再比小境界。
static func rank_meets(actor: RankValue, need: RankValue) -> bool:
	if actor.rank != need.rank:
		return actor.rank > need.rank
	return actor.sub_rank >= need.sub_rank


## 缺多少：材料 id -> 随身包里还差的数量（不缺的不列）。
static func shortfall(r: RecipeBook.Recipe, inv: Inventory) -> Dictionary:
	var out := {}
	for id in r.input_order:
		var short := int(r.inputs[id]) - inv.carry.consumable_count(id)
		if short > 0:
			out[id] = short
	return out


## 已装备的储物袋里能补上多少：材料 id -> 可取回的数量（不超过缺的数量）。
static func in_bags(r: RecipeBook.Recipe, inv: Inventory) -> Dictionary:
	var out := {}
	var short := shortfall(r, inv)
	for id: String in short:
		var have := 0
		for b in inv.bags():
			have += b.consumable_count(id)
		if have > 0:
			out[id] = mini(have, int(short[id]))
	return out


## 判定能否制作（不改库存）。返回 {"reason": 原因码, "missing": 缺料, "in_bags": 袋中可补}。
static func check(r: RecipeBook.Recipe, inv: Inventory, actor_rank: RankValue) -> Dictionary:
	var out := {"reason": OK, "missing": {}, "in_bags": {}}
	if r == null or r.retired:
		out["reason"] = UNKNOWN
		return out
	if inv == null:
		out["reason"] = NO_INVENTORY
		return out
	out["missing"] = shortfall(r, inv)
	out["in_bags"] = in_bags(r, inv)
	if not rank_meets(actor_rank, r.requires_rank):
		out["reason"] = RANK
	elif not (out["missing"] as Dictionary).is_empty():
		out["reason"] = MISSING
	else:
		out["reason"] = dry_run(r, inv)
	return out


## 在事务里试做一遍再退回，返回提交时会得到的原因码（只判材料与空间，位格另判）。
static func dry_run(r: RecipeBook.Recipe, inv: Inventory) -> String:
	var box := [OK]
	InventoryTx.run([inv], func() -> String:
		box[0] = _apply(r, inv)
		return _DRY)
	return str(box[0])


## 提交一次制作：位格、材料、空间都满足才整批扣料并放入成品。返回原因码，"" 表示已制成。
static func commit(r: RecipeBook.Recipe, inv: Inventory, actor_rank: RankValue) -> String:
	if r == null or r.retired:
		return UNKNOWN
	if inv == null:
		return NO_INVENTORY
	if not rank_meets(actor_rank, r.requires_rank):
		return RANK
	return InventoryTx.run([inv], func() -> String: return _apply(r, inv))


static func _apply(r: RecipeBook.Recipe, inv: Inventory) -> String:
	for id in r.input_order:
		if not inv.carry.remove(id, int(r.inputs[id])):
			return MISSING
	if inv.carry.add(r.output_item, r.output_count) > 0:
		return SPACE
	return OK


## 一键从已装备的储物袋取回缺的材料（规格书“缺料提示可一键从袋中取回”）。
## 只取缺的数量，整批成功才提交：随身包放不下时什么都不动，返回 {"reason": SPACE, "moved": {}}。
## 在随身包与袋子之间搬物品，角色库存被外层事务记下时拒绝（IN_TX，审查 0041 F1）。
## 返回 {"reason": 原因码, "moved": 材料 id -> 取回数量}。
static func fetch_from_bags(r: RecipeBook.Recipe, inv: Inventory) -> Dictionary:
	if r == null or inv == null:
		return {"reason": UNKNOWN if r == null else NO_INVENTORY, "moved": {}}
	if InventoryTx.covering(inv):
		return {"reason": IN_TX, "moved": {}}
	var want := in_bags(r, inv)
	var moved := {}
	var err := InventoryTx.run([inv], func() -> String:
		for id: String in want:
			var left := int(want[id])
			for b in inv.bags():
				var take := mini(left, b.consumable_count(id))
				if take > 0 and b.remove(id, take):
					left -= take
				if left <= 0:
					break
			var got := int(want[id]) - left
			if inv.carry.add(id, got) > 0:
				return SPACE
			moved[id] = got
		return OK)
	return {"reason": err, "moved": moved if err == OK else {}}


## 黄金用例入口（tests/core/golden/craft.json）：给定配方、随身包与袋中物品、位格，判定并提交一次。
## input: {"recipe": 配方条目, "carry": {id: n}, "carry_slots": 随身格数, "bag": {id: n}（可选，装一只储物袋）,
##         "rank": {"rank", "sub_rank"}, "fetch": 是否先从袋中取料}
## 返回 {"reason", "missing", "carry_after": {id: n}, "bag_after": {id: n}}。
static func resolve_dict(input: Dictionary, catalog: ItemCatalog) -> Dictionary:
	var data := WorldData.new()
	data._tables["recipes"] = [input.get("recipe", {})]
	var book := RecipeBook.from_data(data, catalog)
	var r: RecipeBook.Recipe = book.get_recipe(str((input.get("recipe", {}) as Dictionary).get("id", "")))
	var inv := Inventory.from_layout(catalog)
	if input.has("carry_slots"):
		inv.carry.slots.resize(int(input["carry_slots"]))
	var carry: Dictionary = input.get("carry", {})
	for id: String in carry:
		inv.carry.add(id, int(carry[id]))
	var bag_items: Dictionary = input.get("bag", {})
	if input.has("bag"):
		var bag := ItemStack.make(catalog, "item.storage_bag")
		for id: String in bag_items:
			bag.contents.add(id, int(bag_items[id]))
		(inv.equip["storage"] as ItemContainer).slots[0] = bag
	if bool(input.get("fetch", false)):
		fetch_from_bags(r, inv)
	var rank := RankValue.from_dict(input.get("rank", {"rank": 1, "sub_rank": 1}))
	var pre := check(r, inv, rank)
	var reason := commit(r, inv, rank)
	var bag_after := {}
	for b in inv.bags():
		b.tally_into(bag_after)
	return {"reason": reason, "check": pre["reason"], "missing": pre["missing"], "carry_after": inv.carry.tally(), "bag_after": bag_after}
