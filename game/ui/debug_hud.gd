class_name DebugHud
extends CanvasLayer
## 调试面板：帧率、帧耗时、调度器、chunk 统计、位置与操作说明。F3 切换。

const HELP := "A/D 移动  空格 跳  F 飞行（W/S 升降，Shift 加速）  左键 破坏  右键 放置  Q 换方块\n" + \
	"滚轮 缩放  F5 存档  F9 读档  F7 新种子  F10 自动绕星一圈  F3 面板"

var _label: Label
var _frame_ms: Array[float] = []
var _work_ms: Array[float] = []
var _accum := 0.0
var lines: PackedStringArray = []


func _ready() -> void:
	layer = 10
	var panel := PanelContainer.new()
	panel.position = Vector2(8, 8)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.55)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 14)
	panel.add_child(_label)
	add_child(panel)


## 每帧调用：帧间隔与本帧脚本耗时（毫秒），保留最近 120 帧。
func record_frame(interval_ms: float, work_ms: float) -> void:
	_frame_ms.append(interval_ms)
	_work_ms.append(work_ms)
	if _frame_ms.size() > 120:
		_frame_ms.pop_front()
		_work_ms.pop_front()


func frame_stats() -> Dictionary:
	var out := {"avg": 0.0, "max": 0.0, "work_avg": 0.0, "work_max": 0.0}
	if _frame_ms.is_empty():
		return out
	for pair: Array in [[_frame_ms, "avg", "max"], [_work_ms, "work_avg", "work_max"]]:
		var s := 0.0
		var m := 0.0
		for v: float in pair[0]:
			s += v
			m = maxf(m, v)
		out[pair[1]] = s / pair[0].size()
		out[pair[2]] = m
	return out


func refresh(delta: float, text_lines: PackedStringArray) -> void:
	_accum += delta
	if _accum < 0.2:
		return
	_accum = 0.0
	_label.text = "\n".join(text_lines) + "\n\n" + HELP
