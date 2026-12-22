extends TestCase
## 突破成长（ADR 0022，docs/rules-draft/growth.md）：门槛、跳变与回满、天赋与装备叠加、灵石品级、旧档上限、存档往返。

const DT := 1.0 / 60.0

var data: WorldData
var c: Cultivation


func before_each() -> void:
	data = SimFixture.data()
	c = SimFixture.cultivation(RankValue.new(1, 1))


func _until_rank(sub: int) -> Array:
	var got: Array = []
	var on := func(x: Dictionary) -> void: got.append(x)
	c.broke_through.connect(on)
	for i in 100000:
		if c.rank.sub_rank >= sub:
			break
		c.gain(1.0e9)
		c.convert_step(DT)
	c.broke_through.disconnect(on)
	return got


func test_breakthrough_jumps_and_refills_all_three() -> void:
	c.set_conversion_bp(8998)
	c.gain(1.0e9)
	c.take_hit(120)   # 护体打碎、体魄受伤
	assert_true(c.vitals.rebuilding())
	var got := _until_rank(2)
	assert_eq(got.size(), 1, "只结算一次")
	assert_eq(got[0]["old_sub_rank"], 1)
	assert_eq(got[0]["new_sub_rank"], 2)
	assert_eq(roundi(got[0]["before"]["lingji"]), 240)
	assert_eq(got[0]["after"], {"guard": 200.0, "vitality": 250.0, "lingji": 600.0})
	assert_eq(c.conversion_bp, 9000, "停在门槛上")
	assert_eq([c.lingji, c.vitality, c.guard], [600.0, 250.0, 200.0], "三条全部回满")
	assert_false(c.vitals.rebuilding(), "护体重构清除")
	assert_eq(c.to_dict()["body_slow_left"], 0.0, "受伤降速清除")
	c.set_conversion_bp(9898)
	got = _until_rank(3)
	assert_eq(got.size(), 1)
	assert_eq(c.conversion_bp, 9900)
	assert_eq([c.lingji, c.vitality, c.guard], [1800.0, 600.0, 500.0])
	assert_true(c.at_cap())


func test_one_long_step_never_skips_a_threshold() -> void:
	c.set_conversion_bp(8990)
	c.gain(1.0e9)
	c.convert_step(1000.0)
	assert_eq(c.conversion_bp, 9000, "一步再长也停在门槛，不带着旧灵机越过去")
	assert_eq(c.lingji, c.capacity())


func test_9899_is_not_late() -> void:
	c.set_conversion_bp(9899)
	assert_eq(c.rank.sub_rank, 2)
	assert_eq(c.max_vitality(), 250.0)
	assert_eq(Cultivation.format_bp(c.conversion_bp), "98.99%")


func test_load_does_not_count_as_breakthrough() -> void:
	c.set_conversion_bp(9000)
	c.vitality = 40.0
	c.guard = 10.0
	c.lingji = 5.0
	var c2 := SimFixture.cultivation(RankValue.new(1, 1))
	var fired := [0]
	c2.broke_through.connect(func(_x: Dictionary) -> void: fired[0] += 1)
	assert_eq(c2.apply_dict(JSON.parse_string(JSON.stringify(c.to_dict())), Cultivation.SAVE_KEYS), "")
	assert_eq(fired[0], 0)
	assert_eq([c2.lingji, c2.vitality, c2.guard], [5.0, 40.0, 10.0], "读档不回满，不能靠读档补血")
	assert_eq([c2.max_vitality(), c2.max_guard()], [250.0, 200.0])


func test_origin_and_gear_stack_across_breakthrough() -> void:
	assert_eq(c.start_as(["plain", "strong", "unknown"]), "")
	var belt := str(c.params.loadout.belt)
	(c.inventory.equip["apparel"] as ItemContainer).add(belt, 1)
	c.sync_gear()
	assert_eq(c.max_vitality(), 140.0, "100 × 1.2 + 20")
	c.set_conversion_bp(8999)
	_until_rank(2)
	assert_eq(c.max_vitality(), 320.0, "250 × 1.2 + 20")
	assert_eq(c.vitality, 320.0)
	# 换上装备的上限要能随档恢复：装备从新储物里认，不看旧储物
	var doc := CharacterSave.serialize("c_x", "甲", c, null)
	var c2 := SimFixture.cultivation(RankValue.new(1, 1))
	assert_eq(CharacterSave.apply(JSON.parse_string(JSON.stringify(doc)), c2).error, "")
	assert_eq(c2.max_vitality(), 320.0)
	assert_eq(c2.vitality, 320.0, "读档时储物还没换上也不能把体魄收低")


func test_layers_refill_as_fast_after_breakthrough() -> void:
	var secs: Array[float] = []
	for bp: int in [5000, 9000, 9900]:
		c.set_conversion_bp(bp)
		c.vitals.reset()
		c.vitality = 1.0
		var t := 0.0
		while c.vitality < c.max_vitality() and t < 200.0:
			c.regen(0.1)
			t += 0.1
		secs.append(t)
	assert_true(absf(secs[0] - secs[1]) < 0.6 and absf(secs[1] - secs[2]) < 0.6, "体魄回满用时相同：%s" % [secs])


func test_high_stone_fits_late_pool_only() -> void:
	var high := data.entry("item.lingshi.high")
	c.set_conversion_bp(9900)
	c.lingji = c.capacity()
	for i in 2000:
		if c.condense_step(0.05, high) > 0:
			break
	assert_eq(c.item_count("item.lingshi.high"), 1, "后期凝得出上品（1600）")
	assert_eq(c.lingji, 200.0)
	for i in 100:
		if c.refine_step(0.05, high) > 0.0:
			break
	assert_eq(c.lingji, 1640.0, "接得住整块 1440")
	c.add_item("item.lingshi.high", 1)
	c.lingji = 361.0
	assert_eq(c.refine_block_reason(high), "lingji_full", "余量不足整块时不开始")
	c.lingji = 360.0
	assert_eq(c.refine_block_reason(high), "")


func test_old_save_lingji_is_clipped() -> void:
	var d := c.to_dict()
	d["conversion_bp"] = 8000
	d["lingji"] = 480.0
	assert_eq(c.apply_dict(d), "")
	assert_eq(c.lingji, 210.0)
	assert_eq(c.load_clipped, 270.0)
	d["lingji"] = 100.0
	assert_eq(c.apply_dict(d), "")
	assert_eq(c.load_clipped, 0.0)


func test_breakthrough_makes_you_sturdier_but_mid_foes_still_hurt() -> void:
	# 站着挨打，每 cooldown 秒一下，直到重伤或 180 秒。返回撑了多久
	var survive := func(bp: int, foe: String, n: int) -> float:
		var x := SimFixture.cultivation(RankValue.new(1, 1))
		x.set_conversion_bp(bp)
		x.vitals.reset()
		var def := data.entry(foe)
		var r := RankValue.from_dict(def["rank"])
		var t := 0.0
		var next := 0.0
		while t < 180.0:
			if t >= next:
				next += float(def["attack_cooldown"])
				for k in n:
					x.take_attack(r, float(def["attack_damage"]))
					if x.vitality <= 0.0:
						return t
			x.regen(0.1)
			t += 0.1
		return t
	for foe: String in ["creature.m09_jiling", "creature.m13_jingji"]:
		var early: float = survive.call(5000, foe, 1)
		var mid1: float = survive.call(9000, foe, 1)
		var mid2: float = survive.call(9000, foe, 2)
		var late: float = survive.call(9900, foe, 2)
		print("    （%s：初期 1 只 %.0f 秒，中期 1 只 %.0f 秒，中期 2 只 %.0f 秒，后期 2 只 %.0f 秒）" % [foe, early, mid1, mid2, late])
		assert_true(early >= 10.0, "初期误入也不会一两下倒地")
		assert_true(mid1 > early * 2.0, "中期明显更耐打")
		assert_true(mid2 < 60.0, "中期面对两只仍有威胁")
		assert_true(late > mid2 * 2.0)
	var beasts_early: float = survive.call(5000, "creature.spirit_beast", 3)
	var beasts_mid: float = survive.call(9000, "creature.spirit_beast", 3)
	assert_true(beasts_mid > beasts_early * 2.0, "初期敌人对中期主角威胁大减：%s → %s" % [beasts_early, beasts_mid])
