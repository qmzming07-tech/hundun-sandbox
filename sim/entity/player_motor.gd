class_name PlayerMotor
extends RefCounted
## 色块主角的运动：把输入意图变成速度，再交给 BodyPhysics。不读输入设备，可在测试中直接驱动。
##
## 灰盒手感参数，单位为格/秒。B1 起飞行速度与加速度由 Actor 从 cultivation.json 的 flight 块写入（apply_flight_params），
## 这里的值只是没有修行数据时（测试）的默认。

## 输入意图（由表现层从键盘鼠标填写）
class Intent extends RefCounted:
	## x：-1 左 … 1 右；y：-1 上 … 1 下（只在飞行时使用）
	var move := Vector2.ZERO
	var jump := false
	var boost := false
	var toggle_fly := false


var walk_speed := 14.0
var ground_accel := 140.0
var air_accel := 70.0
var jump_speed := 26.0
var gravity := 75.0
var max_fall := 48.0
var fly_speed := 30.0
var fly_boost_speed := 100.0
var fly_accel := 220.0
## 高速时加速度的倍数（高速有加减速；敏行等禀赋以后改这里的参数）
var boost_accel_mult := 3.0


func step(body: Body, intent: Intent, grid: WorldGrid, dt: float) -> void:
	if intent.toggle_fly:
		body.flying = not body.flying
		if body.flying:
			body.velocity.y = minf(body.velocity.y, 0.0)
	if body.flying:
		var speed := fly_boost_speed if intent.boost else fly_speed
		var want := intent.move.limit_length(1.0) * speed
		body.velocity = body.velocity.move_toward(want, fly_accel * (boost_accel_mult if intent.boost else 1.0) * dt)
	else:
		var want_x := clampf(intent.move.x, -1.0, 1.0) * walk_speed
		var accel := ground_accel if body.on_floor else air_accel
		body.velocity.x = move_toward(body.velocity.x, want_x, accel * dt)
		if intent.jump and body.on_floor:
			body.velocity.y = -jump_speed
		body.velocity.y = minf(body.velocity.y + gravity * dt, max_fall)
	BodyPhysics.step(body, grid, dt)
