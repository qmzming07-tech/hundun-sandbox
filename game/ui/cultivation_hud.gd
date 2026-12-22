class_name CultivationHud
extends CanvasLayer
## 修行状态（屏幕右上角）：位格、超凡微元转化率、灵机条、体魄条、灵石数，以及正在纳灵 / 炼化 / 修炼的提示。
##
## 灰盒画法：Astra 第二批第二组的 ui.lingji_bar、ui.conversion_ring、ui.rank_badge 还没画，先用调色板色块。
## 文字只在内容变化时重排（Label 改字要重新排版，每帧改很贵），条与环每帧重画。

const WIDTH := 240.0
const MARGIN := 16.0
const BAR_H := 8.0
## 调色板：焦炭 / 灰褐 / 骨白 / 灵石青 / 灵光 / 地火 / 超凡金光
const BG := Color("#1f1a18")
const DIM := Color("#544842")
const TEXT := Color("#c9bba9")
const LING := Color("#3fa596")
const LING_GLOW := Color("#8ce0c8")
const BLOOD := Color("#b83a1e")
const GUARD := Color("#c9a24a")
const GOLD := Color("#ffe6a0")

var rank_text := ""
var conversion := 0.5
## 转化率显示文本（截断，Cultivation.format_bp）；空时按 conversion 显示
var conversion_text := ""
var stage_cap := 0.99
var lingji := 0.0
var capacity := 1.0
var guard := 80.0
var max_guard := 80.0
## 护体正在重构（破碎后）
var guard_rebuilding := false
var vitality := 100.0
var max_vitality := 100.0
var stones := 0
var stone_name := "下品灵石"
## "absorb" / "refine" / "convert" / ""
var activity := ""
## 炼化当前这块的进度 0–1
var refine_progress := 0.0
## 刚扣了灵机时让灵机条闪一下（秒）
var flash_left := 0.0

## 屏幕中央的大字（突破等），淡出前保留多久
const BANNER_FADE := 0.8
const BANNER_SIZE := 44
const BANNER_DETAIL_SIZE := 24

## 正式状态区（StatusHud）接管三条、境界环与数值时为 true：本层只保留突破大字与活动提示
var compact := false

var banner_left := 0.0
var _banner_total := 0.0
var _canvas: Control
var _label: Label
var _banner: Label
var _banner_detail: Label
var _last_text := ""


func _ready() -> void:
	layer = 9
	_canvas = Control.new()
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.draw.connect(_draw_bars)
	add_child(_canvas)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_color", TEXT)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	_banner = _banner_label(BANNER_SIZE, GOLD)
	_banner_detail = _banner_label(BANNER_DETAIL_SIZE, TEXT)


func _banner_label(font_size: int, color: Color) -> Label:
	var l := Label.new()
	var ls := LabelSettings.new()
	ls.font_size = font_size
	ls.font_color = color
	ls.outline_size = 8
	ls.outline_color = BG
	l.label_settings = ls
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.visible = false
	add_child(l)
	return l


## 屏幕中央显示一行大字，seconds 秒后淡出。detail 是大字下面的小字（可多行，突破时列三项上限）。
## delay 秒后才现身（突破：等气浪爆开），seconds 从现身算起。
func banner(text: String, seconds: float, detail: String = "", delay: float = 0.0) -> void:
	_banner.text = text
	_banner_detail.text = detail
	banner_left = seconds + delay
	_banner_total = seconds
	_banner.visible = delay <= 0.0
	_banner_detail.visible = _banner.visible and detail != ""


func refresh(delta: float) -> void:
	flash_left = maxf(0.0, flash_left - delta)
	var vp := _canvas.get_viewport_rect().size
	if banner_left > 0.0:
		banner_left = maxf(0.0, banner_left - delta)
		_banner.visible = banner_left > 0.0 and banner_left <= _banner_total
		_banner.size = Vector2(vp.x, BANNER_SIZE * 1.6)
		# 由大到正常的一下“落定”，最后 BANNER_FADE 秒淡出
		var age := _banner_total - banner_left
		_banner.modulate.a = clampf(banner_left / BANNER_FADE, 0.0, 1.0) * clampf(age / 0.15, 0.0, 1.0)
		# 带小字时整体上移，不挡住站在画面中央的主角
		_banner.position = Vector2(0, vp.y * (0.32 if _banner_detail.text == "" else 0.17))
		_banner_detail.visible = _banner.visible and _banner_detail.text != ""
		_banner_detail.modulate.a = _banner.modulate.a
		_banner_detail.size.x = vp.x
		_banner_detail.position = _banner.position + Vector2(0, _banner.size.y)
	var act: String = {"absorb": "纳灵中", "refine": "炼化中", "convert": "修炼中"}.get(activity, "")
	var text := "%s   转化率 %s%s\n灵机 %d / %d\n护体 %s\n体魄 %d / %d\n%s %d   %s" % [
		rank_text, conversion_text if conversion_text != "" else Cultivation.format_bp(Cultivation.bp_from_fraction(conversion)), "（阶段上限）" if conversion >= stage_cap - 1e-6 else "",
		floori(lingji), roundi(capacity),
		"重构中" if guard_rebuilding else "%d / %d" % [ceili(guard), roundi(max_guard)], ceili(vitality), roundi(max_vitality), stone_name, stones, act]
	if compact:
		text = act
	if text != _last_text:
		_last_text = text
		_label.text = text
	_label.position = Vector2(vp.x - WIDTH - MARGIN, MARGIN) if not compact else Vector2(vp.x * 0.5 - 40, vp.y * 0.62)
	_canvas.queue_redraw()


func _draw_bars() -> void:
	if compact:
		return
	var vp := _canvas.get_viewport_rect().size
	var x := vp.x - WIDTH - MARGIN
	var line_h := 18.0
	# 第一行右侧：转化率环（50% 起，满到阶段上限）
	var ring_c := Vector2(vp.x - MARGIN - 14, MARGIN + 14)
	_canvas.draw_circle(ring_c, 13.0, Color(BG, 0.8))
	_canvas.draw_arc(ring_c, 11.0, 0.0, TAU, 40, DIM, 3.0)
	var k := clampf(conversion, 0.0, 1.0)
	_canvas.draw_arc(ring_c, 11.0, -PI * 0.5, -PI * 0.5 + TAU * k, 40, GOLD if conversion >= stage_cap - 1e-6 else LING_GLOW, 3.0)
	# 灵机条与体魄条画在对应文字行的右边
	var bar_x := x + 120.0
	var bar_w := WIDTH - 120.0 - 34.0
	_bar(Rect2(bar_x, MARGIN + line_h * 1 + 5, bar_w, BAR_H), lingji / maxf(1.0, capacity),
		LING_GLOW if flash_left > 0.0 else LING)
	_bar(Rect2(bar_x, MARGIN + line_h * 2 + 5, bar_w, BAR_H), guard / maxf(1.0, max_guard), GUARD)
	_bar(Rect2(bar_x, MARGIN + line_h * 3 + 5, bar_w, BAR_H), vitality / maxf(1.0, max_vitality), BLOOD)
	if activity == "refine":
		_bar(Rect2(bar_x, MARGIN + line_h * 4 + 7, bar_w, 4), refine_progress, GOLD)
	elif activity == "absorb" or activity == "convert":
		# 纳灵：光点向内收；修炼：向外放
		var t := Time.get_ticks_msec() / 1000.0
		for i in 6:
			var ph := fposmod(t * 0.8 + i / 6.0, 1.0)
			if activity == "absorb":
				ph = 1.0 - ph
			var p := ring_c + Vector2.from_angle(TAU * i / 6.0 + t) * (14.0 + 10.0 * ph)
			_canvas.draw_circle(p, 1.5, Color(LING_GLOW, 1.0 - ph))


func _bar(r: Rect2, ratio: float, col: Color) -> void:
	_canvas.draw_rect(r.grow(1.0), Color(BG, 0.85))
	_canvas.draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(ratio, 0.0, 1.0), r.size.y)), col)
	_canvas.draw_rect(r.grow(1.0), DIM, false, 1.0)
