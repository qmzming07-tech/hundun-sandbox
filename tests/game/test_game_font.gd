extends TestCase
## 界面字体：用字清单里的字都画了，字号只用字格的整数倍，默认主题就是正文。


func _han(path: String) -> String:
	var out := ""
	for line in FileAccess.get_file_as_string(path).split("\n"):
		if line.begins_with("#"):
			continue
		for c in line:
			if c.unicode_at(0) > 0x20:
				out += c
	return out


func _missing(font: Font, chars: String) -> String:
	var own: FontFile = font.duplicate()      # 去掉后备，只看它自己有没有
	own.fallbacks = [] as Array[Font]
	var out := ""
	for c in chars:
		if not own.has_char(c.unicode_at(0)):
			out += c
	return out


func test_every_listed_char_is_drawn() -> void:
	assert_eq(_missing(GameFont.BODY, _han("res://art/fonts/charset-ui.txt")), "", "正文缺字")
	var title := ""
	for c in _han("res://art/fonts/charset-title.txt"):
		if c.unicode_at(0) >= 0x4E00 and c.unicode_at(0) < 0xA000:
			title += c
	assert_true(title.length() >= 70)
	assert_eq(_missing(GameFont.TITLE, title + "0123456789"), "", "标题缺字")
	assert_eq(_missing(GameFont.DIGIT, "0123456789./%+-"), "", "小数字缺字")
	for s: Dictionary in StatusHud.HOTBAR:
		assert_eq(_missing(GameFont.DIGIT, str(s.get("key", ""))), "", "快捷键缺字")


## 名字里什么字都可能有：标题与小数字先退到正文，正文再退到系统字体。
func test_fallback_chain() -> void:
	assert_eq(GameFont.TITLE.fallbacks, [GameFont.BODY] as Array[Font])
	assert_eq(GameFont.DIGIT.fallbacks, [GameFont.BODY] as Array[Font])
	assert_true(GameFont.BODY.allow_system_fallback)
	assert_eq(_missing(GameFont.BODY, "鑫淼龘"), "")


func test_sizes_land_on_the_pixel_grid() -> void:
	assert_eq(GameFont.TITLE_PX % 24, 0)
	assert_eq(GameFont.BODY_PX % 12, 0)
	assert_eq(GameFont.DEBUG_PX % 12, 0)
	assert_eq(GameFont.DIGIT_PX % 8, 0)
	for f: FontFile in [GameFont.TITLE, GameFont.BODY, GameFont.DIGIT]:
		assert_eq(f.antialiasing, TextServer.FONT_ANTIALIASING_NONE)
		assert_eq(f.hinting, TextServer.HINTING_NONE)
		assert_eq(f.subpixel_positioning, TextServer.SUBPIXEL_POSITIONING_DISABLED)
	assert_eq(GameFont.BODY.get_string_size("荒星", HORIZONTAL_ALIGNMENT_LEFT, -1, GameFont.BODY_PX).x, 48.0)


func test_default_theme_is_body() -> void:
	var theme := ThemeDB.get_project_theme()
	assert_eq(theme.default_font, GameFont.BODY)
	assert_eq(theme.default_font_size, GameFont.BODY_PX)


## 界面脚本不写死字号，也不再取引擎默认字体。
func test_scripts_use_the_constants() -> void:
	var bad := RegEx.create_from_string("fallback_font|\"font_size\", \\d|font_size = \\d")
	for dir: String in ["res://game/ui", "res://game/world", "res://game/creature"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd"):
				assert_true(bad.search(FileAccess.get_file_as_string(dir + "/" + f)) == null, f)


func test_journey_panel_is_centred() -> void:
	var p := JourneyPanel.new()
	assert_true(is_equal_approx(p._box.anchor_left, 0.14) and is_equal_approx(p._box.anchor_top, 0.12))
	p.free()
