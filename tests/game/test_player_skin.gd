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


func test_outfit_without_parts_and_unknown_ids_keep_original() -> void:
	skin.set_look(YUEBAI.merged({"hair": "以后的发色"}, true))
	assert_true(skin.texture(IDLE) == skin.art.texture(IDLE))
	if not PlayerSkin.can_recolor("hongling"):
		skin.set_look({"outfit": "hongling", "hair": "violet", "skin": "tea", "cloth": "lotus"})
		assert_true(skin.texture("char.player.idle") == skin.art.texture("char.player.idle"))


func test_every_option_has_art_or_tone() -> void:
	for o: Array in Look.OUTFITS:
		assert_true(PlayerSkin.OUTFIT_PREFIX.has(o[0]))
		assert_true((PlayerSkin.TONES["cloth"] as Dictionary).has(PlayerSkin.BASE_CLOTH[o[0]]))
	for g: Array in [["hair", Look.HAIRS], ["skin", Look.SKINS], ["cloth", Look.CLOTHS]]:
		for o: Array in g[1]:
			assert_true((PlayerSkin.TONES[g[0]] as Dictionary).has(o[0]), str(o))
