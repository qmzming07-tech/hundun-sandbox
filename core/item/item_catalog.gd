class_name ItemCatalog
extends RefCounted
## 物品定义表：从数据（draft-data/items.json，迁移后为设定仓库）读出每种物品的堆叠、装备位、自带空间与放置方式。
##
## 代码只按 id 和字段办事，不认具体物品：新物品、新装备位、新容器只改数据（ADR 0012）。
## 未知字段一律忽略，方便以后加品质、词缀、承载等字段而不改这里。
## 物品 id 一经发布不删除；不再产出的物品标 retired: true，旧存档里的仍能读出。

## 每格最多几个的默认值（数据缺 stack 时；problems() 会报出来）
const DEFAULT_STACK := 1
## 排序（整理）用的类别顺序；数据里出现的新类别排在最后
const CATEGORY_ORDER: Array[String] = ["lingshi", "material", "block", "consumable", "equipment", "container", "placeable"]

var _defs: Dictionary = {}   # id -> Dictionary
var _order: Dictionary = {}  # id -> 数据表中的序号
## 随身布局：id -> 条目（inventory_layouts 表）
var layouts: Dictionary = {}


static func from_data(data: WorldData) -> ItemCatalog:
	var c := ItemCatalog.new()
	var i := 0
	for e: Variant in data.table("items"):
		if typeof(e) == TYPE_DICTIONARY and (e as Dictionary).has("id"):
			c._defs[str(e["id"])] = e
			c._order[str(e["id"])] = i
			i += 1
	for e: Variant in data.table("inventory_layouts"):
		if typeof(e) == TYPE_DICTIONARY and (e as Dictionary).has("id"):
			c.layouts[str(e["id"])] = e
	return c


## 数据问题列表（空表示可用）。完整检查在 tools/check_draft_data.py，这里只查运行必需的。
func problems() -> PackedStringArray:
	var out: PackedStringArray = []
	for id: String in _defs:
		var d: Dictionary = _defs[id]
		if not (typeof(d.get("stack")) in [TYPE_INT, TYPE_FLOAT]) or int(d["stack"]) < 1:
			out.append("物品 %s 缺少合法的 stack" % id)
		elif (d.has("equip") or d.has("container") or d.has("places")) and int(d["stack"]) != 1:
			out.append("物品 %s 带装备位或储物空间，stack 必须为 1" % id)
		if d.has("container") and bool((d["container"] as Dictionary).get("holds_containers", false)):
			out.append("物品 %s 自带的空间不能再装容器" % id)
	return out


func has(id: String) -> bool:
	return _defs.has(id)


func def(id: String) -> Dictionary:
	return _defs.get(id, {})


func ids() -> Array:
	return _defs.keys()


func stack_max(id: String) -> int:
	return maxi(1, int(def(id).get("stack", DEFAULT_STACK)))


func category(id: String) -> String:
	return str(def(id).get("category", ""))


## 能装进哪种装备位；"" 表示不能装备。
func equip_slot(id: String) -> String:
	var e: Variant = def(id).get("equip", {})
	return str((e as Dictionary).get("slot", "")) if typeof(e) == TYPE_DICTIONARY else ""


## 物品自带的储物空间 {"slots", "holds_containers"}；没有时为空。
func container_spec(id: String) -> Dictionary:
	var c: Variant = def(id).get("container", {})
	return c if typeof(c) == TYPE_DICTIONARY else {}


## 是否“容器类”物品：随身带着时自带空间（储物袋）。容器类物品只能放进 holds_containers 的空间。
## 岩匣这类放下后才成为世界容器的物品，带在身上时是空的普通物品，不算。
func is_container(id: String) -> bool:
	return not container_spec(id).is_empty()


## 放进世界后成为容器时的空间；不是时为空。
func world_container_spec(id: String) -> Dictionary:
	var p: Variant = def(id).get("places", {})
	if typeof(p) != TYPE_DICTIONARY or str((p as Dictionary).get("kind", "")) != "world_container":
		return {}
	var c: Variant = (p as Dictionary).get("container", {})
	return c if typeof(c) == TYPE_DICTIONARY else {}


func is_retired(id: String) -> bool:
	return bool(def(id).get("retired", false))


## 整理时的排序键：类别顺序，再按数据表中的顺序，最后按 id。
func sort_key(id: String) -> Array:
	var cat := CATEGORY_ORDER.find(category(id))
	return [cat if cat >= 0 else CATEGORY_ORDER.size(), int(_order.get(id, 1 << 30)), id]
