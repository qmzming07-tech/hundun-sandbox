extends TestCase
## 换色：默认用原图，换了只动对应部位；没有分层图的衣装保持原图；创角页给出的外观都有对应代表色。

const YUEBAI := {"outfit": "yuebai", "hair": "ink", "skin": "warm_jade", "cloth": "frost_blue"}
const IDLE := "char.player_yuebai.idle"

var skin: PlayerSkin


func before_each() -> void:
	skin = PlayerSkin.new(ArtManifest.load_default())


func test_default_is_original_art() -> void:
	assert_true(skin.texture("char.player.idle") == skin.art.texture("char.player.idle"))
	skin.set_look(YUEBAI)
	assert_true(skin.texture(IDLE) == skin.art.texture(IDLE))


func test_recolor_touches_only_its_part() -> void:
	skin.set_look(YUEBAI.merged({"cloth": "cinnabar"}, true))
	var was := skin.art.texture(IDLE).get_image()
	var now := skin.texture(IDLE).get_image()
	var parts := skin.art.texture(IDLE + PlayerSkin.PARTS).get_image()
	var changed := 0
	for y in was.get_height():
		for x in was.get_width():
			assert_eq(now.get_pixel(x, y).a8, was.get_pixel(x, y).a8)
			if parts.get_pixel(x, y).to_html() == "0000ffff":
				changed += 1 if now.get_pixel(x, y) != was.get_pixel(x, y) else 0
			elif was.get_pixel(x, y).a8 > 0:
				assert_eq(now.get_pixel(x, y).to_html(), was.get_pixel(x, y).to_html())
	assert_true(changed > 1000)


func test_unknown_ids_keep_original() -> void:
	skin.set_look(YUEBAI.merged({"hair": "以后的发色"}, true))
	assert_true(skin.texture(IDLE) == skin.art.texture(IDLE))


## 两套衣装的每个动作：三个部位的每个像素都能换到所选色阶里，没有残留的基准色，其余部位不动。
func test_every_action_swaps_without_leftovers() -> void:
	for outfit: String in PlayerSkin.OUTFIT_PREFIX:
		skin.set_look({"outfit": outfit, "hair": "frost_white", "skin": "umber", "cloth": "cinnabar"})
		var want := {}
		for g: Array in [["hair", "frost_white", 0xff0000ff], ["skin", "umber", 0x00ff00ff], ["cloth", "cinnabar", 0x0000ffff]]:
			want[g[2]] = PlayerSkin.ramp(g[0], g[1]).map(func(c: String) -> int: return Color(c).to_rgba32())
		for a in PlayerSkin.ANIMS:
			var id := skin.prefix() + a
			var parts := skin.art.texture(id + PlayerSkin.PARTS)
			assert_true(parts != null, id)
			var mk := _pixels(parts)
			var was := _pixels(skin.art.texture(id))
			var now := _pixels(skin.texture(id))
			var bad := 0
			for i in mk.size():
				if want.has(mk[i]):
					bad += 0 if now[i] in want[mk[i]] else 1
				elif now[i] != was[i]:
					bad += 1
			assert_eq(bad, 0, id)


func _pixels(t: Texture2D) -> PackedInt64Array:
	var img := t.get_image()
	img.convert(Image.FORMAT_RGBA8)
	var d := img.get_data()
	var out := PackedInt64Array()
	out.resize(d.size() / 4)
	for i in out.size():
		out[i] = d[i * 4] << 24 | d[i * 4 + 1] << 16 | d[i * 4 + 2] << 8 | d[i * 4 + 3]
	return out


func test_every_option_has_a_ramp() -> void:
	for o: Array in Look.OUTFITS:
		assert_true(PlayerSkin.OUTFIT_PREFIX.has(o[0]))
		assert_true(PlayerSkin.can_recolor(o[0]))
		assert_false(PlayerSkin.ramp("cloth", PlayerSkin.BASE_CLOTH[o[0]]).is_empty())
	for g: Array in [["hair", Look.HAIRS], ["skin", Look.SKINS], ["cloth", Look.CLOTHS]]:
		for o: Array in g[1]:
			assert_false(PlayerSkin.ramp(g[0], o[0]).is_empty(), str(o))
