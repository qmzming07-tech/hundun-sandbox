class_name PlayerView
extends Node2D
## 主角的显示。position 由 main 设为插值后的可视位置（像素，碰撞盒左上角）。
## 接缝附近镜头能同时看到接缝两侧时，按 WorldShape.aliases_in_range 在另一侧画幽灵副本。
##
## 有正式素材（assets/game/char.player.<动画>.png）时按状态播放帧动画；没有时退回灰盒色块。
## 对齐：登记 anchor_px 在帧底（地面动作）的把脚底对准碰撞盒底边中点；其余（空中动作）水平按 body_center_px、
## 竖直让帧底对准碰撞盒底边，地面与空中动作切换时身体不上下跳。
## 素材面朝右，朝左时水平翻转。
##
## 第三批 B 组（红绫第四稿，18 组 89 帧）状态机，只读 main 写入的模拟结果，不改玩法状态：
## - 一次性动作按优先级抢占：重伤 > 受伤 > 格挡 > 出掌 > 入定 > 落地 / 转身；低优先级的请求在高优先级播放中被忽略。
## - 落地、转身是过渡，不锁操作：移动起来立即打断落地；转身只在地面朝向翻转时播，约 0.12 秒。
## - 起跳停在末帧直到转为下落；凝聚持续时循环 0–3，松手（活动结束）后播 4–5；修炼先入定再打坐循环。
## - 走 / 跑按水平速度放慢或加快播放，让着地脚每帧位移等于实际移动距离（不滑步）。
## 第三批 D 组挂在主角身上的特效（凝聚、凝聚失败、炼化、常速气痕、高速完整尾迹、降档断流）也在这里画，
## 挂点为登记的 attach_px（56×56 主角帧内坐标），随朝向镜像。

## 衣装 → 素材前缀。两套衣装动作名、帧数、挂点逐项相同，只换贴图
const OUTFIT_PREFIX := {"hongling": "char.player.", "yuebai": "char.player_yuebai."}
const RUN_SPEED := 0.5        # 格/秒，水平速度超过它算在移动
const WALK_MAX := 3.0         # 格/秒，低于它（起步、减速）用走路动作，以上用跑
const FAST_FLY_SPEED := 45.0  # 格/秒，没有飞行档位信息时按速度区分高速（普通飞行 30，加速 100）
# 灰盒色块只用调色板颜色：超凡金光 / 灵光 / 焦炭
const BODY_COLOR := Color("#ffe6a0")
const FLY_COLOR := Color("#8ce0c8")
const OUTLINE := Color("#1f1a18")
## 高速完整尾迹（J 组定稿，取代旧的四段拼接）、常速气痕、降档断流、进入高速时的一次性音爆
const TRAIL_ID := "fx.flight_trail_full"
const CRUISE_ID := "fx.cruise_trail"
const BOOST_FAIL_ID := "fx.boost_fail"
const BOOM_ID := "fx.sonic_boom"
## 两次音爆至少相隔多少秒（来回切换高速时不连发）
const BOOM_MIN_GAP := 0.6
## 音爆放大倍数、播放速度（素材 20 FPS 约 0.3 秒，放慢到约 0.5 秒）、前几帧跟着主角走的时长
const BOOM_SCALE := 2.0
const BOOM_FPS := 12.0
const BOOM_FOLLOW := 0.1
## 步幅：跑步（tools/gen_player_run.py 画的大步跑）着地脚每帧后移 8 像素，走路（第三批实测）4 像素。
## 按实际速度调播放倍率，让脚踩住地面；满速 14 格/秒时跑步正好 1 倍（28 帧/秒，每秒约 4.7 步）
const RUN_STRIDE_PX := 8.0
const WALK_STRIDE_PX := 4.0
const RUN_RATE_MIN := 0.25
const RUN_RATE_MAX := 3.5
## 一次性动作的优先级（数值越大越优先）
const PRIORITY := {"hurt_heavy": 6, "hurt": 5, "guard": 4, "cast": 3, "meditate_in": 2, "land": 1, "turn": 1}
## 被移动打断的过渡动作
const MOVE_CANCELS := ["land", "meditate_in"]

## 进入高速飞行、音爆出现时发出（main 接到镜头冲击上）
signal boomed
## 动作到达事件帧（如出掌第 3 帧）：anim 为动作名，at 为该动作的挂点（掌心等）世界像素位置
signal anim_event(anim: String, at: Vector2)

var size_px := Vector2(20, 44)
var shape: WorldShape
## 镜头可见范围（像素），用于决定要不要画幽灵副本
var view_rect := Rect2()
var art: ArtManifest
## 当前衣装（OUTFIT_PREFIX 的键）；不认识的按红绫显示
var outfit := "hongling"

## 由 main 每帧写入的状态（单位：格、格/秒）
var flying := false
var on_floor := false
var velocity := Vector2.ZERO
## 正在用力场托举地形
var holding := false
## 当前修行活动："absorb" / "refine" / "convert" / "condense" / ""
var activity := ""
## 飞行档位：-1 未知（按速度判断），0 常速，1 高速（由 main 从 Actor.flight_mode 写入）
var boosting := -1

var anim := "idle"
var frame := 0
var facing := 1
var _anim_time := 0.0
var _one_shot := ""
## 当前动画的播放进度（按登记的 frame_hold、loop_range 等推进，见 ArtClip）
var _clip: ArtClip
var _was_on_floor := true
var _prev_activity := ""
## 音爆：触发时的世界位置（像素，身体中心）、朝向、已播放时间；_boom_age < 0 表示没有
var boom_pos := Vector2.ZERO
var boom_facing := 1
var _boom_age := -1.0
var _since_boom := 99.0
## 挂在主角身上的特效：[{id, clip, point, front}]，point 为主角帧内挂点
var _attached: Array[Dictionary] = []
var _trail_clip: ArtClip
var _cruise_clip: ArtClip


## 播放一次性动作（如 cast），播完回到按状态选的动画。优先级低于正在播放的一次性动作时忽略。
func play_once(name: String, face: int = 0) -> void:
	if face != 0:
		facing = signi(face)
	if not _has_anim(name):
		return
	if _one_shot != "" and int(PRIORITY.get(name, 0)) < int(PRIORITY.get(_one_shot, 0)):
		return
	_one_shot = name
	_force_anim(name)


func _prefix() -> String:
	return OUTFIT_PREFIX.get(outfit, OUTFIT_PREFIX["hongling"])


func has_art() -> bool:
	return art != null and _has_anim("idle")


func _process(delta: float) -> void:
	_advance(delta)
	queue_redraw()


func _fast() -> bool:
	if boosting >= 0:
		return boosting == 1
	return velocity.length() > FAST_FLY_SPEED


## 推进动画（可单测）。
func _advance(delta: float) -> void:
	var was_facing := facing
	if absf(velocity.x) > RUN_SPEED:
		facing = 1 if velocity.x > 0.0 else -1
	var landed := on_floor and not _was_on_floor and not flying
	_was_on_floor = on_floor
	var moving := absf(velocity.x) > RUN_SPEED
	# 过渡：落地（移动立即打断）、地面转身、入定
	if _one_shot in MOVE_CANCELS and moving:
		_one_shot = ""
	if landed and not moving:
		play_once("land")
	elif on_floor and not flying and facing != was_facing and _one_shot == "":
		play_once("turn")
	if activity == "convert" and _prev_activity != "convert" and on_floor:
		play_once("meditate_in")
	# 凝聚松手：转入 release 段并作为一次性动作播完
	if anim == "condense" and activity != "condense" and _clip != null and _one_shot != "condense":
		_clip.release()
		_one_shot = "condense"
	_prev_activity = activity
	_anim_time += delta * anim_rate()
	if _clip != null:
		var hit := _clip.advance(delta, anim_rate())
		for i in hit:
			anim_event.emit(anim, art_point(anim, "hands_px", position + size_px * 0.5))
	if _one_shot != "" and _finished():
		_one_shot = ""
	var was := anim
	_set_anim(_one_shot if _one_shot != "" else state_anim())
	_advance_boom(delta, was != "fly_fast" and anim == "fly_fast")
	_advance_attached(delta)
	if not has_art() or _clip == null:
		return
	frame = _clip.frame


## 动画播放倍率：走、跑按水平速度播放（让着地脚的每帧位移等于实际移动），其余动画 1 倍。
func anim_rate() -> float:
	if not has_art() or not (anim == "run" or anim == "walk"):
		return 1.0
	var fps := art.fps(_prefix() + anim)
	if fps <= 0.0:
		return 1.0
	var stride := RUN_STRIDE_PX if anim == "run" else WALK_STRIDE_PX
	var px_per_sec := absf(velocity.x) * TileSetFactory.TILE_PX
	return clampf(px_per_sec / (stride * fps), RUN_RATE_MIN, RUN_RATE_MAX)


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


## 按当前状态应播放的动画（不含一次性动作）。
func state_anim() -> String:
	if flying:
		return "fly_fast" if _fast() else "fly"
	if on_floor:
		if activity == "condense" and _has_anim("condense"):
			return "condense"
		if (activity == "absorb" or activity == "refine") and _has_anim("absorb"):
			return "absorb"
		if activity == "convert" and _has_anim("meditate"):
			return "meditate"
		if absf(velocity.x) > RUN_SPEED:
			if absf(velocity.x) < WALK_MAX and _has_anim("walk"):
				return "walk"
			return "run"
		return "lift" if holding and _has_anim("lift") else "idle"
	return "jump" if velocity.y < 0.0 else "fall"


func _set_anim(name: String) -> void:
	if name == anim:
		return
	_force_anim(name)


func _force_anim(name: String) -> void:
	anim = name
	_anim_time = 0.0
	frame = 0
	_clip = ArtClip.new(art, _prefix() + name) if _has_anim(name) else null


func _finished() -> bool:
	var id := _prefix() + anim
	if not has_art() or anim != _one_shot or _clip == null:
		return true
	return art.fps(id) <= 0.0 or _clip.finished()


func _has_anim(name: String) -> bool:
	return art != null and art.has(_prefix() + name)


# ---- 挂在主角身上的特效（D 组） ----

## 挂一个特效：point 为主角帧内挂点（默认取特效登记的 attach_px）；front 为画在人物前面。返回其播放进度。
func attach_fx(id: String, front: bool = true, point := Vector2(-1, -1)) -> ArtClip:
	if art == null or not art.has(id):
		return null
	var p := point if point.x >= 0.0 else art.vec2(id, "attach_px", Vector2(28, 28))
	var clip := ArtClip.new(art, id)
	_attached.append({"id": id, "clip": clip, "point": p, "front": front})
	return clip


func attached_ids() -> Array:
	return _attached.map(func(d: Dictionary) -> String: return str(d["id"]))


## 松开某个挂着的分段循环特效（凝聚：转入完成段）。
func release_fx(id: String) -> void:
	for d in _attached:
		if d["id"] == id:
			(d["clip"] as ArtClip).release()


## 立即去掉某个挂着的特效（凝聚中途松手：换成失败散开）。
func drop_fx(id: String) -> void:
	_attached = _attached.filter(func(d: Dictionary) -> bool: return d["id"] != id)


func _advance_attached(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for d in _attached:
		var c: ArtClip = d["clip"]
		c.advance(delta)
		if not c.finished():
			keep.append(d)
	_attached = keep
	# 常速气痕与高速完整尾迹按飞行档位持续循环（高速时不叠常速气痕）
	if anim == "fly":
		if _cruise_clip == null:
			_cruise_clip = ArtClip.new(art, CRUISE_ID) if art != null and art.has(CRUISE_ID) else null
		if _cruise_clip != null:
			_cruise_clip.advance(delta)
	else:
		_cruise_clip = null
	if anim == "fly_fast":
		if _trail_clip == null:
			_trail_clip = ArtClip.new(art, TRAIL_ID) if art != null and art.has(TRAIL_ID) else null
		if _trail_clip != null:
			_trail_clip.advance(delta)
	else:
		_trail_clip = null


# ---- 绘制 ----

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
			if _trail_clip != null:
				_draw_fx_at(off, TRAIL_ID, _trail_clip.frame, art.vec2(TRAIL_ID, "attach_px", Vector2(12, 28)))
			if _cruise_clip != null:
				_draw_fx_at(off, CRUISE_ID, _cruise_clip.frame, art.vec2(CRUISE_ID, "attach_px", Vector2(3, 28)))
			for d in _attached:
				if not d["front"]:
					_draw_fx_at(off, str(d["id"]), (d["clip"] as ArtClip).frame, d["point"])
			_draw_sprite(off)
			for d in _attached:
				if d["front"]:
					_draw_fx_at(off, str(d["id"]), (d["clip"] as ArtClip).frame, d["point"])
		else:
			_draw_box(off)
	if boom_active():
		_draw_boom()


## 该动作是否按地面对齐：登记的 anchor_px 在帧底（第三批的 jump / fall / fly 把锚点登记在身体中心）。
func is_ground_anim(name: String) -> bool:
	var id := _prefix() + name
	var fs := Vector2(art.frame_size(id))
	return art.vec2(id, "anchor_px", Vector2(fs.x * 0.5, fs.y)).y >= fs.y


## 帧的左上角相对碰撞盒左上角的偏移（面朝右时）。
func frame_offset() -> Vector2:
	return frame_offset_of(anim)


func frame_offset_of(name: String) -> Vector2:
	var id := _prefix() + name
	var fs := Vector2(art.frame_size(id))
	if is_ground_anim(name):
		var a := art.vec2(id, "anchor_px", Vector2(fs.x * 0.5, fs.y))
		return Vector2(size_px.x * 0.5, size_px.y) - a
	# 空中动作：水平按身体中心，竖直仍让帧底对准碰撞盒底边。第三批所有动作的身体中心都在 (28,28)，
	# 这样起跳、下落、落地之间身体不跳动；若按碰撞盒中心对齐，落地瞬间会上下错开 6 像素（帧 56 高、碰撞盒 44 高）。
	var c := art.vec2(id, "body_center_px", fs * 0.5)
	return Vector2(size_px.x * 0.5 - c.x, size_px.y - fs.y)


## 动画 name 的帧内点 key（如 hurt 的 hit_px、cast 的 hands_px）在世界中的位置（像素，按当前朝向翻转）。
## 没有素材或没有登记该点时返回 fallback。
func art_point(name: String, key: String, fallback: Vector2) -> Vector2:
	if not _has_anim(name):
		return fallback
	var p := art.vec2(_prefix() + name, key, Vector2(-1, -1))
	if p.x < 0.0:
		return fallback
	return frame_point(name, p)


## 主角帧内坐标 p（面朝右画法）在动作 name 下的世界位置（像素）。
func frame_point(name: String, p: Vector2) -> Vector2:
	var local := frame_offset_of(name) + p   # 相对碰撞盒左上角，面朝右
	if facing < 0:
		local.x = size_px.x - local.x
	return position + local


func _draw_sprite(off: float) -> void:
	var id := _prefix() + anim
	var tex := art.texture(id)
	var src := art.frame_rect(id, frame)
	var o := frame_offset()
	var cx := off + size_px.x * 0.5
	# 以碰撞盒竖直中线为轴翻转
	draw_set_transform(Vector2(cx, 0), 0.0, Vector2(facing, 1))
	draw_texture_rect_region(tex, Rect2(Vector2(o.x - size_px.x * 0.5, o.y).round(), src.size), src)
	draw_set_transform(Vector2.ZERO)


## 把特效 id 的第 i 帧画在主角帧内挂点 point 上（特效锚点对准挂点），随朝向镜像。
func _draw_fx_at(off: float, id: String, i: int, point: Vector2) -> void:
	var tex := art.texture(id)
	if tex == null:
		return
	var src := art.frame_rect(id, i)
	var a := art.vec2(id, "anchor_px", src.size * 0.5)
	var o := frame_offset_of(anim) + point - a   # 面朝右时特效左上角相对碰撞盒左上角
	var cx := off + size_px.x * 0.5
	draw_set_transform(Vector2(cx, 0), 0.0, Vector2(facing, 1))
	draw_texture_rect_region(tex, Rect2(Vector2(o.x - size_px.x * 0.5, o.y).round(), src.size), src)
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
