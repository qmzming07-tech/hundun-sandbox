class_name JourneyMenuFrame
extends Control
## 与创角画布使用同一设计尺寸。只给底板加透明度，控件不继承透明调制。

var stage := Control.new()
var layout := VBoxContainer.new()
var panel := Panel.new()
var step := Label.new()


func _init() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var fill := ColorRect.new()
	fill.color = Color("#090e19")
	add_child(fill)
	fill.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(stage)
	stage.size = CreationPage.DESIGN
	var bg := TextureRect.new()
	bg.texture = CreationPage.backdrop()
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.size = stage.size
	stage.add_child(bg)
	stage.add_child(panel)
	panel.position = Vector2(816, 92)
	panel.size = Vector2(602, 680)
	var style := box(Color("#102433d1"), Color("#bc9161"), 2)
	style.shadow_size = 14
	style.shadow_color = Color("#03091660")
	panel.add_theme_stylebox_override("panel", style)
	panel.draw.connect(_ornament)
	panel.add_child(layout)
	layout.position = Vector2(42, 38)
	layout.size = panel.size - layout.position * 2
	layout.add_theme_constant_override("separation", 10)
	var title := Label.new()
	title.text = "混 沌 七 天"
	title.position = Vector2(112, 106)
	title.add_theme_color_override("font_color", CreationPage.GOLD)
	title.add_theme_color_override("font_shadow_color", Color("#0c1824"))
	title.add_theme_font_size_override("font_size", 48)
	stage.add_child(title)
	step.position = Vector2(116, 190)
	step.add_theme_color_override("font_color", Color("#e2eee6"))
	step.add_theme_font_size_override("font_size", 22)
	stage.add_child(step)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	var factor := minf(size.x / stage.size.x, size.y / stage.size.y)
	stage.scale = Vector2.ONE * factor
	stage.position = ((size - stage.size * factor) * 0.5).floor()


func _ornament() -> void:
	var end := panel.size
	var gold := CreationPage.GOLD
	panel.draw_rect(Rect2(Vector2.ONE * 6, end - Vector2.ONE * 12), Color("#90734e99"), false)
	for flip: Vector2 in [Vector2(1,1), Vector2(-1,1), Vector2(-1,-1), Vector2(1,-1)]:
		var corner := (Vector2.ONE - flip) * end * 0.5
		panel.draw_rect(Rect2(corner, Vector2(28, 4) * flip).abs(), gold)
		panel.draw_rect(Rect2(corner, Vector2(4, 28) * flip).abs(), gold)
		panel.draw_rect(Rect2(corner + flip * 10, flip * 6).abs(), gold)


static func box(bg: Color, border: Color, thickness := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(thickness)
	s.set_content_margin_all(10.0)
	return s


static func skin(c: Control, primary := false) -> void:
	c.custom_minimum_size.y = 54
	c.add_theme_font_size_override("font_size", 21)
	c.add_theme_color_override("font_color", Color("#f3e7ce"))
	c.add_theme_stylebox_override("normal", box(Color("#215052d9") if primary else Color("#182e4077"), Color("#80bcac") if primary else Color("#657684")))
	c.add_theme_stylebox_override("focus", box(Color.TRANSPARENT, CreationPage.GOLD, 2))
	if c is BaseButton:
		c.add_theme_stylebox_override("hover", box(Color("#31535be6"), CreationPage.GOLD))
		c.add_theme_stylebox_override("pressed", box(Color("#234443ef"), Color("#a5f0da")))
	if c is ItemList:
		c.add_theme_stylebox_override("panel", box(Color("#0c182958"), Color("#576677")))
		for key: String in ["selected", "selected_focus"]:
			c.add_theme_stylebox_override(key, box(Color("#30585bc8"), Color("#86c9ba")))
		c.add_theme_constant_override("v_separation", 12)
