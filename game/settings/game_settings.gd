class_name GameSettings
extends RefCounted
## 玩家可调的表现设置，存在 user://settings.cfg（与存档分开，换世界、读档都不影响）。
## 游戏内：F4 循环切换震屏强度。其余项可直接编辑设置文件。

const DEFAULT_PATH := "user://settings.cfg"
## 震屏强度档位（倍率），F4 依次切换
const SHAKE_STEPS: Array[float] = [0.0, 0.25, 0.5, 0.75, 1.0]
## 默认 75%：第二批美术试玩推算 50% 档全力一击只有约 2 像素，又和镜头拉远同时发生，容易被盖住
const DEFAULT_SHAKE := 0.75

## 震屏强度 0–1
var shake := DEFAULT_SHAKE
## 顿帧（出手瞬间的短暂停顿）
var hitstop := true
## 出手与高速飞行时的镜头拉远
var camera_zoom := true

var path := DEFAULT_PATH


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path


## 读设置；文件不存在或某项缺失时用默认值。
func load_file() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	shake = clampf(float(cfg.get_value("feel", "shake", DEFAULT_SHAKE)), 0.0, 1.0)
	hitstop = bool(cfg.get_value("feel", "hitstop", true))
	camera_zoom = bool(cfg.get_value("feel", "camera_zoom", true))


func save_file() -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("feel", "shake", shake)
	cfg.set_value("feel", "hitstop", hitstop)
	cfg.set_value("feel", "camera_zoom", camera_zoom)
	return cfg.save(path)


## 切到下一档震屏强度并返回新值。
func cycle_shake() -> float:
	var i := 0
	for k in SHAKE_STEPS.size():
		if absf(SHAKE_STEPS[k] - shake) < 0.01:
			i = k
	shake = SHAKE_STEPS[(i + 1) % SHAKE_STEPS.size()]
	return shake


## 把设置应用到打击感状态机。
func apply(feel: CameraFeel) -> void:
	feel.shake_scale = shake
	feel.hitstop_enabled = hitstop
	feel.zoom_enabled = camera_zoom
