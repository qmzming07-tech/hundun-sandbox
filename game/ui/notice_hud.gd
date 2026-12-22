class_name NoticeHud
extends CanvasLayer
## 提示文字（屏幕下方正中）：玩家正常游玩时看提示的唯一位置，不依赖 F3 调试面板（2026-12-22 试玩反馈第 1 条）。
## 自上而下三行：主提示、次提示、常驻状态。重要提示占着主提示时，普通提示显示在次提示行，两者互不覆盖。
## 只负责显示；哪条占哪一行、保留多久由 main._say 决定。

## 三行的顶边（占屏幕高度的比例）：在“修炼中”等活动提示之下、左下角采集预览之上
const TOP := 0.80
const LINE_H := 42.0
const FONT_SIZE := 22
const HINT_SIZE := 17
## 消失前多少秒开始淡出
const FADE := 0.5
const TEXT := Color("#e8ddcc")
const TEXT_DIM := Color("#c9bba9")
const GOLD := Color("#ffe6a0")
const OUTLINE := Color("#1f1a18")
## 半透明底板：岩层花纹上也看得清（作者定：界面一律半透明）
const PLATE := Color("#1f1a18", 0.62)

var main_label: Label
var minor_label: Label
var hint_label: Label


func _ready() -> void:
	layer = 9
	main_label = _make_label(0, FONT_SIZE, TEXT)
	minor_label = _make_label(1, FONT_SIZE, TEXT)
	hint_label = _make_label(2, HINT_SIZE, TEXT_DIM)


func _make_label(row: int, size: int, col: Color) -> Label:
	var l := Label.new()
	var ls := LabelSettings.new()
	ls.font_size = size
	ls.font_color = col
	ls.outline_size = 6
	ls.outline_color = OUTLINE
	l.label_settings = ls
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.anchor_left = 0.5
	l.anchor_right = 0.5
	l.anchor_top = TOP
	l.anchor_bottom = TOP
	# 宽度随文字，从屏幕中线向两侧长
	l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	l.offset_top = LINE_H * row
	l.offset_bottom = LINE_H * row
	var plate := StyleBoxFlat.new()
	plate.bg_color = PLATE
	plate.content_margin_left = 14.0
	plate.content_margin_right = 14.0
	plate.content_margin_top = 3.0
	plate.content_margin_bottom = 3.0
	l.add_theme_stylebox_override("normal", plate)
	l.visible = false
	add_child(l)
	return l


## 每帧调用。*_left 为剩余秒数，≤ 0 时不显示；hint 为空时不显示。
func refresh(text: String, left: float, important: bool, minor: String, minor_left: float, hint: String) -> void:
	_set_line(main_label, text, left)
	main_label.label_settings.font_color = GOLD if important else TEXT
	_set_line(minor_label, minor, minor_left)
	_set_line(hint_label, hint, FADE)


func _set_line(l: Label, text: String, left: float) -> void:
	l.visible = left > 0.0 and text != ""
	if not l.visible:
		return
	# 改字要重新排版，只在内容变化时改
	if l.text != text:
		l.text = text
		# 换成短句时把底板收回来
		l.offset_left = 0.0
		l.offset_right = 0.0
	l.modulate.a = clampf(left / FADE, 0.0, 1.0)
