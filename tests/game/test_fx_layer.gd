extends TestCase
## 特效层：材质换色只用方块自己的颜色、保持透明度；数量有上限。


func test_recolor_maps_to_ramp_only() -> void:
	var img := Image.create(4, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, Color("#6e5e55"))
	img.set_pixel(1, 0, Color("#8a786b"))
	img.set_pixel(2, 0, Color("#c9bba9"))
	img.set_pixel(3, 0, Color(0, 0, 0, 0))
	var ramp := PackedColorArray([Color("#202020"), Color("#606060"), Color("#a0a0a0"), Color("#e0e0e0")])
	var out := FxLayer.recolor(img, ramp).get_image()
	for x in 3:
		assert_true(ramp.has(Color(out.get_pixel(x, 0), 1.0)), "第 %d 格应换成色阶里的颜色" % x)
	assert_eq(out.get_pixel(3, 0).a, 0.0, "透明保持透明")
	assert_true(out.get_pixel(0, 0).get_luminance() < out.get_pixel(2, 0).get_luminance(), "亮度顺序不变")


func test_fx_cap() -> void:
	var fx := FxLayer.new()
	fx.art = ArtManifest.load_default()
	for i in FxLayer.MAX_FX + 200:
		fx.dissolve(Vector2i(i, 0), 0, Vector2.ZERO, true)
	assert_true(fx.count() <= FxLayer.MAX_FX)
	fx.advance(5.0)
	assert_eq(fx.count(), 0, "全部播完后清空")
	fx.free()
