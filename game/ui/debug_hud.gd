class_name DebugHud
extends CanvasLayer
## 调试面板：帧率、帧耗时、调度器、chunk 统计、位置与操作说明。F3 切换。

const HELP := "A/D 移动  空格 跳  F 飞行（W/S 升降，Shift 加速）  左键 化尘  右键 放置  Q 换材料  B 制作  G 建造（T 工具 · Y 镜像）\n" + \
	"R 切换出力（1 收敛 / 2 全力）  E 或中键 力场托举 / 放下（托举时右键放回原处）\n" + \
	"按住 C 纳灵  按住 V 炼化灵石  按住 Z 凝聚灵石  N 换灵石品级  按住 X 修炼（灵机投入转化率）  F6 调试：灵机 +200、灵石 +5\n" + \
	"滚轮 缩放  F4 震屏强度  F5 存档  F9 读档  F7 新种子  F10 自动绕星一圈  F3 面板"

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
	# 动态文字与操作说明分成两个 Label：说明只排版一次。整段中文每 0.2 秒重新排版会造成可见的掉帧。
	var box := VBoxContainer.new()
	panel.add_child(box)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", GameFont.DEBUG_PX)
	box.add_child(_label)
	var help := Label.new()
	help.add_theme_font_size_override("font_size", GameFont.DEBUG_PX)
	help.text = "\n" + HELP
	box.add_child(help)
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
	var text := "\n".join(text_lines)
	if text != _label.text:
		_label.text = text
