class_name PowerHud
extends CanvasLayer
## 出力档位指示（屏幕左下角）：两个图标，当前档位高亮；下方一行显示灵机消耗与托举状态。
## 图标用 ui.power_tier（0 收敛、1 全力，16×16 放大两倍），当前档位外套 ui.power_tier_frame 动画选框；
## 素材缺失时退回程序画法：收敛是一个小点，全力是带放射线的大圈。

const SLOT := 40.0
const MARGIN := 16.0
## 调色板颜色：灰白 / 灵光 / 焦炭
const DIM := Color("#8a786b")
const LIT := Color("#8ce0c8")
const BG := Color("#1f1a18")
const ICON_ID := "ui.power_tier"
const FRAME_ID := "ui.power_tier_frame"
## 像素素材放大倍数（16×16 图标画进 40 像素的格子）
const ART_SCALE := 2.0

var art: ArtManifest

var tier := PowerTier.Tier.RESTRAINED
var spent := 0
var holding := false
## 冷却进度 0–1（1 表示可以出手）
var ready_ratio := 1.0
## 采集预览（B1）：当前光标处一次出手的去向摘要，空串不显示
var preview_text := ""
## 正式快捷栏（StatusHud）接管档位图标时为 true：本层只保留左下角的消耗与采集预览文字
var compact := false
var _canvas: Control
var _label: Label
var _last_state := []


func _ready() -> void:
	layer = 9
	_canvas = Control.new()
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.draw.connect(_draw_icons)
	add_child(_canvas)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 13)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)


## 每帧调用；只有状态变了才重排文字与重画（Label 改字要重新排版，每帧改很贵）。
func refresh() -> void:
	var vp := _canvas.get_viewport_rect().size
	var state := [tier, spent, holding, snappedf(ready_ratio, 0.05), vp, preview_text]
	if state == _last_state:
		if _has_art():
			_canvas.queue_redraw()  # 选框有动画
		return
	_last_state = state
	_label.position = Vector2(MARGIN, vp.y - MARGIN - (36 if preview_text != "" else 18))
	var name := "收敛" if tier == PowerTier.Tier.RESTRAINED else "全力"
	_label.text = "%s   灵机消耗 %d%s" % [name, spent, "   力场托举中（E 放下，右键放回）" if holding else ""]
	if preview_text != "":
		_label.text += "\n" + preview_text
	_canvas.queue_redraw()


func _has_art() -> bool:
	return art != null and art.texture(ICON_ID) != null


func _draw_icons() -> void:
	if compact:
		return
	var vp := _canvas.get_viewport_rect().size
	var base := Vector2(MARGIN, vp.y - MARGIN - 24 - SLOT)
	if _has_art():
		_draw_art_icons(base)
		return
	for i in 2:
		var r := Rect2(base + Vector2(i * (SLOT + 8), 0), Vector2.ONE * SLOT)
		var on := i == int(tier)
		_canvas.draw_rect(r, Color(BG, 0.7))
		_canvas.draw_rect(r, LIT if on else DIM, false, 2.0 if on else 1.0)
		var c := r.get_center()
		var col := LIT if on else DIM
		if i == 0:
			_canvas.draw_circle(c, 4.0, col)
		else:
			_canvas.draw_arc(c, 11.0, 0.0, TAU, 32, col, 2.0)
			for k in 8:
				var a := TAU * k / 8.0
				_canvas.draw_line(c + Vector2.from_angle(a) * 13.0, c + Vector2.from_angle(a) * 17.0, col, 2.0)
			if ready_ratio < 1.0:
				_canvas.draw_rect(Rect2(r.position + Vector2(0, SLOT * ready_ratio), Vector2(SLOT, SLOT * (1.0 - ready_ratio))), Color(BG, 0.6))
		_canvas.draw_string(ThemeDB.fallback_font, r.position + Vector2(3, 12), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, DIM)


func _draw_art_icons(base: Vector2) -> void:
	var icon := art.texture(ICON_ID)
	var frame := art.texture(FRAME_ID)
	var t := Time.get_ticks_msec() / 1000.0
	for i in 2:
		var r := Rect2(base + Vector2(i * (SLOT + 8), 0), Vector2.ONE * SLOT)
		var on := i == int(tier)
		_canvas.draw_rect(r, Color(BG, 0.7))
		var src := art.frame_rect(ICON_ID, i)
		var size := src.size * ART_SCALE
		var at := r.position + (r.size - size) * 0.5
		_canvas.draw_texture_rect_region(icon, Rect2(at, size), src, Color.WHITE if on else Color(1, 1, 1, 0.45))
		if i == 1 and ready_ratio < 1.0:
			_canvas.draw_rect(Rect2(r.position + Vector2(0, SLOT * ready_ratio), Vector2(SLOT, SLOT * (1.0 - ready_ratio))), Color(BG, 0.6))
		if on and frame != null:
			var n := maxi(1, art.frame_count(FRAME_ID))
			var fsrc := art.frame_rect(FRAME_ID, int(t * art.fps(FRAME_ID)) % n)
			# 选框相对图标左上偏移 (-2,-2)（素材像素），一起放大
			var fat := at + art.vec2(FRAME_ID, "offset", Vector2(-2, -2)) * ART_SCALE
			_canvas.draw_texture_rect_region(frame, Rect2(fat, fsrc.size * ART_SCALE), fsrc)
		elif not on:
			_canvas.draw_rect(r, DIM, false, 1.0)
		_canvas.draw_string(ThemeDB.fallback_font, r.position + Vector2(3, 12), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, DIM)
