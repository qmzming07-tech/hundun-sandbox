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


## 放进随身包，返回放不下的个数（调用方负责处理去向，不能悄悄丢掉；采集的三路去向在 B1）。
func add(id: String, n: int = 1) -> int:
	return carry.add(id, n)


## 从随身包取走，够才取。
func remove(id: String, n: int = 1) -> bool:
	return carry.remove(id, n)


## 制作与交换的底座：从随身包取走 take（id -> 数量），再放进 give（id -> 数量）。
## 先扣料后放产物（满包用掉最后一叠也能放下成品），任何一步不成整体退回。返回错误信息，"" 表示成功。
func exchange(take: Dictionary, give: Dictionary) -> String:
	return InventoryTx.run(roots(), func() -> String:
		for id: String in take:
			if not carry.remove(id, int(take[id])):
				return "材料不足：%s" % id
		for id: String in give:
			if not catalog.has(id) or catalog.is_retired(id):
				return "不能产出 %s" % id
			if carry.add(id, int(give[id])) > 0:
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
	return out


func to_dict() -> Dictionary:
	var eq := {}
	for kind: String in equip_kinds:
		eq[kind] = (equip[kind] as ItemContainer).to_dict()
	return {"version": FORMAT_VERSION, "layout": layout_id, "carry": carry.to_dict(), "equip": eq}


## 从存档恢复：先读进临时对象，全部合法才替换自己。返回错误信息，"" 表示成功。
## - {"legacy_counts": {id: n}}：A2 之前的旧档（角色档 v4 及更早）只记了各物品数量，按堆叠放进随身包；
##   放不下或物品不存在时拒绝（原档不动，见 CharacterSave 迁移）。
## - 存档里有、当前布局里没有的装备位：空的忽略，有东西则拒绝（不悄悄丢物品）。
func apply_dict(d: Variant) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "随身储物格式错误"
	var tmp := Inventory.from_layout(catalog, layout_id)
	if (d as Dictionary).has("legacy_counts"):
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
	var v_raw: Variant = d.get("version", FORMAT_VERSION)
	if not (typeof(v_raw) in [TYPE_INT, TYPE_FLOAT]) or int(v_raw) != FORMAT_VERSION:
		return "随身储物版本 %s 不受支持" % str(v_raw)
	var err := tmp.carry.apply_dict(d.get("carry", {}))
	if err != "":
		return "随身包：" + err
	var eq: Variant = d.get("equip", {})
	if typeof(eq) != TYPE_DICTIONARY:
		return "装备位格式错误"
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
	_take(tmp)
	return ""


func _take(other: Inventory) -> void:
	carry.assign_from(other.carry)
	for kind: String in equip_kinds:
		(equip[kind] as ItemContainer).assign_from(other.equip[kind])
