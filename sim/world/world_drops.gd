class_name WorldDrops
extends RefCounted
## 世界掉落（B1，规格书 v0.9 第 3 章“破坏动作无法保留时按类别合并为世界掉落”）：落在世界里的物品堆，
## 随世界档保存（世界档 v4），与角色无关；换角色进同一世界看到的是同一堆。
##
## - 来源：全力化尘（破坏动作）的产物、击杀敌人后随身包放不下的余物、其他“不应发生”的入包失败兜底。
##   有了世界掉落以后，新产出一律不再进角色的待领取 pending（pending 只剩旧档里已有的内容，照旧自动收回）。
## - 合并：同一类别（物品 category）的新掉落落在已有掉落 MERGE_RADIUS 格以内时并进那一堆，否则新建一堆。
##   一堆只装一个类别，里面按物品 id 计数。
## - 拾取：修士身体中心离一堆不超过 PICKUP_RADIUS 格时，按物品 id 顺序尽量放进随身包；
##   放进去多少就从这一堆减去多少，在同一次调用里完成（拾取和移除同一次提交），放不下的留在原地。
## - 横向坐标按世界环绕规整，接缝两侧是同一堆。坐标与 WorldContainers 用同一条校验规则。
## 以后的“明确消散计时”、死亡掉落（B3，绑定角色与掉落实例）可以在 Entry 上加字段并升世界档版本。

const DEATH := "death.v1"
const MERGE_RADIUS := 3.0
const PICKUP_RADIUS := 1.75
## 单堆单种物品的数量上限（防坏档溢出；与 Inventory.MAX_COUNT 一致）
const MAX_COUNT := 1 << 30


class Entry extends RefCounted:
	var id: String
	var cell: Vector2i
	var category: String
	var owner := ""
	var world := ""
	## 物品 id -> 数量（严格正整数）
	var items: Dictionary = {}

	func total() -> int:
		var n := 0
		for k: String in items:
			n += int(items[k])
		return n


var catalog: ItemCatalog
var shape: WorldShape
var _entries: Array[Entry] = []
var _next := 1


func _init(p_catalog: ItemCatalog, p_shape: WorldShape) -> void:
	catalog = p_catalog
	shape = p_shape


func size() -> int:
	return _entries.size()


func entries() -> Array[Entry]:
	return _entries.duplicate()


func _key(cell: Vector2i) -> Vector2i:
	return Vector2i(shape.wrap_x(cell.x), cell.y)


func _dist(a: Vector2, b: Vector2) -> float:
	return Vector2(shape.delta_x(a.x, b.x), b.y - a.y).length()


static func _center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x + 0.5, cell.y + 0.5)


## 遗落包使用独立类别 death.v1，旧读档器因类别不符而拒绝，不能按普通散落物领取。
## 在 cell 放下 n 个 item_id。返回所在的那一堆；物品不存在、数量不合法或位置越界时返回 null，什么都不改。
## 调用方拿到 null 必须自己保留物品（不能当作已经放下）。
func add(cell: Vector2i, item_id: String, n: int) -> Entry:
	if n <= 0 or n > MAX_COUNT or not catalog.has(item_id):
		return null
	var c := _key(cell)
	if c.y < 0 or c.y >= shape.height_cells:
		return null
	var cat := catalog.category(item_id)
	var best: Entry = null
	var best_d := INF
	for e in _entries:
		if e.category != cat:
			continue
		var d := _dist(_center(e.cell), _center(c))
		if d <= MERGE_RADIUS and d < best_d and int(e.items.get(item_id, 0)) + n <= MAX_COUNT:
			best = e
			best_d = d
	if best == null:
		best = Entry.new()
		best.id = "wd_%d" % _next
		_next += 1
		best.cell = c
		best.category = cat
		_entries.append(best)
	best.items[item_id] = int(best.items.get(item_id, 0)) + n
	return best


## 把 center（格坐标，连续值）附近的掉落尽量收进 inv 的随身包。返回 物品 id -> 实际收进的数量。
func leave_stones(cell: Vector2i, inv: Inventory, owner: String, world: String) -> Entry:
	if owner.is_empty() or world.is_empty() or InventoryTx.covering(inv):
		return null
	var e := Entry.new()
	e.cell = _key(cell)
	e.cell.y = clampi(e.cell.y, 0, shape.height_cells - 1)
	e.category = DEATH
	e.owner = owner
	e.world = world
	var carry := {}
	for item: String in catalog.ids():
		if catalog.category(item) == "lingshi":
			carry[item] = inv.consumable_count(item)
	e.items = DeathLoss.resolve_dict({"carry": carry}).drops
	if e.items.is_empty():
		return null
	var err := InventoryTx.run([inv], func() -> String:
		for item: String in e.items:
			if not inv.remove(item, e.items[item]):
				return "missing"
		e.id = "wd_death_" + Crypto.new().generate_random_bytes(16).hex_encode()
		_entries.append(e)
		return "")
	return e if err == "" else null


func pickup(center: Vector2, inv: Inventory, owner: String = "", world: String = "") -> Dictionary:
	var got := {}
	if inv == null or InventoryTx.covering(inv):
		return got
	var keep: Array[Entry] = []
	for e in _entries:
		if e.category == DEATH and (owner != e.owner or world != e.world):
			keep.append(e)
			continue
		if _dist(_center(e.cell), center) <= PICKUP_RADIUS:
			var ids := e.items.keys()
			ids.sort()
			for id: String in ids:
				var n := int(e.items[id])
				var left := inv.add(id, n)
				if left < n:
					got[id] = int(got.get(id, 0)) + n - left
				if left > 0:
					e.items[id] = left
				else:
					e.items.erase(id)
		if not e.items.is_empty():
			keep.append(e)
	_entries = keep
	return got


## 世界里所有掉落的物品总数（守恒检查用）。
func tally() -> Dictionary:
	var out := {}
	for e in _entries:
		for id: String in e.items:
			out[id] = int(out.get(id, 0)) + int(e.items[id])
	return out


func to_array() -> Array:
	var out: Array = []
	for e in _entries:
		var items := {}
		var ids := e.items.keys()
		ids.sort()
		for id: String in ids:
			items[id] = int(e.items[id])
		var row := {"id": e.id, "cell": [e.cell.x, e.cell.y], "category": e.category, "items": items}
		if e.category == DEATH:
			row["owner"] = e.owner
			row["world"] = e.world
		out.append(row)
	return out


## 当前状态能否读回（存档前调用，读不回来的状态不得成为最新提交）。返回错误，"" 表示可以。
func validate(expected_world: String = "") -> String:
	return WorldDrops.new(catalog, shape).apply_array(to_array(), expected_world)


## 从世界档读入（先读进临时表，全部合法才替换）。返回错误信息，"" 表示成功。
## 物品必须在当前数据里存在、数量是严格正整数、类别与物品一致；空堆拒绝（存档不会写出空堆）。
func apply_array(list: Variant, expected_world: String = "") -> String:
	if typeof(list) != TYPE_ARRAY:
		return "世界掉落格式错误"
	var tmp: Array[Entry] = []
	var ids := {}
	var next := 1
	for d: Variant in list:
		if typeof(d) != TYPE_DICTIONARY:
			return "世界掉落条目格式错误"
		var id := str(d.get("id", ""))
		if not id.begins_with("wd_") or ids.has(id):
			return "世界掉落 ID 缺失或重复：%s" % id
		ids[id] = true
		var num := id.trim_prefix("wd_")
		if num.is_valid_int():
			next = maxi(next, int(num) + 1)
		var c: Variant = d.get("cell")
		if typeof(c) != TYPE_ARRAY or (c as Array).size() != 2:
			return "世界掉落 %s 的位置格式错误" % id
		var cx: Variant = WorldContainers._coord(c[0])
		var cy: Variant = WorldContainers._coord(c[1])
		if cx == null or cy == null:
			return "世界掉落 %s 的位置不是有限整数：%s" % [id, str(c)]
		var cell := _key(Vector2i(int(cx), int(cy)))
		if cell.y < 0 or cell.y >= shape.height_cells:
			return "世界掉落 %s 的纵向位置越界" % id
		var items: Variant = d.get("items")
		if typeof(items) != TYPE_DICTIONARY or (items as Dictionary).is_empty():
			return "世界掉落 %s 没有物品" % id
		var e := Entry.new()
		e.id = id
		e.cell = cell
		e.category = str(d.get("category", ""))
		if e.category == DEATH:
			if not id.begins_with("wd_death_") or not (d.get("owner") is String) or not (d.get("world") is String):
				return "遗落灵石缺少归属"
			e.owner = d.owner
			e.world = d.world
			if e.owner.is_empty() or e.world.is_empty() or (expected_world != "" and expected_world != e.world):
				return "遗落灵石归属错误"
		elif id.begins_with("wd_death_") or d.has("owner") or d.has("world"):
			return "掉落类别与归属不匹配"
		for item: Variant in items:
			var iid := str(item)
			if not catalog.has(iid):
				return "世界掉落 %s 的物品 %s 在当前数据中不存在" % [id, iid]
			if catalog.category(iid) != ("lingshi" if e.category == DEATH else e.category):
				return "世界掉落 %s 的物品 %s 类别与这一堆（%s）不符" % [id, iid, e.category]
			if not Inventory.valid_count(items[item]):
				return "世界掉落 %s 的物品 %s 数量不合法" % [id, iid]
			e.items[iid] = int(items[item])
		tmp.append(e)
	_entries = tmp
	_next = next
	return ""
