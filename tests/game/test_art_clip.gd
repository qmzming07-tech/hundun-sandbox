extends TestCase
## ArtManifest v1.2 扩展字段与 ArtClip 播放（逐帧时长、分段循环、收尾、事件帧），用真实第三批登记。

var art: ArtManifest


func before_each() -> void:
	art = ArtManifest.load_default()


func _clip(id: String) -> ArtClip:
	assert_true(art.has(id), "应有正式素材 %s" % id)
	return ArtClip.new(art, id)


func test_frame_hold_doubles_cast_frame_3() -> void:
	var c := _clip("char.player.cast")
	var fps := art.fps("char.player.cast")
	assert_eq(art.hold("char.player.cast", 3), 2)
	var ev := c.advance(3.0 / fps + 0.001)
	assert_eq(c.frame, 3)
	assert_true(ev.has(3), "cast 第 3 帧是出掌事件帧")
	c.advance(1.0 / fps)
	assert_eq(c.frame, 3, "第 3 帧停两倍时长")
	c.advance(1.0 / fps)
	assert_eq(c.frame, 4)


func test_non_loop_holds_last_and_finishes() -> void:
	var c := _clip("char.player.jump")
	assert_true(art.hold_last("char.player.jump"))
	c.advance(10.0)
	assert_eq(c.frame, art.frame_count("char.player.jump") - 1)
	assert_true(c.finished())


func test_loop_range_then_finish_range() -> void:
	var id := "fx.guard_rebuild"
	assert_eq(art.range_of(id, "loop_range"), Vector2i(0, 5))
	assert_eq(art.range_of(id, "finish_range"), Vector2i(6, 7))
	var c := _clip(id)
	var fps := art.fps(id)
	for k in 20:
		c.advance(1.0 / fps)
		assert_true(c.frame <= 5, "release 前只在 0–5 循环")
	c.release()
	assert_eq(c.frame, 6)
	var ev := c.advance(1.0 / fps + 0.001)
	assert_eq(c.frame, 7)
	assert_true(ev.has(7))
	c.advance(1.0)
	assert_true(c.finished())
	assert_eq(c.frame, 7)


func test_condense_release_range() -> void:
	var id := "char.player.condense"
	var c := _clip(id)
	c.advance(5.0)
	assert_true(c.frame <= 3 and not c.finished(), "持续段 0–3 循环")
	c.release()
	assert_eq(c.frame, 4)
	c.advance(5.0)
	assert_eq(c.frame, 5)
	assert_true(c.finished())


func test_rows_variants_order_slices_hurtbox() -> void:
	var streak := "fx.pickup_streak"
	assert_eq(art.name_index(streak, "row_order", "other"), 1)
	assert_eq(art.row_frame(streak, 1, 2), art.frames_per_row(streak) + 2)
	assert_eq(art.variant_frame("ui.gather_mark", "refine", 1), 3)
	assert_eq(art.variant_frame("ui.gather_mark", "nope", 0), -1)
	assert_eq(art.name_index("ui.ability", "order", "absorb"), 3)
	assert_eq(art.slice_ltrb("ui.bar_frame"), Vector4i(6, 3, 6, 3))
	assert_eq(art.hurtbox("creature.m01_chiji.charge"), Rect2(8, 14, 34, 17))
	assert_eq(art.hurtbox("creature.m01_chiji.death"), Rect2(), "化尘没有受击盒")
	assert_eq(art.ints("creature.m01_chiji.alert", "scrape_frames"), PackedInt32Array([2, 4]))


func test_every_batch03_entry_reaches_game_manifest() -> void:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://docs/art/batch-03/manifest.json"))
	assert_true(typeof(doc) == TYPE_DICTIONARY)
	# 后来重画的素材以新的交付清单为准，其余仍须与第三批一致
	var redrawn: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://docs/art/run-v2/manifest.json"))
	assert_true(typeof(redrawn) == TYPE_DICTIONARY)
	(doc as Dictionary).merge(redrawn as Dictionary, true)
	for aid in (doc as Dictionary).keys():
		assert_true(art.has(aid), "第三批 %s 应已发布到 assets/game" % aid)
		var want: Dictionary = doc[aid]
		for k in want.keys():
			if k == "colors":
				continue
			assert_eq(str(art.spec(aid).get(k)), str(want[k]), "%s.%s 参数应与交付清单一致" % [aid, k])
