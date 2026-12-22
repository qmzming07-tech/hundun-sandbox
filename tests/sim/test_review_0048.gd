extends TestCase
## 审查 0048 的回归（模拟层）。F1–F3 都经 WorldSession → Actor 的真实推进顺序（先运动、后修行动作与自行恢复），
## 不直接调 Cultivation：原来的缺陷正是出在这条链路上。
## F1 换灵石品级不继承进度；F2 炼化为整块所得预留位置；F3 切换飞行、惯性滑行、高速都不能刷灵机；
## F4 越界修为按源版本拒绝读档。

const GROUND := 64
const DT := 1.0 / 60.0
const LOW := "item.lingshi.low"
const MID := "item.lingshi.mid"
const HIGH := "item.lingshi.high"

var s: WorldSession
var a: Actor
var c: Cultivation
var codes: Array[String] = []


func before_each() -> void:
	s = WorldSession.new(SimFixture.data(), SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.t", rank, SimFixture.cultivation(rank))
	c = a.cultivation
	s.add_actor(a)
	s.put_at_spawn(a)
	_select(LOW)
	_step({})
	codes.clear()


func _select(id: String) -> void:
	a.refine_item = SimFixture.data().entry(id)
	a.condense_item = SimFixture.data().entry(id)


func _item(id: String) -> Dictionary:
	return SimFixture.data().entry(id)


## 推进一帧。o：held（动作数组）、move、boost、toggle、jump
func _step(o: Dictionary) -> void:
	var it := Actor.Intent.new()
	it.move = o.get("move", Vector2.ZERO)
	it.boost = o.get("boost", false)
	it.toggle_fly = o.get("toggle", false)
	it.jump = o.get("jump", false)
	it.held = PackedStringArray(o.get("held", []))
	s.step(DT, {a.id: it})
	for e: Dictionary in s.update_activities(DT, {a.id: it})[a.id]:
		codes.append(str(e["code"]))


func _frames(n: int, o: Dictionary) -> void:
	for i in n:
		_step(o)


## 一直按住，直到出现事件 code，返回用了几帧（超过 limit 返回 -1）
func _until(code: String, o: Dictionary, limit: int = 1200) -> int:
	codes.clear()
	for i in limit:
		_step(o)
		if codes.has(code):
			return i + 1
	return -1


func _late(lingji: float) -> void:
	c.set_conversion_bp(9900)
	c.lingji = lingji


# ---- F1：换品级重新计时 ----

func test_f1_condense_switch_restarts_the_clock() -> void:
	# 审查复现：下品凝 119 帧后切上品，原来再过 2 帧就得到一枚上品
	for pair: Array in [[LOW, MID], [LOW, HIGH], [MID, HIGH]]:
		before_each()
		_late(1800.0)
		_select(pair[0])
		var hold := {"held": ["condense"]}
		_frames(floori(c.condense_seconds(_item(pair[0])) / DT) - 1, hold)
		assert_eq(c.item_count(pair[0]), 0, "还差一点没凝成")
		_select(pair[1])
		var used := _until("condensed", hold)
		var full := c.condense_seconds(_item(pair[1]))
		assert_true(absf(used * DT - full) <= DT * 2.0, "%s→%s 要重新花 %s 秒，实际 %s" % [pair[0], pair[1], full, used * DT])
		assert_eq(c.item_count(pair[0]), 0, "旧品级没有凝出来")
		assert_eq(c.item_count(pair[1]), 1)
		assert_eq(c.condensed_spent_total, c.condense_cost(_item(pair[1])), "只扣新品级的一份花费")


func test_f1_condense_switch_down_and_back() -> void:
	_late(1800.0)
	_select(HIGH)
	var hold := {"held": ["condense"]}
	_frames(400, hold)
	_select(LOW)
	_step(hold)
	_select(HIGH)
	_frames(120, hold)
	assert_eq(c.condensed_count, 0, "切走再切回来也从头计时")
	assert_eq(c.condensed_spent_total, 0.0, "没凝成不扣灵机")


func test_f1_condense_switch_to_unaffordable_stops_without_cost() -> void:
	_late(700.0)
	var hold := {"held": ["condense"]}
	_frames(119, hold)
	_select(HIGH)
	codes.clear()
	_frames(30, hold)
	assert_eq(codes, ["condense_no_lingji"] as Array[String], "说明原因，而且只说一次")
	assert_eq(a.activity, "")
	assert_eq(c.condensed_spent_total, 0.0)
	assert_eq(c.item_count(HIGH) + c.item_count(LOW), 0)
	_select(LOW)
	_frames(119, hold)
	assert_eq(c.condensed_count, 0, "切回下品同样从头计时")
	assert_true(_until("condensed", hold, 5) > 0, "不用松键就能接着凝新选的品级")


func test_f1_condense_switch_with_full_bag() -> void:
	_late(1800.0)
	var inv := c.inventory
	# 下品留一叠没放满的，其余格子都占住：下品放得下，上品放不下
	inv.add(LOW, 1)
	for i in 200:
		if c.item_space(HIGH) < 1:
			break
		inv.add("item.weathered_sand", 1000)
		if c.item_space("item.weathered_sand") < 1:
			break
	assert_eq(c.item_space(HIGH), 0, "上品放不下")
	assert_true(c.item_space(LOW) > 0, "下品放得下")
	var hold := {"held": ["condense"]}
	_frames(119, hold)
	var l := c.lingji
	_select(HIGH)
	codes.clear()
	_frames(10, hold)
	assert_eq(codes, ["condense_bag_full"] as Array[String])
	assert_eq(c.lingji, l, "不扣灵机")
	assert_eq(c.item_count(LOW), 1)


func test_f1_refine_switch_restarts_and_consumes_only_the_new_grade() -> void:
	for pair: Array in [[LOW, MID], [LOW, HIGH], [MID, HIGH], [HIGH, LOW]]:
		before_each()
		_late(0.0)
		for id: String in [LOW, MID, HIGH]:
			c.add_item(id, 2)
		_select(pair[0])
		var hold := {"held": ["refine"]}
		var n := floori(c.refine_seconds() / DT) - 1
		_frames(n, hold)
		_select(pair[1])
		_frames(n, hold)
		assert_eq(c.item_count(pair[1]), 2, "%s→%s 不继承进度" % pair)
		assert_true(_until("refined", hold, 4) > 0, "按新品级计满才炼完")
		assert_eq(c.item_count(pair[0]), 2, "旧品级一块没少")
		assert_eq(c.item_count(pair[1]), 1, "新品级只扣一块")
		assert_eq(c.refined_total, c.refine_gain(_item(pair[1])), "所得足额")


func test_f1_refine_switch_to_missing_or_too_big_stops() -> void:
	_late(1000.0)
	c.add_item(LOW, 1)
	c.add_item(HIGH, 1)
	var hold := {"held": ["refine"]}
	_frames(30, hold)
	_select(MID)
	codes.clear()
	_frames(10, hold)
	assert_eq(codes, ["no_item"] as Array[String])
	_select(HIGH)
	codes.clear()
	_frames(200, hold)
	assert_eq(codes, ["lingji_full"] as Array[String])
	assert_eq([c.item_count(LOW), c.item_count(HIGH)], [1, 1], "石头都没动")
	assert_eq(c.refined_total, 0.0)


func test_f1_release_midway_changes_nothing() -> void:
	_late(1000.0)
	c.add_item(LOW, 1)
	for what: String in ["refine", "condense"]:
		_frames(60, {"held": [what]})
		_step({})
		_frames(60, {"held": [what]})
		_step({})
	assert_eq(c.item_count(LOW), 1)
	assert_eq([c.refined_total, c.condensed_spent_total], [0.0, 0.0], "中断不累计进度，也不扣费")


# ---- F2：炼化预留位置 ----

## 在余量比整块所得多 extra 的状态下按住 V，返回 [用了几帧, 最后的灵机]
func _refine_with_margin(bp: int, id: String, extra: float) -> int:
	before_each()
	c.set_conversion_bp(bp)
	_select(id)
	c.add_item(id, 1)
	c.lingji = c.capacity() - c.refine_gain(_item(id)) - extra
	return _until("refined", {"held": ["refine"]}, 400)


func test_f2_block_fits_exactly_or_with_small_margin() -> void:
	for t: Array in [[9900, HIGH], [9900, MID], [9000, MID], [5000, LOW]]:
		for extra: float in [0.0, 0.5, 5.0, 30.0]:
			var used := _refine_with_margin(t[0], t[1], extra)
			var why := "%d 基点炼 %s，余量多 %s" % [t[0], t[1], extra]
			assert_true(used > 0, why + "：应能炼完")
			assert_true(absf(used * DT - c.refine_seconds()) <= DT * 2.0, why + "：用时不变")
			assert_eq(c.item_count(t[1]), 0, why + "：只扣一块")
			assert_true(absf(c.refined_total - c.refine_gain(_item(t[1]))) < 1e-6, why + "：足额到账 %s" % c.refined_total)
			assert_true(c.lingji <= c.capacity() + 1e-6, why + "：不超过上限")


func test_f2_reviewer_case_355_of_1800() -> void:
	_late(355.0)
	_select(HIGH)
	c.add_item(HIGH, 1)
	assert_true(_until("refined", {"held": ["refine"]}, 400) > 0)
	assert_true(absf(c.lingji - 1800.0) < 1e-6, "355 起步，恢复填满 5 点空位后停住：%s" % c.lingji)


func test_f2_recovery_still_fills_the_unreserved_part() -> void:
	_late(0.0)
	_select(HIGH)
	c.add_item(HIGH, 1)
	_frames(60, {"held": ["refine"]})
	assert_true(absf(c.lingji - c.idle_rate()) < 0.2, "没碰到预留线之前照常恢复：%s" % c.lingji)


func test_f2_short_by_a_little_does_not_start() -> void:
	for t: Array in [[9900, HIGH], [9000, MID]]:
		var used := _refine_with_margin(t[0], t[1], -0.5)
		assert_eq(used, -1, "差半点就不开始")
		assert_eq(c.item_count(t[1]), 1, "不吞石头")
		assert_eq(c.refined_total, 0.0)
		assert_eq(codes, ["lingji_full"] as Array[String], "说明原因，只说一次")
		assert_true(absf(c.lingji - c.capacity()) < c.refine_gain(_item(t[1])), "恢复不受影响")
		assert_true(c.lingji > c.capacity() - c.refine_gain(_item(t[1])) + 0.5, "没有预留时恢复照常进行")


func test_f2_cancel_releases_the_reservation() -> void:
	_late(360.0)
	_select(HIGH)
	c.add_item(HIGH, 1)
	_frames(60, {"held": ["refine"]})
	assert_true(absf(c.lingji - 360.0) < 1e-6, "炼化期间恢复停在预留线上：%s" % c.lingji)
	assert_eq(a.activity, "refine")
	_frames(60, {})
	assert_true(absf(c.lingji - 360.0 - c.idle_rate()) < 0.5, "松手后立刻恢复：%s" % c.lingji)
	assert_eq(c.item_count(HIGH), 1)
	assert_eq(c.refined_total, 0.0)


func test_f2_holding_refines_one_block_after_another() -> void:
	_late(0.0)
	_select(MID)
	c.add_item(MID, 4)
	_frames(roundi(c.refine_seconds() / DT) * 4 + 8, {"held": ["refine"]})
	assert_eq(c.item_count(MID), 0, "按住不放逐块炼下去")
	assert_true(absf(c.refined_total - 340.0 * 4.0) < 1e-6)


# ---- F3：飞行与惯性 ----

func _airborne() -> void:
	_late(100.0)
	a.body.position.y = 10.0
	a.body.flying = true
	_step({})


func test_f3_toggling_flight_while_travelling_never_gains() -> void:
	var right := Vector2(1, 0)
	# 每 24 帧里关飞 6 帧是审查的复现，其余是不同节奏
	for t: Array in [[24, 6], [24, 12], [10, 5], [2, 1], [40, 15]]:
		before_each()
		_airborne()
		_frames(60, {"move": right})
		c.lingji = 100.0
		var x := a.body.position.x
		var touched := false
		for i in 240:
			var k := i % int(t[0])
			_step({"move": right, "toggle": k == 0 and i > 0 or k == int(t[0]) - int(t[1])})
			touched = touched or a.body.on_floor
		assert_false(touched, "全程未落地")
		assert_true(absf(a.body.position.x - x) > 60.0, "确实在赶路")
		assert_true(c.lingji <= 100.0 + 1e-6, "关飞节奏 %s：灵机 %s" % [t, c.lingji])


func test_f3_glide_after_flight_waits_for_landing() -> void:
	_airborne()
	_frames(60, {"move": Vector2(1, 0)})
	c.lingji = 100.0
	_step({"toggle": true})
	for i in 600:
		if a.body.on_floor:
			break
		assert_eq(c.lingji, 100.0, "滑行与下落途中不恢复")
		_step({})
	assert_true(a.body.on_floor)
	_frames(60, {})
	assert_true(c.lingji > 100.0 + c.idle_rate() * 0.8, "落地站稳后照常恢复")


func test_f3_boost_glide_does_not_recover() -> void:
	_airborne()
	c.lingji = 1000.0
	_frames(60, {"move": Vector2(1, 0), "boost": true})
	_step({"toggle": true, "move": Vector2(1, 0)})
	var l := c.lingji
	_frames(30, {"move": Vector2(1, 0)})
	assert_false(a.body.on_floor)
	assert_eq(c.lingji, l)


func test_f3_cruise_net_zero_hover_and_jump_recover() -> void:
	_airborne()
	_frames(60, {"move": Vector2(1, 0)})
	c.lingji = 100.0
	_frames(240, {"move": Vector2(1, 0)})
	assert_eq(c.lingji, 100.0, "持续巡航净零")
	_frames(30, {})
	c.lingji = 100.0
	_frames(60, {})
	assert_true(absf(c.lingji - 100.0 - c.idle_rate()) < 0.2, "停稳悬停恢复")
	# 地面：边走边跳，全程恢复
	before_each()
	_late(100.0)
	var air := 0
	for i in 240:
		_step({"move": Vector2(1, 0), "jump": i % 60 == 0})
		air += 0 if a.body.on_floor else 1
	assert_true(air > 60, "确实跳起来了")
	assert_true(absf(c.lingji - 100.0 - c.idle_rate() * 4.0) < 0.5, "正常行走与跳落全程恢复：%s" % c.lingji)


func test_f3_plain_fall_recovers() -> void:
	_late(100.0)
	a.body.position.y = 10.0
	_frames(30, {})
	assert_false(a.body.on_floor)
	assert_true(absf(c.lingji - 100.0 - c.idle_rate() * 0.5) < 0.2, "没开过飞行的跌落照常恢复：%s" % c.lingji)


func test_f3_boost_flight_costs() -> void:
	_airborne()
	c.lingji = 1000.0
	_frames(120, {"move": Vector2(1, 0), "boost": true})
	assert_true(c.lingji < 995.0, "高速正常消耗：%s" % c.lingji)


func test_f3_hover_with_boost_cannot_absorb() -> void:
	# 审查复现：悬停 Shift+C 四秒 100→208
	_airborne()
	_frames(240, {"boost": true, "held": ["absorb"]})
	assert_true(c.lingji < 100.0, "高速档悬停仍在付费，不能纳灵：%s" % c.lingji)
	assert_true(codes.has("absorb_boosting"), "说明原因")
	assert_eq(a.activity, "")
	# 灵机耗尽、付不起高速时也不能靠降档绕过去
	c.lingji = 0.0
	_frames(120, {"boost": true, "held": ["absorb"]})
	assert_true(c.lingji <= 1e-6, "灵机为 0 时按着高速也不回：%s" % c.lingji)
	_frames(60, {"held": ["absorb"]})
	assert_true(c.lingji > c.idle_rate() * 2.0, "松开高速立刻能纳灵：%s" % c.lingji)


func test_f3_boost_key_on_ground_does_not_matter() -> void:
	_late(100.0)
	_frames(60, {"boost": true, "held": ["absorb"]})
	assert_true(c.lingji > 100.0 + c.idle_rate() * 2.0, "地面上按着 Shift 照常纳灵")


# ---- F4：越界修为拒绝读档 ----

func _doc(version: int, bp: Variant) -> Dictionary:
	var text := FileAccess.get_file_as_string("res://tests/fixtures/saves/character_v%d.json" % version)
	var d: Dictionary = JSON.parse_string(text)
	d["cultivation"]["conversion_bp"] = bp
	return d


func test_f4_legal_bounds_load() -> void:
	for t: Array in [[5, 9000], [6, 9000], [7, 9000], [8, 5000], [8, 9000], [9, 5000], [9, 9000], [9, 9899], [9, 9900]]:
		var live := SimFixture.cultivation()
		assert_eq(CharacterSave.apply(_doc(t[0], t[1]), live).error, "", "v%d %d 基点合法" % t)
		assert_eq(live.conversion_bp, int(t[1]))


func test_f4_out_of_range_is_rejected_and_nothing_changes() -> void:
	for t: Array in [[5, 9001], [6, 9001], [7, 9001], [8, 9001], [8, 9900], [8, 9999], [8, 4999], [9, 9901], [9, 9999],
			[9, 10000], [9, 4999], [9, 0], [9, -1], [9, 1.0e300]]:
		var live := SimFixture.cultivation()
		live.set_conversion_bp(6100)
		live.lingji = 12.0
		live.inventory.add(LOW, 3)
		live.refine_left = 0.5
		var log := BehaviorLog.new()
		log.record("keep")
		var fired: Array[int] = [0]
		live.sub_rank_changed.connect(func(_x: int, _y: int) -> void: fired[0] += 1)
		var before := [live.to_dict(), live.inventory.to_dict(), log.to_dict(), live.load_epoch, live.refine_left]
		var doc := _doc(t[0], t[1])
		var raw := JSON.stringify(doc)
		var r := CharacterSave.apply(doc, live, log)
		assert_true(r.error.contains("合法范围"), "v%d %s 应拒绝并说明：%s" % [t[0], t[1], r.error])
		assert_eq([live.to_dict(), live.inventory.to_dict(), log.to_dict(), live.load_epoch, live.refine_left], before, "当前角色不变")
		assert_eq(fired[0], 0, "不发信号")
		assert_eq(JSON.stringify(doc), raw, "传入的存档内容不变")


func test_f4_missing_or_malformed_still_rejected() -> void:
	for v: int in [8, 9]:
		for bad: Variant in ["9000", null, 8200.5, true]:
			assert_ne(CharacterSave.apply(_doc(v, bad), SimFixture.cultivation()).error, "", "v%d 基点 %s" % [v, bad])
		var d := _doc(v, 8200)
		(d["cultivation"] as Dictionary).erase("conversion_bp")
		assert_true(CharacterSave.apply(d, SimFixture.cultivation()).error.contains("conversion_bp"), "v%d 缺字段" % v)


func test_f4_old_fraction_saves_checked_after_migration() -> void:
	var doc := {"kind": "character", "version": 4, "id": "c_x", "name": "旧档", "cultivation": {"realm": "realm.tuifan", "conversion": 0.9,
		"lingji": 30.0, "items": {}}, "behavior": {}}
	var live := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(doc.duplicate(true), live).error, "")
	assert_eq(live.conversion_bp, 9000)
	doc["cultivation"]["conversion"] = 0.95
	assert_true(CharacterSave.apply(doc, live).error.contains("合法范围"))


func test_f4_every_strict_version_registers_a_range() -> void:
	for v in range(CharacterSave.STRICT_STRUCTURE_SINCE, CharacterSave.FORMAT_VERSION + 1):
		assert_true(CharacterSave._BP_RANGE_BY_VERSION.has(v), "v%d 登记了修为范围" % v)
	assert_eq(int(CharacterSave._BP_RANGE_BY_VERSION[CharacterSave.FORMAT_VERSION][1]), SimFixture.cultivation().stage_cap_bp(),
		"当前版本的上限与数据一致：改了 stage_cap 就要升存档版本")


func test_f4_old_save_over_new_capacity_still_clipped() -> void:
	var d := _doc(8, 8000)
	d["cultivation"]["lingji"] = 480.0
	var live := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(d, live).error, "")
	assert_eq(live.lingji, 210.0)
	assert_eq(live.load_clipped, 270.0)
