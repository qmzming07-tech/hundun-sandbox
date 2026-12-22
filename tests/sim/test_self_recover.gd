extends TestCase
## 灵机自行恢复（ADR 0022）：站立、行走、悬停会恢复；空中移动与高速飞行不恢复，常速仍净零。

const GROUND := 64
const DT := 1.0 / 60.0

var s: WorldSession
var a: Actor


func before_each() -> void:
	s = WorldSession.new(SimFixture.data(), SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.t", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)


func _run(seconds: float, move: Vector2 = Vector2.ZERO, boost: bool = false, held: Array[String] = []) -> float:
	var it := Actor.Intent.new()
	it.move = move
	it.boost = boost
	it.held = held
	var l := a.cultivation.lingji
	for i in roundi(seconds / DT):
		s.step(DT, {a.id: it})
		s.update_activities(DT, {a.id: it})
	return a.cultivation.lingji - l


func _air() -> void:
	a.body.position.y = GROUND - 20.0
	a.body.flying = true


func test_standing_and_walking_recover() -> void:
	a.cultivation.lingji = 0.0
	var rate := a.cultivation.idle_rate()
	assert_true(absf(_run(3.0) - rate * 3.0) < 0.05, "站着")
	assert_true(absf(_run(3.0, Vector2(1, 0)) - rate * 3.0) < 0.05, "走着")


func test_recovers_while_being_attacked() -> void:
	a.cultivation.lingji = 0.0
	a.cultivation.take_attack(RankValue.new(1, 1), 30.0)
	assert_true(_run(1.0) > 0.0, "战斗中也恢复")


func test_hover_recovers_moving_flight_does_not() -> void:
	_air()
	a.cultivation.lingji = 0.0
	assert_true(_run(3.0) > 1.0, "悬停恢复")
	_run(2.0, Vector2(1, 0))   # 加速到常速
	assert_eq(_run(20.0, Vector2(1, 0)), 0.0, "常速飞行净零，不靠飞行刷灵机")
	a.cultivation.lingji = 100.0
	assert_true(_run(2.0, Vector2(1, 0), true) < -5.0, "高速照样净耗")


func test_higher_stage_cruise_still_net_zero() -> void:
	a.cultivation.set_conversion_bp(9900)
	_air()
	_run(2.0, Vector2(1, 0))
	a.cultivation.lingji = 10.0
	assert_eq(_run(10.0, Vector2(1, 0)), 0.0)


func test_absorb_does_not_add_idle_on_top() -> void:
	a.cultivation.lingji = 0.0
	var got := _run(2.0, Vector2.ZERO, false, ["absorb"] as Array[String])
	assert_true(absf(got - a.cultivation.absorb_rate(0) * 2.0) < 0.1, "主动纳灵已含自行恢复：%s" % got)
	assert_true(got > a.cultivation.idle_rate() * 2.0 * 2.5, "明显快于自行恢复")


func test_breakthrough_stops_cultivation_until_released() -> void:
	var c := a.cultivation
	c.set_conversion_bp(8999)
	c.lingji = c.capacity()
	_run(3.0, Vector2.ZERO, false, ["convert"] as Array[String])
	assert_eq(c.conversion_bp, 9000)
	assert_eq(a.activity, "")
	assert_eq(c.lingji, c.capacity())
	_run(DT)
	_run(1.0, Vector2.ZERO, false, ["convert"] as Array[String])
	assert_true(c.conversion_bp > 9000, "松开再按继续修炼")
