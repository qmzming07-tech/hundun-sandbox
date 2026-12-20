class_name WorldContainers
extends RefCounted
## 留在世界里的容器（岩匣等）：按格子位置登记，随世界档保存，与角色无关（规格书 T05“箱留世界”，ADR 0012）。
##
## 每个容器有稳定 ID（世界内唯一，wc_ + 序号）、所在格、物品种类（items 表里带 places.world_container 的条目）
## 与一块 ItemContainer。放置与拆除时的材料、保护区与掉落在 B2 接入；这里只管登记、查找与存档。
## 横向坐标按世界环绕规整，接缝两侧是同一个容器。
## 占地（作者 2026-12-20：岩匣 2×1）：cell 为左上角锚点，size 取自物品表 places.size；占地内任何一格都能找到这个容器。
## 存档写 size；没有 size 的旧条目（2×1 之前放下的岩匣）按 1×1 读入并保持 1×1，不挤占旁边已有的东西。

## 一个世界容器。
class Entry extends RefCounted:
	var id: String
	var cell: Vector2i
	var kind: String
	var container: ItemContainer
	## 占地格数（宽、高），锚点为左上角
	var size := Vector2i.ONE


var catalog: ItemCatalog
var shape: WorldShape
var _by_cell: Dictionary = {}   # 锚点 Vector2i -> Entry
var _cover: Dictionary = {}     # 占地内每一格 Vector2i -> Entry
var _next := 1

## 存档坐标分量的绝对值上限（横向规整前）
const COORD_LIMIT := 2147483647.0


func _init(p_catalog: ItemCatalog, p_shape: WorldShape) -> void:
	catalog = p_catalog
	shape = p_shape


func _key(cell: Vector2i) -> Vector2i:
	return Vector2i(shape.wrap_x(cell.x), cell.y)


func size() -> int:
	return _by_cell.size()


## cell 所在的容器（占地内任何一格都算）；没有返回 null。
func at(cell: Vector2i) -> Entry:
	return _cover.get(_key(cell))


## 容器占的全部格子（横向已规整）。
func cells_of(e: Entry) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in e.size.y:
		for dx in e.size.x:
			out.append(_key(e.cell + Vector2i(dx, dy)))
	return out


## 占地 size 能否放在锚点 cell：每格纵向不越界、横向不超过一圈、不与 cover 里已有的格子重叠。返回原因，"" 表示可以。
func _fit_error(cell: Vector2i, sz: Vector2i, cover: Dictionary) -> String:
	if sz.x < 1 or sz.y < 1 or sz.x > shape.width_cells:
		return "占地 %s 不合法" % str(sz)
	for dy in sz.y:
		for dx in sz.x:
			var c := _key(cell + Vector2i(dx, dy))
			var why := cell_error(c)
			if why != "":
				return why
			if cover.has(c):
				return "与另一个容器重叠"
	return ""


func entries() -> Array[Entry]:
	var out: Array[Entry] = []
	for e: Entry in _by_cell.values():
		out.append(e)
	out.sort_custom(func(a: Entry, b: Entry) -> bool: return a.id < b.id)
	return out


## 坐标能不能放世界容器（创建、读档、存档前共用同一条规则，审查 0010 F1）：纵向必须在 [0, height_cells)，
## 横向任意（按环绕规整）。返回原因，"" 表示可以。
func cell_error(cell: Vector2i) -> String:
	if cell.y < 0 or cell.y >= shape.height_cells:
		return "纵向位置 %d 越界（0–%d）" % [cell.y, shape.height_cells - 1]
	return ""


## 存档里的坐标分量：必须是有限的整数值（允许 JSON 的 3.0），且在 32 位可表示范围内。不合法返回 null。
static func _coord(v: Variant) -> Variant:
	if not (typeof(v) in [TYPE_INT, TYPE_FLOAT]):
		return null
	var f := float(v)
	if not is_finite(f) or f != floorf(f) or absf(f) > COORD_LIMIT:
		return null
	return int(f)


## 在 cell 建一个 kind 种类的空容器。返回新容器；位置越界、已有容器或 kind 不能成为世界容器时返回 null，
## 且不登记、不消耗 ID。
func create(cell: Vector2i, kind: String) -> Entry:
	var spec := catalog.world_container_spec(kind)
	var sz := catalog.world_footprint(kind)
	if spec.is_empty() or _fit_error(cell, sz, _cover) != "":
		return null
	var e := Entry.new()
	e.id = "wc_%d" % _next
	_next += 1
	e.cell = _key(cell)
	e.kind = kind
	e.size = sz
	e.container = ItemContainer.from_spec(catalog, spec)
	_by_cell[e.cell] = e
	for c in cells_of(e):
		_cover[c] = e
	return e


## 拆掉 cell 的容器。只拆空的（有东西时返回 false，内容的去向由 B2 的拆除规则决定，不能悄悄丢掉）。
func remove(cell: Vector2i) -> bool:
	var e := at(cell)
	if e == null or not e.container.is_empty():
		return false
	_by_cell.erase(e.cell)
	for c in cells_of(e):
		_cover.erase(c)
	return true


## 当前状态能否成为一次有效提交：与读档同一套检查（位置、重叠、ID、种类）。返回错误，"" 表示可以。
## 存档前调用：读不回来的状态不得写成最新提交（审查 0010 F1）。
func validate() -> String:
	var probe := WorldContainers.new(catalog, shape)
	return probe.apply_array(to_array())


## 世界里所有容器内物品的总数（守恒检查用）。
func tally() -> Dictionary:
	var out := {}
	for e: Entry in _by_cell.values():
		e.container.tally_into(out)
	return out


func to_array() -> Array:
	var out: Array = []
	for e in entries():
		out.append({"id": e.id, "cell": [e.cell.x, e.cell.y], "size": [e.size.x, e.size.y], "kind": e.kind,
			"items": e.container.to_dict()})
	return out


## 从世界档读入（先读进临时表，全部合法才替换）。返回错误信息，"" 表示成功。
func apply_array(list: Variant) -> String:
	if typeof(list) != TYPE_ARRAY:
		return "世界容器格式错误"
	var tmp := {}
	var cover := {}
	var next := 1
	var ids := {}
	for d: Variant in list:
		if typeof(d) != TYPE_DICTIONARY:
			return "世界容器条目格式错误"
		var id := str(d.get("id", ""))
		if not id.begins_with("wc_") or ids.has(id):
			return "世界容器 ID 缺失或重复：%s" % id
		ids[id] = true
		var n := id.trim_prefix("wc_")
		if n.is_valid_int():
			next = maxi(next, int(n) + 1)
		var c: Variant = d.get("cell")
		if typeof(c) != TYPE_ARRAY or (c as Array).size() != 2:
			return "世界容器 %s 的位置格式错误" % id
		var cx: Variant = _coord(c[0])
		var cy: Variant = _coord(c[1])
		if cx == null or cy == null:
			return "世界容器 %s 的位置不是有限整数：%s" % [id, str(c)]
		var cell := _key(Vector2i(int(cx), int(cy)))
		var why := cell_error(cell)
		if why != "":
			return "世界容器 %s 的位置越界：%s" % [id, why]
		var kind := str(d.get("kind", ""))
		var spec := catalog.world_container_spec(kind)
		if spec.is_empty():
			return "世界容器 %s 的种类 %s 在当前数据中不是容器" % [id, kind]
		# 占地：没写 size 的旧条目按 1×1；写了的只能是 1×1（旧岩匣）或物品表当前的占地
		var sz := Vector2i.ONE
		if d.has("size"):
			var sv: Variant = d["size"]
			if typeof(sv) != TYPE_ARRAY or (sv as Array).size() != 2 or _coord(sv[0]) == null or _coord(sv[1]) == null:
				return "世界容器 %s 的占地格式错误" % id
			sz = Vector2i(int(sv[0]), int(sv[1]))
			if sz != Vector2i.ONE and sz != catalog.world_footprint(kind):
				return "世界容器 %s 的占地 %s 与物品表不符" % [id, str(sz)]
		var fit := _fit_error(cell, sz, cover)
		if fit != "":
			return "世界容器 %s 的位置不合法：%s" % [id, fit]
		var e := Entry.new()
		e.id = id
		e.cell = cell
		e.kind = kind
		e.size = sz
		e.container = ItemContainer.from_spec(catalog, spec)
		var err := e.container.apply_dict(d.get("items", {}))
		if err != "":
			return "世界容器 %s：%s" % [id, err]
		tmp[cell] = e
		for dy in sz.y:
			for dx in sz.x:
				cover[_key(cell + Vector2i(dx, dy))] = e
	_by_cell = tmp
	_cover = cover
	_next = next
	return ""
