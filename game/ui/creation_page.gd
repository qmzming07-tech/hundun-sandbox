class_name CreationPage
extends Control
## 创角 V1 页面（美术：Codex，docs/art/creation-v1/）。设计尺寸 1536×864，等比适配。
## 只管草稿与表现；点数、互斥与一次性奖励仍由 OriginPlan 校验、Cultivation.start_as 发放。
## 形貌（衣装/发色/肤色/衣色）目前只在本页预览，B3 首版角色档不保存外观。
signal back_requested
signal next_requested

const DESIGN := Vector2(1536, 864)
const DIR := "res://assets/ui/creation/"
const GOLD := Color("#edc58c")
const SEA := Color("#99ead9")
const TEXT := Color("#ede5d0")
const BAD := Color("#ffa899")
const PANEL_TOP := Color("#172a37d3")
const PANEL_BOTTOM := Color("#101d2cdb")
const EXCLUSIVE := {"swift": "slow", "slow": "swift", "strong": "frail", "frail": "strong"}
const ROBES := ["红绫", "月白"]
## 表现层色板，与 V1 样张一致。0 发色 1 肤色 2 衣色。
const TONES := [
	["发色", ["墨黑", "乌青", "霜白", "赤褐", "栗棕", "竹青", "黛紫", "暮金"],
		["242333", "293956", "d2d4df", "803e37", "744e42", "306061", "5f466e", "b28254"]],
	["肤色", ["暖玉", "杏仁", "桃白", "蜜糖", "棕麦", "赤陶", "茶褐", "深褐"],
		["ffba81", "f8cfad", "f5b6a1", "e59e6b", "c38256", "ad6552", "885142", "663f39"]],
	["衣色", ["月白", "霜蓝", "青瓷", "松石", "竹青", "琥珀", "朱砂", "藕紫"],
		["ffe4bd", "badbfd", "86ccb5", "4b93a0", "788c57", "e4a759", "cb6155", "a78ac1"]],
]
## 样张里的 13×13 点阵图标（a 亮金 b 暗金）。
const ICONS := {
	"person": [".....aaa.....", "....abbba....", "....abbba....", ".....aba.....", "..aaa...aaa..", ".abbaa.abbaa.", "aabbbbabbbbaa", "..abbbbbba...", "..abbbabba...", "..abbaabba...", ".abbbaabbba..", "aaaaa..aaaaaa"],
	"star": ["......a......", ".....aba.....", ".....aba.....", "..a.ababa.a..", "...abababa...", ".aabba.abbaa.", "abbb.....bbba", ".aabba.abbaa.", "...abababa...", "..a.ababa.a..", ".....aba.....", ".....aba.....", "......a......"],
	"dice": ["..aaaaaaaaa..", ".abbbbbbbbba.", ".abb..bb..ba.", ".abb..bb..ba.", ".abbbbbbbbba.", ".abbb..bbbba.", ".abbb..bbbba.", ".abbbbbbbbba.", ".abb..bb..ba.", ".abb..bb..ba.", ".abbbbbbbbba.", "..aaaaaaaaa.."],
}
const SURNAMES := "沈顾云林陆苏白谢"
const GIVEN := ["惊鸿", "照夜", "归尘", "知远", "听澜", "长风", "映雪", "望舒"]

static var _backdrop_cache: ImageTexture

var rules: Dictionary
var apt := 0
var past := 0
var traits: Array[String] = []
var robe := 0
var tones: Array[int] = [0, 0, 0]
var name_edit := LineEdit.new()
var next_button: Button
var _stage := Control.new()
var _actor := Control.new()
var _sprite := ImageTexture.new()
var _robe_images: Array[Image] = []
var _buttons := {}
var _tone_buttons: Array = [[], [], []]
var _tone_names: Array[Label] = []
var _robe_buttons: Array[Button] = []
var _points := Label.new()
var _explain := Label.new()
var _who := Label.new()
var _hover := ""
var _spark := -10.0
var _time := 0.0


func setup(origin_rules: Dictionary) -> void:
	rules = origin_rules
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var fill := ColorRect.new()
	fill.color = Color("#090e19")
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fill)
	fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_stage)
	_stage.size = DESIGN
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in ROBES.size():
		_robe_images.append(load(DIR + "role%d.png" % i).get_image())
	var bg := TextureRect.new()
	bg.texture = backdrop()
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.size = DESIGN
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(bg)
	_actor.size = DESIGN
	_actor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_actor.draw.connect(_draw_actor)
	_stage.add_child(_actor)
	_build_header()
	_build_look()
	_build_story()
	_build_footer()
	resized.connect(_fit)
	reset()
	_fit()


func _fit() -> void:
	var s := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	_stage.scale = Vector2(s, s)
	_stage.position = ((size - DESIGN * s) / 2.0).floor()


func _process(delta: float) -> void:
	_time += delta
	_actor.queue_redraw()


# ---------- 草稿 ----------

func reset() -> void:
	apt = 0
	past = 0
	traits.clear()
	robe = 0
	tones = [0, 0, 0]
	name_edit.text = ""
	_hover = ""
	_update()


func plan() -> Array:
	var ids := [OriginPlan.APTITUDE[apt], OriginPlan.PAST[past]]
	for id: String in OriginPlan.TRAITS:
		if id in traits:
			ids.append(id)
	return ids


func error() -> String:
	return OriginPlan.check(plan(), rules)


func left() -> int:
	return int(rules.budget) - OriginPlan.cost(plan(), rules)


func role_name() -> String:
	var n := name_edit.text.strip_edges()
	return CharacterSave.DEFAULT_NAME if n.is_empty() else n


## 与点击按钮等价，供测试与键鼠共用。group: apt / trait / past。
func choose(group: String, index: int) -> void:
	match group:
		"apt":
			apt = index
		"past":
			past = index
		"trait":
			var id: String = OriginPlan.TRAITS[index]
			if id in traits:
				traits.erase(id)
			else:
				traits.erase(EXCLUSIVE.get(id, ""))
				traits.append(id)
	_spark = _time
	_update()


func _update() -> void:
	for i in OriginPlan.APTITUDE.size():
		(_buttons[OriginPlan.APTITUDE[i]] as Button).set_pressed_no_signal(i == apt)
	for i in OriginPlan.PAST.size():
		(_buttons[OriginPlan.PAST[i]] as Button).set_pressed_no_signal(i == past)
	for id: String in OriginPlan.TRAITS:
		(_buttons[id] as Button).set_pressed_no_signal(id in traits)
	for i in _robe_buttons.size():
		_robe_buttons[i].set_pressed_no_signal(i == robe)
	for j in 3:
		for n in (_tone_buttons[j] as Array).size():
			(_tone_buttons[j][n] as Button).set_pressed_no_signal(n == tones[j])
		_tone_names[j].text = TONES[j][1][tones[j]]
	var l := left()
	_points.text = str(l)
	_points.add_theme_color_override("font_color", BAD if l < 0 else SEA)
	var err := error()
	next_button.disabled = err != ""
	if l < 0:
		_explain.text = "超出 %d 点，请调整选择。" % -l
	elif err != "":
		_explain.text = err
	else:
		_explain.text = _hover if _hover != "" else describe(OriginPlan.PAST[past])
	_explain.add_theme_color_override("font_color", BAD if err != "" else Color("#c1d4d6"))
	_who.text = role_name()
	_recolor()


## 说明文字里的数值取自 origin.rates，改数据后自动跟随。
func describe(id: String) -> String:
	var r: Dictionary = rules.get("rates", {})
	var pct := func(key: String) -> int: return roundi(absf(float(r.get(key, 1.0)) - 1.0) * 100.0)
	match id:
		"plain": return "修行速度如常。"
		"clear": return "日常修行速度提高 %d%%。" % pct.call("clear")
		"late": return "日常修行速度降低 %d%%，返还 %d 点。" % [pct.call("late"), -int(rules.options.late[1])]
		"sense": return "纳灵可感应的灵脉范围扩大 %d 格。" % int(r.get("sense", 0))
		"strong": return "体魄上限提高 %d%%，与薄身互斥。" % pct.call("strong")
		"frail": return "体魄上限降低 %d%%，与厚生互斥。" % pct.call("frail")
		"swift": return "高速飞行起步加快 %d%%，与迟滞互斥。" % pct.call("swift")
		"slow": return "高速飞行起步减慢 %d%%，与敏行互斥。" % pct.call("slow")
		"unknown": return "轻装入世，不额外携带物品。"
		"builder": return "启程时已掌握石拱桥蓝图。"
		"walker": return "启程时随身带一盏引灵灯。"
		"sword": return "预留飞剑预设，剑器需另备（能力待开放）。"
	return ""


# ---------- 人物换色（与样张 creation.js 同一分类规则，仅预览） ----------

func _recolor() -> void:
	var img: Image = _robe_images[robe].duplicate()
	var keep := [0, 0, robe]
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a8 == 0:
				continue
			var r := c.r8
			var g := c.g8
			var b := c.b8
			var l := maxi(r, maxi(g, b))
			var kind := -1
			if y < 20 and x > 28 and r > b + 45 and g > 90:
				kind = 1
			elif y < 22 and b >= r and b < 112 and not (x > 30 and y > 9 and y < 18):
				kind = 0
			elif y >= 16 and l > 100 and ((robe == 0 and g > r * 0.66) or (robe == 1 and b >= r)):
				kind = 2
			if kind < 0 or tones[kind] == keep[kind]:
				continue
			var t := Color(TONES[kind][2][tones[kind]])
			var a := maxf(0.0, (l - 13) / 85.0) if kind == 0 else l / 245.0
			img.set_pixel(x, y, Color(minf(1.0, a * t.r), minf(1.0, a * t.g), minf(1.0, a * t.b), c.a))
	_sprite.set_image(img)


# ---------- 构件 ----------

func _label(parent: Control, text: String, at: Vector2, px: int, color: Color, spacing := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.position = at
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	if spacing > 0:
		var f := FontVariation.new()
		f.base_font = ThemeDB.fallback_font
		f.spacing_glyph = spacing
		l.add_theme_font_override("font", f)
	l.add_theme_color_override("font_shadow_color", Color("#281d2b"))
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _style(bg: Color, border: Color, width := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.shadow_color = Color("#0a122080")
	s.shadow_size = 0
	s.shadow_offset = Vector2(0, 2)
	return s


func _button(parent: Control, text: String, rect: Rect2, px := 18, toggle := true) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", px)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color("#fff3da"))
	b.add_theme_color_override("font_pressed_color", Color("#c2f9df"))
	b.add_theme_color_override("font_hover_pressed_color", Color("#d6fff0"))
	b.add_theme_color_override("font_disabled_color", Color("#ede5d080"))
	b.add_theme_stylebox_override("normal", _style(Color("#243846cf"), Color("#687b81")))
	b.add_theme_stylebox_override("hover", _style(Color("#2c4553d8"), Color("#ffdb9d")))
	b.add_theme_stylebox_override("pressed", _style(Color("#215052e0"), Color("#7ed1bb"), 2))
	b.add_theme_stylebox_override("hover_pressed", _style(Color("#27605fe6"), Color("#a5f0da"), 2))
	b.add_theme_stylebox_override("disabled", _style(Color("#1a2833a0"), Color("#4a5559")))
	parent.add_child(b)
	return b


func _frame(rect: Rect2) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	var s := _style(PANEL_TOP.lerp(PANEL_BOTTOM, 0.5), Color("#bc9161"), 2)
	s.shadow_size = 14
	s.shadow_offset = Vector2(0, 12)
	s.shadow_color = Color("#03091660")
	p.add_theme_stylebox_override("panel", s)
	p.mouse_filter = Control.MOUSE_FILTER_STOP  # 半透明区域拦截误触
	p.draw.connect(func() -> void: _draw_corners(p))
	_stage.add_child(p)
	return p


func _draw_corners(p: Control) -> void:
	var w := p.size
	p.draw_rect(Rect2(Vector2(3, 3), w - Vector2(6, 6)), Color("#90734e80"), false, 1.0)
	for k in 4:
		var flip := Vector2(-1 if k in [1, 2] else 1, -1 if k >= 2 else 1)
		var o := Vector2(w.x + 4 if flip.x < 0 else -4, w.y + 4 if flip.y < 0 else -4)
		p.draw_rect(Rect2(o, Vector2(27 * flip.x, 4 * flip.y)).abs(), GOLD)
		p.draw_rect(Rect2(o, Vector2(4 * flip.x, 27 * flip.y)).abs(), GOLD)
		p.draw_rect(Rect2(o + flip * 8, Vector2(6 * flip.x, 6 * flip.y)).abs(), GOLD)
		p.draw_rect(Rect2(o + flip * Vector2(15, 8), Vector2(6 * flip.x, 6 * flip.y)).abs(), Color("#886946"))
		p.draw_rect(Rect2(o + flip * Vector2(8, 15), Vector2(6 * flip.x, 6 * flip.y)).abs(), Color("#886946"))


func _sub(parent: Control, text: String, y: float) -> Label:
	var l := _label(parent, "◆  " + text, Vector2(28, y), 18, Color("#e2cba1"))
	l.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	return l


func _icon(parent: Control, id: String, at: Vector2, px := 2.0) -> void:
	var c := Control.new()
	c.position = at
	c.size = Vector2(13, 13) * px
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func() -> void:
		var rows: Array = ICONS[id]
		for y in rows.size():
			for x in (rows[y] as String).length():
				var v: String = rows[y][x]
				if v != ".":
					c.draw_rect(Rect2(Vector2(x, y) * px, Vector2(px, px)), Color("#fee3a6") if v == "a" else Color("#cd965d")))
	parent.add_child(c)


func _head(parent: Control, text: String, icon: String) -> void:
	_icon(parent, icon, Vector2(28, 30))
	_label(parent, text, Vector2(64, 18), 30, Color("#ffe1a9"), 3)
	var line := ColorRect.new()
	line.color = Color("#ba966478")
	line.position = Vector2(28, 74)
	line.size = Vector2(parent.size.x - 56, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)


func _build_header() -> void:
	var title := _label(_stage, "创建角色", Vector2.ZERO, 52, Color("#ffe1a9"), 9)
	title.size = Vector2(DESIGN.x, 70)
	title.position = Vector2(0, 42)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_constant_override("shadow_offset_y", 3)
	var orn := Control.new()
	orn.size = DESIGN
	orn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orn.draw.connect(func() -> void:
		for side: int in [-1, 1]:
			var cx := DESIGN.x / 2 + side * 190.0
			for i in 196:
				var a := float(i) / 196.0
				orn.draw_rect(Rect2(cx + side * (196 - i) - (1 if side < 0 else 0), 77, 1, 2), Color(GOLD, a * 0.9))
			var tip := Vector2(cx, 78)
			orn.draw_colored_polygon(PackedVector2Array([tip + Vector2(0, -7), tip + Vector2(7, 0), tip + Vector2(0, 7), tip + Vector2(-7, 0)]), Color("#e1b478"))
			orn.draw_colored_polygon(PackedVector2Array([tip + Vector2(0, -4), tip + Vector2(4, 0), tip + Vector2(0, 4), tip + Vector2(-4, 0)]), Color("#192239"))
			var dot := tip + Vector2(-side * 22, 0)
			orn.draw_colored_polygon(PackedVector2Array([dot + Vector2(0, -4), dot + Vector2(4, 0), dot + Vector2(0, 4), dot + Vector2(-4, 0)]), GOLD))
	_stage.add_child(orn)


func _build_look() -> void:
	var p := _frame(Rect2(86, 164, 426, 556))
	_head(p, "形貌", "person")
	var shuffle := _button(p, "随机外观", Rect2(296, 26, 110, 32), 16, false)
	shuffle.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	shuffle.add_theme_color_override("font_color", Color("#b4d8d1"))
	shuffle.pressed.connect(func() -> void:
		robe = randi() % ROBES.size()
		tones = [randi() % 8, randi() % 8, randi() % 8]
		_update())
	_sub(p, "姓名", 88)
	name_edit.position = Vector2(28, 118)
	name_edit.size = Vector2(304, 46)
	name_edit.max_length = 10
	name_edit.placeholder_text = CharacterSave.DEFAULT_NAME
	name_edit.add_theme_font_size_override("font_size", 20)
	name_edit.add_theme_stylebox_override("normal", _style(Color("#0b1826c4"), Color("#687b81")))
	name_edit.add_theme_stylebox_override("focus", _style(Color("#0b1826c4"), Color("#ffdb9d")))
	(name_edit.get_theme_stylebox("normal") as StyleBoxFlat).content_margin_left = 14
	(name_edit.get_theme_stylebox("focus") as StyleBoxFlat).content_margin_left = 14
	name_edit.text_changed.connect(func(_t: String) -> void: _update())
	p.add_child(name_edit)
	var dice := _button(p, "", Rect2(344, 118, 54, 46), 24, false)
	_icon(dice, "dice", Vector2(14, 10))
	dice.tooltip_text = "随机姓名"
	dice.pressed.connect(func() -> void:
		name_edit.text = SURNAMES[randi() % SURNAMES.length()] + GIVEN[randi() % GIVEN.size()]
		_update())
	_sub(p, "衣装", 178)
	for i in ROBES.size():
		var b := _button(p, "", Rect2(28 + i * 190, 208, 180, 74), 20)
		var tag := _label(b, ROBES[i], Vector2(84, 22), 20, TEXT)
		tag.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
		var icon := TextureRect.new()
		icon.texture = load(DIR + "role%d.png" % i)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.stretch_mode = TextureRect.STRETCH_SCALE
		icon.position = Vector2(8, 4)
		icon.size = Vector2(66, 66)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(icon)
		b.pressed.connect(func() -> void:
			robe = i
			tones[2] = i
			_update())
		_robe_buttons.append(b)
	for j in 3:
		var y := 296.0 + j * 84
		_sub(p, TONES[j][0], y)
		var nm := _label(p, "", Vector2(300, y + 2), 16, Color("#adbdc3"))
		nm.size = Vector2(98, 24)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		nm.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
		_tone_names.append(nm)
		for n in 8:
			var b := Button.new()
			b.toggle_mode = true
			b.focus_mode = Control.FOCUS_NONE
			b.position = Vector2(28 + n * 46.3, y + 32)
			b.size = Vector2(36, 33)
			b.tooltip_text = TONES[j][1][n]
			var tone := Color(TONES[j][2][n])
			b.add_theme_stylebox_override("normal", _style(tone, Color("#162330"), 3))
			b.add_theme_stylebox_override("hover", _style(tone.lightened(0.15), Color("#ffdb9d"), 2))
			b.add_theme_stylebox_override("pressed", _style(tone, Color("#ffe4aa"), 3))
			b.add_theme_stylebox_override("hover_pressed", _style(tone, Color("#fff4cf"), 3))
			b.draw.connect(func() -> void:
				if b.button_pressed:
					var c := b.size / 2
					b.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(6, 0), c + Vector2(0, 6), c + Vector2(-6, 0)]), Color("#fff4cf")))
			b.pressed.connect(func() -> void:
				tones[j] = n
				_update())
			p.add_child(b)
			_tone_buttons[j].append(b)


func _option_button(p: Control, id: String, rect: Rect2, group: String, index: int) -> void:
	var price := int(rules.options[id][1])
	var title := str(rules.options[id][0]).split(" · ")[0]
	var b := _button(p, "%s  %s" % [title, ("%+d" % price) if price != 0 else "0"], rect)
	b.mouse_entered.connect(func() -> void:
		_hover = describe(id)
		_update())
	b.mouse_exited.connect(func() -> void:
		_hover = ""
		_update())
	b.pressed.connect(func() -> void: choose(group, index))
	_buttons[id] = b


func _build_story() -> void:
	var p := _frame(Rect2(DESIGN.x - 86 - 426, 164, 426, 556))
	_head(p, "天赋", "star")
	var pts := _label(p, "剩余点数", Vector2(220, 30), 17, Color("#b5cad0"))
	pts.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	_points.position = Vector2(318, 20)
	_points.size = Vector2(36, 36)
	_points.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_points.add_theme_font_size_override("font_size", 25)
	_points.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(_points)
	_label(p, "/ %d" % int(rules.budget), Vector2(360, 30), 17, Color("#b5cad0")).add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	var w := 370.0
	_sub(p, "资质", 88)
	for i in OriginPlan.APTITUDE.size():
		_option_button(p, OriginPlan.APTITUDE[i], Rect2(28 + i * (w + 10) / 3, 118, (w - 20) / 3, 46), "apt", i)
	_sub(p, "禀赋与缺点", 178)
	for i in OriginPlan.TRAITS.size():
		var r := Rect2(28 + i * (w + 10) / 3, 208, (w - 20) / 3, 46) if i < 3 else Rect2(28 + (i - 3) * (w + 10) / 2, 264, (w - 10) / 2, 46)
		_option_button(p, OriginPlan.TRAITS[i], r, "trait", i)
	_sub(p, "过往", 324)
	for i in OriginPlan.PAST.size():
		_option_button(p, OriginPlan.PAST[i], Rect2(28 + (i % 2) * (w + 10) / 2, 354 + (i / 2) * 56, (w - 10) / 2, 46), "past", i)
	var line := ColorRect.new()
	line.color = Color("#8d785c8c")
	line.position = Vector2(28, 474)
	line.size = Vector2(w, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(line)
	_explain.position = Vector2(28, 484)
	_explain.size = Vector2(w, 56)
	_explain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_explain.add_theme_font_size_override("font_size", 16)
	_explain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(_explain)


func _footer_style(b: Button, primary: bool) -> void:
	var bg := Color("#2a6a64") if primary else Color("#162534e8")
	var border := Color("#f2c786") if primary else Color("#aa916f")
	b.add_theme_stylebox_override("normal", _style(bg, border, 2))
	b.add_theme_stylebox_override("hover", _style(bg.lightened(0.12), Color("#ffdb9d"), 2))
	b.add_theme_stylebox_override("pressed", _style(bg.darkened(0.1), border, 2))
	b.add_theme_stylebox_override("disabled", _style(Color(bg, 0.5), Color(border, 0.5), 2))
	b.add_theme_color_override("font_color", Color("#fff0c7") if primary else TEXT)


func _build_footer() -> void:
	var y := DESIGN.y - 51 - 56
	var back := _button(_stage, "‹    返回", Rect2(86, y, 194, 56), 21, false)
	_footer_style(back, false)
	back.pressed.connect(func() -> void: back_requested.emit())
	var reset_button := _button(_stage, "默认散修", Rect2(DESIGN.x - 86 - 260 - 12 - 194, y, 194, 56), 21, false)
	_footer_style(reset_button, false)
	reset_button.pressed.connect(reset)
	next_button = _button(_stage, "选择世界    ›", Rect2(DESIGN.x - 86 - 260, y, 260, 56), 21, false)
	_footer_style(next_button, true)
	next_button.pressed.connect(func() -> void:
		if error() == "":
			next_requested.emit())
	var steps := HBoxContainer.new()
	steps.alignment = BoxContainer.ALIGNMENT_CENTER
	steps.position = Vector2(0, y + 13)
	steps.size = Vector2(DESIGN.x, 30)
	steps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	steps.add_theme_constant_override("separation", 18)
	_stage.add_child(steps)
	for i in 3:
		if i > 0:
			var dash := ColorRect.new()
			dash.color = Color("#6c6d70")
			dash.custom_minimum_size = Vector2(44, 1)
			dash.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			steps.add_child(dash)
		var step := _label(steps, ["◆  角色", "世界", "启程"][i], Vector2.ZERO, 17, GOLD if i == 0 else Color("#97a1b1"))
		step.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	_who.position = Vector2(523, 600)
	_who.size = Vector2(490, 44)
	_who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_who.clip_text = true
	_who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_who.add_theme_font_size_override("font_size", 32)
	_who.add_theme_color_override("font_color", Color("#ffe1a9"))
	var f := FontVariation.new()
	f.base_font = ThemeDB.fallback_font
	f.spacing_glyph = 5
	_who.add_theme_font_override("font", f)
	_who.add_theme_color_override("font_shadow_color", Color("#000000c0"))
	_who.add_theme_constant_override("shadow_offset_y", 3)
	_who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_who)
	var realm := _label(_stage, "蜕凡初期    ·    %s" % Cultivation.format_bp(5000), Vector2(523, 650), 17, Color("#bbdad5"), 3)
	realm.size = Vector2(490, 26)
	realm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


# ---------- 中央人物与动效 ----------

func _draw_actor() -> void:
	var x := 768.0
	var tm := _time
	for n in 40:
		var a := n * 71.4
		var u := fmod(tm * 0.075 + n * 0.237, 1.0)
		var c := Color("#ffe2a4") if n % 3 != 0 else Color("#b3f5e5")
		c.a = 0.75 * sin(u * PI)
		var px := floorf(x + 202 * sin(a + u * 0.24))
		var py := floorf(555 - 290 * u)
		_actor.draw_rect(Rect2(px, py, 3, 3), c)
		if n % 6 == 0:
			_actor.draw_rect(Rect2(px - 3, py + 1, 9, 1), c)
			_actor.draw_rect(Rect2(px + 1, py - 3, 1, 9), c)
	var pulse := maxf(0.0, 1.0 - (tm - _spark) / 1.15)
	_ellipse(Vector2(x, 556), Vector2(99, 12), Color("#141522a6"), true)
	_ellipse(Vector2(x, 554), Vector2(108 + pulse * 26, 12), Color("#e4d898aa"), false)
	_ellipse(Vector2(x, 554), Vector2(122 + pulse * 26, 16), Color("#ffe2a684"), false)
	_actor.draw_texture_rect(_sprite, Rect2(572, 169 + roundf(sin(tm * 1.7) * 4), 392, 392), false)


func _ellipse(center: Vector2, radius: Vector2, color: Color, filled: bool) -> void:
	var pts := PackedVector2Array()
	for i in 49:
		var t := TAU * i / 48.0
		pts.append(center + Vector2(cos(t) * radius.x, sin(t) * radius.y))
	if filled:
		_actor.draw_colored_polygon(pts, color)
	else:
		_actor.draw_polyline(pts, color, 2.0)


# ---------- 背景（按样张 creation.js 的 landscape() 拼接，768×432 后放大 2 倍） ----------

static func backdrop() -> ImageTexture:
	if _backdrop_cache == null:
		_backdrop_cache = ImageTexture.create_from_image(_paint_backdrop())
	return _backdrop_cache


static func _layer(id: String) -> Image:
	var img: Image = (load(DIR + id + ".png") as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	return img


static func _box(g: Image, x: float, y: float, w: float, h: float, c: Color) -> void:
	var x0 := maxi(0, floori(x))
	var y0 := maxi(0, floori(y))
	var x1 := mini(g.get_width(), floori(x) + int(w))
	var y1 := mini(g.get_height(), floori(y) + int(h))
	if c.a >= 1.0:
		if x1 > x0 and y1 > y0:
			g.fill_rect(Rect2i(x0, y0, x1 - x0, y1 - y0), c)
		return
	for py in range(y0, y1):
		for px in range(x0, x1):
			g.set_pixel(px, py, g.get_pixel(px, py).blend(c))


static func _glow(g: Image, cx: float, cy: float, r: float, c: Color) -> void:
	for py in range(maxi(0, floori(cy - r)), mini(g.get_height(), ceili(cy + r))):
		for px in range(maxi(0, floori(cx - r)), mini(g.get_width(), ceili(cx + r))):
			var d := Vector2(px - cx, py - cy).length() / r
			if d < 1.0:
				g.set_pixel(px, py, g.get_pixel(px, py).blend(Color(c, c.a * (1.0 - d))))


static func _paint_backdrop() -> Image:
	var seed_state := [357]
	var rand := func() -> float:
		seed_state[0] = (seed_state[0] * 1664525 + 1013904223) & 0xffffffff
		return seed_state[0] / 4294967296.0
	var g := Image.create_empty(768, 432, false, Image.FORMAT_RGBA8)
	g.fill(Color("#090e19"))
	var sky := _layer("sky")
	sky.resize(768, 505, Image.INTERPOLATE_NEAREST)
	g.blend_rect(sky, Rect2i(0, 0, 768, 432), Vector2i.ZERO)
	var stars := _layer("stars")
	for i in 3:
		g.blend_rect(stars, Rect2i(Vector2i.ZERO, stars.get_size()), Vector2i(i * 256, 0))
	_glow(g, 384, 192, 166, Color("#ff9d5f94"))
	_glow(g, 470, 83, 78, Color("#ffc27070"))
	var moon := _layer("moon")
	var full := moon.get_region(Rect2i(0, 0, 48, 48))
	full.resize(50, 50, Image.INTERPOLATE_NEAREST)
	g.blend_rect(full, Rect2i(0, 0, 50, 50), Vector2i(445, 58))
	var crescent := moon.get_region(Rect2i(48, 16, 32, 32))
	crescent.resize(19, 19, Image.INTERPOLATE_NEAREST)
	g.blend_rect(crescent, Rect2i(0, 0, 19, 19), Vector2i(278, 107))
	for i in 43:
		var x: float = rand.call() * 768
		var y: float = 135 + rand.call() * 60
		_box(g, x, y, 10 + floori(rand.call() * 70), 1, Color("#ffd19942"))
		_box(g, x - 7, y + 2, floori(rand.call() * 40), 1, Color("#ffcccc40"))
	for row: Array in [["far", 170, 184], ["mid", 207, 28], ["near", 244, 104]]:
		var layer := _layer(row[0])
		var x := -int(row[2])
		while x < 768:
			g.blend_rect(layer, Rect2i(Vector2i.ZERO, layer.get_size()), Vector2i(x, row[1]))
			x += layer.get_width()
	for x: int in [279, 478, 502, 319]:
		var h := 20 + floori(rand.call() * 26)
		var c := Color("#443949") if x == 319 else Color("#342e40")
		var y := 266 - h
		_box(g, x, y, 8, h, c)
		_box(g, x - 2, y - 1, 12, 3, c)
		_box(g, x, y - 3, 5, 2, c)
		_box(g, x + 2, y - 6, 3, 3, c)
		_box(g, x + 1, y + 4, 1, h - 5, Color("#73606a78"))
	var ridge := func(x: int) -> int:
		return roundi(304 + sin(x * 0.047) * 7 + 8 * sin(x * 0.02) - maxf(0, 140 - absf(x - 384)) * 0.16)
	for x in 768:
		var y: int = ridge.call(x) + floori(rand.call() * 3)
		_box(g, x, y, 1, 432 - y, Color("#231f2e"))
		_box(g, x, y, 1, 2, Color("#8c5e4d"))
	for i in 240:
		var x := floori(rand.call() * 768)
		var y: int = ridge.call(x) + floori(rand.call() * 60)
		_box(g, x, y, floori(rand.call() * 13) + 1, 2, Color("#55405175"))
	var tiles := {"brick": _layer("brick"), "sand": _layer("sand"), "rock": _layer("rock")}
	for row in 10:
		for j in range(-6, 7):
			var x := 376 + j * 16
			var y := 286 + row * 16 + maxi(0, absi(j) - 3) * 5
			var src: Image = tiles["brick" if row < 1 else "sand" if row < 3 else "rock"]
			g.blend_rect(src, Rect2i(16 * ((j + 20) % 4), 0 if row == 0 else 64, 16, 16), Vector2i(x, y))
			_box(g, x, y, 16, 16, Color(14 / 255.0, 15 / 255.0, 33 / 255.0, minf(0.94, 0.22 + row * 0.15)))
	for i in 3:
		var x := 308 + i * 8
		var y := 288 - i * 5
		var w := 768 - 2 * x
		_box(g, x - 2, y - 1, w + 4, 7, Color("#171827"))
		_box(g, x, y, w, 4, Color("#785445"))
		_box(g, x, y, w, 1, Color("#efb674"))
		_box(g, x + 2, y + 1, w - 4, 1, Color("#ae7960"))
		for j in 12:
			_box(g, x + floori(rand.call() * w), y + 1, floori(rand.call() * 6), 1, Color("#422f3b"))
	for i in 9:
		var x := 331 + i * 12
		_box(g, x, 293, 7, 4, Color("#211f2c"))
		_box(g, x + 1, 293, 5, 1, Color("#ad8560"))
		_box(g, x + 5, 294, 1, 2, Color("#987153"))
	for x: int in [294, 467]:
		var y := 279
		_box(g, x, y, 7, 15, Color("#2f2631"))
		_box(g, x, y, 1, 13, Color("#c88c56"))
		_box(g, x - 2, y - 3, 11, 4, Color("#201f2d"))
		_box(g, x - 1, y - 8, 9, 5, Color("#a77250"))
		_box(g, x, y - 8, 7, 4, Color("#ffcf70"))
		_box(g, x - 3, y - 10, 13, 2, Color("#231e2a"))
		_box(g, x, y - 12, 7, 2, Color("#68403a"))
		_box(g, x + 3, y - 14, 1, 2, Color("#ffebac"))
		_glow(g, x + 3, y - 6, 22, Color("#ff8a3469"))
	var top := Color("#0b111d00")
	var mid := Color("#080f1f99")
	var bottom := Color("#080e1a")
	for y in range(275, 432):
		var t := (y - 275) / 157.0
		var c := top.lerp(mid, t / 0.4) if t < 0.4 else mid.lerp(bottom, (t - 0.4) / 0.6)
		_box(g, 0, y, 768, 1, c)
	for i in 32:
		var x: float = rand.call() * 768
		var y: float = rand.call() * 130
		_box(g, x - 1, y, 3, 1, Color("#ffe1b4"))
		_box(g, x, y - 1, 1, 3, Color("#ffe1b4"))
	return g
