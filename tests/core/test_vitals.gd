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
	v.step(0.2)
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
