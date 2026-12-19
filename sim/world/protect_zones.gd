class_name ProtectZones
extends RefCounted
## 自伤保护区（B2b，规格书第 2 章“免费划定自伤保护区，仍允许主动改建，不免敌方攻击”）。随世界档保存。
##
## 保护区是世界里的矩形，记着是哪位角色划的。效果只有一条：**全力化尘（破坏动作）不作用于保护区内的格子**
## （不排队、不扣额度、不计花费）。收敛档逐格化尘、建造工具、托举都是“主动改建”，照常作用；
## 敌人的攻击不经过这里（规格书：不免敌方攻击）。横向按世界环绕规整，可以跨接缝。

const MAX_ZONES := 16
const MAX_SIZE := 256

class Zone extends RefCounted:
	var id: String
	var owner: String
	## 左上角（x 已按环绕规整到 [0, 宽度)）与尺寸
	var x: int
	var y: int
	var w: int
	var h: int


var shape: WorldShape
var _zones: Array[Zone] = []
var _next := 1


func _init(p_shape: WorldShape) -> void:
	shape = p_shape


func size() -> int:
	return _zones.size()


func zones() -> Array[Zone]:
	return _zones.duplicate()


## 新划一块：a、b 为对角（可视坐标）。返回错误原因，"" 表示已加入。
func add(a: Vector2i, b: Vector2i, owner: String) -> String:
	var x0 := mini(a.x, b.x)
	var y0 := mini(a.y, b.y)
	var w := absi(b.x - a.x) + 1
	var h := absi(b.y - a.y) + 1
	var why := _rect_error(y0, w, h)
	if why != "":
		return why
	if _zones.size() >= MAX_ZONES:
		return "保护区已有 %d 块，先删掉一块" % MAX_ZONES
	var z := Zone.new()
	z.id = "pz_%d" % _next
	_next += 1
	z.owner = owner
	z.x = shape.wrap_x(x0)
	z.y = y0
	z.w = w
	z.h = h
	_zones.append(z)
	return ""


func _rect_error(y0: int, w: int, h: int) -> String:
	if w < 1 or h < 1 or w > MAX_SIZE or h > MAX_SIZE or w > shape.width_cells:
		return "保护区尺寸不合法（每边 1–%d 格）" % MAX_SIZE
	if y0 < 0 or y0 + h > shape.height_cells:
		return "保护区越出世界上下边界"
	return ""


## 包含 cell 的第一块保护区（可视坐标，按环绕比较）；没有时为 null。
func zone_at(cell: Vector2i) -> Zone:
	for z in _zones:
		if _contains(z, cell):
			return z
	return null


func _contains(z: Zone, cell: Vector2i) -> bool:
	if cell.y < z.y or cell.y >= z.y + z.h:
		return false
	return posmod(shape.wrap_x(cell.x) - z.x, shape.width_cells) < z.w


func protects(cell: Vector2i) -> bool:
	return zone_at(cell) != null


## 删掉包含 cell 且属于 owner 的保护区（重叠时删最后划的那块）。返回是否删了。
## 按“包含 + 所有者”一起找，别人的区域盖在上面也不影响删自己的（审查 0018 F7）。
func remove_at(cell: Vector2i, owner: String) -> bool:
	for i in range(_zones.size() - 1, -1, -1):
		var z := _zones[i]
		if z.owner == owner and _contains(z, cell):
			_zones.remove_at(i)
			return true
	return false


func to_array() -> Array:
	var out: Array = []
	for z in _zones:
		out.append({"id": z.id, "owner": z.owner, "x": z.x, "y": z.y, "w": z.w, "h": z.h})
	return out


static func _int(v: Variant) -> Variant:
	if not (typeof(v) in [TYPE_INT, TYPE_FLOAT]):
		return null
	var f := float(v)
	if not is_finite(f) or f != floorf(f) or absf(f) > 2147483647.0:
		return null
	return int(f)


## 严格读入：全部合法才替换。返回错误，"" 表示成功。
func apply_array(list: Variant) -> String:
	if typeof(list) != TYPE_ARRAY:
		return "保护区表格式错误"
	if (list as Array).size() > MAX_ZONES:
		return "保护区超过 %d 块" % MAX_ZONES
	var tmp: Array[Zone] = []
	var ids := {}
	var next := 1
	for d: Variant in list:
		if typeof(d) != TYPE_DICTIONARY:
			return "保护区条目格式错误"
		var id := str(d.get("id", ""))
		if not id.begins_with("pz_") or ids.has(id):
			return "保护区 ID 缺失或重复：%s" % id
		ids[id] = true
		if id.trim_prefix("pz_").is_valid_int():
			next = maxi(next, int(id.trim_prefix("pz_")) + 1)
		var vals: Array = []
		for k: String in ["x", "y", "w", "h"]:
			var v: Variant = _int(d.get(k))
			if v == null:
				return "保护区 %s 的 %s 不是有限整数" % [id, k]
			vals.append(v)
		if typeof(d.get("owner")) != TYPE_STRING:
			return "保护区 %s 缺少 owner" % id
		var why := _rect_error(int(vals[1]), int(vals[2]), int(vals[3]))
		if why != "":
			return "保护区 %s：%s" % [id, why]
		var z := Zone.new()
		z.id = id
		z.owner = str(d["owner"])
		z.x = shape.wrap_x(int(vals[0]))
		z.y = int(vals[1])
		z.w = int(vals[2])
		z.h = int(vals[3])
		tmp.append(z)
	_zones = tmp
	_next = next
	return ""
