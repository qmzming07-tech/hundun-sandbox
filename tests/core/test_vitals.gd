extends TestCase
## 护体与体魄（T04）：固定降幅不叠加、2 秒与重构分离、重构回 30%、体魄独立计时、全免不改计时。

const GUARD := {"max": 80, "regen_per_s": 6, "hurt_drop": 3, "hurt_delay": 2, "rebuild_s": 5, "rebuild_ratio": 0.3}
const BODY := {"max": 100, "regen_per_s": 4, "hurt_drop": 3.5, "regen_delay": 4}

var v: Vitals


func before_each() -> void:
	v = Vitals.from_params(GUARD, BODY)


func _near(a: float, b: float, msg: String = "") -> void:
	assert_true(absf(a - b) < 1e-4, "%s：%f ≠ %f" % [msg, a, b])


func test_damage_hits_guard_then_overflows_to_body() -> void:
	assert_false(v.take(30.0))
	_near(v.guard, 50.0, "护体先抵")
	_near(v.vitality, 100.0, "体魄不动")
	v.take(70.0)
	_near(v.guard, 0.0)
	_near(v.vitality, 80.0, "余伤 20 穿到体魄")
	assert_true(v.rebuilding(), "护体破碎进入重构")


func test_guard_regen_drop_is_fixed_and_does_not_stack() -> void:
	v.take(40.0)
	v.step(0.5)
	v.take(1.0)
	v.take(1.0)
	v.take(1.0)
	var g := v.guard
	v.step(1.0)
	_near(v.guard - g, 3.0, "受损后每秒少 3（6 → 3），连续受损不叠加")
	v.step(1.0)
	g = v.guard
	v.step(1.0)
	_near(v.guard - g, 6.0, "距最后受损 2 秒后恢复常态")


func test_regen_splits_at_delay_boundary() -> void:
	v.take(40.0)
	var g := v.guard
	v.step(3.0)
	_near(v.guard - g, 2.0 * 3.0 + 1.0 * 6.0, "前 2 秒按受损速度，之后常态")


func test_rebuild_is_separate_and_not_refreshed() -> void:
	v.take(80.0)
	assert_true(v.rebuilding())
	v.step(3.0)
	_near(v.guard, 0.0, "重构中不恢复")
	v.take(10.0)
	_near(v.guard, 0.0)
	_near(v.vitality, 90.0, "重构中伤害全落到体魄")
	v.step(1.9)
	assert_true(v.rebuilding())
	v.step(0.1)
	assert_false(v.rebuilding(), "继续受击不刷新重构：5 秒到就完成")
	_near(v.guard, 24.0, "上限 80 完成回 24（30%）")


func test_body_timer_is_independent_and_regen_continues() -> void:
	v.take(80.0)
	v.take(20.0)
	_near(v.vitality, 80.0)
	v.step(1.0)
	_near(v.vitality, 80.5, "体魄受伤仍恢复，降幅更大（4 → 0.5）")
	v.step(3.0)
	_near(v.vitality, 82.0)
	v.step(1.0)
	_near(v.vitality, 86.0, "4 秒后常态，与护体 2 秒、重构 5 秒无关")


func test_fully_immune_hit_changes_no_timer() -> void:
	v.take(40.0)
	v.step(1.5)
	var since := v.guard_since_hurt
	var body_since := v.body_since_hurt
	assert_false(v.take(0.0))
	assert_false(v.apply(0.0, 0.0))
	assert_eq(v.guard_since_hurt, since)
	assert_eq(v.body_since_hurt, body_since)


## 审查 0008 F5：跨过重构完成点时余下时间按常态恢复，结果与步长无关。
func test_rebuild_crossing_keeps_remaining_time() -> void:
	for steps: Array in [[5.0], [5.1], [6.0], [5.0, 1.0], [3.0, 2.05, 0.95], [2.5, 2.6]]:
		var w := Vitals.from_params(GUARD, BODY)
		w.take(80.0)
		var total := 0.0
		for dt: float in steps:
			w.step(dt)
			total += dt
		var expect := 24.0 + 6.0 * (total - 5.0)
		_near(w.guard, expect, "破盾后推进 %s 秒（%s）" % [total, steps])


func test_rebuild_single_step_equals_split_steps() -> void:
	var a := Vitals.from_params(GUARD, BODY)
	var b := Vitals.from_params(GUARD, BODY)
	a.take(80.0)
	b.take(80.0)
	a.step(6.0)
	for i in 360:
		b.step(1.0 / 60.0)
	_near(a.guard, b.guard, "单步与 1/60 拆步一致")
	_near(a.guard, 30.0)


## 审查 0008 F2：恢复累加残差下，理论相等的护体与伤害按相等处理。
func test_guard_equal_to_damage_breaks_despite_float_residue() -> void:
	v.take(79.0)
	for i in 140:
		v.step(1.0 / 60.0)
	_near(v.guard, 9.0)
	var body_since := v.body_since_hurt
	var r := DefensePath.resolve(RankValue.new(1, 1), 9.0, [DefensePath.Layer.new(RankValue.new(1, 1), v.guard_absorb())] as Array[DefensePath.Layer], RankValue.new(1, 1))
	assert_eq(r.damage(), 0, "理论相等：没有穿透到体魄")
	v.apply(r.absorbed[0], float(r.damage()) if r.remaining > 0.0 else 0.0)
	assert_eq(v.guard, 0.0)
	assert_true(v.rebuilding(), "护体恰好打空：开始重构")
	assert_eq(v.vitality, 100.0, "体魄无损")
	assert_eq(v.body_since_hurt, body_since, "体魄计时不变")


func test_guard_regen_then_equal_hit_enters_rebuild() -> void:
	v.take(79.0)
	for i in 350:
		v.step(1.0 / 60.0)
	_near(v.guard, 30.0)
	var r := DefensePath.resolve(RankValue.new(1, 1), 30.0, [DefensePath.Layer.new(RankValue.new(1, 1), v.guard_absorb())] as Array[DefensePath.Layer], RankValue.new(1, 1))
	v.apply(r.absorbed[0], float(r.damage()) if r.remaining > 0.0 else 0.0)
	assert_eq(v.guard, 0.0, "没有残留护体")
	assert_true(v.rebuilding())
	assert_eq(v.vitality, 100.0)


func test_real_small_penetration_still_hurts_at_least_one() -> void:
	v.guard = 9.0
	var r := DefensePath.resolve(RankValue.new(1, 1), 9.01, [DefensePath.Layer.new(RankValue.new(1, 1), v.guard_absorb())] as Array[DefensePath.Layer], RankValue.new(1, 1))
	assert_eq(r.damage(), 1, "真实小额穿透仍保底 1")


## 审查 0008 F3：计时随存档往返。
func test_timers_round_trip() -> void:
	v.take(90.0)
	v.step(1.0)
	var w := Vitals.from_params(GUARD, BODY)
	w.guard = v.guard
	w.vitality = v.vitality
	assert_eq(w.apply_timers(v.to_dict()), "")
	_near(w.rebuild_left, v.rebuild_left, "重构剩余")
	_near(w.body_since_hurt, v.body_since_hurt, "体魄降速")
	for k: String in ["guard_slow_left", "body_slow_left", "rebuild_left"]:
		var bad := v.to_dict()
		bad[k] = "x"
		assert_ne(w.apply_timers(bad), "", "%s 类型错拒绝" % k)
		bad[k] = INF
		assert_ne(w.apply_timers(bad), "", "%s 非有限数拒绝" % k)
	var far := v.to_dict()
	far["rebuild_left"] = 999.0
	far["body_slow_left"] = 999.0
	assert_eq(w.apply_timers(far), "")
	assert_true(w.rebuild_left <= 5.0 and w.body_since_hurt >= 0.0, "越界截到合法范围")
