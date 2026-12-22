class_name Inventory
extends RefCounted
## 角色的随身储物：随身包（carry）、各种装备位（含储物位里的储物袋及其内容）。跟着角色走，与世界无关。
##
## 布局（格数、装备位种类与数量）来自数据 inventory_layouts 表，物品定义来自 items 表（ItemCatalog）。
## 以后加境界、加装备位、加新的随身空间只改数据；新的整批操作用 InventoryTx 包起来（ADR 0012）。
## 规格书第 3 章：制作只查随身包；转移与制作先扣料后放产物、整批成功才提交；装着物品的袋子可以整体
## 转移到合法空槽；禁止自包含与递归储物。“装备不减承载”：装备与储物都不占承载（承载系统在 E 步）。

const FORMAT_VERSION := 1
const DEFAULT_LAYOUT := "inventory.player"

var catalog: ItemCatalog
var layout_id := DEFAULT_LAYOUT
var carry: ItemContainer
## 装备位种类 -> 该种装备位（每格一件）
var equip: Dictionary = {}
## 装备位种类按数据顺序
var equip_kinds: Array[String] = []
## 待领取：随身包放不下的击杀掉落等，物品 id -> 数量（随角色档保存；有空位时 claim_pending 收回，
## 只能收回一次）。审查 0010 F2 的守恒兜底，B1 再接世界掉落与明确消散。
var pending: Dictionary = {}

## 单次数量的上限（交换、待领取的输入校验用）
const MAX_COUNT := 1 << 30


static func from_layout(p_catalog: ItemCatalog, p_layout_id: String = DEFAULT_LAYOUT) -> Inventory:
	var inv := Inventory.new()
	inv.catalog = p_catalog
	inv.layout_id = p_layout_id
	var lay: Dictionary = p_catalog.layouts.get(p_layout_id, {})
	inv.carry = ItemContainer.from_spec(p_catalog, lay.get("carry", {}))
	for e: Variant in lay.get("equip", []):
		var kind := str((e as Dictionary).get("slot", ""))
		inv.equip_kinds.append(kind)
		inv.equip[kind] = ItemContainer.new(p_catalog, int(e.get("count", 0)), bool(e.get("holds_containers", false)), kind)
	return inv


static func from_data(data: WorldData, p_layout_id: String = DEFAULT_LAYOUT) -> Inventory:
	return from_layout(ItemCatalog.from_data(data), p_layout_id)


func problems() -> PackedStringArray:
	var out := catalog.problems()
	if not catalog.layouts.has(layout_id):
		out.append("随身布局 %s 不存在（draft-data/inventory.json）" % layout_id)
	elif carry.size() <= 0:
		out.append("随身布局 %s 的随身格数为 0" % layout_id)
	return out


## 清空（新角色）。
func reset() -> void:
	InventoryTx.note_pending_change(self)
	pending.clear()
	carry.slots.fill(null)
	for kind: String in equip_kinds:
		(equip[kind] as ItemContainer).slots.fill(null)


## 直接持有的空间：随身包与各装备位（不含袋内）。整批改动以它们为根。
func roots() -> Array:
	var out: Array = [carry]
	for kind: String in equip_kinds:
		out.append(equip[kind])
	return out


## 已装备的储物袋等的内容空间（按装备位顺序）。
func bags() -> Array[ItemContainer]:
	var out: Array[ItemContainer] = []
	for kind: String in equip_kinds:
		for s: Variant in (equip[kind] as ItemContainer).slots:
			if s != null and (s as ItemStack).contents != null:
				out.append((s as ItemStack).contents)
	return out


## 随身包里的数量（制作只查随身包）；include_bags 时连同已装备袋子里的。
func count(id: String, include_bags: bool = false) -> int:
	var n := carry.count(id)
	if include_bags:
		for b in bags():
			n += b.count(id)
	return n


## 能当材料消耗的数量（与 remove 同一口径，只数普通叠，审查 0016 F3）；include_bags 时连同已装备袋子里的。
func consumable_count(id: String, include_bags: bool = false) -> int:
	var n := carry.consumable_count(id)
	if include_bags:
		for b in bags():
			n += b.consumable_count(id)
	return n


## 放进随身包，返回放不下的个数（调用方负责处理去向，不能悄悄丢掉；采集的三路去向在 B1）。
func add(id: String, n: int = 1) -> int:
	return carry.add(id, n)


## 从随身包取走，够才取。
func remove(id: String, n: int = 1) -> bool:
	return carry.remove(id, n)


## 数量是否为严格正整数（允许 JSON 的 1.0），且不超过 MAX_COUNT。
static func valid_count(v: Variant) -> bool:
	if not (typeof(v) in [TYPE_INT, TYPE_FLOAT]):
		return false
	var f := float(v)
	return is_finite(f) and f == floorf(f) and f >= 1.0 and f <= float(MAX_COUNT)


## 待领取里 id 还能再记多少个（单种上限 MAX_COUNT；物品不存在时为 0）。
func stash_room(id: String) -> int:
	return MAX_COUNT - int(pending.get(id, 0)) if catalog.has(id) else 0


## 记进待领取，返回记不下的个数（到上限或物品不存在；调用方必须处理，不能悄悄截断，审查 0046 F4）。
func stash(id: String, n: int) -> int:
	if n < 1:
		return 0
	var put := mini(n, stash_room(id))
	if put > 0:
		InventoryTx.note_pending_change(self)
		pending[id] = int(pending.get(id, 0)) + put
	return n - put


## 把待领取尽量收进随身包，返回这次收回的 id -> 数量（收回的从待领取里减掉，不会重复领取）。
func claim_pending() -> Dictionary:
	var got := {}
	if pending.is_empty():
		return got
	InventoryTx.note_pending_change(self)
	var keys: Array = pending.keys()
	keys.sort()
	for id: String in keys:
		var n: int = pending[id]
		var want := mini(n, carry.space_for(id))
		var put := want - carry.add(id, want)
		if put > 0:
			got[id] = put
			if put >= n:
				pending.erase(id)
			else:
				pending[id] = n - put
	return got


## 制作与交换的底座：从随身包取走 take（id -> 数量），再放进 give（id -> 数量）。
## 先校验全部输入（id 存在、数量为严格正整数），任何一项不合法都不动库存（审查 0010 F5）；
## 再先扣料后放产物（满包用掉最后一叠也能放下成品），任何一步不成整体退回。返回错误信息，"" 表示成功。
func exchange(take: Dictionary, give: Dictionary) -> String:
	for part: Array in [[take, "消耗"], [give, "产出"]]:
		var dict: Dictionary = part[0]
		for k: Variant in dict:
			if typeof(k) != TYPE_STRING and typeof(k) != TYPE_STRING_NAME:
				return "%s的物品 id 不是字符串：%s" % [part[1], str(k)]
			if not catalog.has(str(k)):
				return "%s的物品 %s 不存在" % [part[1], str(k)]
			if not valid_count(dict[k]):
				return "%s的物品 %s 数量 %s 不是正整数" % [part[1], str(k), str(dict[k])]
	return InventoryTx.run([self], func() -> String:
		for k: Variant in take:
			var id := str(k)
			if not carry.remove(id, int(take[k])):
				return "材料不足：%s" % id
		for k: Variant in give:
			var id := str(k)
			if catalog.is_retired(id):
				return "不能产出 %s" % id
			if carry.add(id, int(give[k])) > 0:
				return "随身包放不下 %s" % id
		return "")


## 把 src 第 i 格整叠移到 dst 第 j 格（存取、替换、卸下）。j < 0 表示 dst 里任意合法位置。
## 目标空：移过去；同种普通物品：补到满，余下留在原处；否则两格互换（双方都要合法）。
## 失败时两边都不变。返回错误信息，"" 表示成功。
static func move(src: ItemContainer, i: int, dst: ItemContainer, j: int = -1) -> String:
	var a := src.at(i)
	if a == null:
		return "这一格是空的"
	if src == dst and i == j:
		return ""
	var why := dst.refuse_reason(a)
	if why != "":
		return why
	if j < 0:
		if src == dst:
			return ""
		if not dst.add_stack(a):
			return "放不下"
		src.slots[i] = null
		return ""
	if j >= dst.size():
		return "格位不存在"
	var b := dst.at(j)
	if b == null:
		dst.slots[j] = a
		src.slots[i] = null
		return ""
	if b.can_merge(a) and b.count < dst.catalog.stack_max(b.id):
		var put := mini(a.count, dst.catalog.stack_max(b.id) - b.count)
		b.count += put
		a.count -= put
		if a.count <= 0:
			src.slots[i] = null
		return ""
	why = src.refuse_reason(b)
	if why != "":
		return "无法互换：" + why
	dst.slots[j] = a
	src.slots[i] = b
	return ""


## 装备 src 第 i 格的物品：放进对应种类的空装备位；都满时与第一格互换（替换）。
func equip_from(src: ItemContainer, i: int) -> String:
	var a := src.at(i)
	if a == null:
		return "这一格是空的"
	var kind := catalog.equip_slot(a.id)
	if kind == "" or not equip.has(kind):
		return "%s 不能装备" % a.id
	var slot: ItemContainer = equip[kind]
	var j := slot.first_free()
	return move(src, i, slot, j if j >= 0 else 0)


## 卸下 kind 装备位第 i 格到 dst（默认随身包）的空格。装着东西的袋子整体卸下。
func unequip(kind: String, i: int, dst: ItemContainer = null) -> String:
	if not equip.has(kind):
		return "没有装备位 %s" % kind
	var to := dst if dst != null else carry
	var j := to.first_free()
	if j < 0:
		return "没有空格"
	return move(equip[kind], i, to, j)


## 全部物品总数（含装备与袋内），守恒检查用。
func tally() -> Dictionary:
	var out := {}
	for c: Variant in roots():
		(c as ItemContainer).tally_into(out)
	for id: String in pending:
		out[id] = int(out.get(id, 0)) + int(pending[id])
	return out


func to_dict() -> Dictionary:
	var eq := {}
	for kind: String in equip_kinds:
		eq[kind] = (equip[kind] as ItemContainer).to_dict()
	var pend := {}
	var keys: Array = pending.keys()
	keys.sort()
	for id: String in keys:
		pend[id] = pending[id]
	return {"version": FORMAT_VERSION, "layout": layout_id, "carry": carry.to_dict(), "equip": eq, "pending": pend}


## 从存档恢复：先读进临时对象，全部合法才替换自己。返回错误信息，"" 表示成功。
## - 当前格式（allow_legacy 为 false）：version、carry、equip、pending 都必须在，且类型正确；字段缺失与
##   明确的空表区别对待，缺失一律拒绝（审查 0010 F3），不当成空包加载。
## - {"legacy_counts": {id: n}}：只有从角色档 v4 及更早迁移来时才接受（allow_legacy），按堆叠放进随身包；
##   放不下或物品不存在时拒绝（原档不动，见 CharacterSave 迁移）。legacy_counts 与新格式字段混用一律拒绝。
## - 存档里有、当前布局里没有的装备位：空的忽略，有东西则拒绝（不悄悄丢物品）。
func apply_dict(d: Variant, allow_legacy: bool = false) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "随身储物格式错误"
	var tmp := Inventory.from_layout(catalog, layout_id)
	if (d as Dictionary).has("legacy_counts"):
		if not allow_legacy:
			return "当前版本的存档不应带旧格式 legacy_counts"
		for k: String in ["version", "carry", "equip", "pending"]:
			if (d as Dictionary).has(k):
				return "旧格式 legacy_counts 与新格式字段 %s 混用" % k
		var lc: Variant = d["legacy_counts"]
		if typeof(lc) != TYPE_DICTIONARY:
			return "旧档物品格式错误"
		var keys: Array = (lc as Dictionary).keys()
		keys.sort()
		for k: Variant in keys:
			var id := str(k)
			var n_raw: Variant = lc[k]
			if not (typeof(n_raw) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(n_raw)) or float(n_raw) != floorf(float(n_raw)):
				return "旧档物品 %s 的数量不是整数" % id
			var n := int(n_raw)
			if n <= 0:
				continue
			if not catalog.has(id):
				return "旧档物品 %s 在当前数据中不存在" % id
			if tmp.carry.add(id, n) > 0:
				return "旧档物品 %s 共 %d 个，随身包放不下" % [id, n]
		_take(tmp)
		return ""
	for k: String in ["version", "carry", "equip", "pending"]:
		if not (d as Dictionary).has(k):
			return "缺少字段 %s" % k
	var v_raw: Variant = d["version"]
	if not (typeof(v_raw) in [TYPE_INT, TYPE_FLOAT]) or float(v_raw) != float(FORMAT_VERSION):
		return "随身储物版本 %s 不受支持" % str(v_raw)
	var err := tmp.carry.apply_dict(d["carry"])
	if err != "":
		return "随身包：" + err
	var eq: Variant = d["equip"]
	if typeof(eq) != TYPE_DICTIONARY:
		return "装备位格式错误"
	# 布局里的每个装备位都必须在档里（明确为空写成空表）；缺失可能是坏档，不能当成空位加载（审查 0011 F1）。
	# 布局以后新增装备位时，由角色档版本迁移补上空表。
	for kind: String in tmp.equip_kinds:
		if not (eq as Dictionary).has(kind):
			return "缺少装备位 %s" % kind
	for k: Variant in eq:
		var kind := str(k)
		if not tmp.equip.has(kind):
			var list: Variant = (eq[k] as Dictionary).get("stacks", []) if typeof(eq[k]) == TYPE_DICTIONARY else null
			if typeof(list) == TYPE_ARRAY and (list as Array).is_empty():
				continue
			return "存档里的装备位 %s 当前版本没有，且装着物品" % kind
		err = (tmp.equip[kind] as ItemContainer).apply_dict(eq[k])
		if err != "":
			return "装备位 %s：%s" % [kind, err]
	var pd: Variant = d["pending"]
	if typeof(pd) != TYPE_DICTIONARY:
		return "待领取格式错误"
	for k: Variant in pd:
		if not catalog.has(str(k)):
			return "待领取的物品 %s 在当前数据中不存在" % str(k)
		if not valid_count(pd[k]):
			return "待领取的物品 %s 数量不是正整数" % str(k)
		tmp.pending[str(k)] = int(pd[k])
	_take(tmp)
	return ""


## 用 other（同布局）的内容替换自己的内容；对象身份不变，界面持有的引用仍有效。
func assign_from(other: Inventory) -> void:
	_take(other)


func _take(other: Inventory) -> void:
	InventoryTx.note_pending_change(self)
	pending = other.pending
	carry.assign_from(other.carry)
	for kind: String in equip_kinds:
		(equip[kind] as ItemContainer).assign_from(other.equip[kind])
