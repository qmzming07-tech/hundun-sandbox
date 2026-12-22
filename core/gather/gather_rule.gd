class_name GatherRule
extends RefCounted
## 采集去向（B1，规格书 v0.9 第 2 章“化尘 · 采矿”、第 3 章“采集、炼化与防复制”，验收 T08）。纯规则。
##
## 一格方块化尘后的产物按预设（draft-data/gather.json）分三路：保留、炼化、明确消散；再按能否接收落到实处：
## | 意图 | 主动采集（mode = gather） | 破坏动作（mode = destroy） |
## |---|---|---|
## | 保留 | 包里放得下 → KEEP 入包；放不下 → KEEP_BLOCK 保留原块不处理 | WORLD_DROP 按类别合并为世界掉落 |
## | 炼化 | 灵机（自身→允许接收的容器）接得住 → REFINE；接不住 → KEEP_BLOCK | 接得住 → REFINE；接不住 → WORLD_DROP |
## | 明确消散 | DISCARD（只有玩家在预设里明确选的才舍弃） | DISCARD |
## | 没有产物 | DISSIPATE（普通岩土本来就不成物品，预览单独计数） | DISSIPATE |
## 所以任何去向都不会“悄悄损失”：要么入包、要么成灵机、要么原块不动、要么落地，舍弃只来自明确选择。
## 预设里 refine / discard 列物品 id 或 "category:类别"；没列出的产物默认保留。

const RULE_VERSION := 1

enum Route { KEEP, REFINE, DISCARD, DISSIPATE, WORLD_DROP, KEEP_BLOCK }

const ROUTE_IDS := {
	Route.KEEP: "keep", Route.REFINE: "refine", Route.DISCARD: "discard",
	Route.DISSIPATE: "dissipate", Route.WORLD_DROP: "world_drop", Route.KEEP_BLOCK: "keep_block",
}

const MODES: Array[String] = ["gather", "destroy"]


## 预设条目是否合法。返回原因，"" 表示可以。
static func preset_error(preset: Dictionary) -> String:
	if not MODES.has(str(preset.get("mode", ""))):
		return "采集预设 %s 的 mode 必须是 %s" % [str(preset.get("id", "?")), str(MODES)]
	for k: String in ["refine", "discard"]:
		if typeof(preset.get(k, [])) != TYPE_ARRAY:
			return "采集预设 %s 的 %s 必须是数组" % [str(preset.get("id", "?")), k]
	return ""


static func is_destroy(preset: Dictionary) -> bool:
	return str(preset.get("mode", "gather")) == "destroy"


static func _listed(preset: Dictionary, key: String, item_id: String, category: String) -> bool:
	var list: Variant = preset.get(key, [])
	if typeof(list) != TYPE_ARRAY:
		return false
	return (list as Array).has(item_id) or (category != "" and (list as Array).has("category:" + category))


## 产物的去向意图（还没考虑能否接收）：KEEP / REFINE / DISCARD / DISSIPATE。item_id 为 "" 表示没有产物。
static func intent(preset: Dictionary, item_id: String, category: String) -> Route:
	if item_id == "":
		return Route.DISSIPATE
	if _listed(preset, "discard", item_id, category):
		return Route.DISCARD
	if _listed(preset, "refine", item_id, category):
		return Route.REFINE
	return Route.KEEP


## 最终去向。bag_room：随身包能不能再放下一个该产物；refine_room：灵机（自身 + 允许接收的容器）
## 能不能接住这一个产物的炼化所得（所得为 0 的产物视为接得住）。
static func route(preset: Dictionary, item_id: String, category: String, bag_room: bool, refine_room: bool) -> Route:
	var want := intent(preset, item_id, category)
	var destroy := is_destroy(preset)
	match want:
		Route.KEEP:
			if destroy:
				return Route.WORLD_DROP
			return Route.KEEP if bag_room else Route.KEEP_BLOCK
		Route.REFINE:
			if refine_room:
				return Route.REFINE
			return Route.WORLD_DROP if destroy else Route.KEEP_BLOCK
	return want


## 这条去向是否会改动地形（化掉原块）。只有 KEEP_BLOCK 保留原块。
static func breaks_block(r: Route) -> bool:
	return r != Route.KEEP_BLOCK


## 预览：一次出手的分类总量与去向（规格书：先预览范围、可作用对象、分类总量、包内余位、预计灵机和去向）。
## products：产物 id → 格数；no_product：没有产物的可化尘格数；blocked：位格挡下的格数；
## bag：随身包（carry）的**副本**（预览会往里试放，调用方不要传真身）；refine_room：灵机还能接收多少；
## refine_gain(item_id) -> float：一个产物炼化所得；category(item_id) -> String。
## costs（可省）：产物 id → 每格化尘花费的数组（与 products 的格数对应，缺的按 0）。
## 返回 {"keep": {id: n}, "refine": {id: n}, "refine_gain": float, "discard": {id: n}, "dissipate": n,
##       "world_drop": {id: n}, "keep_block": {id: n}, "blocked": n, "bag_free": 随身包剩余空格数,
##       "product_cost": 会真正化掉原块的产物格的花费合计（KEEP_BLOCK 保留原块、不扣费，不计入，审查 0014 F5）}
static func preview(preset: Dictionary, products: Dictionary, no_product: int, blocked: int, bag: ItemContainer,
		refine_room: float, refine_gain: Callable, category: Callable, costs: Dictionary = {}) -> Dictionary:
	var out := {"keep": {}, "refine": {}, "refine_gain": 0.0, "discard": {}, "dissipate": maxi(0, no_product),
		"world_drop": {}, "keep_block": {}, "blocked": maxi(0, blocked), "bag_free": 0, "product_cost": 0.0,
		"routes": {}}
	var room := maxf(0.0, refine_room)
	var ids := products.keys()
	ids.sort()
	for id: String in ids:
		var cat := str(category.call(id))
		for i in maxi(0, int(products[id])):
			var gain := maxf(0.0, float(refine_gain.call(id)))
			var fits := bag != null and bag.space_for(id) > 0
			var r := route(preset, id, cat, fits, gain <= room + 1e-9)
			var key: String = ROUTE_IDS[r]
			# 每件产物按处理顺序的去向（表现层给逐格采集标记用；总数与上面的分类计数一致）
			if not out["routes"].has(id):
				out["routes"][id] = []
			(out["routes"][id] as Array).append(key)
			if out[key] is Dictionary:
				out[key][id] = int(out[key].get(id, 0)) + 1
			if breaks_block(r):
				var cl: Array = costs.get(id, [])
				if i < cl.size():
					out["product_cost"] = float(out["product_cost"]) + float(cl[i])
			match r:
				Route.KEEP:
					bag.add(id, 1)
				Route.REFINE:
					room -= gain
					out["refine_gain"] = float(out["refine_gain"]) + gain
	out["bag_free"] = bag.free_slots() if bag != null else 0
	return out


## 黄金用例入口：{"preset": {...}, "item": id, "category": 类别, "bag_room": bool, "refine_room": bool} → {"route": 去向 id}
static func resolve_dict(input: Dictionary) -> Dictionary:
	var preset: Dictionary = input.get("preset", {})
	if preset_error(preset) != "":
		return {"error": "bad_preset"}
	var r := route(preset, str(input.get("item", "")), str(input.get("category", "")),
		bool(input.get("bag_room", false)), bool(input.get("refine_room", false)))
	return {"route": ROUTE_IDS[r]}

