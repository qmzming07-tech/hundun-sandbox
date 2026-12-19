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
	if ids_exhausted():
		return "设施编号已用尽"
	var sz := catalog.world_footprint(kind)
	if sz.x > shape.width_cells:
		return "设施比世界还宽"
	for c in footprint(anchor, sz):
		if c.y < 0 or c.y >= shape.height_cells:
			return "越出世界上下边界"
		if _by_cell.has(_key(c)):
			return "与另一个设施重叠"
	return ""


## 下一个要分配的序号已超出合法范围（读到上限序号 MAX_SEQ 的档之后）：不能再登记新设施，否则会写出读不回来的 ID
## （审查 0022 F1）。分配与读档用同一个范围（_seq）。
func ids_exhausted() -> bool:
	return _next > MAX_SEQ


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


## 设施 ID 的序号：必须是 "wf_" 加规范的正整数（不带符号、前导零），且不超过 MAX_SEQ；不合法返回 -1（审查 0021 F4）。
const MAX_SEQ := 2147483646


static func _seq(id: Variant) -> int:
	if typeof(id) != TYPE_STRING or not (id as String).begins_with("wf_"):
		return -1
	var n := (id as String).trim_prefix("wf_")
	if n.is_empty() or n.length() > 10 or not n.is_valid_int() or n.begins_with("0") or n.begins_with("+") or n.begins_with("-"):
		return -1
	var v := n.to_int()
	return v if v >= 1 and v <= MAX_SEQ else -1


## 设施与世界其它部分的冲突（读档、写档前共用，审查 0021 F2、F3）：占地每格前景必须为空、不能有世界容器。
## 下方承托不检查（作者定：失去承托的设施悬浮原地，照样可读）。返回错误，"" 表示没有冲突。
func world_error(grid: WorldGrid, containers: WorldContainers) -> String:
	for e in _entries:
		for c in footprint(e.cell, e.size):
			if containers != null and containers.at(c) != null:
				return "设施 %s 与世界容器 %s 重叠" % [e.id, containers.at(c).id]
			if grid != null and grid.get_fg(c.x, c.y) != TileRegistry.AIR:
				return "设施 %s 的占地 (%d, %d) 里有方块" % [e.id, shape.wrap_x(c.x), c.y]
	return ""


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
		var id: Variant = d.get("id")
		var seq := _seq(id)
		if seq < 1 or ids.has(id):
			return "设施 ID 缺失、格式错误或重复：%s" % str(id)
		ids[id] = true
		next = maxi(next, seq + 1)
		var c: Variant = d.get("cell")
		if typeof(c) != TYPE_ARRAY or (c as Array).size() != 2:
			return "设施 %s 的位置格式错误" % id
		var cx: Variant = WorldContainers._coord(c[0])
		var cy: Variant = WorldContainers._coord(c[1])
		if cx == null or cy == null:
			return "设施 %s 的位置不是有限整数：%s" % [id, str(c)]
		# owner 必须写出来（显式空串表示没有放置者，仍然接受），缺失不按空串补（审查 0021 F4）
		if not d.has("owner") or typeof(d["owner"]) != TYPE_STRING:
			return "设施 %s 缺少放置者或格式错误" % id
		var owner: String = d["owner"]
		var kind := str(d.get("kind", ""))
		var anchor := Vector2i(int(cx), int(cy))
		var why := tmp.add_error(anchor, kind)
		if why != "":
			return "设施 %s：%s" % [str(id), why]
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
