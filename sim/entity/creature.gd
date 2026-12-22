class_name Creature
extends RefCounted
## 一只敌人：数据定义（draft-data/creatures.json 的条目）、矩形身体、位格、生命与简单的行为。
##
## 行为只有三种：游荡、追向主角、贴近后攻击。攻击是否生效不在这里判定，由 CreatureField 交给 CombatRule。
## 走路复用 PlayerMotor（不飞行），速度与跳跃取自数据。

enum State { IDLE, MOVE, ATTACK, HURT, DEAD }

## 攻击动作持续多久（秒），表现层据此播攻击帧
const ATTACK_ANIM := 0.35
const HURT_ANIM := 0.25
## 被收敛档逐格化尘拖过时，同一只敌人在这段时间内只吃一次伤害
const HIT_IMMUNE := 0.2
## 死亡后保留多久（播化尘）再移除
const DEATH_TIME := 0.6
const KNOCKBACK := Vector2(10.0, -9.0)

var id: String
var def: Dictionary
var serial: int
var body := Body.new()
var rank: RankValue
var max_hp: int
var hp: int
var motor := PlayerMotor.new()
var natural := false
var encounter: Encounter
var facing := 1
var state := State.IDLE
## 当前状态已持续的秒数
var state_time := 0.0
var attack_cd := 0.0
var immune_left := 0.0
## 被主角打中后还记仇多久（秒）：期间不受安全带的起手限制，见 CreatureField
var provoked_left := 0.0
var dead := false

var _wander_dir := 0
var _wander_left := 0.0


static func from_def(p_def: Dictionary, p_serial: int) -> Creature:
	var c := Creature.new()
	c.def = p_def
	c.id = str(p_def.get("id", ""))
	c.serial = p_serial
	var sz: Array = p_def.get("size", [1.0, 1.0])
	c.body.size = Vector2(float(sz[0]), float(sz[1]))
	c.rank = RankValue.from_dict(p_def.get("rank"))
	c.max_hp = maxi(1, int(p_def.get("max_hp", 1)))
	c.hp = c.max_hp
	c.motor.walk_speed = float(p_def.get("walk_speed", 4.0))
	c.motor.jump_speed = float(p_def.get("jump_speed", 14.0))
	c.attack_cd = float(p_def.get("attack_cooldown", 1.0)) * 0.5
	return c


func alive() -> bool:
	return not dead


## 与 rect（可视坐标，格）在 x 方向（按最短路）与 y 方向的间隙；重叠时为负。
func gap_to(rect: Rect2, shape: WorldShape) -> Vector2:
	var dx := absf(shape.delta_x(body.center().x, rect.get_center().x))
	var dy := absf(rect.get_center().y - body.center().y)
	return Vector2(dx - (body.size.x + rect.size.x) * 0.5, dy - (body.size.y + rect.size.y) * 0.5)


## 一帧的行为：决定移动意图并走一步物理。target 为主角碰撞盒。返回本帧是否出手攻击。
func step(dt: float, target: Rect2, grid: WorldGrid, rng: RandomNumberGenerator, can_attack := true) -> bool:
	state_time += dt
	attack_cd = maxf(0.0, attack_cd - dt)
	immune_left = maxf(0.0, immune_left - dt)
	if dead:
		body.velocity.x = move_toward(body.velocity.x, 0.0, 40.0 * dt)
		BodyPhysics.step(body, grid, dt)
		return false
	var intent := PlayerMotor.Intent.new()
	var dx := grid.shape.delta_x(body.center().x, target.get_center().x)
	var gap := gap_to(target, grid.shape)
	var aggro := absf(dx) <= float(def.get("aggro_range", 20.0)) and absf(target.get_center().y - body.center().y) < 16.0
	var attacked := false
	if state == State.HURT and state_time < HURT_ANIM:
		pass  # 受击硬直：只受击退速度影响
	elif aggro:
		facing = 1 if dx >= 0.0 else -1
		if gap.x <= float(def.get("attack_range", 1.0)) and gap.y <= 0.5:
			if can_attack and attack_cd <= 0.0:
				attack_cd = float(def.get("attack_cooldown", 1.0))
				_set_state(State.ATTACK)
				attacked = true
		else:
			intent.move.x = facing
	else:
		_wander_left -= dt
		if _wander_left <= 0.0:
			_wander_left = rng.randf_range(1.5, 3.5)
			_wander_dir = rng.randi_range(-1, 1)
		intent.move.x = _wander_dir * 0.4
		if _wander_dir != 0:
			facing = _wander_dir
	# 撞墙就跳（迈不上一格的台阶时）
	intent.jump = intent.move.x != 0.0 and body.on_wall
	if state == State.ATTACK and state_time >= ATTACK_ANIM:
		_set_state(State.IDLE)
	if state != State.ATTACK and state != State.HURT or (state == State.HURT and state_time >= HURT_ANIM):
		_set_state(State.MOVE if absf(intent.move.x) > 0.01 else State.IDLE)
	motor.step(body, intent, grid, dt)
	return attacked


## 受到伤害。from_x 为来源的 x（可视坐标），决定击退方向。返回是否因此死亡。
func hurt(damage: int, from_x: float, shape: WorldShape) -> bool:
	if dead:
		return false
	immune_left = HIT_IMMUNE
	hp = maxi(0, hp - damage)
	var away := signf(shape.delta_x(from_x, body.center().x))
	if away == 0.0:
		away = 1.0
	body.velocity = Vector2(KNOCKBACK.x * away, KNOCKBACK.y)
	if hp <= 0:
		kill()
		return true
	_set_state(State.HURT)
	return false


func kill() -> void:
	hp = 0
	dead = true
	if encounter != null:
		encounter.change("death")
		encounter.shots.clear()
	_set_state(State.DEAD)


## 死亡动画播完，可以移除。
func finished() -> bool:
	return dead and state_time >= DEATH_TIME


func _set_state(s: State) -> void:
	if s != state:
		state = s
		state_time = 0.0
