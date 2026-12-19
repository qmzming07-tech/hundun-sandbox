class_name WorldFacilities
extends RefCounted
## 留在世界里的设施（引灵灯、归息台……，B2c1，ADR 0016）：按占用的格子登记，随世界档保存（v6，facilities）。
##
## 设施不是方块：所在格的前景保持为空，设施独立登记（与世界容器相同的做法），所以化尘、托举、建造都按“格子被占用”
## 处理，而不会把设施当方块化掉或复制。每个设施有稳定 ID（wf_ + 序号）、锚点（左上角，横向按环绕规整）、
## 占地大小（来自物品表 places.size）、种类（物品 id）与放置者（角色 id，供“营造”行为核对，不限制谁能拆）。
## 功能由数据决定：places.light 照亮、places.respawn 可作重生点（B3 死亡时选择）。以后加设施只改物品表。

class Entry extends RefCounted:
	var id: String
	var kind: String
	var cell: Vector2i      # 锚点（左上角），横向已规整
	var size: Vector2i
	var owner: String

	func light_radius(p_catalog: ItemCatalog) -> float:
		var l: Variant = p_catalog.facility_spec(kind).get("light")
		return float((l as Dictionary).get("radius", 0.0)) if typeof(l) == TYPE_DICTIONARY else 0.0

	func is_respawn(p_catalog: ItemCatalog) -> bool:
		return bool(p_catalog.facility_spec(kind).get("respawn", false))


## 一个世界最多多少个设施（防止坏档或误操作撑爆存档）
const MAX_FACILITIES := 4096

var catalog: ItemCatalog
var shape: WorldShape
var _entries: Array[Entry] = []
var _by_cell: Dictionary = {}   # 规整后的格子 -> Entry
var _next := 1


func _init(p_catalog: ItemCatalog, p_shape: WorldShape) -> void:
	catalog = p_catalog
	shape = p_shape


func _key(c: Vector2i) -> Vector2i:
	return Vector2i(shape.wrap_x(c.x), c.y)


func size() -> int:
	return _entries.size()


func entries() -> Array[Entry]:
	return _entries.duplicate()


## 占着 cell 的设施；没有时为 null。
func at(cell: Vector2i) -> Entry:
	return _by_cell.get(_key(cell))


## 锚点 anchor、大小 sz 的设施占的格子（可视坐标，从左上到右下）。
static func footprint(anchor: Vector2i, sz: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in sz.y:
		for dx in sz.x:
			out.append(anchor + Vector2i(dx, dy))
	return out


## 能否在 anchor 放 kind（只看设施表自己的规则：种类、上下边界、和别的设施重叠、数量上限）。
## 地形、世界容器、承托由放置规则（FacilityPlacer）检查。返回原因，"" 表示可以。
func add_error(anchor: Vector2i, kind: String) -> String:
	var spec := catalog.facility_spec(kind)
	if spec.is_empty():
		return "%s 不是设施" % kind
	if _entries.size() >= MAX_FACILITIES:
		return "设施已达上限 %d" % MAX_FACILITIES
	var sz := catalog.world_footprint(kind)
	if sz.x > shape.width_cells:
		return "设施比世界还宽"
	for c in footprint(anchor, sz):
		if c.y < 0 or c.y >= shape.height_cells:
			return "越出世界上下边界"
		if _by_cell.has(_key(c)):
			return "与另一个设施重叠"
	return ""


## 登记一个设施。条件不满足时返回 null，不登记、不消耗 ID。
func add(anchor: Vector2i, kind: String, owner: String) -> Entry:
	if add_error(anchor, kind) != "":
		return null
	var e := Entry.new()
	e.id = "wf_%d" % _next
	_next += 1
	e.kind = kind
	e.cell = _key(anchor)
	e.size = catalog.world_footprint(kind)
	e.owner = owner
	_insert(e)
	return e


func _insert(e: Entry) -> void:
	_entries.append(e)
	for c in footprint(e.cell, e.size):
		_by_cell[_key(c)] = e


## 拆掉一个设施（只改登记；物品去向由放置规则处理）。返回是否拆了。
func remove(e: Entry) -> bool:
	if e == null or not _entries.has(e):
		return false
	_entries.erase(e)
	for c in footprint(e.cell, e.size):
		_by_cell.erase(_key(c))
	return true


## 可作重生点的设施（B3 死亡时选择；只在死亡时选，不提供主动传送）。
func respawn_points() -> Array[Entry]:
	var out: Array[Entry] = []
	for e in _entries:
		if e.is_respawn(catalog):
			out.append(e)
	return out


## 世界里设施物品的数量（守恒检查用：放下的设施仍算一件物品）。
func tally() -> Dictionary:
	var out := {}
	for e in _entries:
		out[e.kind] = int(out.get(e.kind, 0)) + 1
	return out


func to_array() -> Array:
	var out: Array = []
	for e in _entries:
		out.append({"id": e.id, "kind": e.kind, "cell": [e.cell.x, e.cell.y], "owner": e.owner})
	return out


## 当前状态能否成为一次有效提交（与读档同一套检查）。返回错误，"" 表示可以。
func validate() -> String:
	return WorldFacilities.new(catalog, shape).apply_array(to_array())


## 从世界档读入（先读进临时表，全部合法才替换）。返回错误信息，"" 表示成功。
## 占地大小不进存档，按当前物品表计算；种类在当前数据里不是设施、坐标不是有限整数、越界、重叠都拒绝。
func apply_array(list: Variant) -> String:
	if typeof(list) != TYPE_ARRAY:
		return "设施格式错误"
	if (list as Array).size() > MAX_FACILITIES:
		return "设施数量超过上限 %d" % MAX_FACILITIES
	var tmp := WorldFacilities.new(catalog, shape)
	var ids := {}
	var next := 1
	for d: Variant in list:
		if typeof(d) != TYPE_DICTIONARY:
			return "设施条目格式错误"
		var id := str(d.get("id", ""))
		var n := id.trim_prefix("wf_")
		if not id.begins_with("wf_") or not n.is_valid_int() or ids.has(id):
			return "设施 ID 缺失、格式错误或重复：%s" % id
		ids[id] = true
		next = maxi(next, int(n) + 1)
		var c: Variant = d.get("cell")
		if typeof(c) != TYPE_ARRAY or (c as Array).size() != 2:
			return "设施 %s 的位置格式错误" % id
		var cx: Variant = WorldContainers._coord(c[0])
		var cy: Variant = WorldContainers._coord(c[1])
		if cx == null or cy == null:
			return "设施 %s 的位置不是有限整数：%s" % [id, str(c)]
		var owner: Variant = d.get("owner", "")
		if typeof(owner) != TYPE_STRING:
			return "设施 %s 的放置者格式错误" % id
		var kind := str(d.get("kind", ""))
		var anchor := Vector2i(int(cx), int(cy))
		var why := tmp.add_error(anchor, kind)
		if why != "":
			return "设施 %s：%s" % [id, why]
		var e := Entry.new()
		e.id = id
		e.kind = kind
		e.cell = tmp._key(anchor)
		e.size = catalog.world_footprint(kind)
		e.owner = owner
		tmp._insert(e)
	_entries = tmp._entries
	_by_cell = tmp._by_cell
	_next = next
	return ""
