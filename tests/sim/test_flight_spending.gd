extends TestCase
## T06：低灵机采凡俗岩层，常速飞再高速施法。凡俗可处理；常速净平、高速与施法并扣；默认不撞穿。

const GROUND := 64
const DT := 1.0 / 60.0

var data: WorldData
var s: WorldSession
var a: Actor


func before_each() -> void:
	data = SimFixture.data()
	s = WorldSession.new(data, SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.t", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)
	a.body.position.y = GROUND - 20.0
	a.body.flying = true


func _fly(seconds: float, move: Vector2, boost: bool) -> void:
	var it := Actor.Intent.new()
	it.move = move
	it.boost = boost
	for i in roundi(seconds / DT):
		s.step(DT, {a.id: it})


func test_motor_speeds_come_from_data() -> void:
	var f := a.cultivation.flight_params()
	assert_eq(a.motor.fly_speed, float(f["cruise_speed"]))
	assert_eq(a.motor.fly_boost_speed, float(f["boost_speed"]))


func test_cruise_is_net_zero_on_barren_ground() -> void:
	a.cultivation.lingji = 0.0
	_fly(20.0, Vector2(1, 0), false)
	assert_eq(a.cultivation.lingji, 0.0, "零灵机常速飞 20 秒仍为 0，不欠也不涨")
	assert_eq(a.cultivation.flight_spent_total, 0.0)
	assert_true(a.body.velocity.x > a.motor.fly_speed * 0.9, "一直在常速飞")


func test_cruise_does_not_farm_lingji_near_veins() -> void:
	a.cultivation.lingji = 10.0
	a.veins_near = 40
	a.aura_scale = 1.0
	var it := Actor.Intent.new()
	it.move = Vector2(1, 0)
	for i in 600:
		a.step_motion(it, s.grid, DT)   # 不给扫描函数：保持 40 格灵石脉
	assert_eq(a.cultivation.lingji, 10.0, "浓度高也只抵飞行消耗，不入账")


func test_boost_costs_and_falls_back_to_cruise_when_low() -> void:
	var f := a.cultivation.flight_params()
	a.cultivation.lingji = 6.0
	_fly(1.0, Vector2(1, 0), true)
	assert_true(absf(a.cultivation.lingji - (6.0 - float(f["boost_cost_per_s"]))) < 0.06, "高速一秒约扣 %s：剩 %s" % [f["boost_cost_per_s"], a.cultivation.lingji])
	assert_eq(a.flight_mode, FlightRule.Mode.BOOST)
	_fly(3.0, Vector2(1, 0), true)
	assert_true(a.cultivation.lingji >= 0.0, "不透支")
	assert_eq(a.flight_mode, FlightRule.Mode.CRUISE, "付不起就降回常速")
	assert_true(a.boost_denied)
	_fly(1.0, Vector2(1, 0), false)
	assert_true(absf(a.body.velocity.x - a.motor.fly_speed) < 1.0, "降到可持续的常速：%s" % a.body.velocity.x)


func test_boost_and_cast_are_both_charged() -> void:
	var f := a.cultivation.flight_params()
	a.cultivation.lingji = 100.0
	var rank := a.rank
	var q := DissolveQueue.new(s.grid, s.scheduler, rank)
	q.cultivation = a.cultivation
	var vein := s.registry.index_of("tile.lingshi_vein.low")
	var low := PowerTier.of(PowerTier.Tier.RESTRAINED)
	var it := Actor.Intent.new()
	it.move = Vector2(1, 0)
	it.boost = true
	for i in 60:
		var c := Vector2i(10 + i, GROUND + 2)
		s.grid.set_cell(c.x, c.y, Cell.pack(vein, 0))
		q.strike(c, low)
		q.flush()
		s.step(DT, {a.id: it})
	var cast := 60.0 * float(low.supra_cost)
	assert_eq(q.dissolved, 60)
	assert_true(absf(a.cultivation.flight_spent_total - float(f["boost_cost_per_s"])) < 0.06, "高速一秒照扣")
	assert_true(absf((100.0 - a.cultivation.lingji) - cast - a.cultivation.flight_spent_total) < 1e-6, "施法另扣、不被飞行替代")


func test_mundane_layer_processed_with_zero_lingji() -> void:
	a.cultivation.lingji = 0.0
	var q := DissolveQueue.new(s.grid, s.scheduler, a.rank)
	q.cultivation = a.cultivation
	q.strike(Vector2i(40, GROUND + 1), PowerTier.of(PowerTier.Tier.RESTRAINED))
	q.flush()
	assert_eq(q.dissolved, 1, "无灵机仍可作用于凡俗")


func test_flight_never_tunnels_through_terrain() -> void:
	# 在飞行路线上立一堵玄岩墙，高速撞上去：停在墙前，墙一格不少
	var basalt := s.registry.index_of("tile.dense_basalt")
	var wall_x := int(a.body.position.x) + 12
	var cells := 0
	for y in range(GROUND - 40, GROUND):
		s.grid.set_cell(wall_x, y, Cell.pack(basalt, 0))
		cells += 1
	a.cultivation.lingji = a.cultivation.capacity()
	_fly(2.0, Vector2(1, 0), true)
	for y in range(GROUND - 40, GROUND):
		assert_eq(s.grid.get_fg(wall_x, y), basalt, "第 %d 行的墙还在" % y)
	assert_true(a.body.position.x + a.body.size.x <= wall_x + 1e-3, "停在墙前")
