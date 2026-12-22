class_name Cultivation
extends RefCounted
## 蜕凡的修行状态与灵机经济：灵机池、纳灵、有限炼化、以灵机推进转化率、体魄。纯规则，不碰场景树。
##
## 规则（草案，见 docs/rules-draft/cultivation.md，黄金用例 tests/core/golden/cultivation.json）：
## - 三项上限按小境界一档一档跳变（参数 stages，ADR 0022）：灵机上限在段内缓涨，体魄、护体上限在段内不变。
##   灵机不能超过容量，也不能为负。叠加次序：境界值 × 天赋倍率（厚生 / 薄身，只管体魄，取整）+ 装备加成。
## - 突破（修炼时跨过小境界门槛）：三项上限跳变，同时三条全部回满，护体重构与受伤降速清除，修炼停在门槛上。
## - 自行恢复（recover）：从空到满 idle_full_s 秒，与境界无关；主动纳灵 absorb_full_s 秒，附近灵石脉越多越快。
##   何时能自行恢复由 Actor 判断（空中移动时不恢复，不靠飞行刷修为）。
## - 飞行抵扣（ambient_rate）：每秒 base_per_s，附近每格灵石脉再加 per_vein_per_s，只抵飞行消耗、不入账。
## - 有限炼化：一块灵石耗时 refine.seconds，得到 refine_yield × refine.efficiency 灵机，且不超过物品的 refine_cap
##   （任何加成后都不得超过，B1）。所得先补自身，再补允许接收的容器（lingji_sinks）；接不住整块所得就不开始，
##   不会炼掉灵石却只收进一部分。允许跨小阶炼化，禁止向上跨大阶（物品大位格高于自身时不能炼化）。
## - 凝聚（自凝，B1）：花物品 condense.cost 灵机、condense.seconds 秒凝出一枚灵石，只允许当前或更低位格；
##   随身包放不下就不开始。凝聚花费 >= 炼回上限（数据检查保证），反复凝聚再炼化不会无中生有（T08）。
## - 飞行（B1）：飞行消耗按 FlightRule 结算，记在 flight_spent_total；参数在 flight 块。
## - 瞬时额度（B1）：采集立刻处理的格数（BurstQuota，参数在 gather_quota 块），随角色档保存。
## - 转化：以每秒 convert_per_s 的速度把灵机投入转化率；每 1% 的价钱在段内线性上涨（cost_per_percent，都在 stages 里）。
##   转化率到 stage_cap（99%）为止：外物积累的极限，之后要一点真（D1）。
## - 转化率内部是整数基点（conversion_bp，10000 = 100%，规格书 K3）：灵机只按整基点买入，
##   境界门槛按基点比较，显示一律截断（format_bp），98.99% 不会显示或判定成 99%。
## - 小境界由 realms.json 中各 sub_rank 的 progress_min 决定；rank 是共享的 RankValue，变化会直接反映到所有判定。
## - 体魄：同阶敌人的攻击扣体魄，归零即重伤；脱战 regen_delay 秒后按 regen_per_s 恢复。
## 参数来自 draft-data/cultivation.json，代码里不写数值。

signal sub_rank_changed(old_sub_rank: int, new_sub_rank: int)
## 修炼中突破小境界（读档、调试直接设定转化率不发）。change = {"old_sub_rank", "new_sub_rank",
## "before", "after"}，before / after 是突破前后的三项上限 {"guard", "vitality", "lingji"}（含天赋与装备）。
signal broke_through(change: Dictionary)

## 2：转化率改为整数基点（A2，规格书 K3）
## 3：炼化上限 refine_cap 与“接不住不开始”、凝聚、飞行收支、瞬时额度（B1）
## 4：三项上限按小境界跳变、突破回满、灵机自行恢复、90%→99%（ADR 0022）
const RULE_VERSION := 4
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


# ---- 突破成长（stages） ----

## 某境界某小境界的成长条目；没有时返回空字典。
func stage(realm_id: String, sub_rank: int) -> Dictionary:
	for s: Dictionary in params.get("stages", []):
		if str(s.get("realm", "")) == realm_id and int(s.get("sub_rank", 0)) == sub_rank:
			return s
	return {}


## 转化率基点 bp 所在的成长条目（门槛按整数基点比较，8999 仍是初期）。
func stage_at(bp: int) -> Dictionary:
	return stage(str(realm.get("id", "")), sub_rank_for_bp(bp))


## bp 在它那一段里走了多少（0–1）：段的起点是本小境界门槛，终点是下一小境界门槛（最后一段到 100%）。
## bp 可带小数（取一个基点的中点价钱时用），属于哪一段只看整数部分。
func _stage_ratio(bp: float) -> float:
	var sub := sub_rank_for_bp(floori(bp + 1e-6))
	var from := 0
	var to := BP_SCALE
	for s: Dictionary in realm.get("sub_ranks", []):
		if not s.has("progress_min"):
			continue
		var at := bp_of_threshold(float(s["progress_min"]))
		if int(s["sub_rank"]) == sub:
			from = at
		elif int(s["sub_rank"]) > sub:
			to = mini(to, at)
	return clampf((bp - from) / maxf(1.0, to - from), 0.0, 1.0)


## 段内取值：curve = [起点值, 终点值]。
func _stage_value(key: String, bp: float) -> float:
	var curve: Array = stage_at(floori(bp + 1e-6)).get(key, [])
	return lerpf(float(curve[0]), float(curve[1]), _stage_ratio(bp)) if curve.size() == 2 else 0.0


## 护体 / 体魄的参数：上限取该条目，恢复速度与受损降幅随上限同比放大（以第一条为基准），所以各境界回满用时相同。
func _layer_params(key: String, max_key: String, st: Dictionary) -> Dictionary:
	var p: Dictionary = params.get(key, {}).duplicate()
	var top := float(st.get(max_key, 0.0))
	var first: Dictionary = params.get("stages", [{}])[0]
	var k := top / maxf(1.0, float(first.get(max_key, top)))
	p["max"] = top
	p["regen_per_s"] = float(p.get("regen_per_s", 0.0)) * k
	p["hurt_drop"] = float(p.get("hurt_drop", 0.0)) * k
	return p


func _guard_params(robe: bool, st: Dictionary) -> Dictionary:
	var p := _layer_params("guard", "guard_max", st)
	if robe:
		p.max += float(params.loadout.guard_bonus)
	return p


func _body_params(ids: Array, belt: bool, st: Dictionary) -> Dictionary:
	var p := _layer_params("vitality", "vitality_max", st)
	if params.has("origin"):
		p["max"] = roundf(float(p["max"]) * OriginPlan.factor(ids, params.origin.rates, ["strong", "frail"]))
	if belt:
		p.max += float(params.loadout.body_bonus)
	return p


## 按当前境界、天赋、装备重算护体与体魄上限（穿脱护具、境界变化后调用）；当前值超出时收到上限。
func sync_gear() -> void:
	var st := stage_at(conversion_bp)
	vitals.guard_params = _guard_params(_equipped(inventory, "robe"), st)
	vitals.body_params = _body_params(origin, _equipped(inventory, "belt"), st)
	guard = minf(guard, max_guard())
	vitality = minf(vitality, max_vitality())


## 当前境界在 stages 里的次序（第一条 0，最后一条 1），界面用它决定状态条多长。
func growth_ratio() -> float:
	var all: Array = params.get("stages", [])
	return float(all.find(stage_at(conversion_bp))) / maxf(1.0, all.size() - 1)


## 三项上限的当前值（含天赋与装备）。
func maxes() -> Dictionary:
	return {"guard": max_guard(), "vitality": max_vitality(), "lingji": capacity()}


func scan_scale() -> float:
	return float(params.loadout.scan_scale) if _equipped(inventory, "crown") else 1.0


## 能否直接服用（目前只有归元丹，登记在 cultivation.json 的 loadout.pill）。
func is_pill(id: String) -> bool:
	return params.has("loadout") and id == str(params.loadout.pill)


## 服用 src 第 i 格的一枚丹药：满池不耗。返回错误信息，"" 表示成功。由 InventoryOps.use 调用并检查事务。
func take_pill(src: ItemContainer, i: int) -> String:
	var st := src.at(i)
	if st == null:
		return "空格"
	if not is_pill(st.id) or not st.plain():
		return "无法服用"
	if lingji >= capacity():
		return "灵机已满"
	st.count -= 1
	if st.count == 0:
		src.slots[i] = null
	gain(float(params.loadout.restore))
	return ""


var origin: Array = ["plain", "unknown"]


func start_as(ids: Array) -> String:
	var err := OriginPlan.check(ids, params.origin)
	if err != "":
		return err
	reset()
	origin = ids.duplicate()
	sync_gear()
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
## 正在炼化的物品条目与正在凝聚的物品 id：计时只对这一种有效，换了品级就从头计时（审查 0048 F1）
var _refining: Dictionary = {}
var _condensing := ""
## 瞬时额度（采集立刻处理的格数，随角色档保存）
var quota := BurstQuota.new()
## 允许接收灵机的容器（先补自身，再按顺序补这些）。首版为空，储能法器以后登记进来
var lingji_sinks: Array[LingjiSink] = []
## 修炼的进度时间：每秒累积 convert_per_s，够买下一个基点才扣灵机（不存档，停下即清零）
var _convert_credit := 0.0
## 累计统计（界面与测试用）
var absorbed_total := 0.0
## 自行恢复的累计（不含主动纳灵）
var recovered_total := 0.0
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
	for k: String in ["start_conversion", "stage_cap", "stages", "recover", "absorb", "refine", "guard", "vitality", "knockout",
			"flight", "gather_quota"]:
		if not params.has(k):
			out.append("修行参数缺少 %s" % k)
	for s: Dictionary in realm.get("sub_ranks", []):
		if stage(str(realm.get("id", "")), int(s.get("sub_rank", 0))).is_empty():
			out.append("修行参数 stages 缺少小境界 %d" % int(s.get("sub_rank", 0)))
	return out


## 回到开局状态（新角色）。
func reset() -> void:
	refine_stones = false
	origin = ["plain", "unknown"]
	load_epoch += 1
	conversion_bp = start_bp()
	if inventory != null:
		inventory.reset()
	sync_gear()
	vitals.reset()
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

func capacity() -> float:
	return capacity_at(conversion_bp)


func capacity_at(bp: int) -> float:
	return _stage_value("capacity", bp)


func max_vitality() -> float:
	return vitals.max_vitality()


func max_guard() -> float:
	return vitals.max_guard()


func stage_cap() -> float:
	return float(params.get("stage_cap", 0.99))


func at_cap() -> bool:
	return conversion_bp >= stage_cap_bp()


## 现在能否继续修炼：没到上限，且灵机够买下一个基点。
func can_convert() -> bool:
	return not at_cap() and lingji + 1e-6 >= bp_price(conversion_bp)


## 转化率在 c 时，再提升 1 个百分点要多少灵机。
func cost_per_percent(c: float) -> float:
	return _stage_value("cost_per_percent", c * BP_SCALE)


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


func _vein_count(veins: int) -> int:
	return clampi(veins, 0, int(params.get("absorb", {}).get("max_veins", 0)))


## 当地浓度下抵扣飞行消耗的速度：基准（base_per_s × 星球的 base_scale，见 draft-data/aura.json）+ 每格灵石脉
## per_vein_per_s（最多计 max_veins 格）。只给 FlightRule 用，不入账，也不随境界变化。
func ambient_rate(veins: int, base_scale: float = 1.0) -> float:
	var a: Dictionary = params.get("absorb", {})
	return float(a.get("base_per_s", 0.0)) * maxf(0.0, base_scale) + float(a.get("per_vein_per_s", 0.0)) * _vein_count(veins)


## 自行恢复速度：从空到满 recover.idle_full_s 秒（最低浓度下），随上限一起涨。cap < 0 时用当前上限。
func idle_rate(base_scale: float = 1.0, cap: float = -1.0) -> float:
	return (capacity() if cap < 0.0 else cap) / maxf(0.001, float(params.recover.idle_full_s)) * maxf(0.0, base_scale)


## 主动纳灵速度（已含自行恢复，不再另加）：从空到满 recover.absorb_full_s 秒，附近灵石脉计满 max_veins 格时再加 vein_bonus 倍。
func absorb_rate(veins: int, base_scale: float = 1.0, cap: float = -1.0) -> float:
	var near := float(_vein_count(veins)) / maxf(1.0, float(params.absorb.max_veins))
	return (capacity() if cap < 0.0 else cap) / maxf(0.001, float(params.recover.absorb_full_s)) \
		* (maxf(0.0, base_scale) + float(params.recover.vein_bonus) * near)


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


## 可炼化也可凝聚的灵石，按位格从低到高（界面切换品级用）。
static func stone_grades(items: Array) -> PackedStringArray:
	var found: Array[Dictionary] = []
	for it: Dictionary in items:
		if str(it.get("category", "")) == "lingshi" and it.has("condense") and it.has("refine_yield"):
			found.append(it)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra := item_rank(a)
		var rb := item_rank(b)
		return ra.sub_rank < rb.sub_rank if ra.rank == rb.rank else ra.rank < rb.rank)
	var out: PackedStringArray = []
	for it in found:
		out.append(str(it["id"]))
	return out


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


## 自行恢复 dt 秒，返回实际恢复的灵机。能不能恢复由 Actor.can_recover 判断。
## 炼化期间只填没有预留的部分，不挤掉这块灵石所得的位置（审查 0048 F2）。
func recover(dt: float, base_scale: float = 1.0) -> float:
	var free := maxf(0.0, capacity() - refine_reserve() - lingji)
	var g := gain(minf(idle_rate(base_scale) * maxf(0.0, dt), free))
	recovered_total += g
	return g


## 正在炼化的这块灵石要在自身灵机里预留多少：整块所得减去容器接得住的部分。没有在炼化时为 0，
## 所以完成、取消、重伤、读档都自动释放。
func refine_reserve() -> float:
	if refine_left < 0.0:
		return 0.0
	var r := refine_gain(_refining)
	for s in lingji_sinks:
		r -= maxf(0.0, s.room())
	return maxf(0.0, r)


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
## 中途换成另一种物品时，原来的进度作废，从头计时。
## 返回本次完成的一块所得灵机（没有完成时为 0）。灵机不在库存事务里，有事务在进行时原地等待（审查 0041 F1）。
func refine_step(dt: float, item: Dictionary) -> float:
	if InventoryTx.busy():
		return 0.0
	var id := str(item.get("id", ""))
	if refine_block_reason(item) != "":
		refine_left = -1.0
		return 0.0
	if refine_left < 0.0 or str(_refining.get("id", "")) != id:
		refine_left = refine_seconds()
		_refining = item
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


## 凝聚 dt 秒（按住凝聚键时每帧调用）。中途换成另一种时从头计时。完成时一次提交：扣灵机、入包；做不了时不开始，中途停下不扣。
## 返回本步凝出的枚数（0 或 1）。有事务在进行时原地等待，同 refine_step。
func condense_step(dt: float, item: Dictionary) -> int:
	if InventoryTx.busy():
		return 0
	if condense_block_reason(item) != "":
		condense_left = -1.0
		return 0
	var id := str(item.get("id", ""))
	if condense_left < 0.0 or _condensing != id:
		condense_left = condense_seconds(item)
		_condensing = id
	condense_left -= dt
	if condense_left > 0.0:
		return 0
	condense_left = -1.0
	var cost := condense_cost(item)
	# 上面已确认付得起、放得下：先入包再扣费，入包失败就不扣
	if add_item(id, 1) > 0:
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
## 每秒积累 convert_per_s 的进度时间，够买下一个基点且灵机足够时才扣灵机、加一基点（整基点，无残差）。
## 每买一个基点都核对门槛：跨过小境界就在门槛上突破并停下，不会带着旧上限继续买（ADR 0022）。
func convert_step(dt: float) -> int:
	if at_cap():
		_convert_credit = 0.0
		return 0
	var price := bp_price(conversion_bp)
	var rate := OriginPlan.factor(origin, params.origin.rates, ["clear", "late"]) if params.has("origin") else 1.0
	_convert_credit += rate * float(stage_at(conversion_bp).get("convert_per_s", 0.0)) * maxf(0.0, dt)
	var bought := 0
	while conversion_bp < stage_cap_bp() and price > 0.0 and _convert_credit + 1e-9 >= price and lingji + 1e-6 >= price:
		_convert_credit -= price
		lingji = maxf(0.0, lingji - price)
		invested_total += price
		conversion_bp += 1
		bought += 1
		if rank != null and sub_rank_for_bp(conversion_bp) != rank.sub_rank:
			_break_through()
			return bought
		price = bp_price(conversion_bp)
	# 灵机不够时不囤积进度时间，免得之后一帧连买很多
	if lingji + 1e-6 < price or at_cap():
		_convert_credit = 0.0
	else:
		_convert_credit = minf(_convert_credit, price)
	return bought


## 突破：境界与三项上限跳变，三条全部回满（作者 2026-12-22 定），护体重构与受伤降速清除。
func _break_through() -> void:
	# 突破前的上限按上一个基点取：conversion_bp 已经在门槛上，灵机上限会算成新一段的
	var before := {"guard": max_guard(), "vitality": max_vitality(), "lingji": capacity_at(conversion_bp - 1)}
	var old := rank.sub_rank
	_convert_credit = 0.0
	_update_rank()
	lingji = capacity()
	vitals.reset()
	broke_through.emit({"old_sub_rank": old, "new_sub_rank": rank.sub_rank, "before": before, "after": maxes()})


func cancel_convert() -> void:
	_convert_credit = 0.0


## 按转化率更新小境界与护体、体魄上限。sync_layers = false：上限已由调用方写好（读档时储物还没换成新的）。
func _update_rank(sync_layers: bool = true) -> void:
	if sync_layers:
		sync_gear()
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


## 收进随身包，返回放不下的个数（调用方必须处理余数：保留原物或走 receive_item，审查 0010 F2）。
func add_item(id: String, n: int = 1) -> int:
	return inventory.add(id, n) if inventory != null and n > 0 else maxi(0, n)


## 随身包还能放进多少个 id。
func item_space(id: String) -> int:
	return inventory.carry.space_for(id) if inventory != null else 0


## 收进随身包（所有产物入包的统一入口）：随身包 → land(id, n) -> bool（落成世界掉落）→ 待领取。
## 返回每一处各接住多少：{"bag", "landed", "pending", "left"}，四项之和恒等于 n。left 只在没有落点、
## 待领取也到上限（Inventory.MAX_COUNT）时才大于 0，调用方必须处理，不能当作已经收下（审查 0046 F4）。
## 事务进行中不会走到这里：产物的来源（化尘、出手）在开头就被 InventoryTx.busy 挡下，来源还在、没有产物。
func receive_item(id: String, n: int, land: Callable = Callable()) -> Dictionary:
	var out := {"bag": 0, "landed": 0, "pending": 0, "left": 0}
	if n <= 0:
		return out
	var left := add_item(id, n)
	out["bag"] = n - left
	if left > 0 and land.is_valid() and bool(land.call(id, left)):
		out["landed"] = left
	elif left > 0:
		out["left"] = inventory.stash(id, left) if inventory != null else left
		out["pending"] = left - int(out["left"])
	return out


## 不靠落地能不能接住一个 id（随身包有空位，或待领取没到上限）。
func can_hold(id: String) -> bool:
	return item_space(id) >= 1 or (inventory != null and inventory.stash_room(id) >= 1)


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
## 上次读档时超出灵机上限、被收掉的灵机（旧档的上限曲线不同，ADR 0022）。只供界面提示，不存档。
var load_clipped := 0.0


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
	var bp := clampi(int(bp_raw), start_bp(), stage_cap_bp())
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
	# 三项上限按档里的境界、天赋与装备算，缺护体或体魄时按这份上限补满
	var st := stage_at(bp)
	var nv := Vitals.from_params(_guard_params(_equipped(gear, "robe"), st), _body_params(ids, _equipped(gear, "belt"), st))
	var l := float(d.get("lingji", 0.0))
	var v := float(d.get("vitality", nv.max_vitality()))
	var g := float(d.get("guard", nv.max_guard()))
	if not (is_finite(l) and is_finite(v) and is_finite(g)):
		return "修行状态不是有限数"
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
	conversion_bp = bp
	lingji = clampf(l, 0.0, capacity())
	load_clipped = maxf(0.0, l - capacity())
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
	_update_rank(false)
	return ""


## 黄金用例入口：{"op": ..., ...}
##   capacity / cost_per_percent / sub_rank：{"conversion": c}
##   lingji_between：{"from": a, "to": b}
##   ambient_rate（飞行抵扣）：{"veins": n, "base_scale": s（可省，默认 1）}
##   idle_rate / absorb_rate：{"conversion": c, "veins": n, "base_scale": s}，按该转化率的上限算
##   maxes：{"realm", "sub_rank", "origin": [...], "robe": bool, "belt": bool}（后三项可省）→ 三项上限，灵机为 [段首, 段尾]
##   refine_gain：{"refine_yield": y}
##   bp_from_fraction：{"conversion": c} → 基点（截断）
##   sub_rank_bp：{"bp": n}
##   format_bp：{"bp": n} → 显示文本（截断）
func resolve_dict(input: Dictionary) -> Dictionary:
	match str(input.get("op", "")):
		"capacity":
			return {"value": snappedf(capacity_at(bp_from_fraction(float(input["conversion"]))), 0.01)}
		"cost_per_percent":
			return {"value": snappedf(cost_per_percent(float(input["conversion"])), 0.01)}
		"sub_rank":
			return {"value": sub_rank_for(float(input["conversion"]))}
		"lingji_between":
			return {"value": snappedf(lingji_between(float(input["from"]), float(input["to"])), 1.0)}
		"ambient_rate":
			return {"value": snappedf(ambient_rate(int(input["veins"]), float(input.get("base_scale", 1.0))), 0.001)}
		"idle_rate":
			return {"value": snappedf(idle_rate(float(input.get("base_scale", 1.0)), capacity_at(bp_from_fraction(float(input["conversion"])))), 0.001)}
		"absorb_rate":
			return {"value": snappedf(absorb_rate(int(input["veins"]), float(input.get("base_scale", 1.0)),
				capacity_at(bp_from_fraction(float(input["conversion"])))), 0.001)}
		"maxes":
			var st := stage(str(input["realm"]), int(input["sub_rank"]))
			if st.is_empty():
				return {"error": "no_stage"}
			return {"lingji": st["capacity"], "guard": _guard_params(bool(input.get("robe", false)), st)["max"],
				"vitality": _body_params(input.get("origin", ["plain", "unknown"]), bool(input.get("belt", false)), st)["max"]}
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
