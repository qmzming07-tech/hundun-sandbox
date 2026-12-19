class_name ArtClip
extends RefCounted
## 一段登记动画的播放进度（表现层，与具体节点无关，可单测）。按 art/manifest.json 的参数推进：
## - fps 与 frame_hold：第 i 帧持续 frame_hold[i] / fps 秒；
## - loop：整条循环；loop_range：先播到区间起点，再在区间内循环，直到 release()；
## - release() 后播 finish_range 或 release_range（都没有就播区间之后的余帧），播完停在末帧；
## - 不循环的动画播完停在末帧（hold_last 只是把这一点写明，供状态机判断“可保持”）；
## - advance() 返回本次推进经过的 event_frame（如出掌帧、发射帧），供表现层同步特效。
## 不读也不改玩法状态：何时 release、何时打断由调用方按模拟结果决定。

enum Phase { INTRO, LOOP, FINISH, DONE }

var art: ArtManifest
var id := ""
var frame := 0
var phase := Phase.INTRO
var _t := 0.0          # 当前帧已停留的时间（秒）
var _released := false
var _loop := Vector2i(-1, -1)
var _finish := Vector2i(-1, -1)
var _events := PackedInt32Array()


func _init(manifest: ArtManifest, clip_id: String) -> void:
	art = manifest
	id = clip_id
	_loop = art.range_of(id, "loop_range")
	_finish = art.range_of(id, "finish_range")
	if _finish.x < 0:
		_finish = art.range_of(id, "release_range")
	if _finish.x < 0 and _loop.x >= 0 and _loop.y + 1 < count():
		_finish = Vector2i(_loop.y + 1, count() - 1)
	_events = art.event_frames(id)
	phase = Phase.LOOP if _loop.x == 0 else Phase.INTRO


func count() -> int:
	return maxi(1, art.frame_count(id))


func frame_seconds(i: int) -> float:
	var fps := art.fps(id)
	return INF if fps <= 0.0 else float(art.hold(id, i)) / fps


## 松手 / 收尾：从循环段转入收尾段（没有循环段时无效）。
func release() -> void:
	if _released or _loop.x < 0:
		return
	_released = true
	if phase == Phase.LOOP or phase == Phase.INTRO:
		if _finish.x >= 0:
			phase = Phase.FINISH
			frame = _finish.x
			_t = 0.0
		else:
			phase = Phase.DONE


func finished() -> bool:
	return phase == Phase.DONE


## 推进 dt 秒（rate 为播放倍率，如跑步按速度）。返回经过的事件帧号。
func advance(dt: float, rate: float = 1.0) -> PackedInt32Array:
	var hit := PackedInt32Array()
	if phase == Phase.DONE:
		return hit
	_t += dt * rate
	var guard := 0
	while _t >= frame_seconds(frame) and phase != Phase.DONE and guard < 256:
		guard += 1
		_t -= frame_seconds(frame)
		var nxt := _next(frame)
		if nxt < 0:
			phase = Phase.DONE
			_t = 0.0
			break
		frame = nxt
		if _events.has(frame):
			hit.append(frame)
	return hit


func _next(i: int) -> int:
	var n := count()
	match phase:
		Phase.INTRO:
			if _loop.x >= 0 and i + 1 >= _loop.x:
				phase = Phase.LOOP
				return _loop.x
			if i + 1 < n:
				return i + 1
			return 0 if art.loops(id) else -1
		Phase.LOOP:
			return _loop.x if i + 1 > _loop.y else i + 1
		Phase.FINISH:
			return i + 1 if i + 1 <= _finish.y else -1
	return -1
