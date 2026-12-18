class_name FxLayer
extends Node2D
## 化尘、冲击波、碎石、尘雾、位格不足等一次性特效。所有特效在一个节点里统一推进、统一绘制（一次 _draw），
## 数量有上限，超过时新特效直接丢弃，不会拖慢帧率。
##
## 有正式素材（assets/game/fx.*.png）时播帧动画；没有时退回程序画法（色块、圆环），保证阶段 2 不依赖美术进度。
## 化尘、碎石、尘雾按“材质色阶”换色：取方块图集里的颜色按亮度排序，替换特效原本的灰褐色阶（asset-plan P5 的运行时版本）。
## 坐标一律为像素（可视坐标，不取模）。

const MAX_FX := 1600
const GRAVITY_PX := 900.0
const TILE := 16.0
## 程序画法用的调色板颜色：灰白尘、封纹紫、灵光
const DUST_COLOR := Color("#a8978a")
const NULL_COLOR := Color("#c49be0")
const WAVE_COLOR := Color("#e8ddcc")
const CHARGE_COLOR := Color("#8ce0c8")
## 地火：超出距离等“出手失败”的提示
const DENY_COLOR := Color("#b83a1e")

class Fx extends RefCounted:
	var art_id := ""
	var tex: Texture2D
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var age := 0.0
	var life := 0.5
	var fps := 12.0
	var frames := 1
	var fixed_frame := -1
	var gravity := 0.0
	var drag := 0.0
	var scale := 1.0
	var color := Color.WHITE
	## 0 帧动画，1 方块（程序），2 圆环（程序）
	var shape := 0
	var radius := 0.0

var art: ArtManifest
var registry: TileRegistry
var frozen := false
## 蓄力圈：圆心（像素）与进度 0–1；进度 < 0 表示不显示
var charge_center := Vector2.ZERO
var charge_progress := -1.0
var charge_radius_px := 0.0

var _fx: Array[Fx] = []
var _ramps: Dictionary = {}      # 方块序号 -> PackedColorArray（亮度升序）
var _recolored: Dictionary = {}  # "序号|素材 id" -> Texture2D
var _rng := RandomNumberGenerator.new()
var _time := 0.0


func _ready() -> void:
	_rng.seed = 20261218


func count() -> int:
	return _fx.size()


func clear() -> void:
	_fx.clear()
	queue_redraw()


# ---- 生成 ----

## 一格化尘。cell 为格坐标，from 为冲击来源（像素），决定碎石飞散方向；heavy 为全力一击。
func dissolve(cell: Vector2i, tile: int, from: Vector2, heavy: bool) -> void:
	var p := Vector2(cell) * TILE
	var f := _anim("fx.dust_dissolve", p, tile)
	if f == null:
		f = _block(p + Vector2.ONE * TILE * 0.5, _ramp_color(tile, 0.6), 0.28)
	_push(f)
	var center := p + Vector2.ONE * TILE * 0.5
	var away := (center - from).normalized() if center.distance_to(from) > 1.0 else Vector2.UP
	var n_debris := 2 if heavy else 1
	for i in n_debris:
		if _rng.randf() < (0.55 if heavy else 0.35):
			var speed := _rng.randf_range(120.0, 420.0) if heavy else _rng.randf_range(40.0, 120.0)
			var dir := (away + Vector2(_rng.randf_range(-0.6, 0.6), _rng.randf_range(-1.0, -0.2))).normalized()
			_debris(center, dir * speed, tile)
	if _rng.randf() < (0.2 if heavy else 0.12):
		_dust(center, away * _rng.randf_range(10.0, 50.0), tile)


## 位格不足：作用打在方块上被弹开。附近已经有一个同类特效时不重复放。
func resisted(cell: Vector2i, _tile: int) -> void:
	var c := (Vector2(cell) + Vector2.ONE * 0.5) * TILE
	for f in _fx:
		if f.art_id == "fx.rank_null" or (f.shape == 2 and f.color == NULL_COLOR):
			if f.pos.distance_squared_to(c) < 48.0 * 48.0:
				return
	var a := _anim("fx.rank_null", c - Vector2(16, 16), 0)
	if a == null:
		a = _ring(c, NULL_COLOR, 14.0, 0.35)
	_push(a)


## 冲击波，center 为像素坐标。
func shockwave(center: Vector2, large: bool) -> void:
	var id := "fx.shockwave_large" if large else "fx.shockwave"
	var fs := Vector2(art.frame_size(id)) if art != null and art.has(id) else Vector2.ZERO
	var a := _anim(id, center - fs * 0.5, 0)
	if a == null:
		a = _ring(center, WAVE_COLOR, 128.0 if large else 64.0, 0.4)
	_push(a)


## 出手失败（超出距离）：光标处闪一个红圈。
func deny(cell: Vector2i) -> void:
	_push(_ring((Vector2(cell) + Vector2.ONE * 0.5) * TILE, DENY_COLOR, 18.0, 0.3))


## 被碾碎（托举放下时撞上已有方块）：与化尘相同的崩解动画，再加尘与碎石，让玩家看见碾掉了哪些格。
func crushed(cell: Vector2i, tile: int) -> void:
	var c := (Vector2(cell) + Vector2.ONE * 0.5) * TILE
	var f := _anim("fx.dust_dissolve", Vector2(cell) * TILE, tile)
	_push(f if f != null else _block(c, _ramp_color(tile, 0.6), 0.28))
	_dust(c, Vector2(_rng.randf_range(-20, 20), -20), tile)
	_debris(c, Vector2(_rng.randf_range(-120, 120), _rng.randf_range(-200, -60)), tile)


## 托举起地形时，原处扬起的尘。
func lift_dust(cell: Vector2i, tile: int) -> void:
	if _rng.randf() < 0.25:
		_dust((Vector2(cell) + Vector2.ONE * 0.5) * TILE, Vector2(0, -30), tile)


# ---- 推进与绘制 ----

func _process(delta: float) -> void:
	_time += delta
	if not frozen:
		advance(delta)
	queue_redraw()


func advance(delta: float) -> void:
	var keep: Array[Fx] = []
	for f in _fx:
		f.age += delta
		if f.age >= f.life:
			continue
		f.vel.y += f.gravity * delta
		f.vel *= maxf(0.0, 1.0 - f.drag * delta)
		f.pos += f.vel * delta
		keep.append(f)
	_fx = keep


func _draw() -> void:
	for f in _fx:
		match f.shape:
			0:
				var i := f.fixed_frame if f.fixed_frame >= 0 else mini(int(f.age * f.fps), f.frames - 1)
				var src := art.frame_rect(f.art_id, i)
				draw_texture_rect_region(f.tex, Rect2(f.pos, src.size * f.scale), src)
			1:
				var k := 1.0 - f.age / f.life
				var s := TILE * f.scale * k
				draw_rect(Rect2(f.pos - Vector2.ONE * s * 0.5, Vector2.ONE * s), f.color)
			2:
				var k := f.age / f.life
				draw_arc(f.pos, f.radius * (0.3 + k), 0.0, TAU, 48, Color(f.color, 1.0 - k), 3.0 * (1.0 - k) + 1.0)
	if charge_progress >= 0.0:
		var k := clampf(charge_progress, 0.0, 1.0)
		var r := lerpf(charge_radius_px, TILE * 0.8, k)
		draw_arc(charge_center, r, 0.0, TAU, 64, Color(CHARGE_COLOR, 0.35 + 0.5 * k), 1.5 + 2.0 * k)
		draw_arc(charge_center, TILE * (0.5 + 0.5 * sin(_time * 30.0)), 0.0, TAU, 24, Color(CHARGE_COLOR, k), 2.0)


# ---- 内部 ----

func _push(f: Fx) -> void:
	if f != null and _fx.size() < MAX_FX:
		_fx.append(f)


func _debris(center: Vector2, vel: Vector2, tile: int) -> void:
	var f := _anim("fx.debris", center - Vector2(4, 4), tile)
	if f == null:
		f = _block(center, _ramp_color(tile, 0.3), 0.9)
		f.scale = 0.35
	else:
		f.fixed_frame = _rng.randi_range(0, f.frames - 1)
	f.vel = vel
	f.gravity = GRAVITY_PX
	f.drag = 0.4
	f.life = _rng.randf_range(0.6, 1.1)
	_push(f)


func _dust(center: Vector2, vel: Vector2, tile: int) -> void:
	var f := _anim("fx.dust_cloud", center - Vector2(16, 16), tile)
	if f == null:
		f = _block(center, Color(_ramp_color(tile, 0.8), 0.5), 0.6)
		f.scale = 1.6
	f.vel = vel
	f.drag = 2.0
	_push(f)


func _anim(id: String, top_left: Vector2, tile: int) -> Fx:
	if art == null or not art.has(id):
		return null
	var f := Fx.new()
	f.art_id = id
	f.tex = _texture(id, tile)
	f.pos = top_left
	f.frames = art.frame_count(id)
	f.fps = maxf(1.0, art.fps(id))
	f.life = float(f.frames) / f.fps
	return f


func _block(center: Vector2, color: Color, life: float) -> Fx:
	var f := Fx.new()
	f.shape = 1
	f.pos = center
	f.color = color
	f.life = life
	return f


func _ring(center: Vector2, color: Color, radius: float, life: float) -> Fx:
	var f := Fx.new()
	f.shape = 2
	f.pos = center
	f.color = color
	f.radius = radius
	f.life = life
	return f


## 特效贴图；tile > 0 且能取到材质色阶时返回换色后的版本。
func _texture(id: String, tile: int) -> Texture2D:
	var base := art.texture(id)
	if tile <= 0 or registry == null or not (id in ["fx.dust_dissolve", "fx.debris", "fx.dust_cloud"]):
		return base
	var key := "%d|%s" % [tile, id]
	if _recolored.has(key):
		return _recolored[key]
	var ramp := _ramp(tile)
	var tex := base
	if ramp.size() >= 2:
		tex = recolor(base.get_image(), ramp)
	_recolored[key] = tex
	return tex


## 把 img 中的不透明颜色按亮度排名映射到 ramp（亮度升序）上的同一分位。只换色，不改透明度。
static func recolor(img: Image, ramp: PackedColorArray) -> Texture2D:
	var src := img.duplicate() as Image
	if src.is_compressed():
		src.decompress()
	src.convert(Image.FORMAT_RGBA8)
	var colors: Array[Color] = []
	var seen := {}
	for y in src.get_height():
		for x in src.get_width():
			var c := src.get_pixel(x, y)
			if c.a > 0.0 and not seen.has(c.to_html()):
				seen[c.to_html()] = true
				colors.append(c)
	colors.sort_custom(func(a: Color, b: Color) -> bool: return a.get_luminance() < b.get_luminance())
	var map := {}
	for i in colors.size():
		var q := 0.5 if colors.size() == 1 else float(i) / float(colors.size() - 1)
		var t := ramp[clampi(roundi(lerpf(0.15, 0.95, q) * (ramp.size() - 1)), 0, ramp.size() - 1)]
		map[colors[i].to_html()] = Color(t, colors[i].a)
	for y in src.get_height():
		for x in src.get_width():
			var c := src.get_pixel(x, y)
			if c.a > 0.0:
				src.set_pixel(x, y, map[c.to_html()])
	return ImageTexture.create_from_image(src)


## 方块的材质色阶：图集里出现的颜色，按亮度升序。取不到时为空。
func _ramp(tile: int) -> PackedColorArray:
	if _ramps.has(tile):
		return _ramps[tile]
	var out := PackedColorArray()
	var path := "%s/%s.png" % [TileSetFactory.GAME_DIR, registry.id_of(tile)]
	if not ResourceLoader.exists(path):
		path = "%s/%s.png" % [TileSetFactory.PLACEHOLDER_DIR, registry.id_of(tile)]
	if ResourceLoader.exists(path):
		var img := (load(path) as Texture2D).get_image()
		if img.is_compressed():
			img.decompress()
		var counts := {}
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if c.a > 0.5:
					counts[c.to_html(false)] = int(counts.get(c.to_html(false), 0)) + 1
		var cs: Array[Color] = []
		for h: String in counts:
			if int(counts[h]) >= 4:   # 去掉零星点缀色，只留主色阶
				cs.append(Color(h))
		cs.sort_custom(func(a: Color, b: Color) -> bool: return a.get_luminance() < b.get_luminance())
		out = PackedColorArray(cs)
	_ramps[tile] = out
	return out


func _ramp_color(tile: int, q: float) -> Color:
	if registry == null or tile <= 0:
		return DUST_COLOR
	var r := _ramp(tile)
	return DUST_COLOR if r.is_empty() else r[clampi(roundi(q * (r.size() - 1)), 0, r.size() - 1)]
