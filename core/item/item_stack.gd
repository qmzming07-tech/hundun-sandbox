class_name ItemStack
extends RefCounted
## 一格里的一叠物品：id、数量，容器类物品另带自己的空间（contents），以后的品质、词缀等实例数据放 extra。
##
## 只有“没有实例数据、没有内容”的同 id 物品才能合并成一叠。数量不超过该物品的 stack。

var id: String
var count: int
## 自带空间（储物袋等）；不是容器类物品时为 null
var contents: ItemContainer
## 实例数据（预留：品质、词缀、位格等，B2/E 再定）。非空时这一叠不与别的合并
var extra: Dictionary = {}


func _init(p_id: String = "", p_count: int = 1) -> void:
	id = p_id
	count = p_count


## 按定义新建一叠；容器类物品带一个空的自带空间。物品不存在时返回 null。
static func make(catalog: ItemCatalog, p_id: String, n: int = 1) -> ItemStack:
	if not catalog.has(p_id) or n < 1:
		return null
	var s := ItemStack.new(p_id, mini(n, catalog.stack_max(p_id)))
	var spec := catalog.container_spec(p_id)
	if not spec.is_empty():
		s.contents = ItemContainer.from_spec(catalog, spec)
	return s


func plain() -> bool:
	return extra.is_empty() and (contents == null or contents.is_empty())


func can_merge(other: ItemStack) -> bool:
	return other != null and other.id == id and plain() and other.plain() and contents == null and other.contents == null


func clone() -> ItemStack:
	var s := ItemStack.new(id, count)
	s.extra = extra.duplicate(true)
	if contents != null:
		s.contents = contents.clone()
	return s


## 这一叠及其内容里各物品的总数（守恒检查用）。
func tally_into(out: Dictionary) -> void:
	out[id] = int(out.get(id, 0)) + count
	if contents != null:
		contents.tally_into(out)


func to_dict() -> Dictionary:
	var d := {"id": id, "count": count}
	if contents != null:
		d["contents"] = contents.to_dict()
	if not extra.is_empty():
		d["extra"] = extra.duplicate(true)
	return d


## 从存档读一叠。错误写进 err[0]（不为空即失败，返回 null）。容器类物品的内容按其定义校验。
static func from_dict(d: Variant, catalog: ItemCatalog, err: PackedStringArray) -> ItemStack:
	if typeof(d) != TYPE_DICTIONARY:
		err.append("物品格式错误")
		return null
	var id_s := str(d.get("id", ""))
	if not catalog.has(id_s):
		err.append("存档里的物品 %s 在当前数据中不存在" % id_s)
		return null
	var n_raw: Variant = d.get("count")
	if not (typeof(n_raw) in [TYPE_INT, TYPE_FLOAT]) or float(n_raw) != floorf(float(n_raw)):
		err.append("物品 %s 的数量不是整数" % id_s)
		return null
	var n := int(n_raw)
	if n < 1 or n > catalog.stack_max(id_s):
		err.append("物品 %s 的数量 %d 超出 1–%d" % [id_s, n, catalog.stack_max(id_s)])
		return null
	var s := ItemStack.new(id_s, n)
	var ex: Variant = d.get("extra", {})
	if typeof(ex) != TYPE_DICTIONARY:
		err.append("物品 %s 的实例数据格式错误" % id_s)
		return null
	s.extra = (ex as Dictionary).duplicate(true)
	var spec := catalog.container_spec(id_s)
	if spec.is_empty():
		if d.has("contents"):
			err.append("物品 %s 没有储物空间，存档里却有内容" % id_s)
			return null
	else:
		s.contents = ItemContainer.from_spec(catalog, spec)
		# 容器类物品必须带 contents（空袋写成空表）；缺失不能当成空袋，否则袋内物品会悄悄丢失（审查 0011 F1）。
		# 容器物品从 A2（角色档 v5、世界档 v3）才有，没有不带 contents 的旧格式。
		if not d.has("contents"):
			err.append("物品 %s 缺少储物内容 contents" % id_s)
			return null
		var e := s.contents.apply_dict(d["contents"])
		if e != "":
			err.append("%s 内：%s" % [id_s, e])
			return null
	return s
