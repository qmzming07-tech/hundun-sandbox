class_name CultivationFx
extends Node2D
## 修行与突破的粒子：纳灵、炼化、凝聚、修炼的持续表现，以及突破的“收、停、发、余”。
## 只负责画面：外部每帧写入身体中心、活动与进度，本节点不读规则、不改任何数值。
##
## 画法：气是一根根会流动的细丝（Strand），位置由时间直接算出，尾迹 = 同一条路径上稍早的位置，
## 所以丝会贴着自己走过的弯路，不会甩成直线。所有像素落在整数格、只用核心色、不用半透明；淡出靠
## 变细、断成点、降一档颜色。身后的丝画在 _back（z = -1，会被前景方块和人物挡住），身前的画在本节点。
## 数量全部有上限，满了就不再生成。坐标为像素（可视坐标，不取模）。

const MAX_STRANDS := 220
const MAX_GRAINS := 240
const MAX_SPRITES := 72
const WAVE_ID := "fx.qi_wave"
const BURST_ID := "fx.qi_burst"
const DUST_ID := "fx.dust_roll"
const REFINE_ID := "fx.refine"

const MOON := Color("#e8ddcc")   # 月砂
const GLOW := Color("#8ce0c8")   # 灵光
const TEAL := Color("#3fa596")   # 灵石青
const DEEP := Color("#2c6f6a")   # 灵石青暗
const GOLD := Color("#ffe6a0")   # 超凡金光：只在突破的一点真火上出现
const DUST := [Color("#6e5e55"), Color("#8a786b"), Color("#a8978a"), Color("#c9bba9")]
## 丝从头到尾的颜色，按亮度分四档
const RAMPS := [[DEEP, DEEP], [TEAL, DEEP, DEEP], [GLOW, TEAL, DEEP, DEEP], [MOON, GLOW, TEAL, DEEP]]

## 突破各段时长（秒）：收、停；发与余之后自行散尽
const GATHER_TIME := 1.1
const HOLD_TIME := 0.32
## 各级突破的强度：0 初→中，1 中→后（凝真留给 D1，加一行即可）
const TIERS := [
	{"reach": 120.0, "strands": 34, "column": 10, "pebbles": 10, "waves": 1, "after": 2.4, "dim": 0.82},
	{"reach": 210.0, "strands": 56, "column": 30, "pebbles": 22, "waves": 2, "after": 4.0, "dim": 0.62},
]

enum Path {FLOW, ORBIT, RISE, BURST, HELIX}

class Strand extends RefCounted:
	var path := Path.FLOW
	var a := Vector2.ZERO        # 起点 / 圆心偏移
	var to_hand := false         # FLOW 的终点：掌心还是丹田
	var from_body := false       # FLOW 的起点相对身体（跟着人走）
	var bend := 0.0
	var swell := Vector2.ZERO    # FLOW：途中向外鼓出的偏移
	var phase := 0.0
	var speed := 1.0
	var size := Vector2.ONE
	var age := 0.0
	var life := 1.0
	var tail := 0.2              # 尾迹长度（秒）
	var level := 1               # 颜色档
	var thick := false
	var ease_pow := 1.8
	var back := false

class Grain extends RefCounted:
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var gravity := 0.0
	var drag := 0.0
	var age := 0.0
	var life := 1.0
	var color := MOON
	var big := false
	var floating := false        # 临近门槛时被托离地面的砂砾
	var rest_y := INF

class Sprite extends RefCounted:
	var id := ""
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var age := 0.0
	var fps := 12.0
	var flip := false
	var back := false

## 突破爆发的一刻（震屏、顿帧接在这里）
signal released(tier: int)

var art: ArtManifest
## 丹田、掌心（像素）；由外部每帧写入
var core := Vector2.ZERO
var hand := Vector2.ZERO
var feet_y := 0.0
## "absorb" / "refine" / "condense" / "convert" / ""
var activity := ""
## 修炼：本段离门槛的进度 0–1；炼化、凝聚：这一块的完成度 0–1
var progress := 0.0
## 附近灵石脉露头处（像素），纳灵时从这些点引气
var veins: PackedVector2Array = []
## 给出 x 处的地面高度（像素），没有地面返回 INF
var ground: Callable
## 某点（像素）是否在实心方块里；洞里纳灵时，灵光只从看得见的空处来
var solid: Callable
## 世界一圈的宽度（像素）；主角跨过接缝时粒子跟着平移。0 表示不环绕
var wrap_px := 0.0
## 脚下方块的色阶（暗到亮）；空则用灰褐。换色在赋值时就做好，免得爆发那一帧卡顿（先设 art 再设它）
var dust_ramp := PackedColorArray():
	set(v):
		if v == dust_ramp:
			return
		dust_ramp = v
		_dust_tex = null
		if v.size() >= 3 and art != null and art.has(DUST_ID):
			var key := hash(v)
			if not _dust_cache.has(key):
				_dust_cache[key] = FxLayer.recolor(art.texture(DUST_ID).get_image(), v)
			_dust_tex = _dust_cache[key]

## 供外部读取：人物描边强度 0–1、剪影闪一下（人物压成深色，衬在身后的亮团上）、环境压暗倍数
var outline := 0.0
var flash := false
var dim := 1.0

var _strands: Array[Strand] = []
var _grains: Array[Grain] = []
var _sprites: Array[Sprite] = []
var _back: Node2D
var _rng := RandomNumberGenerator.new()
var _due := {}
var _t := 0.0
var _tier := -1
var _bt := 0.0
var _released := false
var _dust_tex: Texture2D
var _dust_cache := {}      # 色阶 -> 换色后的尘卷
var _ground_cache := {}    # 列 -> 地面高度，每帧清空
var _last_core := Vector2.INF
var _pixels := 0
var _paint_usec := 0


func _init() -> void:
	_rng.seed = 20261222
	_back = Node2D.new()
	_back.z_index = -1
	_back.draw.connect(func() -> void: _timed_paint(_back, true))
	add_child(_back)


func strand_count() -> int:
	return _strands.size()


func particle_count() -> int:
	return _strands.size() + _grains.size() + _sprites.size()


## 上一帧画了多少个像素块（性能统计用）
func drawn_pixels() -> int:
	return _pixels


## 上一帧两层绘制用掉的脚本时间（微秒，性能统计用）
func paint_usec() -> int:
	return _paint_usec


func clear() -> void:
	_strands.clear()
	_grains.clear()
	_sprites.clear()
	_due.clear()
	_last_core = Vector2.INF
	_tier = -1
	outline = 0.0
	flash = false
	dim = 1.0


## 开始突破演出。tier：0 初→中，1 中→后。爆发那一刻发 released。
func breakthrough(tier: int) -> void:
	_tier = clampi(tier, 0, TIERS.size() - 1)
	_bt = 0.0
	_released = false
	for s in _strands:
		if s.path == Path.RISE:
			s.life = minf(s.life, s.age + 0.3)


## 演出是否还在“收、停、发”之中（人物应保持打坐）。
func holding_pose() -> bool:
	return _tier >= 0 and _bt < GATHER_TIME + HOLD_TIME + 0.9


func breaking() -> bool:
	return _tier >= 0


func release_time() -> float:
	return GATHER_TIME + HOLD_TIME


func advance(dt: float) -> void:
	_t += dt
	_ground_cache.clear()
	if wrap_px > 0.0 and _last_core.is_finite() and absf(core.x - _last_core.x) > wrap_px * 0.5:
		_shift(roundf((core.x - _last_core.x) / wrap_px) * wrap_px)
	_last_core = core
	var still := _tier >= 0 and _bt >= GATHER_TIME and _bt < release_time()
	if _tier >= 0:
		_advance_breakthrough(dt)
	else:
		outline = 0.0
		match activity:
			"absorb": _emit_absorb(dt)
			"refine": _emit_refine(dt)
			"condense": _emit_condense(dt)
			"convert": _emit_convert(dt)
	# “停”的一瞬，悬着的砂砾定在半空
	if not still:
		_move(dt)
	_pixels = 0
	_paint_usec = 0
	queue_redraw()
	_back.queue_redraw()


# ---- 持续活动 ----

## 每秒 rate 次；返回这一帧该生成几个
func _count(key: String, rate: float, dt: float) -> int:
	var v: float = float(_due.get(key, 0.0)) + rate * dt
	var n := floori(v)
	_due[key] = v - n
	return n


## 纳灵：四周的灵光弯着汇入丹田；有灵石脉时，从脉上引出一股明显的流。
func _emit_absorb(dt: float) -> void:
	for i in _count("abs", 13.0, dt):
		var ang := _rng.randf_range(-PI * 1.08, PI * 0.08)
		var p := core + Vector2.from_angle(ang) * Vector2(1.25, 0.85) * _rng.randf_range(58.0, 118.0)
		p.y = minf(p.y, _ground(p.x) - 1.0)
		p = _reach(p)
		_flow(p, false, _rng.randf_range(10.0, 34.0) * (1.0 if p.x < core.x else -1.0), _rng.randf_range(1.2, 1.9), _rng.randi_range(1, 2))
	if veins.is_empty():
		return
	for i in _count("vein", minf(26.0, 12.0 + veins.size() * 1.5), dt):
		var v := veins[_rng.randi() % veins.size()]
		var side := 1.0 if v.x < core.x else -1.0
		# 同一条脉的丝弯度接近，合起来像一股流
		var s := _flow(v + Vector2(_rng.randf_range(-5, 5), _rng.randf_range(-3, 0)), false,
			side * (26.0 + 9.0 * sin(_t * 1.3) + _rng.randf_range(-5, 5)), _rng.randf_range(1.3, 1.7), 3 if _rng.randf() < 0.3 else 2)
		if s != null:
			s.thick = _rng.randf() < 0.25
	for i in _count("glint", 7.0, dt):
		_grain(veins[_rng.randi() % veins.size()] + Vector2(_rng.randf_range(-7, 7), _rng.randf_range(-5, 1)),
			Vector2(0, -_rng.randf_range(4, 14)), GLOW, 0.5)


## 炼化：掌中灵石一层层剥成光屑，顺着手臂绕进丹田；石头的灰渣往下掉。
func _emit_refine(dt: float) -> void:
	for i in _count("ref", lerpf(14.0, 30.0, progress), dt):
		# 光屑先从石上腾起、向外鼓一圈，再落进身体
		var s := _flow(hand - core + Vector2(_rng.randf_range(-2, 3), _rng.randf_range(-3, 3)), false,
			_rng.randf_range(-5.0, 5.0), _rng.randf_range(0.9, 1.4), _rng.randi_range(2, 3))
		if s != null:
			s.from_body = true
			s.ease_pow = 1.3
			s.swell = Vector2(_rng.randf_range(4.0, 20.0) * (1.0 if hand.x > core.x else -1.0), -_rng.randf_range(2.0, 26.0))
			s.back = false
			s.tail = 0.26
			s.thick = _rng.randf() < 0.35
	for i in _count("ash", 9.0, dt):
		_grain(hand + Vector2(_rng.randf_range(-2, 2), 2), Vector2(_rng.randf_range(-7, 7), _rng.randf_range(-10, 4)), DUST[_rng.randi_range(1, 3)], 0.8, 150.0)


## 凝聚：反过来，丹田的气顺臂而出，四周细屑旋入掌心，中间一点越来越实。
func _emit_condense(dt: float) -> void:
	for i in _count("con", lerpf(12.0, 24.0, progress), dt):
		var s := _flow(Vector2(_rng.randf_range(-2, 2), _rng.randf_range(-3, 3)), true, _rng.randf_range(-14.0, 10.0), _rng.randf_range(0.5, 0.8), 2)
		if s != null:
			s.from_body = true
			s.ease_pow = 1.2
	for i in _count("con2", 12.0, dt):
		var off := Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(20.0, 38.0)
		off.y = minf(off.y, feet_y - 2.0 - hand.y)
		var s := _flow(hand - core + off, true, off.length() * 0.75, _rng.randf_range(0.6, 1.0), _rng.randi_range(1, 2))
		if s != null:
			s.from_body = true


## 修炼：气绕身盘旋而上，四周地面缓缓升起细气；越近门槛越密、越亮，砂砾开始离地。
func _emit_convert(dt: float) -> void:
	var k := clampf(progress, 0.0, 1.0)
	for i in _count("orb", lerpf(1.7, 4.4, k), dt):
		_orbit(k)
	for i in _count("rise", lerpf(8.0, 24.0, k * k), dt):
		var spread := lerpf(34.0, 62.0, k)
		var x := core.x + _rng.randf_range(-1.0, 1.0) * spread
		var g := _ground(x)
		if absf(g - feet_y) < 48.0:
			var s := _strand(Path.RISE, Vector2(x, g - 1.0), _rng.randf_range(1.6, 2.8))
			if s != null:
				s.speed = _rng.randf_range(11.0, 20.0) * lerpf(1.0, 1.6, k)
				s.size = Vector2(_rng.randf_range(2.0, 4.5), 0)
				s.phase = _rng.randf() * TAU
				s.tail = _rng.randf_range(0.7, 1.3)
				s.level = clampi(_rng.randi_range(0, 1) + (1 if k > 0.55 and _rng.randf() < k * 0.6 else 0), 0, 2)
				s.back = _rng.randf() < 0.6
	if k > 0.6:
		for i in _count("peb", lerpf(0.0, 7.0, (k - 0.6) / 0.4), dt):
			_float_pebble(60.0, _rng.randf_range(1.4, 2.4))
		outline = (k - 0.6) / 0.4 * (0.28 + 0.12 * sin(_t * 3.0))


func _orbit(k: float) -> void:
	var s := _strand(Path.ORBIT, Vector2(0, _rng.randf_range(10.0, 15.0)), _rng.randf_range(3.2, 4.6))
	if s == null:
		return
	s.size = Vector2(_rng.randf_range(27.0, 37.0), _rng.randf_range(11.0, 15.0))
	s.phase = _rng.randf() * TAU
	s.speed = _rng.randf_range(1.9, 2.5) * lerpf(1.0, 1.35, k)
	s.bend = _rng.randf_range(26.0, 40.0)       # 盘旋上升的总高度
	s.tail = _rng.randf_range(0.5, 0.85)
	s.level = 3 if _rng.randf() < 0.15 + 0.6 * k else 2
	s.thick = _rng.randf() < 0.2 + 0.5 * k


func _float_pebble(spread: float, life: float) -> void:
	var x := core.x + _rng.randf_range(-spread, spread)
	var y := _ground(x)
	if absf(y - feet_y) > 48.0:
		return
	var g := _grain(Vector2(x, y - 1.0), Vector2(0, -_rng.randf_range(5, 13)), _dust_color(_rng.randf_range(0.3, 0.9)), life)
	if g != null:
		g.floating = true
		g.big = _rng.randf() < 0.45


# ---- 突破 ----

func _advance_breakthrough(dt: float) -> void:
	var cfg: Dictionary = TIERS[_tier]
	var before := _bt
	_bt += dt
	flash = false
	var reach: float = cfg["reach"]
	if _bt < GATHER_TIME:
		# 收：越来越急，身边盘旋的气一起缩进来
		var k := _bt / GATHER_TIME
		outline = 0.25 + 0.5 * k
		dim = snappedf(lerpf(1.0, float(cfg["dim"]), k), 0.06)
		if _bt < GATHER_TIME - 0.26:
			for i in _count("in", float(cfg["strands"]) * lerpf(1.2, 3.4, k), dt):
				var ang := _rng.randf_range(-PI * 1.05, PI * 0.05)
				var p := core + Vector2.from_angle(ang) * Vector2(1.2, 0.8) * _rng.randf_range(0.45, 0.95) * reach
				p.y = minf(p.y, _ground(p.x) - 1.0)
				p = _reach(p)
				# 时长收口在“停”的前一刻：所有丝同时到
				var s := _flow(p, false, _rng.randf_range(14.0, 40.0) * (1.0 if p.x < core.x else -1.0), minf(0.62, GATHER_TIME - _bt), _rng.randi_range(2, 3))
				if s != null:
					s.ease_pow = 2.6
					s.tail = 0.12
					s.thick = _rng.randf() < 0.3
		# 贴地的沙向脚下收
		for i in _count("drag", 26.0 + 20.0 * _tier, dt):
			var x := core.x + _rng.randf_range(24.0, reach * 0.7) * (1.0 if _rng.randf() < 0.5 else -1.0)
			var y := _ground(x)
			if absf(y - feet_y) < 60.0:
				var g := _grain(Vector2(x, y - 1.0 - _rng.randf_range(0, 3)), Vector2((core.x - x) * _rng.randf_range(1.4, 2.4), -3), _dust_color(_rng.randf()), 0.4)
				if g != null:
					g.big = _rng.randf() < 0.3
		for i in _count("peb", float(cfg["pebbles"]), dt):
			_float_pebble(reach * 0.45, 3.0)
		for s in _strands:
			if s.path == Path.ORBIT:
				s.size = s.size.move_toward(Vector2(3, 1), 60.0 * k * dt)
				s.speed += 5.0 * dt
				s.bend = move_toward(s.bend, 0.0, 40.0 * dt)
				s.a.y = move_toward(s.a.y, 0.0, 22.0 * dt)
	elif _bt < release_time():
		# 停：气全收进体内，只剩丹田一点
		if before < GATHER_TIME:
			_strands.clear()
		outline = 1.0
		dim = cfg["dim"]
	else:
		if not _released:
			_released = true
			_release(cfg)
			released.emit(_tier)
		var since := _bt - release_time()
		flash = since < 0.12
		dim = 1.0 if since > 0.25 else (1.0 if since < 0.12 else 0.9)
		if _tier >= 1 and since > 0.16 and before - release_time() <= 0.16:
			_sprite(WAVE_ID, core, 15.0, false, true)
		var after: float = cfg["after"]
		outline = clampf(1.0 - since / after, 0.0, 1.0) * (0.85 + 0.15 * sin(_t * 9.0))
		# 余：气柱升完后，几缕气绕身慢慢散尽，细屑飘落
		if since < 0.7:
			for i in _count("col", float(cfg["column"]) / 0.7, dt):
				_helix(reach)
		if since < after * 0.65:
			var fade := 1.0 - since / after
			for i in _count("aft", 3.0 * fade + 1.0, dt):
				_orbit(fade)
			for i in _count("mote", (9.0 + 9.0 * _tier) * fade, dt):
				var g := _grain(core + Vector2(_rng.randf_range(-0.55, 0.55) * reach, -_rng.randf_range(10.0, reach * 0.55)),
					Vector2(_rng.randf_range(-6, 6), _rng.randf_range(6, 16)), GLOW if _rng.randf() < 0.5 else TEAL, _rng.randf_range(1.0, 1.8))
				if g != null:
					g.drag = 0.4
		if since > after:
			_tier = -1
			outline = 0.0
			dim = 1.0


func _release(cfg: Dictionary) -> void:
	var reach: float = cfg["reach"]
	var burst := _sprite(BURST_ID, core, 18.0, false, true)
	if burst != null:
		burst.age = 1.0 / 18.0   # 第 0 帧太小，会被剪影全挡住，直接从亮团开始
	_sprite(WAVE_ID, core, 18.0, false, true)
	# 迸发的丝：贴地两侧与上方长，斜下短；前快后慢
	for i in int(cfg["strands"]):
		var ang := TAU * (i + _rng.randf_range(-0.4, 0.4)) / float(cfg["strands"])
		var s := _strand(Path.BURST, Vector2.from_angle(ang), _rng.randf_range(0.55, 1.0))
		if s == null:
			break
		s.size = Vector2(_rng.randf_range(0.5, 1.0) * reach * (0.75 + 0.35 * maxf(0.0, -sin(ang))), 0)
		s.bend = _rng.randf_range(0.25, 0.7)
		s.tail = _rng.randf_range(0.06, 0.13)
		s.level = 3 if _rng.randf() < 0.45 else 2
		s.thick = _rng.randf() < 0.4
		s.back = _rng.randf() < 0.5 or sin(ang) > 0.1   # 朝下的走身后，被地面挡住
	# 气浪掀沙：从脚下向两侧推，越远越晚、越小
	var step := 13.0
	for side: float in [-1.0, 1.0]:
		var d := 12.0
		while d < reach:
			var x: float = core.x + side * d
			var y := _ground(x)
			if absf(y - feet_y) < 72.0:
				var sp := _sprite(DUST_ID, Vector2(x, y + 1.0), _rng.randf_range(11.0, 14.0), side < 0.0, false)
				if sp != null:
					sp.age = -d / 330.0
					sp.vel = Vector2(side * lerpf(46.0, 14.0, d / reach), 0)
				for j in 2 + _tier:
					var g := _grain(Vector2(x, y - 2.0), Vector2(side * _rng.randf_range(30, 130), -_rng.randf_range(50, 150)), _dust_color(_rng.randf_range(0.2, 1.0)), _rng.randf_range(0.5, 1.0), 380.0)
					if g != null:
						g.age = -d / 330.0
						g.big = _rng.randf() < 0.35
			d += step
	# 悬着的砂砾被一起震开
	for g in _grains:
		if g.floating:
			var dir := (g.pos - core).normalized()
			g.floating = false
			g.vel = dir * _rng.randf_range(120, 260) + Vector2(0, -50)
			g.gravity = 380.0
			g.life = g.age + _rng.randf_range(0.6, 1.0)


func _helix(reach: float) -> void:
	var s := _strand(Path.HELIX, Vector2(_rng.randf_range(-5, 5), 14), _rng.randf_range(0.8, 1.3))
	if s == null:
		return
	s.size = Vector2(_rng.randf_range(7.0, 17.0), reach * _rng.randf_range(0.65, 1.05))
	s.phase = _rng.randf() * TAU
	s.speed = _rng.randf_range(5.0, 7.5)
	s.tail = _rng.randf_range(0.16, 0.26)
	s.level = 3 if _rng.randf() < 0.5 else 2
	s.thick = _rng.randf() < 0.45


# ---- 生成与推进 ----

func _strand(path: Path, a: Vector2, life: float) -> Strand:
	if _strands.size() >= MAX_STRANDS:
		return null
	var s := Strand.new()
	s.path = path
	s.a = a
	s.life = life
	_strands.append(s)
	return s


func _flow(from: Vector2, to_hand: bool, bend: float, life: float, level: int) -> Strand:
	var s := _strand(Path.FLOW, from, life)
	if s == null:
		return null
	s.to_hand = to_hand
	s.bend = bend
	s.level = level
	s.tail = _rng.randf_range(0.14, 0.24)
	s.back = _rng.randf() < 0.35
	return s


func _grain(pos: Vector2, vel: Vector2, color: Color, life: float, gravity := 0.0) -> Grain:
	if _grains.size() >= MAX_GRAINS:
		return null
	var g := Grain.new()
	g.pos = pos
	g.vel = vel
	g.color = color
	g.life = life
	g.gravity = gravity
	_grains.append(g)
	return g


func _sprite(id: String, pos: Vector2, fps: float, flip: bool, back: bool) -> Sprite:
	if _sprites.size() >= MAX_SPRITES or art == null or not art.has(id):
		return null
	var s := Sprite.new()
	s.id = id
	s.pos = pos
	s.fps = fps
	s.flip = flip
	s.back = back
	_sprites.append(s)
	return s


func _move(dt: float) -> void:
	for s in _strands:
		s.age += dt
	_strands = _strands.filter(func(s: Strand) -> bool: return s.age < s.life + s.tail)
	for g in _grains:
		g.age += dt
		if g.age < 0.0:
			continue
		g.vel.y += g.gravity * dt
		if g.drag > 0.0:
			g.vel *= maxf(0.0, 1.0 - g.drag * dt)
		if g.floating:
			g.vel.y = move_toward(g.vel.y, 0.0, 4.0 * dt)
		g.pos += g.vel * dt
		if g.gravity > 0.0 and g.vel.y > 0.0:
			var y := _ground(g.pos.x)
			if g.pos.y >= y - 1.0 and g.pos.y < y + 10.0:
				g.pos.y = y - 1.0
				g.vel = Vector2.ZERO
				g.gravity = 0.0
	_grains = _grains.filter(func(g: Grain) -> bool: return g.age < g.life)
	for s in _sprites:
		s.age += dt
		if s.age > 0.0:
			s.pos += s.vel * dt
			if s.id == DUST_ID:   # 尘贴着地形走：遇坎抬升，出崖下沉
				var y := _ground(s.pos.x) + 1.0
				if y < INF:
					s.pos.y = move_toward(s.pos.y, y, 130.0 * dt)
	_sprites = _sprites.filter(func(s: Sprite) -> bool: return s.age * s.fps < art.frame_count(s.id))


func _ground(x: float) -> float:
	if not ground.is_valid():
		return feet_y
	var col := floori(x / 16.0)
	if not _ground_cache.has(col):
		_ground_cache[col] = float(ground.call(x))
	return _ground_cache[col]


## 从丹田朝 to 走，碰到实心方块就停在前一步。
func _reach(to: Vector2) -> Vector2:
	if not solid.is_valid():
		return to
	var n := maxi(1, ceili(core.distance_to(to) / 8.0))
	for i in range(1, n + 1):
		if solid.call(core.lerp(to, float(i) / n)):
			return core.lerp(to, float(i - 1) / n)
	return to


## 跨接缝：把已有粒子整体平移，继续留在主角身边（跟着身体走的那些本来就是相对坐标）。
func _shift(dx: float) -> void:
	for s in _strands:
		if s.path == Path.RISE or (s.path == Path.FLOW and not s.from_body):
			s.a.x += dx
	for g in _grains:
		g.pos.x += dx
	for s in _sprites:
		s.pos.x += dx


func _dust_color(q: float) -> Color:
	if dust_ramp.size() >= 3:
		return dust_ramp[clampi(roundi(lerpf(0.25, 0.95, q) * (dust_ramp.size() - 1)), 0, dust_ramp.size() - 1)]
	return DUST[clampi(int(q * 4.0), 0, 3)]


# ---- 路径 ----

## 丝在时刻 t（秒，0..life）的位置。
func _at(s: Strand, t: float) -> Vector2:
	var k := clampf(t / s.life, 0.0, 1.0)
	match s.path:
		Path.FLOW:
			var from := s.a + core if s.from_body else s.a
			var to := hand if s.to_hand else core
			var e := pow(k, s.ease_pow)
			var d := to - from
			return from + d * e + d.orthogonal().normalized() * s.bend * sin(PI * e) * (1.0 - 0.4 * e) + s.swell * sin(PI * e)
		Path.ORBIT:
			var ang := s.phase + s.speed * t
			var shrink := 1.0 - 0.45 * k * k
			return core + s.a + Vector2(cos(ang) * s.size.x * shrink, sin(ang) * s.size.y * shrink - s.bend * k)
		Path.RISE:
			return s.a + Vector2(sin(s.phase + t * 2.6) * s.size.x, -s.speed * t)
		Path.BURST:
			var e := 1.0 - pow(1.0 - k, 3.0)
			return core + s.a.rotated(s.bend * e) * (6.0 + s.size.x * e)
		Path.HELIX:
			var e := 1.0 - pow(1.0 - k, 2.0)
			var r := s.size.x * (0.5 + 0.9 * e)
			return core + s.a + Vector2(cos(s.phase + s.speed * t) * r, -s.size.y * e)
	return core


func _is_back(s: Strand, t: float) -> bool:
	if s.path == Path.ORBIT or s.path == Path.HELIX:
		return sin(s.phase + s.speed * t) < 0.0
	return s.back


# ---- 绘制 ----

func _draw() -> void:
	_timed_paint(self, false)
	if activity == "refine" and _tier < 0 and art != null and art.has(REFINE_ID):
		# 掌中灵石：剥到后半段换成开裂的一帧，快碎时轻颤
		var src := art.frame_rect(REFINE_ID, 0 if progress < 0.6 else 1)
		var shiver := Vector2(int(_t * 20.0) % 2, 0) if progress > 0.8 else Vector2.ZERO
		draw_texture_rect_region(art.texture(REFINE_ID), Rect2(hand.round() - src.size * 0.5 + shiver, src.size), src)
	if _tier >= 0 and _bt >= GATHER_TIME - 0.12 and _bt < release_time():
		_draw_core()


## “停”时丹田的一点真火：一横一竖，越压越小。
func _draw_core() -> void:
	var c := core.round()
	var k := clampf((_bt - GATHER_TIME) / HOLD_TIME, 0.0, 1.0)
	var w := roundi(lerpf(18.0, 5.0, k)) + 8 * _tier
	draw_rect(Rect2(c.x - w, c.y, w * 2 + 1, 1), GLOW)
	draw_rect(Rect2(c.x - w * 0.5, c.y, w + 1, 1).abs(), MOON)
	draw_rect(Rect2(c.x, c.y - 5, 1, 11), MOON)
	draw_rect(Rect2(c.x - 1, c.y - 1, 3, 3), GOLD)


func _timed_paint(on: Node2D, back: bool) -> void:
	var t0 := Time.get_ticks_usec()
	_paint(on, back)
	_paint_usec += Time.get_ticks_usec() - t0


func _paint(on: Node2D, back: bool) -> void:
	for s in _sprites:
		if s.back == back and s.age >= 0.0:
			_paint_sprite(on, s)
	for s in _strands:
		_paint_strand(on, s, back)
	if back:
		return
	for g in _grains:
		if g.age < 0.0:
			continue
		var left := g.life - g.age
		if left < 0.25 and int(g.age * 24.0) % 2 == 0:
			continue   # 末尾闪断，代替半透明淡出
		var p := g.pos.round()
		_pixels += 1
		on.draw_rect(Rect2(p, Vector2(2, 2) if g.big and left > 0.3 else Vector2.ONE), g.color)
		if g.big and left > 0.3:
			on.draw_rect(Rect2(p + Vector2(1, 1), Vector2.ONE), _dust_color(0.05))


func _paint_sprite(on: Node2D, s: Sprite) -> void:
	var tex := art.texture(s.id)
	if s.id == DUST_ID and _dust_tex != null:
		tex = _dust_tex
	var src := art.frame_rect(s.id, mini(int(s.age * s.fps), art.frame_count(s.id) - 1))
	var a := art.vec2(s.id, "anchor_px", src.size * 0.5)
	on.draw_set_transform(s.pos.round(), 0.0, Vector2(-1 if s.flip else 1, 1))
	on.draw_texture_rect_region(tex, Rect2(-a, src.size), src)
	on.draw_set_transform(Vector2.ZERO)


## 一根丝：沿路径回看 tail 秒，逐像素连起来。头粗尾细，尾段隔点成虚线。
func _paint_strand(on: Node2D, s: Strand, back: bool) -> void:
	var turns := s.path == Path.ORBIT or s.path == Path.HELIX   # 会绕到身后的，两层各画一半
	if not turns and s.back != back:
		return
	# 起笔和收笔时变短；流入类到达后尾巴继续被吸进去
	var head := minf(s.age, s.life)
	var tail_at := maxf(0.0, s.age - s.tail)
	if s.path != Path.FLOW:
		tail_at = maxf(0.0, head - s.tail * clampf((s.life - s.age) / (s.life * 0.3) , 0.0, 1.0))
	if head - tail_at < 0.004:
		return
	var level := s.level
	if s.path != Path.FLOW:
		var k := s.age / s.life
		if k > 0.75 or (s.path == Path.RISE and k < 0.12):
			level = maxi(0, level - 1)
	var ramp: Array = RAMPS[level]
	var n := 18 if turns else 10
	var prev := _at(s, head).round()
	var i_px := 0
	var last := Vector2.INF
	for j in range(1, n + 1):
		var u0 := float(j - 1) / n
		var t := lerpf(head, tail_at, float(j) / n)
		var p := _at(s, t).round()
		var steps := int(maxf(absf(p.x - prev.x), absf(p.y - prev.y)))
		var behind := _is_back(s, t)
		for q in steps:
			var u := u0 + float(q) / steps / n
			var at := prev.lerp(p, float(q) / steps).round()
			i_px += 1
			if behind != back or at == last or (u > 0.62 and i_px % 2 == 0) or (u > 0.85 and i_px % 4 != 1):
				continue
			last = at
			var c: Color = ramp[mini(int(u * ramp.size()), ramp.size() - 1)]
			if behind and turns:
				c = DEEP if c == TEAL else (TEAL if c == GLOW else (GLOW if c == MOON else c))
			on.draw_rect(Rect2(at, Vector2(1, 2) if s.thick and u < 0.4 else Vector2.ONE), c)
			_pixels += 1
		prev = p
