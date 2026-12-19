class_name RecipeBook
extends RefCounted
## 配方表：从数据（draft-data/recipes.json，迁移后为设定仓库）读出每条配方的成品、材料、最早位格与用时（B2，ADR 0014）。
##
## 代码只按 id 和字段办事，不认具体配方：新配方、新材料只改数据。未知字段一律忽略，
## 以后加制作台条件（station）、批量、特殊配方线索等只加字段。
## 配方 id 一经发布不删除；停用的配方标 retired: true（不再列出、不能制作）。

## 一条配方（解析后的只读视图）。
class Recipe extends RefCounted:
	var id: String
	var code: String
	var name_key: String
	var output_item: String
	var output_count: int
	## 材料：物品 id -> 数量（同一物品只出现一次）
	var inputs: Dictionary = {}
	## 材料的数据顺序（界面按这个顺序列出）
	var input_order: Array[String] = []
	var requires_rank: RankValue
	var seconds: float
	var retired := false


var _recipes: Dictionary = {}   # id -> Recipe
var _order: Array[String] = []
var _errors: PackedStringArray = []


static func from_data(data: WorldData, catalog: ItemCatalog) -> RecipeBook:
	var b := RecipeBook.new()
	for e: Variant in data.table("recipes"):
		if typeof(e) != TYPE_DICTIONARY or not (e as Dictionary).has("id"):
			b._errors.append("配方表有条目缺少 id")
			continue
		var r := b._parse(e, catalog)
		if r == null:
			continue
		if b._recipes.has(r.id):
			b._errors.append("配方 id 重复：%s" % r.id)
			continue
		b._recipes[r.id] = r
		b._order.append(r.id)
	return b


func _parse(e: Dictionary, catalog: ItemCatalog) -> Recipe:
	var r := Recipe.new()
	r.id = str(e["id"])
	r.code = str(e.get("code", ""))
	r.name_key = str(e.get("name_key", r.id))
	r.retired = bool(e.get("retired", false))
	var out: Variant = e.get("output", {})
	if typeof(out) != TYPE_DICTIONARY or not catalog.has(str((out as Dictionary).get("item", ""))):
		_errors.append("配方 %s 的成品不存在" % r.id)
		return null
	r.output_item = str(out["item"])
	if not Inventory.valid_count(out.get("count", 1)):
		_errors.append("配方 %s 的成品数量不是正整数" % r.id)
		return null
	r.output_count = int(out.get("count", 1))
	if r.output_count > catalog.stack_max(r.output_item):
		_errors.append("配方 %s 一次产出超过一格的堆叠上限" % r.id)
		return null
	if catalog.is_retired(r.output_item):
		_errors.append("配方 %s 的成品 %s 已停产" % [r.id, r.output_item])
		return null
	var ins: Variant = e.get("inputs", [])
	if typeof(ins) != TYPE_ARRAY or (ins as Array).is_empty():
		_errors.append("配方 %s 没有材料" % r.id)
		return null
	for i: Variant in ins:
		if typeof(i) != TYPE_DICTIONARY:
			_errors.append("配方 %s 的材料格式错误" % r.id)
			return null
		var item := str((i as Dictionary).get("item", ""))
		if not catalog.has(item):
			_errors.append("配方 %s 的材料 %s 不存在" % [r.id, item])
			return null
		if r.inputs.has(item):
			_errors.append("配方 %s 的材料 %s 重复列出" % [r.id, item])
			return null
		if item == r.output_item:
			_errors.append("配方 %s 的成品不能同时是材料" % r.id)
			return null
		if not Inventory.valid_count(i.get("count")):
			_errors.append("配方 %s 的材料 %s 数量不是正整数" % [r.id, item])
			return null
		r.inputs[item] = int(i["count"])
		r.input_order.append(item)
	# 位格要求必须明确写出，缺失不按凡俗处理（审查 0016 F5，与 tools/check_draft_data.py 一致）
	var req: Variant = e.get("requires")
	if typeof(req) != TYPE_DICTIONARY or not (req as Dictionary).has("rank") or typeof(req["rank"]) != TYPE_DICTIONARY:
		_errors.append("配方 %s 缺少 requires.rank" % r.id)
		return null
	r.requires_rank = RankValue.from_dict(req["rank"])
	if not r.requires_rank.is_valid():
		_errors.append("配方 %s 的位格要求非法：%s" % [r.id, r.requires_rank.validate()])
		return null
	var sec: Variant = e.get("seconds", 1.0)
	if not (typeof(sec) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(sec)) or float(sec) <= 0.0:
		_errors.append("配方 %s 的 seconds 必须是正数" % r.id)
		return null
	r.seconds = float(sec)
	return r


## 数据问题列表（空表示可用）。完整检查在 tools/check_draft_data.py。
func problems() -> PackedStringArray:
	return _errors


func has(id: String) -> bool:
	return _recipes.has(id)


func get_recipe(id: String) -> Recipe:
	return _recipes.get(id)


## 可列出的配方 id（数据顺序，不含停用的）。
func ids() -> Array[String]:
	var out: Array[String] = []
	for id in _order:
		if not (_recipes[id] as Recipe).retired:
			out.append(id)
	return out


## “从材料查可制品”（规格书第 2 章 制作 → 用途）：以 item_id 为材料的配方 id。
func uses_of(item_id: String) -> Array[String]:
	var out: Array[String] = []
	for id in ids():
		if (_recipes[id] as Recipe).inputs.has(item_id):
			out.append(id)
	return out


## 产出 item_id 的配方 id（从缺料跳到来源）。
func makers_of(item_id: String) -> Array[String]:
	var out: Array[String] = []
	for id in ids():
		if (_recipes[id] as Recipe).output_item == item_id:
			out.append(id)
	return out
