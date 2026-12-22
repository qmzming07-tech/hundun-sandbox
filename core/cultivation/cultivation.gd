class_name Cultivation
extends RefCounted
## 蜕凡的修行状态与灵机经济：灵机池、纳灵、有限炼化、以灵机推进转化率、体魄。纯规则，不碰场景树。
##
## 规则（草案，见 docs/rules-draft/cultivation.md，黄金用例 tests/core/golden/cultivation.json）：
## - 灵机池容量随转化率线性增长（参数 capacity）。灵机不能超过容量，也不能为负。
## - 纳灵：每秒 base_per_s，附近每格灵石脉再加 per_vein_per_s（最多计 max_veins 格）。荒星灵机匮乏，纳灵极慢。
## - 有限炼化：一块灵石耗时 refine.seconds，得到 refine_yield × refine.efficiency 灵机，且不超过物品的 refine_cap
##   （任何加成后都不得超过，B1）。所得先补自身，再补允许接收的容器（lingji_sinks）；接不住整块所得就不开始，
##   不会炼掉灵石却只收进一部分。允许跨小阶炼化，禁止向上跨大阶（物品大位格高于自身时不能炼化）。
## - 凝聚（自凝，B1）：花物品 condense.cost 灵机、condense.seconds 秒凝出一枚灵石，只允许当前或更低位格；
##   随身包放不下就不开始。凝聚花费 >= 炼回上限（数据检查保证），反复凝聚再炼化不会无中生有（T08）。
## - 飞行（B1）：飞行消耗按 FlightRule 结算，记在 flight_spent_total；参数在 flight 块。
## - 瞬时额度（B1）：采集立刻处理的格数（BurstQuota，参数在 gather_quota 块），随角色档保存。
## - 转化：以每秒 convert.lingji_per_s 的速度把灵机投入转化率；每 1% 的价钱随转化率线性上涨（cost_per_percent）。
##   转化率到 stage_cap 为止（阶段 3 为 90%，此后到 99% 与一点真在阶段 4 开放）。
## - 转化率内部是整数基点（conversion_bp，10000 = 100%，规格书 K3）：灵机只按整基点买入，
##   境界门槛按基点比较，显示一律截断（format_bp），98.99% 不会显示或判定成 99%。
## - 小境界由 realms.json 中各 sub_rank 的 progress_min 决定；rank 是共享的 RankValue，变化会直接反映到所有判定。
## - 体魄：同阶敌人的攻击扣体魄，归零即重伤；脱战 regen_delay 秒后按 regen_per_s 恢复。
## 参数来自 draft-data/cultivation.json，代码里不写数值。

signal sub_rank_changed(old_sub_rank: int, new_sub_rank: int)

## 2：转化率改为整数基点（A2，规格书 K3）
## 3：炼化上限 refine_cap 与“接不住不开始”、凝聚、飞行收支、瞬时额度（B1）
const RULE_VERSION := 3
## 转化率的整数精度：10000 基点 = 100%
const BP_SCALE := 10000

var refine_stones := false


func set_refine_stones(enabled: bool) -> void:
	refine_stones = enabled


func _equipped(inv: Inventory, key: String) -> bool:
	if inv == null or not params.has("loadout"):
		return false
	var item: String = params.loadout[key]
	var kind := inv.catalog.equip_slot(item)
	return inv.equip.has(kind) and (inv.equip[kind] as ItemContainer).count(item) > 0


func _guard_params(inv: Inventory) -> Dictionary:
	var p: Dictionary = params.get("guard", {}).duplicate()
	if _equipped(inv, "robe"):
		p.max += float(params.loadout.guard_bonus)
	return p


func sync_gear() -> void:
	vitals.guard_params = _guard_params(inventory)
	vitals.body_params = _body_params(origin, inventory)
	guard = minf(guard, max_guard())
	vitality = minf(vitality, max_vitality())


func scan_scale() -> float:
	return float(params.loadout.scan_scale) if _equipped(inventory, "crown") else 1.0


func slot_action(kind: String, i: int, command: String) -> String:
	if InventoryTx.covering(inventory):
		return "库存操作进行中"
	if i < 0:
		return "请先选定物品"
	if command == "use" and kind == "carry":
		return use_slot(i)
	if command == "off" and inventory.equip.has(kind):
		var err := inventory.unequip(kind, i)
		if err == "":
			sync_gear()
		return err
	if command == "move" and kind in ["carry", "bag"] and not inventory.bags().is_empty():
		var bag: ItemContainer = inventory.bags()[0]
		if InventoryTx.covering_container(bag):
			return "库存操作进行中"
		return Inventory.move(inventory.carry, i, bag) if kind == "carry" else Inventory.move(bag, i, inventory.carry)
	return "该位置不支持此操作"


func use_slot(i: int) -> String:
	if InventoryTx.covering(inventory):
		return "库存操作进行中"
	var st := inventory.carry.at(i)
	if st == null:
		return "空格"
	if st.id == params.loadout.pill:
		if lingji >= capacity():
			return "灵机已满"
		if not st.plain():
			return "无法服用"
		st.count -= 1
		if st.count == 0:
			inventory.carry.slots[i] = null
		gain(float(params.loadout.restore))
		return ""
	var err := inventory.equip_from(inventory.carry, i)
	if err == "":
		sync_gear()
	return err


var origin: Array = ["plain", "unknown"]


func _body_params(ids: Array, inv: Inventory = null) -> Dictionary:
	var p: Dictionary = params.get("vitality", {}).duplicate()
	if params.has("origin"):
		p["max"] = roundf(float(p["max"]) * OriginPlan.factor(ids, params.origin.rates, ["strong", "frail"]))
	if _equipped(inv, "belt"):
		p.max += float(params.loadout.body_bonus)
	return p


func start_as(ids: Array) -> String:
	var err := OriginPlan.check(ids, params.origin)
	if err != "":
		return err
	reset()
	origin = ids.duplicate()
	vitals.body_params = _body_params(ids)
	vitals.reset()
	return ""


var params: Dictionary = {}
var realm: Dictionary = {}
var rank: RankValue

## 转化率，整数基点（10000 = 100%）。规则判定一律用它
var conversion_bp := 5000
## 转化率的小数视图（只读用途：曲线取值、界面）。写入时按基点截断，不更新小境界（调试、测试用）
var conversion: float:
	get:
		return float(conversion_bp) / BP_SCALE
	set(v):
		conversion_bp = bp_from_fraction(v)
var lingji := 0.0
## 护体与体魄（Vitals，规格书 v0.9 第 2 章）。vitality / guard 是它的便捷入口。
var vitals := Vitals.new()
var vitality: float:
	get:
		return vitals.vitality
	set(v):
		vitals.vitality = v
var guard: float:
	get:
		return vitals.guard
	set(v):
		vitals.guard = v
## 随身储物（跟着角色走）。修行只用它取灵石炼化、收取掉落；存档时由 CharacterSave 单独写（ADR 0012）
var inventory: Inventory
## 当前这块灵石还要炼化多少秒；< 0 表示没有在炼化
var refine_left := -1.0
## 当前这枚灵石还要凝聚多少秒；< 0 表示没有在凝聚（不存档：完成时才扣灵机，中断不扣）
var condense_left := -1.0
## 瞬时额度（采集立刻处理的格数，随角色档保存）
var quota := BurstQuota.new()
## 允许接收灵机的容器（先补自身，再按顺序补这些）。首版为空，储能法器以后登记进来
var lingji_sinks: Array[LingjiSink] = []
## 修炼的进度时间：每秒累积 lingji_per_s，够买下一个基点才扣灵机（不存档，停下即清零）
var _convert_credit := 0.0
## 累计统计（界面与测试用）
var absorbed_total := 0.0
var refined_total := 0.0
var invested_total := 0.0
var spent_total := 0.0
## 飞行累计扣掉的灵机（也计入 spent_total）
var flight_spent_total := 0.0
## 凝聚累计花掉的灵机（也计入 spent_total）与凝出的枚数
var condensed_spent_total := 0.0
var condensed_count := 0
## 被更高位格完全挡下的出手累计扣掉的灵机
var blocked_spent_total := 0.0

## 出手汇总账：同一次出手打在多格、多个敌人上只结算一次（ActionLedger）
var actions := ActionLedger.new()
var _next_action := 1


## 从数据构建。params_id 为 cultivation 表的条目，其 realm 字段指向 realms 表。
## rank 传入时就地更新这个对象（主角的位格只有一份），否则新建。
static func from_data(data: WorldData, params_id: String = "cultivation.tuifan", p_rank: RankValue = null) -> Cultivation:
	var c := Cultivation.new()
	c.params = data.entry(params_id)
	c.realm = data.entry(str(c.params.get("realm", "")))
	c.rank = p_rank if p_rank != null else RankValue.new()
	c.vitals = Vitals.from_params(c.params.get("guard", {}), c.params.get("vitality", {}))
	c.quota = BurstQuota.from_params(c.params.get("gather_quota", {}))
	c.inventory = Inventory.from_data(data)
	c.reset()
	return c


## 构建时检查参数是否齐全，返回问题列表（空表示可用）。
func problems() -> PackedStringArray:
	var out: PackedStringArray = []
	if params.is_empty():
		out.append("缺少修行参数（draft-data/cultivation.json）")
	if realm.is_empty():
		out.append("修行参数指向的境界不存在")
	if inventory != null:
		out.append_array(inventory.problems())
	for k: String in ["start_conversion", "stage_cap", "capacity", "absorb", "refine", "convert", "guard", "vitality", "knockout",
			"flight", "gather_quota"]:
		if not params.has(k):
			out.append("修行参数缺少 %s" % k)
	return out


## 回到开局状态（新角色）。
func reset() -> void:
	refine_stones = false
	vitals.guard_params = _guard_params(null)
	origin = ["plain", "unknown"]
	vitals.body_params = _body_params(origin)
	load_epoch += 1
	conversion_bp = start_bp()
	vitals.reset()
	if inventory != null:
		inventory.reset()
	refine_left = -1.0
	condense_left = -1.0
	_convert_credit = 0.0
	quota.reset()
	_update_rank()
	lingji = minf(float(params.get("start_lingji", 0.0)), capacity())


## 直接设定转化率（调试、测试用），夹在开局值与阶段上限之间，同步更新小境界。
func set_conversion(c: float) -> void:
	set_conversion_bp(bp_from_fraction(c))


## 直接设定转化率基点，夹在开局值与阶段上限之间，同步更新小境界。
func set_conversion_bp(bp: int) -> void:
	conversion_bp = clampi(bp, start_bp(), stage_cap_bp())
	_update_rank()
	lingji = minf(lingji, capacity())


# ---- 基点 ----

## 小数 → 基点：截断（只容忍浮点表示误差 1e-6 基点），0.98995 得 9899，绝不向上进位。
static func bp_from_fraction(f: float) -> int:
	return floori(f * BP_SCALE + 1e-6)


## 数据里的门槛（0.6、0.9 这类整齐小数）→ 基点：四舍五入到最近的基点，只用于门槛本身。
static func bp_of_threshold(f: float) -> int:
	return roundi(f * BP_SCALE)


## 显示用：截断到 0.01%，如 9899 → "98.99%"。
static func format_bp(bp: int) -> String:
	return "%d.%02d%%" % [floori(bp / 100.0), bp % 100]


func start_bp() -> int:
	return bp_of_threshold(float(params.get("start_conversion", 0.5)))


func stage_cap_bp() -> int:
	return bp_of_threshold(stage_cap())


## 从 bp 再买 1 个基点要多少灵机（按该基点中点的每百分点价钱，积分与 lingji_between 一致）。
func bp_price(bp: int) -> float:
	return cost_per_percent((float(bp) + 0.5) / BP_SCALE) / 100.0


# ---- 参数 ----

## 分段线性取值：curve = {"at": [x0, x1, ...], "value": [y0, y1, ...]}，两端外取端点值。
static func curve_value(curve: Dictionary, x: float) -> float:
	var xs: Array = curve.get("at", [])
	var ys: Array = curve.get("value", [])
	if xs.is_empty() or xs.size() != ys.size():
		return 0.0
	if x <= float(xs[0]):
		return float(ys[0])
	for i in range(1, xs.size()):
		if x <= float(xs[i]):
			var t := (x - float(xs[i - 1])) / maxf(1e-9, float(xs[i]) - float(xs[i - 1]))
			return lerpf(float(ys[i - 1]), float(ys[i]), t)
	return float(ys[-1])


func capacity() -> float:
	return curve_value(params.get("capacity", {}), conversion)


func max_vitality() -> float:
	return vitals.max_vitality()


func max_guard() -> float:
	return vitals.max_guard()


func stage_cap() -> float:
	return float(params.get("stage_cap", 0.9))


func at_cap() -> bool:
	return conversion_bp >= stage_cap_bp()


## 现在能否继续修炼：没到上限，且灵机够买下一个基点。
func can_convert() -> bool:
	return not at_cap() and lingji + 1e-6 >= bp_price(conversion_bp)


## 转化率在 c 时，再提升 1 个百分点要多少灵机。
func cost_per_percent(c: float) -> float:
	return curve_value(params.get("convert", {}).get("cost_per_percent", {}), c)


## 从转化率 a 推进到 b 需要的灵机总量（对每百分点价钱积分）。
func lingji_between(a: float, b: float) -> float:
	if b <= a:
		return 0.0
	var steps := maxi(1, ceili((b - a) * 1000.0))
	var total := 0.0
	var h := (b - a) / steps
	for i in steps:
		total += cost_per_percent(a + h * (i + 0.5)) * h * 100.0
	return total


## 纳灵速度：基准浓度（base_per_s × 星球的 base_scale，见 draft-data/aura.json）+ 局部来源（每格灵石脉 per_vein_per_s，
## 最多计 max_veins 格）。主动纳灵与飞行中的被动纳灵用同一个速度。
func absorb_rate(veins: int, base_scale: float = 1.0) -> float:
	var a: Dictionary = params.get("absorb", {})
	var n := clampi(veins, 0, int(a.get("max_veins", 0)))
	return float(a.get("base_per_s", 0.0)) * maxf(0.0, base_scale) + float(a.get("per_vein_per_s", 0.0)) * n


func absorb_radius() -> int:
	return int(params.get("absorb", {}).get("radius", 8)) + (int(params.origin.rates.sense) if "sense" in origin else 0)


## 一块物品炼化后得到的灵机（有限炼化：只取其中一部分），不超过物品的 refine_cap（B1）。
func refine_gain(item: Dictionary) -> float:
	var g := maxf(0.0, float(item.get("refine_yield", 0)) * float(params.get("refine", {}).get("efficiency", 0.5)))
	if item.has("refine_cap"):
		g = minf(g, maxf(0.0, float(item["refine_cap"])))
	return g


## 物品的位格 {"rank", "sub_rank"}；没写时按凡俗。
static func item_rank(item: Dictionary) -> RankValue:
	var r: Variant = item.get("rank")
	if typeof(r) != TYPE_DICTIONARY:
		return RankValue.new()
	return RankValue.from_dict(r)


## 能否炼化该物品：大位格不高于自身（允许跨小阶，禁止向上跨大阶，规格书第 3 章）。
func can_refine_rank(item: Dictionary) -> bool:
	return item_rank(item).rank <= rank.rank


## 能否凝聚该物品：物品带 condense，且位格不高于自身（只允许当前或更低位格）。
func can_condense_rank(item: Dictionary) -> bool:
	if typeof(item.get("condense")) != TYPE_DICTIONARY:
		return false
	var r := item_rank(item)
	return r.rank < rank.rank or (r.rank == rank.rank and r.sub_rank <= rank.sub_rank)


func condense_cost(item: Dictionary) -> float:
	var c: Variant = item.get("condense")
	return maxf(0.0, float((c as Dictionary).get("cost", 0.0))) if typeof(c) == TYPE_DICTIONARY else 0.0


func condense_seconds(item: Dictionary) -> float:
	var c: Variant = item.get("condense")
	return maxf(0.0, float((c as Dictionary).get("seconds", 1.0))) if typeof(c) == TYPE_DICTIONARY else 1.0


## 飞行参数（flight 块）。
func flight_params(accelerating: bool = false) -> Dictionary:
	var f: Dictionary = params.get("flight", {}).duplicate()
	if params.has("origin"):
		f.boost_accel_mult = float(f.get("boost_accel_mult", 3.0)) * OriginPlan.factor(origin, params.origin.rates, ["swift", "slow"])
	if accelerating and _equipped(inventory, "boots"):
		f.boost_cost_per_s = float(f.boost_cost_per_s) * float(params.loadout.accel_cost_scale)
	return f


func refine_seconds() -> float:
	return float(params.get("refine", {}).get("seconds", 1.0))


func sub_rank_for(c: float) -> int:
	return sub_rank_for_bp(bp_from_fraction(c))


## 小境界按基点判定：门槛 progress_min 换成基点后整数比较。
func sub_rank_for_bp(bp: int) -> int:
	var best := 0
	for s: Dictionary in realm.get("sub_ranks", []):
		if s.has("progress_min") and bp >= bp_of_threshold(float(s["progress_min"])):
			best = maxi(best, int(s["sub_rank"]))
	return best


# ---- 灵机 ----

## 灵机还能接收多少：自身余量 + 允许接收的容器余量。
func lingji_room() -> float:
	var r := maxf(0.0, capacity() - lingji)
	for s in lingji_sinks:
		r += maxf(0.0, s.room())
	return r


## 存入灵机：先补自身，再按顺序补允许接收的容器。返回实际存入的量（全满时少于 amount）。
func store_lingji(amount: float) -> float:
	var left := maxf(0.0, amount)
	var stored := gain(left)
	left -= stored
	for s in lingji_sinks:
		if left <= 1e-9:
			break
		var put := clampf(s.put(minf(left, maxf(0.0, s.room()))), 0.0, left)
		stored += put
		left -= put
	return stored


## 付飞行费（FlightRule.step_cost 算好的量）：尽量支付，返回实际扣掉的量。
func pay_flight(cost: float) -> float:
	var paid := pay_up_to(cost)
	flight_spent_total += paid
	return paid


## 增加灵机（不超过容量），返回实际增加的量。
func gain(amount: float) -> float:
	var before := lingji
	lingji = clampf(lingji + maxf(0.0, amount), 0.0, maxf(lingji, capacity()))
	return lingji - before


func can_pay(cost: float) -> bool:
	return cost <= 0.0 or lingji + 1e-6 >= cost


## 全额支付：够就扣并返回 true，不够就一点不扣并返回 false。cost <= 0 永远成功。
func pay(cost: float) -> bool:
	if cost <= 0.0:
		return true
	if lingji + 1e-6 < cost:
		return false
	lingji = maxf(0.0, lingji - cost)
	spent_total += cost
	return true


## 尽量支付：灵机不够时扣到 0 为止。返回实际扣掉的量（被位格挡下的出手用：力量已经出手，收不回来）。
func pay_up_to(cost: float) -> float:
	var paid := clampf(cost, 0.0, lingji)
	lingji -= paid
	spent_total += paid
	return paid


## 新的一次出手的序号（化尘、托举、打敌人共用，用来保证“被挡下”只扣一次）。
func next_action() -> int:
	_next_action += 1
	return _next_action


## ---- 出手汇总（审查 0004 F4：完全挡下才扣 blocked_cost，部分成功只结算实际生效的成本）----

## 登记 action 的 n 个稍后才有结果的目标。
func action_expect(action: int, n: int) -> void:
	actions.expect(action, n)


## 报告 action 的一个目标的结果；结算时付款。返回此刻实际扣掉的“被挡下”灵机。
func action_report(action: int, kind: ActionLedger.Kind, blocked_cost: float = 0.0, from_pending: bool = false) -> float:
	return _settle(actions.report(action, kind, blocked_cost, from_pending))


## action 的目标登记完毕；结算时付款。返回此刻实际扣掉的“被挡下”灵机。
func action_seal(action: int) -> float:
	return _settle(actions.seal(action))


## 取消 action 的 n 个待处理目标，整次出手不再扣“被挡下”的消耗。
func action_cancel(action: int, n: int = 0) -> void:
	actions.cancel(action, n)


func _settle(due: float) -> float:
	if due <= 0.0:
		return 0.0
	var paid := pay_up_to(due)
	blocked_spent_total += paid
	return paid


## 纳灵 dt 秒，veins 为附近灵石脉格数。返回实际纳入的灵机。
func absorb(dt: float, veins: int, base_scale: float = 1.0) -> float:
	var g := gain(absorb_rate(veins, base_scale) * dt)
	absorbed_total += g
	return g


## 这块物品现在为什么不能炼化："" 表示可以；"no_item" 没有、"rank" 大位格高于自身、"lingji_full" 接不住整块所得。
func refine_block_reason(item: Dictionary) -> String:
	if item_count(str(item.get("id", ""))) <= 0:
		return "no_item"
	if not can_refine_rank(item):
		return "rank"
	var g := refine_gain(item)
	if g <= 0.0 or g > lingji_room() + 1e-6:
		return "lingji_full"
	return ""


## 炼化 dt 秒（按住炼化键时每帧调用）。没有灵石、位格不够、灵机接不住整块所得时不开始（B1：不再炼掉整块只收一部分）。
## 返回本次完成的一块所得灵机（没有完成时为 0）。
func refine_step(dt: float, item: Dictionary) -> float:
	var id := str(item.get("id", ""))
	if refine_block_reason(item) != "":
		refine_left = -1.0
		return 0.0
	if refine_left < 0.0:
		refine_left = refine_seconds()
	refine_left -= dt
	if refine_left > 0.0:
		return 0.0
	refine_left = -1.0
	if not inventory.remove(id, 1):
		return 0.0
	var g := store_lingji(refine_gain(item))
	refined_total += g
	return g


## 这枚灵石现在为什么不能凝聚："" 表示可以；"not_condensable"、"rank"（高于自身位格）、
## "no_lingji"（灵机不够花费）、"bag_full"（随身包放不下）。
func condense_block_reason(item: Dictionary) -> String:
	if typeof(item.get("condense")) != TYPE_DICTIONARY:
		return "not_condensable"
	if not can_condense_rank(item):
		return "rank"
	if not can_pay(condense_cost(item)):
		return "no_lingji"
	if item_space(str(item.get("id", ""))) < 1:
		return "bag_full"
	return ""


## 凝聚 dt 秒（按住凝聚键时每帧调用）。完成时一次提交：扣灵机、入包；做不了时不开始，中途停下不扣。
## 返回本步凝出的枚数（0 或 1）。
func condense_step(dt: float, item: Dictionary) -> int:
	if condense_block_reason(item) != "":
		condense_left = -1.0
		return 0
	if condense_left < 0.0:
		condense_left = condense_seconds(item)
	condense_left -= dt
	if condense_left > 0.0:
		return 0
	condense_left = -1.0
	var cost := condense_cost(item)
	# 上面已确认付得起、放得下：先入包再扣费，入包失败就不扣
	if add_item(str(item.get("id", "")), 1) > 0:
		return 0
	pay(cost)
	condensed_spent_total += cost
	condensed_count += 1
	return 1


func cancel_condense() -> void:
	condense_left = -1.0


func cancel_refine() -> void:
	refine_left = -1.0


## 把灵机投入转化率 dt 秒（按住修炼键时每帧调用）。返回本步买下的基点数。
## 每秒积累 lingji_per_s 的进度时间，够买下一个基点且灵机足够时才扣灵机、加一基点（整基点，无残差）。
func convert_step(dt: float) -> int:
	if at_cap():
		_convert_credit = 0.0
		return 0
	var price := bp_price(conversion_bp)
	var rate := OriginPlan.factor(origin, params.origin.rates, ["clear", "late"]) if params.has("origin") else 1.0
	_convert_credit += rate * float(params.get("convert", {}).get("lingji_per_s", 0.0)) * maxf(0.0, dt)
	var bought := 0
	while conversion_bp < stage_cap_bp() and price > 0.0 and _convert_credit + 1e-9 >= price and lingji + 1e-6 >= price:
		_convert_credit -= price
		lingji = maxf(0.0, lingji - price)
		invested_total += price
		conversion_bp += 1
		bought += 1
		price = bp_price(conversion_bp)
	# 灵机不够时不囤积进度时间，免得之后一帧连买很多
	if lingji + 1e-6 < price or at_cap():
		_convert_credit = 0.0
	else:
		_convert_credit = minf(_convert_credit, price)
	if bought > 0:
		_update_rank()
	return bought


func cancel_convert() -> void:
	_convert_credit = 0.0


func _update_rank() -> void:
	if rank == null:
		return
	var new_sub := sub_rank_for_bp(conversion_bp)
	rank.rank = int(realm.get("rank", 1))
	if new_sub != rank.sub_rank:
		var old := rank.sub_rank
		rank.sub_rank = new_sub
		sub_rank_changed.emit(old, new_sub)


# ---- 物品 ----

## 随身包里 id 的数量（炼化只取随身包）。
func item_count(id: String) -> int:
	return inventory.count(id) if inventory != null else 0


## 收进随身包，返回放不下的个数（调用方必须处理余数：保留原物或 stash_item，审查 0010 F2）。
func add_item(id: String, n: int = 1) -> int:
	return inventory.add(id, n) if inventory != null and n > 0 else maxi(0, n)


## 随身包还能放进多少个 id。
func item_space(id: String) -> int:
	return inventory.carry.space_for(id) if inventory != null else 0


## 放不下的物品记进待领取（随角色档保存，有空位时领取）。没有储物时返回 false。
func stash_item(id: String, n: int) -> bool:
	if inventory == null:
		return false
	inventory.stash(id, n)
	return true


## 收进随身包（所有入包的统一入口）。放不下的交给 spill(id, n) -> bool（B1 起由世界掉落接住，见 WorldDrops）；
## 没给 spill 或 spill 接不住时进待领取，绝不丢。返回实际入包的个数。
func receive_item(id: String, n: int, spill: Callable = Callable()) -> int:
	if n <= 0:
		return 0
	var left := add_item(id, n)
	if left > 0 and not (spill.is_valid() and bool(spill.call(id, left))):
		stash_item(id, left)
	return n - left


# ---- 护体与体魄 ----

## 受到一次同位格伤害（系数已算过）：先扣护体，余伤到体魄。返回是否重伤（体魄归零）。
func take_hit(damage: int) -> bool:
	return vitals.take(float(damage))


## 受到 source 位格、基础力量 power 的一次攻击：沿“护体 → 体魄”路径按多层防御方案 A 结算（DefensePath）。
## 护体与体魄都是主角的位格，系数只作用一次。返回路径结果；重伤与否看 vitality。
## 全免（大位格低于主角）时什么都不改，计时也不动。
func take_attack(source: RankValue, power: float) -> DefensePath.Result:
	var layers: Array[DefensePath.Layer] = [DefensePath.Layer.new(rank, vitals.guard_absorb())]
	var r := DefensePath.resolve(source, power, layers, rank)
	if r.any_effect():
		vitals.apply(r.absorbed[0], float(r.damage()) if r.remaining > 0.0 else 0.0)
	return r


## 每帧调用：护体重构与恢复、体魄恢复（各自计时）。
func regen(dt: float) -> void:
	vitals.step(dt)


## 重伤：保留一部分灵机，体魄回满，损失向下取整。返回损失的灵机。
func knockout() -> float:
	var keep := float(params.get("knockout", {}).get("lingji_keep", 0.5))
	var lost: float = DeathLoss.resolve_dict({"lingji": lingji, "loss_ratio": 1.0 - keep}).lost
	lingji -= lost
	vitals.reset()
	refine_left = -1.0
	condense_left = -1.0
	return lost


# ---- 存档 ----

func to_dict() -> Dictionary:
	# 物品不在这里：随身储物由 CharacterSave 单独写成 "inventory"（角色档 v5）
	var d := {"realm": str(realm.get("id", "")), "conversion_bp": conversion_bp, "lingji": lingji}
	# 护体、体魄与三项计时（guard_slow_left / body_slow_left / rebuild_left，审查 0008 F3）
	d["origin_v1"] = origin.duplicate()
	d["refine_stones"] = refine_stones
	d.merge(vitals.to_dict())
	# 瞬时额度当前值（角色档 v6，B1）：读档原样恢复，不刷新
	d["gather_quota"] = quota.value
	return d


## 读档或重置（换了一个角色状态）的次数。化尘队列登记作业时记下它，退还瞬时额度前核对：
## 旧角色的作业不能把额度退给新读入的角色（审查 0014 F3）。不存档。
var load_epoch := 0


## 当前版本存档里 cultivation 必须有的字段（审查 0011 F2）。旧版本各自必须有哪些见
## CharacterSave.required_cultivation_keys。
const SAVE_KEYS: Array[String] = ["realm", "conversion_bp", "lingji", "guard", "vitality",
	"guard_slow_left", "body_slow_left", "rebuild_left", "gather_quota", "origin_v1", "refine_stones"]


## 从存档恢复。返回错误信息，空字符串表示成功。
## 先在局部变量与临时 Vitals 里完成全部解析和校验，全部合法才一次性写入自己；失败时什么都不改，
## 不发 sub_rank_changed，炼化等瞬态计时也保持原样（审查 0011 F3）。
## required：文档必须带齐的字段，缺一个就拒绝，不按默认值补（审查 0011 F2）。由调用方按文档的
## 源版本给出（CharacterSave.required_cultivation_keys）：当前版本给 SAVE_KEYS，v5 给它当时就有的
## 八项（审查 0014 F1），v4 及更早给空数组、按默认值补缺。
func apply_dict(d: Variant, required: Array[String] = [], incoming: Inventory = null) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "修行状态格式错误"
	for k: String in required:
		if not (d as Dictionary).has(k):
			return "修行状态缺少 %s" % k
	# 大境界随存档持久化：读到本版本不支持的境界时拒绝，不把它截回蜕凡（审查 0004 F13）
	var saved_realm := str(d.get("realm", ""))
	if saved_realm != "" and saved_realm != str(realm.get("id", "")):
		return "角色境界 %s 本版本尚不支持" % saved_realm
	if d.has("conversion") and not d.has("conversion_bp"):
		return "修为是旧格式（小数），应先经角色档迁移"
	var bp_raw: Variant = d.get("conversion_bp", start_bp())
	if not (typeof(bp_raw) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(bp_raw)) or float(bp_raw) != floorf(float(bp_raw)):
		return "修为基点不是整数"
	for k: String in ["lingji", "vitality", "guard"]:
		if d.has(k) and not (typeof(d[k]) in [TYPE_INT, TYPE_FLOAT]):
			return "修行状态 %s 不是数" % k
	var l := float(d.get("lingji", 0.0))
	var v := float(d.get("vitality", max_vitality()))
	var g := float(d.get("guard", max_guard()))
	if not (is_finite(l) and is_finite(v) and is_finite(g)):
		return "修行状态不是有限数"
	var ids: Variant = d.get("origin_v1", ["plain", "unknown"])
	if not ids is Array:
		return "出身应为字符串数组"
	for value: Variant in ids:
		if not value is String:
			return "出身应为字符串数组"
	if params.has("origin"):
		var why := OriginPlan.check(ids, params.origin)
		if why != "":
			return why
	if typeof(d.get("refine_stones", false)) != TYPE_BOOL:
		return "采集预设格式错误"
	var gear := incoming if incoming != null else inventory
	var nv := Vitals.from_params(_guard_params(gear), _body_params(ids, gear))
	nv.vitality = clampf(v, 1.0, nv.max_vitality())
	nv.guard = clampf(g, 0.0, nv.max_guard())
	# 受伤计时随档恢复，读档不能跳过降速或重构（审查 0008 F3）
	var terr := nv.apply_timers(d)
	if terr != "":
		return terr
	# 瞬时额度（v6）：v5 及更早的档没有这项时按满额（只发生一次；required 已拦住 v6 缺字段）
	var qv := quota.max_value
	if d.has("gather_quota"):
		var qerr := BurstQuota.value_error(d["gather_quota"])
		if qerr != "":
			return qerr
		qv = clampf(float(d["gather_quota"]), 0.0, quota.max_value)
	if nv.guard <= 0.0 and nv.max_guard() > 0.0 and not nv.rebuilding():
		# 旧档（角色档 v3 及更早）没有 rebuild_left：护体为 0 时重新开始重构
		nv.rebuild_left = float(nv.guard_params.get("rebuild_s", 5.0))
	# ---- 全部合法，提交 ----
	origin = ids.duplicate()
	vitals.body_params = nv.body_params
	vitals.guard_params = nv.guard_params
	refine_stones = d.get("refine_stones", false)
	conversion_bp = clampi(int(bp_raw), start_bp(), stage_cap_bp())
	lingji = clampf(l, 0.0, capacity())
	vitals.guard = nv.guard
	vitals.vitality = nv.vitality
	vitals.guard_since_hurt = nv.guard_since_hurt
	vitals.body_since_hurt = nv.body_since_hurt
	vitals.rebuild_left = nv.rebuild_left
	quota.value = qv
	load_epoch += 1
	refine_left = -1.0
	condense_left = -1.0
	_convert_credit = 0.0
	_update_rank()
	return ""


## 黄金用例入口：{"op": ..., ...}
##   capacity / cost_per_percent / sub_rank：{"conversion": c}
##   lingji_between：{"from": a, "to": b}
##   absorb_rate：{"veins": n, "base_scale": s（可省，默认 1）}
##   refine_gain：{"refine_yield": y}
##   bp_from_fraction：{"conversion": c} → 基点（截断）
##   sub_rank_bp：{"bp": n}
##   format_bp：{"bp": n} → 显示文本（截断）
func resolve_dict(input: Dictionary) -> Dictionary:
	match str(input.get("op", "")):
		"capacity":
			return {"value": snappedf(curve_value(params["capacity"], float(input["conversion"])), 0.01)}
		"cost_per_percent":
			return {"value": snappedf(cost_per_percent(float(input["conversion"])), 0.01)}
		"sub_rank":
			return {"value": sub_rank_for(float(input["conversion"]))}
		"lingji_between":
			return {"value": snappedf(lingji_between(float(input["from"]), float(input["to"])), 1.0)}
		"absorb_rate":
			return {"value": snappedf(absorb_rate(int(input["veins"]), float(input.get("base_scale", 1.0))), 0.001)}
		"refine_gain":
			var it := {"refine_yield": input["refine_yield"]}
			if input.has("refine_cap"):
				it["refine_cap"] = input["refine_cap"]
			return {"value": snappedf(refine_gain(it), 0.01)}
		"bp_from_fraction":
			return {"value": bp_from_fraction(float(input["conversion"]))}
		"sub_rank_bp":
			return {"value": sub_rank_for_bp(int(input["bp"]))}
		"format_bp":
			return {"value": format_bp(int(input["bp"]))}
	return {"error": "bad_op"}
