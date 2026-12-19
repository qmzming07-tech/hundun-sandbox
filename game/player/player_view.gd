class_name PlayerView
extends Node2D
## 主角的显示。position 由 main 设为插值后的可视位置（像素，碰撞盒左上角）。
## 接缝附近镜头能同时看到接缝两侧时，按 WorldShape.aliases_in_range 在另一侧画幽灵副本。
##
## 有正式素材（assets/game/char.player.<动画>.png）时按状态播放帧动画；没有时退回灰盒色块。
## 对齐：着地动画把帧的 anchor_px（脚底）对准碰撞盒底边中点；空中动画把 body_center_px 对准碰撞盒中心。
## 素材面朝右，朝左时水平翻转。

const ART_PREFIX := "char.player."
const GROUND_ANIMS := ["idle", "run", "cast", "lift"]
const RUN_SPEED := 0.5        # 格/秒，水平速度超过它算在跑
const FAST_FLY_SPEED := 45.0  # 格/秒，飞行速度超过它用高速飞行动画（普通飞行 30，加速 100）
# 灰盒色块只用调色板颜色：超凡金光 / 灵光 / 焦炭
const BODY_COLOR := Color("#ffe6a0")
const FLY_COLOR := Color("#8ce0c8")
const OUTLINE := Color("#1f1a18")
## 高速飞行的尾迹（接在身后、向左衰减）与进入高速时的一次性音爆
const TRAIL_ID := "fx.flight_trail"
const BOOM_ID := "fx.sonic_boom"
## 两次音爆至少相隔多少秒（来回切换高速时不连发）
const BOOM_MIN_GAP := 0.6
## 音爆放大倍数、播放速度（素材 20 FPS 约 0.3 秒，放慢到约 0.5 秒）、前几帧跟着主角走的时长
const BOOM_SCALE := 2.0
const BOOM_FPS := 12.0
const BOOM_FOLLOW := 0.1
## 尾迹：几段 16 像素素材首尾相接（约 64 像素），越往后越淡
const TRAIL_SEGMENTS := 4
const TRAIL_TINT := Color(1.1, 1.5, 1.4)   # 调制值大于 1：提亮并偏灵光青
## 跑步：素材里着地脚每帧后移约 9 像素。动画按跑速播放，让脚踩住地面不打滑
const RUN_STRIDE_PX := 9.0
const RUN_RATE_MIN := 0.5
const RUN_RATE_MAX := 2.5

## 进入高速飞行、音爆出现时发出（main 接到镜头冲击上）
signal boomed

var size_px := Vector2(20, 44)
var shape: WorldShape
## 镜头可见范围（像素），用于决定要不要画幽灵副本
var view_rect := Rect2()
var art: ArtManifest

## 由 main 每帧写入的状态（单位：格、格/秒）
var flying := false
var on_floor := false
var velocity := Vector2.ZERO
## 正在用力场托举地形
var holding := false

var anim := "idle"
var frame := 0
var facing := 1
var _anim_time := 0.0
var _one_shot := ""
## 当前动画的播放进度（按登记的 frame_hold、loop_range 等推进，见 ArtClip）
var _clip: ArtClip
## 音爆：触发时的世界位置（像素，身体中心）、朝向、已播放时间；_boom_age < 0 表示没有
var boom_pos := Vector2.ZERO
var boom_facing := 1
var _boom_age := -1.0
var _since_boom := 99.0


## 播放一次性动作（如 cast），播完回到按状态选的动画。
func play_once(name: String, face: int = 0) -> void:
	if face != 0:
		facing = signi(face)
	if not _has_anim(name):
		return
	_one_shot = name
	_set_anim(name)


func has_art() -> bool:
	return art != null and _has_anim("idle")


func _process(delta: float) -> void:
	_advance(delta)
	queue_redraw()


## 推进动画（可单测）。
func _advance(delta: float) -> void:
	if absf(velocity.x) > RUN_SPEED:
		facing = 1 if velocity.x > 0.0 else -1
	_anim_time += delta * anim_rate()
	if _clip != null:
		_clip.advance(delta, anim_rate())
	if _one_shot != "" and _finished():
		_one_shot = ""
	var was := anim
	_set_anim(_one_shot if _one_shot != "" else state_anim())
	_advance_boom(delta, was != "fly_fast" and anim == "fly_fast")
	if not has_art() or _clip == null:
		return
	frame = _clip.frame


## 动画播放倍率：跑步按水平速度播放（满速 14 格/秒约 2 倍），其余动画 1 倍。
func anim_rate() -> float:
	if anim != "run" or not has_art():
		return 1.0
	var fps := art.fps(ART_PREFIX + "run")
	if fps <= 0.0:
		return 1.0
	var px_per_sec := absf(velocity.x) * TileSetFactory.TILE_PX
	return clampf(px_per_sec / (RUN_STRIDE_PX * fps), RUN_RATE_MIN, RUN_RATE_MAX)


func _advance_boom(delta: float, entered_fast: bool) -> void:
	_since_boom += delta
	if _boom_age >= 0.0:
		_boom_age += delta
		# 前 BOOM_FOLLOW 秒跟着主角，之后留在原地让主角飞出去
		if _boom_age <= BOOM_FOLLOW:
			boom_pos = position + size_px * 0.5
		if art == null or _boom_age * BOOM_FPS >= art.frame_count(BOOM_ID):
			_boom_age = -1.0
	if entered_fast and _since_boom >= BOOM_MIN_GAP and art != null and art.has(BOOM_ID):
		boom_pos = position + size_px * 0.5
		boom_facing = facing
		_boom_age = 0.0
		_since_boom = 0.0
		boomed.emit()


func boom_active() -> bool:
	return _boom_age >= 0.0


## 按当前状态应播放的动画。
func state_anim() -> String:
	if flying:
		return "fly_fast" if velocity.length() > FAST_FLY_SPEED else "fly"
	if on_floor:
		if absf(velocity.x) > RUN_SPEED:
			return "run"
		return "lift" if holding and _has_anim("lift") else "idle"
	return "jump" if velocity.y < 0.0 else "fall"


func _set_anim(name: String) -> void:
	if name == anim:
		return
	anim = name
	_anim_time = 0.0
	frame = 0
	_clip = ArtClip.new(art, ART_PREFIX + name) if _has_anim(name) else null


func _finished() -> bool:
	var id := ART_PREFIX + anim
	if not has_art() or anim != _one_shot or _clip == null:
		return true
	return art.fps(id) <= 0.0 or _clip.finished()


func _has_anim(name: String) -> bool:
	return art != null and art.has(ART_PREFIX + name)


func _draw() -> void:
	if shape == null:
		return
	var w_px := float(shape.width_cells * TileSetFactory.TILE_PX)
	var x := position.x
	var offsets: Array[float] = [0.0]
	for alias in shape.aliases_in_range(x / TileSetFactory.TILE_PX,
			(view_rect.position.x - size_px.x - 32.0) / TileSetFactory.TILE_PX,
			(view_rect.end.x + 32.0) / TileSetFactory.TILE_PX):
		var off := alias * TileSetFactory.TILE_PX - x
		if absf(off) > 0.5 and absf(absf(off) - w_px) < 1.0:
			offsets.append(off)
	for off in offsets:
		if has_art():
			if anim == "fly_fast":
				_draw_trail(off)
			_draw_sprite(off)
		else:
			_draw_box(off)
	if boom_active():
		_draw_boom()


## 帧的左上角相对碰撞盒左上角的偏移（面朝右时）。
func frame_offset() -> Vector2:
	return frame_offset_of(anim)


func frame_offset_of(name: String) -> Vector2:
	var id := ART_PREFIX + name
	var fs := Vector2(art.frame_size(id))
	if name in GROUND_ANIMS:
		var a := art.vec2(id, "anchor_px", Vector2(fs.x * 0.5, fs.y))
		return Vector2(size_px.x * 0.5, size_px.y) - a
	var c := art.vec2(id, "body_center_px", fs * 0.5)
	return size_px * 0.5 - c


## 动画 name 的帧内点 key（如 hurt 的 hit_px、cast 的 hands_px）在世界中的位置（像素，按当前朝向翻转）。
## 没有素材或没有登记该点时返回 fallback。
func art_point(name: String, key: String, fallback: Vector2) -> Vector2:
	if not _has_anim(name):
		return fallback
	var id := ART_PREFIX + name
	var p := art.vec2(id, key, Vector2(-1, -1))
	if p.x < 0.0:
		return fallback
	var local := frame_offset_of(name) + p   # 相对碰撞盒左上角，面朝右
	if facing < 0:
		local.x = size_px.x - local.x
	return position + local


func _draw_sprite(off: float) -> void:
	var id := ART_PREFIX + anim
	var tex := art.texture(id)
	var src := art.frame_rect(id, frame)
	var o := frame_offset()
	var cx := off + size_px.x * 0.5
	# 以碰撞盒竖直中线为轴翻转
	draw_set_transform(Vector2(cx, 0), 0.0, Vector2(facing, 1))
	draw_texture_rect_region(tex, Rect2(Vector2(o.x - size_px.x * 0.5, o.y), src.size), src)
	draw_set_transform(Vector2.ZERO)


func _draw_trail(off: float) -> void:
	var tex := art.texture(TRAIL_ID)
	if tex == null:
		return
	var n := maxi(1, art.frame_count(TRAIL_ID))
	var src := art.frame_rect(TRAIL_ID, int(Time.get_ticks_msec() / 1000.0 * art.fps(TRAIL_ID)) % n)
	var c := Vector2(off, 0) + size_px * 0.5
	# 面朝右时尾迹右端接在身体中心偏后，几段向左接长、越来越淡；朝左翻转
	draw_set_transform(c, 0.0, Vector2(facing, 1))
	for k in TRAIL_SEGMENTS:
		var x := -2.0 - src.size.x * (k + 1)
		var a := 1.0 - float(k) / TRAIL_SEGMENTS
		draw_texture_rect_region(tex, Rect2(Vector2(x, -src.size.y * 0.5), src.size), src, Color(TRAIL_TINT, a))
	draw_set_transform(Vector2.ZERO)


func _draw_boom() -> void:
	var tex := art.texture(BOOM_ID)
	if tex == null:
		return
	var n := art.frame_count(BOOM_ID)
	var src := art.frame_rect(BOOM_ID, mini(n - 1, int(_boom_age * BOOM_FPS)))
	# 音爆先跟主角一小段再留在原地；素材向右突破、开口朝左，向左飞时翻转；放大 BOOM_SCALE 倍
	draw_set_transform(boom_pos - position, 0.0, Vector2(boom_facing, 1) * BOOM_SCALE)
	draw_texture_rect_region(tex, Rect2(-src.size * 0.5, src.size), src)
	draw_set_transform(Vector2.ZERO)


func _draw_box(off: float) -> void:
	var r := Rect2(Vector2(off, 0), size_px)
	draw_rect(r, FLY_COLOR if flying else BODY_COLOR)
	draw_rect(r, OUTLINE, false, 2.0)
	# 朝向无关的“眼睛”，方便看出色块在动
	draw_rect(Rect2(Vector2(off + size_px.x * 0.55, 8), Vector2(5, 5)), OUTLINE)
