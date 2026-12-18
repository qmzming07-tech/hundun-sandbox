extends TestCase
## 色块主角的移动、飞行与碰撞，以及绕星一圈。

const DT := 1.0 / 60.0

var grid: WorldGrid
var motor: PlayerMotor
var body: Body
var reg: TileRegistry


func before_each() -> void:
	grid = SimFixture.flat_grid(64)
	reg = grid.registry
	motor = PlayerMotor.new()
	body = Body.new()
	body.position = Vector2(20, 40)


func _intent(x: float = 0.0, y: float = 0.0) -> PlayerMotor.Intent:
	var i := PlayerMotor.Intent.new()
	i.move = Vector2(x, y)
	return i


func _run(seconds: float, intent: PlayerMotor.Intent) -> void:
	for i in int(seconds / DT):
		motor.step(body, intent, grid, DT)


func test_falls_and_lands_on_ground() -> void:
	_run(2.0, _intent())
	assert_true(body.on_floor)
	assert_eq(body.position.y + body.size.y, 64.0, "脚底正好落在地面格的顶边")
	assert_eq(body.velocity.y, 0.0)


func test_walks_and_is_blocked_by_wall() -> void:
	var g := grid.generator as FlatGenerator
	for x in range(30, 31):
		g.pillars[x] = 60   # 4 格高的墙
	grid = WorldGrid.new(g, reg)
	_run(1.0, _intent())
	_run(3.0, _intent(1.0))
	assert_true(body.on_wall)
	assert_eq(body.position.x + body.size.x, 30.0, "贴墙停住")


func test_steps_up_single_block() -> void:
	var g := grid.generator as FlatGenerator
	g.pillars[30] = 63
	grid = WorldGrid.new(g, reg)
	_run(1.0, _intent())
	_run(2.0, _intent(1.0))
	assert_true(body.position.x > 31.0, "一格高的台阶应自动迈上去")


func test_jump_reaches_expected_height() -> void:
	_run(1.0, _intent())
	var ground := body.position.y
	var jump := _intent()
	jump.jump = true
	motor.step(body, jump, grid, DT)
	var top := body.position.y
	for i in 120:
		motor.step(body, _intent(), grid, DT)
		top = minf(top, body.position.y)
	var h := ground - top
	assert_true(h > 3.0 and h < 6.5, "跳跃高度 %.2f 格不在灰盒手感范围" % h)
	assert_true(body.on_floor)


func test_flight_ignores_gravity_and_collides() -> void:
	var t := _intent()
	t.toggle_fly = true
	motor.step(body, t, grid, DT)
	assert_true(body.flying)
	var y := body.position.y
	_run(1.0, _intent())
	assert_true(absf(body.position.y - y) < 0.5, "飞行时悬停")
	_run(3.0, _intent(0.0, 1.0))
	assert_eq(body.position.y + body.size.y, 64.0, "飞行也不能穿过地面")
	_run(1.0, _intent(0.0, -1.0))
	assert_true(body.position.y < 40.0)


func test_no_tunnelling_at_high_speed() -> void:
	var g := grid.generator as FlatGenerator
	g.pillars[50] = 0   # 一整列墙
	grid = WorldGrid.new(g, reg)
	body.flying = true
	body.velocity = Vector2(5000, 0)
	BodyPhysics.step(body, grid, DT)
	assert_eq(body.position.x + body.size.x, 50.0, "高速也不能穿过单格墙")


func test_walk_across_seam_without_snag() -> void:
	var w := float(grid.shape.width_cells)
	body.position = Vector2(w - 8.0, 60.0)
	_run(0.5, _intent())
	var y := body.position.y
	var travelled := 0.0
	var prev := body.position.x
	for i in 120:
		motor.step(body, _intent(1.0), grid, DT)
		var d := grid.shape.delta_x(prev, body.position.x)
		assert_true(d >= 0.0 and d < 0.5, "第 %d 步位移异常：%f" % [i, d])
		travelled += d
		prev = body.position.x
		assert_true(body.position.x >= 0.0 and body.position.x < w)
	assert_eq(body.position.y, y, "跨过接缝时高度不变")
	assert_false(body.on_wall, "接缝处不应撞到看不见的墙")
	assert_true(body.position.x < 20.0, "已越过接缝到达另一侧")
	assert_true(travelled > 15.0)


func test_wall_at_seam_blocks_from_both_sides() -> void:
	var g := grid.generator as FlatGenerator
	g.pillars[0] = 0
	grid = WorldGrid.new(g, reg)
	var w := float(grid.shape.width_cells)
	body.flying = true
	body.position = Vector2(w - 5.0, 40.0)
	body.velocity = Vector2(60, 0)
	for i in 30:
		BodyPhysics.step(body, grid, DT)
	assert_eq(body.position.x + body.size.x, w, "从左侧撞上接缝右侧的墙")
	body.position = Vector2(5.0, 40.0)
	body.velocity = Vector2(-60, 0)
	for i in 30:
		BodyPhysics.step(body, grid, DT)
	assert_eq(body.position.x, 1.0, "从右侧撞上同一面墙")


func test_circumnavigate_real_planet() -> void:
	# 完成标准：绕星一圈无缝。在默认尺寸的真实荒星上，于高空加速飞行一整圈。
	grid = SimFixture.terrain_grid(2026, WorldShape.new())
	var w := float(grid.shape.width_cells)
	body.position = Vector2(100.0, 20.0)
	body.flying = true
	var fly := _intent(1.0)
	fly.boost = true
	var travelled := 0.0
	var prev := body.position.x
	var steps := 0
	while travelled < w and steps < 20000:
		motor.step(body, fly, grid, DT)
		var d := grid.shape.delta_x(prev, body.position.x)
		if d < 0.0 or d > 2.0:
			fail("第 %d 步位移跳变：%f" % [steps, d])
			return
		travelled += d
		prev = body.position.x
		steps += 1
	assert_true(travelled >= w, "未飞完一圈")
	assert_true(absf(grid.shape.delta_x(100.0, body.position.x)) < 2.0, "飞完一圈应回到起点附近")
	assert_false(body.on_wall)
