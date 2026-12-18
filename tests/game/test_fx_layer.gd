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


func test_charge_frame_reaches_last() -> void:
	assert_eq(FxLayer.charge_frame(0.0, 6), 0)
	assert_eq(FxLayer.charge_frame(0.5, 6), 3)
	assert_eq(FxLayer.charge_frame(0.99, 6), 5)
	assert_eq(FxLayer.charge_frame(1.0, 6), 5, "进度满时停在末帧凝光")
	assert_eq(FxLayer.charge_frame(2.0, 6), 5)
	assert_eq(FxLayer.charge_frame(-1.0, 6), 0)


func test_rank_null_centered_on_cell() -> void:
	var fx := FxLayer.new()
	fx.art = ArtManifest.load_default()
	fx.resisted(Vector2i(10, 4), 0)
	assert_eq(fx.count(), 1)
	var f: FxLayer.Fx = fx._fx[0]
	var fs := Vector2(fx.art.frame_size("fx.rank_null"))
	assert_eq(fs, Vector2(48, 48), "第二批 rank_null 为 48×48 帧")
	assert_eq(f.pos + fs * 0.5, Vector2(10.5, 4.5) * 16.0, "按半帧居中到格子中心")
	fx.resisted(Vector2i(11, 4), 0)
	assert_eq(fx.count(), 1, "附近已有同类特效时不重复")
	fx.resisted(Vector2i(20, 4), 0)
	assert_eq(fx.count(), 2)
	fx.free()


func test_guarded_flips_by_side() -> void:
	var fx := FxLayer.new()
	fx.art = ArtManifest.load_default()
	fx.guarded(Vector2(100, 100), 200.0)
	fx.guarded(Vector2(100, 100), 0.0)
	var guards: Array[FxLayer.Fx] = []
	for f in fx._fx:
		if f.art_id == "fx.rank_guard":
			guards.append(f)
	assert_eq(guards.size(), 2)
	assert_eq(fx.count(), 4, "每次另垫一圈灵光环")
	var right := guards[0]
	var left := guards[1]
	assert_false(right.flip, "右侧来袭用原图")
	assert_true(left.flip, "左侧来袭水平翻转")
	# 阶段 3 试玩反馈：放大、放慢，仍以身体中心为中心
	assert_eq(right.scale, FxLayer.GUARD_SCALE)
	assert_eq(right.pos, Vector2(100, 100) - Vector2(32, 32) * FxLayer.GUARD_SCALE, "身体中心减半帧（按放大后）")
	assert_eq(fx._center_of(right), Vector2(100, 100))
	assert_true(right.life >= 0.8, "至少显示 0.8 秒（原来 0.5 秒）")
	fx.advance(right.life + 0.05)
	assert_eq(fx.count(), 0, "播完即清除")
	fx.free()


func test_scorch_dedupe_and_cap() -> void:
	var fx := FxLayer.new()
	fx.art = ArtManifest.load_default()
	fx.scorch(Vector2i(0, 0))
	fx.scorch(Vector2i(0, 0))
	assert_eq(fx.decal_count(), 1, "同一处不叠焦痕")
	for i in FxLayer.MAX_DECALS + 20:
		fx.scorch(Vector2i(i * 4, 0))
	assert_eq(fx.decal_count(), FxLayer.MAX_DECALS, "超过上限时丢掉最早的")
	fx.clear()
	assert_eq(fx.decal_count(), 0)
	fx.free()


func test_scorch_chance_peaks_at_center() -> void:
	var r := 11.5
	assert_eq(PowerController.scorch_chance(0.0, r), PowerController.SCORCH_CHANCE_CENTER)
	assert_true(PowerController.scorch_chance(r * 0.5, r) < PowerController.scorch_chance(1.0, r))
	assert_eq(PowerController.scorch_chance(r, r), 0.0, "边缘不留")
	assert_eq(PowerController.scorch_chance(r + 3.0, r), 0.0)
	# 整片圆盘平均约 4%（中心值的三分之一）
	var sum := 0.0
	var n := 0
	for y in range(-12, 13):
		for x in range(-12, 13):
			var d := Vector2(x, y).length()
			if d <= r:
				sum += PowerController.scorch_chance(d, r)
				n += 1
	assert_true(absf(sum / n - 0.04) < 0.006, "平均概率约 4%%，实际 %.3f" % (sum / n))


func test_ember_floats_up_and_glows() -> void:
	var fx := FxLayer.new()
	fx.art = ArtManifest.load_default()
	fx._ember(Vector2(100, 100), Vector2(0, -60))
	var f: FxLayer.Fx = fx._fx[0]
	assert_true(f.gravity < 0.0, "余烬上浮，和下落的碎石分开")
	assert_true(f.color.r > 1.0, "余烬提亮")
	fx.free()
