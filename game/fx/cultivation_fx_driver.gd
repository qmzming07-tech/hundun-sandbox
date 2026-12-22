class_name CultivationFxDriver
extends RefCounted
## 把模拟状态翻译给 CultivationFx：丹田与掌心的位置、当前活动与进度、附近露头的灵石脉、脚下地面与尘色，
## 并把它给出的描边、剪影、压暗用到人物和地形上。只读模拟层；网格只查已加载的 chunk，不触发生成。

const PX := float(TileSetFactory.TILE_PX)
const GLOW_SHADER := preload("res://game/fx/body_glow.gdshader")
## 隔多久重新找一次灵石脉（秒）；最多记多少处
const VEIN_EVERY := 0.5
const VEIN_MAX := 16
const GROUND_UP := 5
const GROUND_DOWN := 8
## 主角帧内的丹田位置：打坐、站立；掌心位置：抱气、合掌
const CORE_SEATED := Vector2(29, 40)
const CORE_STANDING := Vector2(26, 27)
const HAND_ABSORB := Vector2(38, 27)

var fx: CultivationFx
var view: PlayerView
var actor: Actor
var grid: WorldGrid
var layer: FxLayer
## 突破时压暗的节点（背景、地形）
var dimmed: Array[CanvasItem] = []

## 上一次 update 用掉的脚本时间（微秒，性能统计用）
var last_usec := 0

var _mat := ShaderMaterial.new()
var _core_off := Vector2.INF
var _vein_left := 0.0
var _tile := -1
var _dim := 1.0


func _init(p_fx: CultivationFx, p_view: PlayerView, p_layer: FxLayer) -> void:
	fx = p_fx
	view = p_view
	layer = p_layer
	_mat.shader = GLOW_SHADER
	fx.ground = ground_y
	fx.solid = solid_at


## 换世界、传送、读档：旧位置的粒子全部作废。
func reset() -> void:
	fx.clear()
	fx.veins = PackedVector2Array()
	_core_off = Vector2.INF
	_vein_left = 0.0
	_apply()


## 突破。new_sub_rank 为新的小境界（2 中期、3 后期）。
func breakthrough(new_sub_rank: int) -> void:
	_refresh_dust()
	fx.breakthrough(new_sub_rank - 2)


## 突破演出中、人又没动，就保持打坐；一移动或开始别的活动立即放手，不锁操作。
func shown_activity(activity: String) -> String:
	if activity == "" and fx.holding_pose() and view.on_floor and actor.is_still():
		return "convert"
	return activity


## 每帧调用（view 的位置与状态已更新）。frozen 为顿帧。
func update(dt: float, frozen: bool) -> void:
	var t0 := Time.get_ticks_usec()
	var c := actor.cultivation
	var act := actor.activity
	fx.wrap_px = float(grid.shape.width_cells) * PX
	fx.feet_y = view.position.y + view.size_px.y
	var seated := view.anim == "meditate" or view.anim == "meditate_in"
	var off := _point("meditate" if seated else "absorb", CORE_SEATED if seated else CORE_STANDING) - view.position
	# 坐下、起身时丹田平滑移过去，绕身的气不跳
	_core_off = off if not _core_off.is_finite() else _core_off.move_toward(off, 90.0 * dt)
	fx.core = view.position + _core_off
	fx.hand = view.art_point("condense", "hands_px", fx.core) if act == "condense" else _point("absorb", HAND_ABSORB)
	if act != fx.activity:
		fx.activity = act
		_vein_left = 0.0
		if act == "convert":
			_refresh_dust()
	match act:
		"convert":
			fx.progress = gate_progress(c)
		"refine":
			fx.progress = 1.0 - clampf(c.refine_left / maxf(0.01, c.refine_seconds()), 0.0, 1.0) if c.refine_left >= 0.0 else 0.0
		"condense":
			fx.progress = 1.0 - clampf(c.condense_left / maxf(0.01, c.condense_seconds(actor.condense_item)), 0.0, 1.0) if c.condense_left >= 0.0 else 0.0
		"absorb":
			_vein_left -= dt
			if _vein_left <= 0.0:
				_vein_left = VEIN_EVERY
				fx.veins = find_veins(c.absorb_radius())
	if not frozen:
		fx.advance(dt)
	_apply()
	last_usec = Time.get_ticks_usec() - t0


## 本小境界里离下一道门槛走了多少（0–1）；外物积累的极限（99%）算 1。
static func gate_progress(c: Cultivation) -> float:
	var from := 0
	var to := c.stage_cap_bp()
	for s: Dictionary in c.realm.get("sub_ranks", []):
		if s.has("progress_min"):
			var at := Cultivation.bp_of_threshold(float(s["progress_min"]))
			if at <= c.conversion_bp:
				from = maxi(from, at)
			else:
				to = mini(to, at)
	return clampf(float(c.conversion_bp - from) / (to - from), 0.0, 1.0) if to > from else 1.0


func _apply() -> void:
	var lit := fx.outline > 0.0 or fx.flash
	view.material = _mat if lit else null
	if lit:
		_mat.set_shader_parameter("strength", fx.outline)
		_mat.set_shader_parameter("flash", fx.flash)
	if fx.dim != _dim:
		_dim = fx.dim
		for n in dimmed:
			n.modulate = Color(_dim, _dim, minf(1.0, _dim * 1.08))


func _point(anim: String, p: Vector2) -> Vector2:
	return view.frame_point(anim, p) if view.has_art() else view.position + view.size_px * 0.5


# ---- 地形查询（像素坐标） ----

func _solid(x: int, y: int) -> bool:
	if not grid.shape.in_bounds_y(y):
		return y >= grid.shape.height_cells
	if not grid.is_loaded(floori(float(x) / WorldShape.CHUNK_SIZE), floori(float(y) / WorldShape.CHUNK_SIZE)):
		return false
	return grid.is_solid(x, y)


func solid_at(p: Vector2) -> bool:
	return _solid(floori(p.x / PX), floori(p.y / PX))


## x 处离脚底最近的地面：脚的高度在空中就往下找，埋在土里就往上找。找不到返回 INF。
func ground_y(x: float) -> float:
	var cx := floori(x / PX)
	var y := floori((fx.feet_y - 1.0) / PX)
	if _solid(cx, y):
		for i in GROUND_UP:
			if not _solid(cx, y - i - 1):
				return (y - i) * PX
		return INF
	for i in GROUND_DOWN:
		if _solid(cx, y + i + 1):
			return (y + i + 1) * PX
	return INF


## 半径内露头（上下左右有空气）的灵石脉，取格子靠空气一侧的点；都埋着时取它们正上方的地面。
func find_veins(radius: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var buried := PackedVector2Array()
	var c := Vector2i((fx.core / PX).floor())
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var p := c + Vector2i(dx, dy)
			if dx * dx + dy * dy > radius * radius or not _solid(p.x, p.y):
				continue
			if not grid.registry.id_of(grid.get_fg(p.x, p.y)).begins_with("tile.lingshi_vein"):
				continue
			var mid := (Vector2(p) + Vector2(0.5, 0.5)) * PX
			var open := false
			for d: Vector2i in [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]:
				if not _solid(p.x + d.x, p.y + d.y):
					out.append(mid + Vector2(d) * PX * 0.5)
					open = true
					break
			if not open:
				var g := ground_y(mid.x)
				if is_finite(g):
					buried.append(Vector2(mid.x, g - 1.0))
	if out.is_empty():
		out = buried
	if out.size() <= VEIN_MAX:
		return out
	var some := PackedVector2Array()
	for i in VEIN_MAX:
		some.append(out[i * out.size() / VEIN_MAX])
	return some


## 尘与砂砾用脚下方块的颜色。
func _refresh_dust() -> void:
	var x := floori(fx.core.x / PX)
	var y := floori((fx.feet_y + 2.0) / PX)
	var tile := grid.get_fg(x, y) if _solid(x, y) and grid.shape.in_bounds_y(y) else 0
	if tile == _tile:
		return
	_tile = tile
	fx.dust_ramp = layer.ramp_of(tile) if tile > 0 else PackedColorArray()
