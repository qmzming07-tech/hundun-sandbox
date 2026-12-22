extends TestCase
## 修行与灵机经济：黄金用例（按 draft-data 暂定参数）+ 灵机池、纳灵、炼化、转化、体魄、存档往返。

const GOLDEN := "res://tests/core/golden/cultivation.json"
const STONE := "item.lingshi.low"

var data: WorldData
var c: Cultivation


func before_each() -> void:
	data = WorldData.new()
	data.load_from()
	data.load_overlay()
	c = Cultivation.from_data(data, "cultivation.tuifan", RankValue.new(1, 1))


func _golden() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))


func test_overlay_loads_without_errors() -> void:
	assert_eq(data.errors.size(), 0, "\n".join(data.errors))
	assert_true(data.has_entry("creature.sand_crawler"))
	assert_true(data.has_entry(STONE))
	assert_eq(data.text("creature.spirit_beast"), "灵化兽")
	assert_eq(c.problems().size(), 0, "\n".join(c.problems()))


func test_rule_version_matches_golden() -> void:
	assert_eq(_golden().get("rule_version"), Cultivation.RULE_VERSION)


func test_all_golden_cases() -> void:
	var cases: Array = _golden().get("cases", [])
	assert_true(cases.size() >= 10, "黄金用例太少")
	for g: Dictionary in cases:
		var got := c.resolve_dict(g["input"])
		for key: String in g["expect"]:
			assert_eq(got.get(key), g["expect"][key], "%s %s — %s" % [g["id"], key, g["desc"]])


func test_start_state() -> void:
	assert_eq(c.conversion, 0.5)
	assert_eq(c.rank.sub_rank, 1)
	assert_true(c.lingji > 0.0 and c.lingji <= c.capacity())


func test_pool_never_overflows_or_goes_negative() -> void:
	c.gain(100000.0)
	assert_eq(c.lingji, c.capacity())
	assert_false(c.pay(c.capacity() + 1.0), "不够时全额支付失败")
	assert_eq(c.lingji, c.capacity(), "全额支付失败时一点不扣")
	assert_eq(c.pay_up_to(100000.0), c.capacity(), "尽量支付扣到 0 为止")
	assert_eq(c.lingji, 0.0)
	assert_true(c.pay(0.0), "零消耗永远成功")


## 从空到满要多少秒（不修炼、最低浓度）
func _fill_seconds(step: Callable) -> float:
	c.lingji = 0.0
	var t := 0.0
	while c.lingji < c.capacity() and t < 1000.0:
		step.call(0.1)
		t += 0.1
	return t


func test_every_stage_refills_in_the_same_time() -> void:
	for bp: int in [5000, 8999, 9000, 9899, 9900]:
		c.set_conversion_bp(bp)
		assert_true(absf(_fill_seconds(func(dt: float) -> void: c.recover(dt)) - 180.0) < 0.3, "%d 自行恢复约 3 分钟" % bp)
		assert_true(absf(_fill_seconds(func(dt: float) -> void: c.absorb(dt, 0)) - 60.0) < 0.3, "%d 主动纳灵约 1 分钟" % bp)
		assert_true(absf(_fill_seconds(func(dt: float) -> void: c.absorb(dt, 40)) - 30.0) < 0.3, "%d 灵石脉旁约 30 秒" % bp)
	assert_true(c.recovered_total > 0.0 and c.absorbed_total > 0.0)


func test_refine_consumes_stone_after_delay() -> void:
	c.lingji = 0.0
	c.add_item(STONE, 2)
	var stone := data.entry(STONE)
	var got := 0.0
	var t := 0.0
	while t < c.refine_seconds() - 0.05:
		got += c.refine_step(1.0 / 60.0, stone)
		t += 1.0 / 60.0
	assert_eq(got, 0.0, "炼化需要时间")
	assert_eq(c.item_count(STONE), 2)
	for i in 10:
		got += c.refine_step(1.0 / 60.0, stone)
	assert_eq(got, c.refine_gain(stone), "一块的所得（作者定：下品回 80）")
	assert_eq(c.item_count(STONE), 1)


func test_refine_refuses_when_full_or_empty() -> void:
	var stone := data.entry(STONE)
	assert_eq(c.refine_step(5.0, stone), 0.0, "没有灵石")
	c.add_item(STONE, 1)
	c.gain(100000.0)
	assert_eq(c.refine_step(5.0, stone), 0.0, "灵机已满不炼化")
	assert_eq(c.item_count(STONE), 1)


func test_convert_reaches_late_and_stops_at_cap() -> void:
	var changes: Array = []
	c.sub_rank_changed.connect(func(a: int, b: int) -> void: changes.append([a, b]))
	var need := c.lingji_between(0.5, 0.99)
	var fed := 0.0
	var guard := 0
	while not c.at_cap() and guard < 200000:
		c.lingji = c.capacity()
		c.convert_step(1.0 / 60.0)
		guard += 1
	assert_true(c.at_cap())
	fed = c.invested_total
	assert_eq(c.conversion_bp, 9900, "物质积累止于 99%")
	assert_eq(c.rank.sub_rank, 3, "99% 入后期")
	assert_eq(changes, [[1, 2], [2, 3]])
	assert_true(absf(fed - need) / need < 0.01, "投入 %f，应约为 %f" % [fed, need])
	var l := c.lingji
	assert_eq(c.convert_step(1.0), 0, "到上限后不再转化")
	assert_eq(c.lingji, l, "到上限后不再扣灵机")


func test_vitality_hit_knockout_regen() -> void:
	c.gain(100.0)
	var l := c.lingji
	var g := c.max_guard()
	assert_eq(g, 80.0, "规格书试用护体上限")
	assert_false(c.take_hit(int(g) + 30))
	assert_eq(c.guard, 0.0, "护体先抵，破碎")
	assert_eq(c.vitality, 70.0, "余伤穿到体魄")
	c.regen(1.0)
	assert_true(c.vitality > 70.0 and c.vitality < 71.0, "体魄受伤仍恢复，只是很慢")
	c.regen(5.0)
	assert_true(absf(c.guard - (g * 0.3 + 6.0)) < 0.001, "重构 5 秒完成回 30%，余下 1 秒按常态恢复（审查 0008 F5）")
	assert_true(c.take_hit(1000))
	var lost := c.knockout()
	assert_true(absf(lost - l * (1.0 - float(c.params["knockout"]["lingji_keep"]))) < 0.001)
	assert_eq(c.vitality, c.max_vitality())
	assert_eq(c.guard, c.max_guard(), "重伤后护体也回满")


func test_take_attack_uses_defense_path() -> void:
	# 同阶敌人：护体与体魄同属主角，系数只作用一次
	var r := c.take_attack(RankValue.new(1, 1), 30.0)
	assert_eq(r.absorbed[0], 30.0)
	assert_eq(c.guard, 50.0)
	assert_eq(c.vitality, c.max_vitality())
	# 低一小阶的敌人打中期主角：90%，护体抵完余伤到体魄
	c.set_conversion(0.9)
	assert_eq(c.rank.sub_rank, 2)
	c.vitality = c.max_vitality()
	r = c.take_attack(RankValue.new(1, 1), 100.0)
	assert_eq(r.absorbed[0], 50.0)
	assert_eq(c.vitality, c.max_vitality() - 40.0)
	# 凡俗或低一大阶：全免，什么都不改
	var since := c.vitals.body_since_hurt
	r = c.take_attack(RankValue.new(0, 0), 1000.0)
	assert_false(r.any_effect())
	assert_eq(c.vitals.body_since_hurt, since, "全免命中不改计时")


func test_save_round_trip() -> void:
	c.lingji = 0.0
	c.conversion = 0.7
	c.gain(123.0)
	c.add_item(STONE, 4)
	c.vitality = 55.0
	var d: Variant = JSON.parse_string(JSON.stringify(c.to_dict()))
	assert_false((d as Dictionary).has("items"), "物品不在修行状态里（角色档 v5 单独存 inventory）")
	assert_eq(d["conversion_bp"], 7000.0)
	var c2 := Cultivation.from_data(data, "cultivation.tuifan", RankValue.new(1, 1))
	assert_eq(c2.apply_dict(d), "")
	assert_eq(c2.conversion_bp, 7000)
	assert_eq(c2.lingji, 123.0)
	assert_eq(c2.vitality, 55.0)
	assert_eq(c2.inventory.apply_dict(JSON.parse_string(JSON.stringify(c.inventory.to_dict()))), "")
	assert_eq(c2.item_count(STONE), 4)
	assert_ne(c2.apply_dict("坏数据"), "")
	assert_eq(c2.apply_dict({"conversion_bp": 50000, "lingji": -3}), "")
	assert_eq(c2.conversion_bp, 9900, "越界转化率夹到上限")
	assert_eq(c2.lingji, 0.0)
	assert_ne(c2.apply_dict({"conversion": 0.7}), "", "小数旧格式不能绕过迁移直接读")
	assert_ne(c2.apply_dict({"conversion_bp": 7000.5}), "", "基点必须是整数")
	assert_eq(c2.conversion_bp, 9900, "拒绝时不改")


## 审查 0008 F3：存读后推进与连续推进一致（正常受伤、破盾中、重构将结束三种状态）。
func _reload(src: Cultivation) -> Cultivation:
	var d: Variant = JSON.parse_string(JSON.stringify(src.to_dict()))
	var c2 := Cultivation.from_data(data, "cultivation.tuifan", RankValue.new(1, 1))
	assert_eq(c2.apply_dict(d), "")
	return c2


func _same_after(setup: Callable, before_save: float, after: float, label: String) -> void:
	var a := Cultivation.from_data(data, "cultivation.tuifan", RankValue.new(1, 1))
	setup.call(a)
	a.regen(before_save)
	var b := _reload(a)
	a.regen(after)
	b.regen(after)
	assert_true(absf(a.guard - b.guard) < 1e-6, "%s 护体：连续 %f，存读 %f" % [label, a.guard, b.guard])
	assert_true(absf(a.vitality - b.vitality) < 1e-6, "%s 体魄：连续 %f，存读 %f" % [label, a.vitality, b.vitality])
	assert_eq(a.vitals.rebuilding(), b.vitals.rebuilding(), "%s 重构状态" % label)


func test_vitals_timers_survive_save() -> void:
	_same_after(func(x: Cultivation) -> void: x.take_hit(30), 1.0, 1.0, "正常受伤")
	_same_after(func(x: Cultivation) -> void: x.take_hit(90), 1.0, 1.0, "破盾中")
	_same_after(func(x: Cultivation) -> void: x.take_hit(90), 4.9, 0.5, "重构将结束")


func test_v3_save_without_timers_keeps_old_behavior() -> void:
	var d := c.to_dict()
	for k: String in ["guard_slow_left", "body_slow_left", "rebuild_left"]:
		d.erase(k)
	d["guard"] = 0.0
	assert_eq(c.apply_dict(d), "")
	assert_true(c.vitals.rebuilding(), "旧档护体为 0：重新开始重构")
	d.erase("guard")
	assert_eq(c.apply_dict(d), "")
	assert_eq(c.guard, c.max_guard(), "旧档没有护体：按满护体")


## 规格书 K3：转化率是整数基点，只按整基点扣灵机，门槛整数比较，显示截断。
func test_conversion_is_integer_basis_points() -> void:
	c.set_conversion_bp(8990)
	c.lingji = c.capacity()
	var l0 := c.lingji
	var bought := 0
	for i in 600:
		bought += c.convert_step(1.0 / 60.0)
		if c.conversion_bp >= 8999:
			break
	assert_eq(c.conversion_bp, 8999)
	assert_eq(c.rank.sub_rank, 1, "89.99% 仍为初期")
	assert_eq(Cultivation.format_bp(c.conversion_bp), "89.99%", "显示截断，不进位成 90%")
	var price_sum := 0.0
	for bp in range(8990, 8999):
		price_sum += c.bp_price(bp)
	assert_true(absf((l0 - c.lingji) - price_sum) < 1e-6, "扣掉的灵机正好是买下的基点之价")
	# 灵机不够下一个基点：不扣、不前进，can_convert 为假
	c.lingji = c.bp_price(c.conversion_bp) * 0.5
	var l := c.lingji
	assert_false(c.can_convert())
	assert_eq(c.convert_step(10.0), 0)
	assert_eq(c.lingji, l)
	c.lingji = c.capacity()
	while c.convert_step(1.0 / 60.0) == 0 and not c.at_cap():
		pass
	assert_eq(c.conversion_bp, 9000)
	assert_eq(c.rank.sub_rank, 2, "整 9000 基点入中期")
	assert_false(c.at_cap(), "90% 不是终点（作者 2026-12-22）")
