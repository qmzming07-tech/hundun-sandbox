class_name FxLayer
extends Node2D
## 化尘、冲击波、碎石、尘雾、位格不足等一次性特效。所有特效在一个节点里统一推进、统一绘制（一次 _draw），
## 数量有上限，超过时新特效直接丢弃，不会拖慢帧率。
##
## 有正式素材（assets/game/fx.*.png）时播帧动画；没有时退回程序画法（色块、圆环），保证阶段 2 不依赖美术进度。
## 化尘、碎石、尘雾按“材质色阶”换色：取方块图集里的颜色按亮度排序，替换特效原本的灰褐色阶（asset-plan P5 的运行时版本）。
## 坐标一律为像素（可视坐标，不取模）。

const MAX_FX := 1600
## 背景墙上的焦痕贴花最多保留多少个（只在本次运行中保留，不进存档）
const MAX_DECALS := 96
const SCORCH_ID := "fx.scorch"
## 焦痕余温（第三批 J 组）：命中时选编号 i，第 i 行 4 帧按 3 fps 播一次（约 1.33 秒），之后换成 fx.scorch 第 i 格
const SCORCH_GLOW_ID := "fx.scorch_glow"
const CHARGE_ID := "fx.charge"
const GUARD_ID := "fx.rank_guard"
## 三层防御（第三批 A 组定稿）：护体受击、护体破碎、护体重构（持续段循环 0–5，结束单播 6–7）、
## 体魄受伤、重伤扬尘、命中火花。位格挡下用 fx.rank_guard（第三批金色竖纹，64×64，16 fps，身体中心对齐）。
## 定稿素材按原尺寸、原帧率整数像素绘制，不再放大放慢（第二批旧青色罩的临时处理已去掉）。
const GUARD_HIT_ID := "fx.guard_hit"
const GUARD_BREAK_ID := "fx.guard_break"
const GUARD_REBUILD_ID := "fx.guard_rebuild"
const BODY_HIT_ID := "fx.body_hit"
const HEAVY_WOUND_ID := "fx.heavy_wound"
const HIT_SPARK_ID := "fx.hit_spark"
## 位格挡下至少显示多久（阶段 3 试玩反馈：太快注意不到）。素材按原帧率播完后停在末帧补足时长
const GUARD_MIN_LIFE := 0.8
const GRAVITY_PX := 900.0
const TILE := 16.0
## 程序画法用的调色板颜色：灰白尘、封纹紫、灵光
const DUST_COLOR := Color("#a8978a")
const NULL_COLOR := Color("#c49be0")
const WAVE_COLOR := Color("#e8ddcc")
const CHARGE_COLOR := Color("#8ce0c8")
## 地火：超出距离等“出手失败”的提示
const DENY_COLOR := Color("#b83a1e")
## 余烬：轻微上浮（负重力），颜色提亮（调制值大于 1 会把熔光推向黄白）
const EMBER_LIFT := -60.0
const EMBER_GLOW := Color(1.5, 1.35, 1.0)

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
	var loop := false
	var flip := false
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

## 护体重构：跟随角色身体中心（main 每帧写 rebuild_center）。null 表示没有在重构
var rebuild_center := Vector2.ZERO
var _rebuild: ArtClip
var _rebuild_flip := false

var _fx: Array[Fx] = []
## 焦痕贴花：[左上角像素, 第几种, 已过秒数, 所在格]，画在背景墙与前景之间（见 _decal_node）
var _decals: Array = []
var _decal_node: Node2D
var _ramps: Dictionary = {}      # 方块序号 -> PackedColorArray（亮度升序）
var _recolored: Dictionary = {}  # "序号|素材 id" -> Texture2D
var _rng := RandomNumberGenerator.new()
var _time := 0.0


func _ready() -> void:
	_rng.seed = 20261218
	# 焦痕要盖在背景墙上、被前景方块挡住：背景墙层 z_index 为 -2（ChunkView），这里用 -1
	_decal_node = Node2D.new()
	_decal_node.z_index = -1
	_decal_node.draw.connect(_draw_decals)
	add_child(_decal_node)


func count() -> int:
	return _fx.size()


func clear() -> void:
	_fx.clear()
	_decals.clear()
	queue_redraw()
	if _decal_node != null:
		_decal_node.queue_redraw()


func decal_count() -> int:
	return _decals.size()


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
	if heavy and _rng.randf() < 0.08:
		# 余烬往上飘、比碎石亮，和往下掉的橙褐碎石分开
		_ember(center, Vector2(away.x * _rng.randf_range(20.0, 60.0), -_rng.randf_range(40.0, 110.0)))


## 位格不足：我方作用打在高位格上被挡下（出手方照样消耗灵机）。附近已经有一个同类特效时不重复放。
func resisted(cell: Vector2i, _tile: int) -> void:
	var c := (Vector2(cell) + Vector2.ONE * 0.5) * TILE
	for f in _fx:
		if f.art_id == "fx.rank_null" or (f.shape == 2 and f.color == NULL_COLOR):
			if _center_of(f).distance_squared_to(c) < 48.0 * 48.0:
				return
	var a := _anim_centered("fx.rank_null", c)
	if a == null:
		a = _ring(c, NULL_COLOR, 14.0, 0.35)
	_push(a)


## 位格挡下：攻击打在角色身上，被其位格挡下（防守方不消耗灵机）。center 为身体中心（像素），
## from_x 为来袭方的 x：素材按右侧来袭画，从左边来时水平翻转。金纹同屏只留一处（新的替换旧的）。
func guarded(center: Vector2, from_x: float) -> void:
	var a := _anim_anchored(GUARD_ID, center, from_x < center.x)
	if a == null:
		_push(_ring(center, CHARGE_COLOR, 22.0, 0.4))
		return
	_fx = _fx.filter(func(f: Fx) -> bool: return f.art_id != GUARD_ID)
	a.life = maxf(a.life, GUARD_MIN_LIFE)
	_push(a)


## 护体吸收了这一下（护体有实际损失、没有破碎）。
func guard_hit(center: Vector2, from_x: float) -> void:
	var a := _anim_anchored(GUARD_HIT_ID, center, from_x < center.x)
	_push(a if a != null else _ring(center, Color("#9cc6d9"), 18.0, 0.3))


## 护体在这一下被打破：播破碎，然后进入重构循环，直到 rebuild_done()。
func guard_break(center: Vector2, from_x: float) -> void:
	var a := _anim_anchored(GUARD_BREAK_ID, center, from_x < center.x)
	_push(a if a != null else _ring(center, Color("#9cc6d9"), 30.0, 0.45))
	rebuild_center = center
	_rebuild_flip = from_x < center.x
	_rebuild = ArtClip.new(art, GUARD_REBUILD_ID) if art != null and art.has(GUARD_REBUILD_ID) else null


## 护体重构完成（Vitals 不再 rebuilding）：转入收尾 6–7 后消失。
func rebuild_done() -> void:
	if _rebuild != null:
		_rebuild.release()


func rebuilding_fx() -> bool:
	return _rebuild != null and not _rebuild.finished()


## 体魄受伤（伤害穿过护体到达本体）：对准角色受击点 hit_px（世界像素）。
func body_hit(at: Vector2, from_x: float) -> void:
	var a := _anim_anchored(BODY_HIT_ID, at, from_x < at.x)
	_push(a if a != null else _ring(at, DENY_COLOR, 12.0, 0.25))


## 重伤：扬尘固定在受击时的地面脚底点（世界像素），向远离来袭方的一侧擦出。素材按“向左擦出”画。
func heavy_wound(foot: Vector2, from_x: float) -> void:
	var a := _anim_anchored(HEAVY_WOUND_ID, foot, from_x < foot.x)
	if a != null:
		_push(a)


## 命中火花：我方出手打中敌方的接触点。
func hit_spark(at: Vector2, from_x: float) -> void:
	var a := _anim_anchored(HIT_SPARK_ID, at, from_x > at.x)
	if a != null:
		_push(a)


## 背景墙上留一块焦痕（全力一击化尘后、该格还有背景墙时由 PowerController 调用）。cell 为格坐标。
## 同一编号先播余温行（fx.scorch_glow 第 i 行），播完留下静态焦痕（fx.scorch 第 i 格），两者轮廓一致。
func scorch(cell: Vector2i) -> void:
	if art == null or not art.has(SCORCH_ID):
		return
	var fs := Vector2(art.frame_size(SCORCH_ID))
	var tl := (Vector2(cell) + Vector2.ONE * 0.5) * TILE - fs * 0.5
	for d: Array in _decals:
		if (d[0] as Vector2).distance_squared_to(tl) < fs.x * fs.x * 0.36:
			return   # 附近已有焦痕，避免叠成一片
	_decals.append([tl, _rng.randi_range(0, art.frame_count(SCORCH_ID) - 1), 0.0, cell])
	if _decals.size() > MAX_DECALS:
		_decals.pop_front()
	if _decal_node != null:
		_decal_node.queue_redraw()


## 背景墙没了（被破坏）：这一格上的焦痕一并去掉，不悬在空中。
func forget_scorch(cell: Vector2i) -> void:
	var n := _decals.size()
	_decals = _decals.filter(func(d: Array) -> bool: return d[3] != cell)
	if _decals.size() != n and _decal_node != null:
		_decal_node.queue_redraw()


## 余温还要播多久（秒）。
func glow_seconds() -> float:
	if art == null or not art.has(SCORCH_GLOW_ID):
		return 0.0
	return float(art.frames_per_row(SCORCH_GLOW_ID)) / maxf(1.0, art.fps(SCORCH_GLOW_ID))


## 第 k 块焦痕此刻该画哪张图哪一帧：[素材 id, 帧号]（测试用）。
func decal_frame(k: int) -> Array:
	var d: Array = _decals[k]
	var i := int(d[1])
	var age := float(d[2])
	if age < glow_seconds():
		return [SCORCH_GLOW_ID, art.row_frame(SCORCH_GLOW_ID, i, floori(age * art.fps(SCORCH_GLOW_ID)))]
	return [SCORCH_ID, i]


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
	var glowing := false
	var g := glow_seconds()
	for d: Array in _decals:
		if float(d[2]) < g:
			d[2] = float(d[2]) + delta
			glowing = true
	if glowing and _decal_node != null:
		_decal_node.queue_redraw()
	if _rebuild != null:
		_rebuild.advance(delta)
		if _rebuild.finished():
			_rebuild = null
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
				var i := f.fixed_frame
				if i < 0:
					i = int(f.age * f.fps) % f.frames if f.loop else mini(int(f.age * f.fps), f.frames - 1)
				var src := art.frame_rect(f.art_id, i)
				var size := src.size * f.scale
				if f.flip:
					draw_set_transform(Vector2(f.pos.x * 2.0 + size.x, 0.0), 0.0, Vector2(-1, 1))
				draw_texture_rect_region(f.tex, Rect2(f.pos, size), src, f.color)
				if f.flip:
					draw_set_transform(Vector2.ZERO)
			1:
				var k := 1.0 - f.age / f.life
				var s := TILE * f.scale * k
				draw_rect(Rect2(f.pos - Vector2.ONE * s * 0.5, Vector2.ONE * s), f.color)
			2:
				var k := f.age / f.life
				draw_arc(f.pos, f.radius * (0.3 + k), 0.0, TAU, 48, Color(f.color, 1.0 - k), 3.0 * (1.0 - k) + 1.0)
	if _rebuild != null:
		var src := art.frame_rect(GUARD_REBUILD_ID, _rebuild.frame)
		var a := art.vec2(GUARD_REBUILD_ID, "anchor_px", src.size * 0.5)
		var tl := (rebuild_center - a).round()
		if _rebuild_flip:
			draw_set_transform(Vector2(tl.x * 2.0 + src.size.x, 0.0), 0.0, Vector2(-1, 1))
		draw_texture_rect_region(art.texture(GUARD_REBUILD_ID), Rect2(tl, src.size), src)
		if _rebuild_flip:
			draw_set_transform(Vector2.ZERO)
	if charge_progress >= 0.0:
		var k := clampf(charge_progress, 0.0, 1.0)
		var r := lerpf(charge_radius_px, TILE * 0.8, k)
		draw_arc(charge_center, r, 0.0, TAU, 64, Color(CHARGE_COLOR, 0.35 + 0.5 * k), 1.5 + 2.0 * k)
		if art != null and art.has(CHARGE_ID):
			# 蓄力的帧按进度取，保证蓄力结束时最后一帧（凝光）一定出现
			var i := charge_frame(k, art.frame_count(CHARGE_ID))
			var src := art.frame_rect(CHARGE_ID, i)
			draw_texture_rect_region(art.texture(CHARGE_ID), Rect2(charge_center - src.size * 0.5, src.size), src)
		else:
			draw_arc(charge_center, TILE * (0.5 + 0.5 * sin(_time * 30.0)), 0.0, TAU, 24, Color(CHARGE_COLOR, k), 2.0)


static func charge_frame(progress: float, frames: int) -> int:
	return mini(frames - 1, floori(clampf(progress, 0.0, 1.0) * frames))


func _draw_decals() -> void:
	if _decals.is_empty():
		return
	for k in _decals.size():
		var f := decal_frame(k)
		var id := str(f[0])
		var src := art.frame_rect(id, int(f[1]))
		_decal_node.draw_texture_rect_region(art.texture(id), Rect2(_decals[k][0], src.size), src)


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


func _ember(center: Vector2, vel: Vector2) -> void:
	var f := _anim("fx.ember", center - Vector2(2, 2), 0)
	if f == null:
		return
	f.loop = true
	f.vel = vel
	f.gravity = EMBER_LIFT
	f.drag = 0.6
	f.color = EMBER_GLOW
	f.life = _rng.randf_range(0.9, 1.8)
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


## 按登记的 anchor_px 对准 at 放置（没有 anchor_px 时用帧中心），整数像素对齐；flip 时以锚点为轴镜像。
func _anim_anchored(id: String, at: Vector2, flip: bool) -> Fx:
	if art == null or not art.has(id):
		return null
	var fs := Vector2(art.frame_size(id))
	var a := art.vec2(id, "anchor_px", fs * 0.5)
	if flip:
		a.x = fs.x - a.x
	var f := _anim(id, (at - a).round(), 0)
	f.flip = flip
	return f


## 以中心点放置的帧动画（按登记的帧尺寸取半帧偏移）。
func _anim_centered(id: String, center: Vector2) -> Fx:
	if art == null or not art.has(id):
		return null
	return _anim(id, center - Vector2(art.frame_size(id)) * 0.5, 0)


func _center_of(f: Fx) -> Vector2:
	if f.shape != 0:
		return f.pos
	return f.pos + Vector2(art.frame_size(f.art_id)) * f.scale * 0.5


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


## 方块的材质色阶，供别的特效换色。
func ramp_of(tile: int) -> PackedColorArray:
	return _ramp(tile)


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
