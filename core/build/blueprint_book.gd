class_name BlueprintBook
extends RefCounted
## 一位角色保存的蓝图（随角色档，B2b）。最多 MAX 张，按保存顺序；同名覆盖。

const MAX := 32

var items: Array[Blueprint] = []


func size() -> int:
	return items.size()


## 加入（同名覆盖）。满了返回 false。
func put(bp: Blueprint) -> bool:
	for i in items.size():
		if items[i].name == bp.name:
			items[i] = bp
			return true
	if items.size() >= MAX:
		return false
	items.append(bp)
	return true


func remove_at(i: int) -> void:
	if i >= 0 and i < items.size():
		items.remove_at(i)


func to_array() -> Array:
	var out: Array = []
	for bp in items:
		out.append(bp.to_dict())
	return out


## 严格读入：先全部校验，任何一张不合法返回错误且不改动自身。
func apply_array(list: Variant, known_tile: Callable) -> String:
	if typeof(list) != TYPE_ARRAY:
		return "蓝图表格式错误"
	if (list as Array).size() > MAX:
		return "蓝图超过 %d 张" % MAX
	var tmp: Array[Blueprint] = []
	var names := {}
	for d: Variant in list:
		var res := Blueprint.from_dict(d, known_tile)
		if res[0] == null:
			return str(res[1])
		var bp: Blueprint = res[0]
		if names.has(bp.name):
			return "蓝图重名：%s" % bp.name
		names[bp.name] = true
		tmp.append(bp)
	items = tmp
	return ""
