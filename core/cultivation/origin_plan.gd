class_name OriginPlan
extends RefCounted
## 创角选择独立于难度。旧角色没有此字段时按普通散修解释，不补发物品。

const APTITUDE := ["plain", "clear", "late"]
const TRAITS := ["sense", "strong", "swift", "slow", "frail"]
const PAST := ["unknown", "builder", "walker", "sword"]


static func cost(ids: Array, rules: Dictionary) -> int:
	var n := 0
	for id: String in ids:
		n += int(rules.options[id][1])
	return n


static func check(ids: Variant, rules: Dictionary) -> String:
	if not ids is Array:
		return "出身格式错误"
	var seen := {}
	var aptitude := 0
	var past := 0
	for id: Variant in ids:
		if not id is String or not rules.options.has(id) or seen.has(id):
			return "出身条目未知或重复"
		seen[id] = true
		aptitude += int(id in APTITUDE)
		past += int(id in PAST)
	if aptitude != 1 or past != 1:
		return "请选择一项资质和一项过往"
	if ("swift" in ids and "slow" in ids) or ("strong" in ids and "frail" in ids):
		return "敏行与迟滞、厚生与薄身不能同时选择"
	var extra := cost(ids, rules) - int(rules.budget)
	return "还差 %d 点" % extra if extra > 0 else ""


static func factor(ids: Array, rates: Dictionary, keys: Array) -> float:
	for id: String in keys:
		if id in ids:
			return float(rates[id])
	return 1.0


static func grant(c: Cultivation, book: BlueprintBook) -> void:
	var rules: Dictionary = c.params.origin
	if "walker" in c.origin:
		c.inventory.add(rules.lamp, 1)
	if "builder" in c.origin:
		var tiles := {}
		for x in 9:
			tiles[Vector2i(x, maxi(0, absi(x - 4) - 2))] = rules.bridge
		book.put(Blueprint.capture("石拱桥", tiles))
