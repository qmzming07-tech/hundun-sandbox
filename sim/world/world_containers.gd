class_name WorldContainers
extends RefCounted
## 留在世界里的容器（岩匣等）：按格子位置登记，随世界档保存，与角色无关（规格书 T05“箱留世界”，ADR 0012）。
##
## 每个容器有稳定 ID（世界内唯一，wc_ + 序号）、所在格、物品种类（items 表里带 places.world_container 的条目）
## 与一块 ItemContainer。放置与拆除时的材料、保护区与掉落在 B2 接入；这里只管登记、查找与存档。
## 横向坐标按世界环绕规整，接缝两侧是同一个容器。

## 一个世界容器。
class Entry extends RefCounted:
	var id: String
	var cell: Vector2i
	var kind: String
	var container: ItemContainer


var catalog: ItemCatalog
var shape: WorldShape
var _by_cell: Dictionary = {}   # Vector2i -> Entry
var _next := 1


func _init(p_catalog: ItemCatalog, p_shape: WorldShape) -> void:
	catalog = p_catalog
	shape = p_shape


func _key(cell: Vector2i) -> Vector2i:
	return Vector2i(shape.wrap_x(cell.x), cell.y)


func size() -> int:
	return _by_cell.size()


func at(cell: Vector2i) -> Entry:
	return _by_cell.get(_key(cell))


func entries() -> Array[Entry]:
	var out: Array[Entry] = []
	for e: Entry in _by_cell.values():
		out.append(e)
	out.sort_custom(func(a: Entry, b: Entry) -> bool: return a.id < b.id)
	return out


## 在 cell 建一个 kind 种类的空容器。返回新容器；位置已有容器或 kind 不能成为世界容器时返回 null。
func create(cell: Vector2i, kind: String) -> Entry:
	var spec := catalog.world_container_spec(kind)
	if spec.is_empty() or _by_cell.has(_key(cell)):
		return null
	var e := Entry.new()
	e.id = "wc_%d" % _next
	_next += 1
	e.cell = _key(cell)
	e.kind = kind
	e.container = ItemContainer.from_spec(catalog, spec)
	_by_cell[e.cell] = e
	return e


## 拆掉 cell 的容器。只拆空的（有东西时返回 false，内容的去向由 B2 的拆除规则决定，不能悄悄丢掉）。
func remove(cell: Vector2i) -> bool:
	var e := at(cell)
	if e == null or not e.container.is_empty():
		return false
	_by_cell.erase(e.cell)
	return true


## 世界里所有容器内物品的总数（守恒检查用）。
func tally() -> Dictionary:
	var out := {}
	for e: Entry in _by_cell.values():
		e.container.tally_into(out)
	return out


func to_array() -> Array:
	var out: Array = []
	for e in entries():
		out.append({"id": e.id, "cell": [e.cell.x, e.cell.y], "kind": e.kind, "items": e.container.to_dict()})
	return out


## 从世界档读入（先读进临时表，全部合法才替换）。返回错误信息，"" 表示成功。
func apply_array(list: Variant) -> String:
	if typeof(list) != TYPE_ARRAY:
		return "世界容器格式错误"
	var tmp := {}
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
		var cell := _key(Vector2i(int(c[0]), int(c[1])))
		if cell.y < 0 or cell.y >= shape.height_cells or tmp.has(cell):
			return "世界容器 %s 的位置越界或重叠" % id
		var kind := str(d.get("kind", ""))
		var spec := catalog.world_container_spec(kind)
		if spec.is_empty():
			return "世界容器 %s 的种类 %s 在当前数据中不是容器" % [id, kind]
		var e := Entry.new()
		e.id = id
		e.cell = cell
		e.kind = kind
		e.container = ItemContainer.from_spec(catalog, spec)
		var err := e.container.apply_dict(d.get("items", {}))
		if err != "":
			return "世界容器 %s：%s" % [id, err]
		tmp[cell] = e
	_by_cell = tmp
	_next = next
	return ""
