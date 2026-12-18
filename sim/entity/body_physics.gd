class_name BodyPhysics
extends RefCounted
## 矩形实体与方块网格的碰撞移动（轴分离 + 子步，防止高速穿墙）。
##
## 在未取模的坐标上移动，查询方块时由 WorldGrid 取模，所以穿过接缝与在其他地方移动完全一样；
## 每步结束后再把 x 取模回 [0, 宽)。

## 每个子步的最大位移（格），小于半格保证不穿过单格墙
const MAX_SUBSTEP := 0.45
const EPS := 0.0001
## 贴地行走时能自动迈上的台阶高度（格）
const STEP_HEIGHT := 1.0


## 按 body.velocity 移动 dt 秒，更新接触状态，撞到的轴速度清零。
static func step(body: Body, grid: WorldGrid, dt: float) -> void:
	var motion := body.velocity * dt
	var n := maxi(1, ceili(maxf(absf(motion.x), absf(motion.y)) / MAX_SUBSTEP))
	var sub := motion / n
	var was_on_floor := body.on_floor
	body.on_floor = false
	body.on_ceiling = false
	body.on_wall = false
	for i in n:
		if sub.x != 0.0:
			_move_x(body, grid, sub.x, was_on_floor or body.on_floor)
		if sub.y != 0.0:
			_move_y(body, grid, sub.y)
	# 静止时也要知道脚下是否有地
	if not body.on_floor and body.velocity.y >= 0.0:
		body.on_floor = overlaps(grid, body.position + Vector2(0, EPS * 10.0), body.size)
	body.position.x = grid.shape.wrap_xf(body.position.x)


## 矩形 [pos, pos+size) 是否与任何实心格重叠。
static func overlaps(grid: WorldGrid, pos: Vector2, size: Vector2) -> bool:
	var x0 := floori(pos.x + EPS)
	var x1 := floori(pos.x + size.x - EPS)
	var y0 := floori(pos.y + EPS)
	var y1 := floori(pos.y + size.y - EPS)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if grid.is_solid(x, y):
				return true
	return false


static func _move_x(body: Body, grid: WorldGrid, dx: float, grounded: bool) -> void:
	var target := body.position + Vector2(dx, 0)
	if not overlaps(grid, target, body.size):
		body.position = target
		return
	# 自动迈台阶：只在贴地且非飞行时
	if grounded and not body.flying:
		var up := target - Vector2(0, STEP_HEIGHT)
		if not overlaps(grid, up, body.size) and not overlaps(grid, body.position - Vector2(0, STEP_HEIGHT), body.size):
			body.position = up
			return
	# 贴墙：对齐到格边
	if dx > 0.0:
		body.position.x = floorf(target.x + body.size.x - EPS) - body.size.x
	else:
		body.position.x = floorf(target.x + EPS) + 1.0
	body.velocity.x = 0.0
	body.on_wall = true


static func _move_y(body: Body, grid: WorldGrid, dy: float) -> void:
	var target := body.position + Vector2(0, dy)
	if not overlaps(grid, target, body.size):
		body.position = target
		return
	if dy > 0.0:
		body.position.y = floorf(target.y + body.size.y - EPS) - body.size.y
		body.on_floor = true
	else:
		body.position.y = floorf(target.y + EPS) + 1.0
		body.on_ceiling = true
	body.velocity.y = 0.0
