class_name Encounter
extends RefCounted
## 一只生灵的局部状态。不保存场景、角色或网格引用，换世界随个体释放。

var kind: String
var cfg: Dictionary
var home: Vector2
var phase: String
var elapsed := 0.0
var aim := Vector2.RIGHT
var wave := 0.0
var wet := false
var spent := false
var shots: Array[Array] = []
var roam := 0.0
var side := 1
var water_span := Vector2i.ZERO
var flight_left := 0.0
var detached := 0.0


func _init(d: Dictionary, center: Vector2) -> void:
	kind = d.habitat
	cfg = d.encounter
	home = center
	phase = rest()


func rest() -> String:
	match kind:
		"air": return "glide"
		"wall": return "dormant"
	return "idle"


func warning() -> bool:
	return phase in ["alert", "lock", "clamp", "wake"] or (phase == "charge" and kind == "wall")


func change(next: String) -> void:
	if phase != next:
		phase = next
		elapsed = 0.0


static func offset(g: WorldGrid, a: Vector2, b: Vector2) -> Vector2:
	return Vector2(g.shape.delta_x(a.x, b.x), b.y - a.y)


static func solid(g: WorldGrid, pos: Vector2) -> bool:
	var ch := g.shape.chunk_of(floori(pos.x), floori(pos.y))
	return not g.shape.in_bounds_y(floori(pos.y)) or not g.is_loaded(ch.x, ch.y) or g.is_solid(floori(pos.x), floori(pos.y))


## 逐格走线，包含起点与终点；两轴交界同时跨过时也检查两侧。
static func clear_line(g: WorldGrid, a: Vector2, b: Vector2) -> bool:
	var v := offset(g, a, b)
	var cell := a.floor()
	var end := (a + v).floor()
	var sign_v := v.sign()
	var edge := cell + (sign_v + Vector2.ONE) * 0.5
	var step := Vector2(absf(1.0 / v.x) if v.x else INF, absf(1.0 / v.y) if v.y else INF)
	var t := Vector2(absf(edge.x - a.x) * step.x if v.x else INF, absf(edge.y - a.y) * step.y if v.y else INF)
	while not solid(g, cell):
		if cell == end:
			return true
		if cell.x == end.x or (cell.y != end.y and t.y < t.x):
			cell.y += sign_v.y
			t.y += step.y
		else:
			if t.x == t.y and cell.y != end.y and solid(g, cell + Vector2(0, sign_v.y)):
				return false
			cell.x += sign_v.x
			t.x += step.x
	return false


## 浅水按连续底床扩展；挖穿中心或填堵中心会干涸，边缘封堵截断传播。
func refresh_pool(g: WorldGrid) -> void:
	water_span = Vector2i.ZERO
	wet = solid(g, home + Vector2.DOWN) and not solid(g, home)
	if not wet:
		return
	for dir: int in [-1, 1]:
		for n in range(1, int(cfg.water_radius) + 1):
			var p := home + Vector2(dir * n, 0)
			if solid(g, p) or not solid(g, p + Vector2.DOWN):
				break
			if dir < 0:
				water_span.x = -n
			else:
				water_span.y = n


func _fire(c: Creature, g: WorldGrid) -> void:
	var origin := c.body.center()
	if kind == "pool":
		origin = c.body.feet() + Vector2(float(cfg.emit_x) * c.facing, cfg.emit_y)
	else:
		origin += Vector2(float(cfg.emit_x) * side, cfg.emit_y)
	if not clear_line(g, c.body.center(), origin):
		return
	for angle: float in ([-float(cfg.fan), 0.0, float(cfg.fan)] if kind == "wall" else [0.0]):
		shots.append([origin, aim.rotated(angle), float(c.def.attack_range)])


func _fly_shots(c: Creature, g: WorldGrid, player: Body, dt: float) -> bool:
	var hit := false
	for i in range(shots.size() - 1, -1, -1):
		var shot := shots[i]
		var length := minf(shot[2], dt * float(cfg.speed))
		var p: Vector2 = shot[0]
		var q: Vector2 = p + shot[1] * length
		shot[2] -= length
		var box := Rect2(p + offset(g, p, player.center()) - player.size * 0.5, player.size)
		if not clear_line(g, p, q):
			shots.remove_at(i)
		elif box.has_point(Geometry2D.get_closest_point_to_segment(box.get_center(), p, q)) and clear_line(g, p, player.center()):
			shots.remove_at(i)
			if not spent:
				hit = true
				spent = true
		elif shot[2] <= 0:
			shots.remove_at(i)
		else:
			shot[0] = q
	return hit


func tick(c: Creature, g: WorldGrid, player: Body, dt: float, hidden: bool, available: bool) -> bool:
	c.state_time += dt
	c.attack_cd = maxf(0, c.attack_cd - dt)
	c.immune_left = maxf(0, c.immune_left - dt)
	elapsed += dt
	wave = maxf(0, wave - dt)
	if c.dead:
		shots.clear()
		return false
	var b := c.body
	var pos := b.center()
	var to_player := offset(g, pos, player.center())
	var back := offset(g, pos, home)
	var hit := _fly_shots(c, g, player, dt)
	b.velocity = Vector2.ZERO
	if c.state == Creature.State.HURT:
		if c.state_time < Creature.HURT_ANIM:
			change("hurt")
			c.attack_cd = float(c.def.attack_cooldown)
			return hit
		c.state = Creature.State.IDLE
		change(rest())
	if kind == "pool":
		refresh_pool(g)
		if not wet:
			change("dormant")
			return hit
		if phase == "dormant":
			change(rest())
	if kind == "wall" and not solid(g, home - Vector2(side, 0)):
		change("dormant")
		c.attack_cd = float(cfg.wake)
		# 拆掉附着块后短暂休眠，若仍无附着则退出本地遭遇，不发战利品。
		detached += dt
		if detached >= float(cfg.detach_delay):
			c.kill()
		return hit
	detached = 0.0
	if phase in ["stun", "pullup", "burst", "shoot"]:
		if phase == "pullup":
			b.velocity.y = -float(c.def.walk_speed) * float(cfg.pullup_mult)
			BodyPhysics.step(b, g, dt)
		if elapsed >= float(cfg.recovery):
			change(rest())
		return hit
	if kind == "nest" and phase == "charge" and not solid(g, b.feet() + Vector2(0, 0.1)):
		change("stun")
		return hit
	if back.length() > float(cfg.leash) or to_player.length() > float(cfg.leash) * float(cfg.disengage):
		change(rest())
		if kind != "wall":
			_move(c, g, back, dt)
		return hit
	if phase == "dive" or (kind == "nest" and phase == "charge"):
		flight_left -= dt
		b.velocity = aim * float(cfg.speed)
		b.on_floor = false
		BodyPhysics.step(b, g, dt)
		if b.on_wall or (kind == "air" and b.on_floor) or b.on_ceiling or flight_left <= 0:
			change("pullup" if kind == "air" else "stun")
		if not spent and c.gap_to(Rect2(player.position, player.size), g.shape).maxf(0.0).is_zero_approx() and clear_line(g, b.center(), player.center()):
			spent = true
			return true
		return hit
	if warning():
		if phase == "wake":
			if elapsed >= float(cfg.wake):
				change("charge")
			return hit
		if elapsed >= float(cfg.windup):
			spent = false
			c.attack_cd = float(c.def.attack_cooldown)
			flight_left = float(c.def.attack_range) / float(cfg.speed)
			match kind:
				"air": change("dive")
				"nest": change("charge")
				_:
					change("shoot" if kind == "pool" else "burst")
					_fire(c, g)
		return hit
	# 追击结束先脱离，回到巢区才允许下一轮起手。
	if kind in ["air", "nest"] and back.length() > float(cfg.patrol) + float(cfg.return_margin):
		change(rest())
		_move(c, g, back, dt)
		return hit
	var dist := to_player.length()
	var local := offset(g, home, player.feet())
	var ripple := wet and local.y >= -float(cfg.ripple_above) and local.y <= float(cfg.ripple_below) and local.x >= water_span.x - 0.5 and local.x <= water_span.y + 0.5 and player.velocity.length() > 0.1
	var sensed := EncounterRule.resolve_dict({"habitat": kind, "hidden": hidden, "ripple": ripple,
		"tremor": wave > 0 or (kind == "wall" and dist < float(cfg.tremor)), "clear": clear_line(g, pos, player.center()),
		"in_range": dist <= float(c.def.aggro_range) and (kind != "wall" or to_player.x * side >= 0),
		"available": available and c.attack_cd <= 0 and shots.is_empty()})
	if sensed.warn:
		aim = to_player.normalized() if dist > 0 else Vector2.RIGHT
		if kind == "pool":
			var muzzle := b.feet() + Vector2(float(cfg.emit_x) * signf(aim.x), cfg.emit_y)
			var line := offset(g, muzzle, player.center())
			if absf(to_player.x) > float(cfg.emit_x):
				aim = line.normalized()
		c.facing = -1 if aim.x < 0 else 1
		if kind == "nest":
			aim = Vector2(c.facing, 0)
		change({"nest":"alert", "air":"lock", "pool":"clamp", "wall":"wake"}[kind])
	elif kind != "wall":
		roam += dt
		var goal := back + Vector2(sin(maxf(0, roam - 0.5)) * float(cfg.patrol), 0)
		if kind == "pool":
			goal.x = back.x + clampf(goal.x - back.x, water_span.x, water_span.y)
		_move(c, g, goal, dt)
	return hit


func _move(c: Creature, g: WorldGrid, goal: Vector2, dt: float) -> void:
	var b := c.body
	if kind != "air":
		goal.y = 0
	var speed := float(c.def.walk_speed)
	b.velocity = goal.limit_length(speed * dt) / maxf(dt, 0.00001)
	if absf(b.velocity.x) > 0.1:
		c.facing = 1 if b.velocity.x > 0 else -1
	if kind != "air":
		change("walk" if absf(b.velocity.x) > 0.25 else "idle")
		if kind == "nest":
			b.velocity.y = 5
	BodyPhysics.step(b, g, dt)
