extends TestCase
## WorldSession 与 Actor：模拟统一入口、多个修士、修行动作的事件码、重伤、地形放置（审查 0004 F7；B2 起放置消耗物品）。

const GROUND := 64

var data: WorldData
var reg: TileRegistry
var sched: FrameBudgetScheduler
var s: WorldSession


func _actor(id: String) -> Actor:
	var rank := RankValue.new(1, 1)
	var a := Actor.new(id, rank, SimFixture.cultivation(rank))
	a.refine_item = data.entry("item.lingshi.low")
	s.add_actor(a)
	return a


func before_each() -> void:
	data = SimFixture.data()
	reg = SimFixture.registry()
	sched = FrameBudgetScheduler.new(100000)
	s = WorldSession.new(data, reg, sched)
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0


func _settle(a: Actor) -> void:
	s.put_at_spawn(a)
	for i in 30:
		s.step(1.0 / 60.0, {})


func test_actors_move_independently_by_id() -> void:
	var a := _actor("actor.a")
	var b := _actor("actor.b")
	_settle(a)
	b.body.position = a.body.position + Vector2(10, 0)
	var ia := Actor.Intent.new()
	ia.move = Vector2(1, 0)
	var ax := a.body.position.x
	var bx := b.body.position.x
	for i in 30:
		s.step(1.0 / 60.0, {"actor.a": ia})
	assert_true(a.body.position.x > ax + 1.0, "a 按意图向右走")
	assert_true(absf(b.body.position.x - bx) < 0.01, "b 没有意图就不动")
	assert_eq(s.find_actor("actor.b"), b)


func test_world_time_advances_even_when_frozen() -> void:
	var a := _actor("actor.a")
	_settle(a)
	var t := s.world_time
	var p := a.body.position
	var ia := Actor.Intent.new()
	ia.move = Vector2(1, 0)
	s.step(0.5, {"actor.a": ia}, true)
	assert_eq(s.world_time, t + 0.5)
	assert_eq(a.body.position, p, "顿帧时修士不动")


func test_place_item_refuses_any_actor_body() -> void:
	var a := _actor("actor.a")
	var b := _actor("actor.b")
	_settle(a)
	b.body.position = a.body.position + Vector2(6, 0)
	a.cultivation.add_item("item.weathered_sand", 1)
	var tile := reg.index_of("tile.weathered_sand")
	var in_b := Vector2i(b.body.center().floor())
	assert_eq(s.place_item(a, in_b, "item.weathered_sand"), WorldSession.PLACE_BODY, "不能放进别的修士身体里")
	assert_eq(a.cultivation.item_count("item.weathered_sand"), 1, "没放下就不扣")
	var free := Vector2i(a.body.center().floor()) + Vector2i(0, -6)
	assert_eq(s.place_item(a, free, "item.weathered_sand"), WorldSession.PLACE_OK)
	assert_eq(s.grid.get_fg(free.x, free.y), tile)
	assert_eq(a.cultivation.item_count("item.weathered_sand"), 0, "放下一格扣一件")


func test_activity_needs_stillness_and_reports_codes() -> void:
	var a := _actor("actor.a")
	_settle(a)
	var i := Actor.Intent.new()
	i.held.append("refine")
	i.pressed.append("refine")
	var ev: Dictionary = s.update_activities(0.1, {"actor.a": i})
	assert_eq(str(ev["actor.a"][0]["code"]), "no_item", "没有灵石：说明原因")
	assert_true(s.update_activities(0.1, {"actor.a": i})["actor.a"].is_empty(), "自动停下后按住不放：不再重复提示")
	s.update_activities(0.1, {})   # 松开
	a.body.velocity = Vector2(10, 0)
	ev = s.update_activities(0.1, {"actor.a": i})
	assert_eq(str(ev["actor.a"][0]["code"]), "need_still")
	assert_eq(a.activity, "")


func test_refine_reports_amount_then_auto_stops() -> void:
	var a := _actor("actor.a")
	_settle(a)
	a.cultivation.add_item("item.lingshi.low", 1)
	a.cultivation.lingji = 0.0
	var i := Actor.Intent.new()
	i.held.append("refine")
	var got := 0.0
	for k in 120:
		for e: Dictionary in s.update_activities(1.0 / 30.0, {"actor.a": i})["actor.a"]:
			if e["code"] == "refined":
				got += float(e["amount"])
	assert_true(got > 0.0)
	assert_eq(a.activity, "", "炼完就停，等松开再按")
	assert_eq(a.cultivation.item_count("item.lingshi.low"), 0)


func test_knockout_returns_to_spawn_and_signals() -> void:
	var a := _actor("actor.a")
	_settle(a)
	var spawn := a.body.position
	a.body.position.x += 20.0
	a.cultivation.lingji = 100.0
	var seen := []
	s.knocking_out.connect(func(x: Actor) -> void: seen.append(["before", x.body.position.x]))
	s.knocked_out.connect(func(x: Actor, by: String, lost: float) -> void: seen.append([by, lost]))
	s.knockout(a, "creature.spirit_beast")
	assert_eq(seen.size(), 2)
	assert_true(absf(float(seen[0][1]) - (spawn.x + 20.0)) < 0.01, "重伤前的信号里还在原地")
	assert_eq(str(seen[1][0]), "creature.spirit_beast")
	assert_true(absf(a.body.position.x - spawn.x) < 0.01)
	assert_true(a.cultivation.lingji < 100.0)


## 审查 0008 F1：两只灵化兽同帧命中，护体破碎、体魄 1、灵机 100：只重伤一次，灵机剩 75，重生位置与速度不被旧命中改变。
func test_two_beasts_same_step_knock_out_once() -> void:
	var a := _actor("actor.a")
	_settle(a)
	var spawn := a.body.position
	a.body.position.x += 20.0
	for cy in range(0, s.grid.shape.height_chunks):
		for cx in range(0, s.grid.shape.width_chunks):
			s.grid.ensure_chunk(cx, cy)
	for dx: float in [1.2, -1.2]:
		s.creatures.spawn_at("creature.spirit_beast", a.body.feet() + Vector2(dx, 0)).attack_cd = 0.0
	var c := a.cultivation
	c.vitals.guard = 0.0
	c.vitals.rebuild_left = 5.0
	c.vitality = 1.0
	c.lingji = 100.0
	var downs := []
	var attacks := []
	s.attacked.connect(func(_x: Actor, h: CreatureField.Hit) -> void: attacks.append(h))
	s.knocked_out.connect(func(_x: Actor, by: String, lost: float) -> void: downs.append(lost))
	s.step(1.0 / 60.0, {})
	assert_eq(attacks.size(), 1, "致命一击之后的命中不再报告")
	assert_eq(downs.size(), 1, "重伤信号只有一次")
	assert_true(absf(c.lingji - 75.0) < 1e-6, "只扣一次：100 × 0.75 = 75，实际 %f" % c.lingji)
	assert_true(a.body.position.distance_to(spawn) < 0.01, "回到出生点")
	assert_eq(a.body.velocity, Vector2.ZERO, "重生后速度不被旧命中改变")
	assert_eq(c.vitality, c.max_vitality())
