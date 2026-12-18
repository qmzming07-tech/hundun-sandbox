class_name CameraFeel
extends RefCounted
## 打击感三件套的状态机：顿帧（hitstop）、震屏（trauma 模型）、镜头拉远（出手时的推拉 + 高速飞行时的远景）。
## 只算数，不碰节点；main 每帧调用 update()，再把 offset / zoom_mul / frozen() 用到镜头与物理上。

## 震屏：位移 = trauma² × 最大幅度，trauma 每秒线性衰减
const SHAKE_MAX_PX := 10.0
const SHAKE_DECAY := 1.6
const SHAKE_FREQ := 26.0
## 镜头随速度拉远：飞行速度达到 SPEED_FULL 时缩放乘以 SPEED_ZOOM
const SPEED_ZOOM := 0.78
const SPEED_START := 35.0
const SPEED_FULL := 100.0
const SPEED_ZOOM_RATE := 2.5
## 出手时的拉远：zoom_mul 先在 punch_in 秒内降到 punch_to，保持 punch_hold 秒，再在 punch_out 秒内回到 1
const PUNCH_IN := 0.12
const PUNCH_OUT := 0.9

var trauma := 0.0
## 玩家设置（GameSettings）：震屏倍率、是否顿帧、是否拉远镜头
var shake_scale := 1.0
var hitstop_enabled := true
var zoom_enabled := true
var hitstop_left := 0.0
var offset := Vector2.ZERO
var zoom_mul := 1.0

var _time := 0.0
var _seed := 0.0
var _speed_mul := 1.0
var _punch_to := 1.0
var _punch_t := -1.0
var _punch_hold := 0.0


func _init(p_seed: int = 0) -> void:
	_seed = float(p_seed % 1000)


## 加一次震动，0–1。叠加后封顶 1。
func shake(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


## 小幅震动（连续挖掘时每格一次）：只把 trauma 抬到 cap 为止，不会越挖越晃。
func nudge(amount: float, cap: float) -> void:
	if trauma < cap:
		trauma = minf(cap, trauma + amount)


## 顿帧：接下来 sec 秒内物理与特效暂停。多次请求取最长的一次，不累加。
func hitstop(sec: float) -> void:
	if not hitstop_enabled:
		return
	hitstop_left = maxf(hitstop_left, sec)


## 镜头拉远到 to 倍（如 0.7），保持 hold 秒后缓缓回来。
func punch_zoom(to: float, hold: float) -> void:
	_punch_to = minf(to, _punch_to if _punch_t >= 0.0 else 1.0)
	_punch_t = 0.0
	_punch_hold = hold


func frozen() -> bool:
	return hitstop_left > 0.0


## speed 为主角当前速度（格/秒），flying 为是否在飞。
func update(dt: float, speed: float = 0.0, flying: bool = false) -> void:
	_time += dt
	hitstop_left = maxf(0.0, hitstop_left - dt)
	trauma = maxf(0.0, trauma - SHAKE_DECAY * dt)
	var s := trauma * trauma
	offset = Vector2(_wave(1.0), _wave(2.3)) * SHAKE_MAX_PX * s * shake_scale

	var target := 1.0
	if flying and speed > SPEED_START:
		target = lerpf(1.0, SPEED_ZOOM, clampf((speed - SPEED_START) / (SPEED_FULL - SPEED_START), 0.0, 1.0))
	_speed_mul = move_toward(_speed_mul, target, SPEED_ZOOM_RATE * dt * absf(1.0 - SPEED_ZOOM))

	var punch := 1.0
	if _punch_t >= 0.0:
		_punch_t += dt
		var t := _punch_t
		if t < PUNCH_IN:
			punch = lerpf(1.0, _punch_to, _ease(t / PUNCH_IN))
		elif t < PUNCH_IN + _punch_hold:
			punch = _punch_to
		elif t < PUNCH_IN + _punch_hold + PUNCH_OUT:
			punch = lerpf(_punch_to, 1.0, _ease((t - PUNCH_IN - _punch_hold) / PUNCH_OUT))
		else:
			_punch_t = -1.0
			_punch_to = 1.0
	zoom_mul = _speed_mul * punch if zoom_enabled else 1.0


func _wave(k: float) -> float:
	var t := _time * SHAKE_FREQ + _seed * k
	return (sin(t * 1.0 * k) + sin(t * 1.7 + 0.5 * k) * 0.6 + sin(t * 3.1 + k) * 0.3) / 1.9


static func _ease(x: float) -> float:
	var c := clampf(x, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)
