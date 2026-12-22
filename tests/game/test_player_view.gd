extends TestCase
## 主角动画的状态选择、一次性动作、朝向与锚点对齐（不渲染，只测逻辑）。

var pv: PlayerView


func before_each() -> void:
	pv = PlayerView.new()
	pv.art = ArtManifest.load_default()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(pv):
		pv.free()


func test_art_present() -> void:
	assert_true(pv.has_art(), "assets/game 里应有主角素材与登记")


func test_outfits_share_layout() -> void:
	# 两套衣装的动作必须齐全，版式、帧率、挂点逐项相同，切换时不跳、不打滑
	for name in ["idle", "walk", "run", "turn", "jump", "fall", "land", "fly", "fly_fast", "cast", "lift", "absorb",
			"condense", "meditate_in", "meditate", "guard", "hurt", "hurt_heavy"]:
		assert_true(pv.art.has("char.player_yuebai." + name), name)
		assert_eq(pv.art.spec("char.player_yuebai." + name), pv.art.spec("char.player." + name), name)


func test_outfit_switches_art_and_falls_back() -> void:
	pv.skin.set_look({"outfit": "yuebai", "hair": "ink", "skin": "warm_jade", "cloth": "frost_blue"})
	assert_true(pv.has_art())
	assert_eq(pv._prefix(), "char.player_yuebai.")
	pv.skin.set_look({"outfit": "没有的衣装", "hair": "ink", "skin": "warm_jade", "cloth": "frost_blue"})
	assert_eq(pv._prefix(), "char.player.", "不认识的衣装按红绫显示")


func test_state_anim() -> void:
	pv.on_floor = true
	assert_eq(pv.state_anim(), "idle")
	pv.velocity = Vector2(10, 0)
	assert_eq(pv.state_anim(), "run")
	pv.on_floor = false
	pv.velocity = Vector2(0, -5)
	assert_eq(pv.state_anim(), "jump")
	pv.velocity = Vector2(0, 5)
	assert_eq(pv.state_anim(), "fall")
	pv.flying = true
	pv.velocity = Vector2(30, 0)
	assert_eq(pv.state_anim(), "fly")
	pv.velocity = Vector2(100, 0)
	assert_eq(pv.state_anim(), "fly_fast")


func test_facing_follows_velocity() -> void:
	pv.on_floor = true
	pv.velocity = Vector2(-10, 0)
	pv._advance(0.016)
	assert_eq(pv.facing, -1)
	pv.velocity = Vector2.ZERO
	pv._advance(0.016)
	assert_eq(pv.facing, -1, "停下后保持原朝向")


func test_loop_and_frames() -> void:
	pv.on_floor = true
	var fps := pv.art.fps("char.player.run")
	pv.velocity = Vector2(PlayerView.RUN_STRIDE_PX * fps / 16.0, 0)   # 倍率正好 1
	pv._advance(0.0)
	assert_eq(pv.anim, "run")
	pv._advance(1.0 / fps * 13.5)   # 12 帧循环，第 13 帧回到第 1 帧
	assert_eq(pv.frame, 1)


func test_cast_plays_once_then_returns() -> void:
	pv.on_floor = true
	pv._advance(0.0)
	pv.play_once("cast", -1)
	assert_eq(pv.anim, "cast")
	assert_eq(pv.facing, -1, "出手朝向目标")
	# 时长按登记算：各帧 frame_hold 之和 / fps（第三批 cast 8 帧、第 3 帧停两倍）
	var id := "char.player.cast"
	var units := 0
	for i in pv.art.frame_count(id):
		units += pv.art.hold(id, i)
	var total := float(units) / pv.art.fps(id)
	pv._advance(total * 0.6)
	assert_eq(pv.anim, "cast")
	pv._advance(total * 0.5)
	assert_eq(pv.anim, "idle", "一次性动作播完回到状态动画")


func test_ground_anchor_puts_feet_on_box_bottom() -> void:
	pv.on_floor = true
	pv._advance(0.0)
	var o := pv.frame_offset()
	var anchor := pv.art.vec2("char.player.idle", "anchor_px", Vector2.ZERO)
	assert_eq(o.y + anchor.y, pv.size_px.y, "脚底基准应落在碰撞盒底边")
	assert_eq(o.x + anchor.x, pv.size_px.x * 0.5, "水平居中")


func test_sonic_boom_once_on_entering_fast_flight() -> void:
	pv.flying = true
	pv.velocity = Vector2(30, 0)
	pv._advance(0.1)
	assert_false(pv.boom_active())
	pv.velocity = Vector2(100, 0)
	pv._advance(0.016)
	assert_eq(pv.anim, "fly_fast")
	assert_true(pv.boom_active(), "进入高速时触发音爆")
	assert_eq(pv.boom_facing, 1)
	pv._advance(0.55)
	assert_false(pv.boom_active(), "6 帧按 12 FPS 约 0.5 秒播完即消失")
	# 立刻掉回普通再进高速：间隔不足不连发
	pv.velocity = Vector2(30, 0)
	pv._advance(0.016)
	pv.velocity = Vector2(-100, 0)
	pv._advance(0.016)
	assert_false(pv.boom_active(), "两次音爆至少相隔 BOOM_MIN_GAP")
	pv.velocity = Vector2(-30, 0)
	pv._advance(0.7)
	pv.velocity = Vector2(-100, 0)
	pv._advance(0.016)
	assert_true(pv.boom_active())
	assert_eq(pv.boom_facing, -1, "向左飞时翻转")


func test_run_rate_follows_speed() -> void:
	pv.on_floor = true
	pv.velocity = Vector2(14, 0)
	pv._advance(0.0)
	assert_eq(pv.anim, "run")
	# 满速 14 格/秒 = 224 像素/秒，大步跑着地脚每帧后移 8 像素 → 28 帧/秒，正好是登记帧率
	assert_true(absf(pv.anim_rate() - 1.0) < 0.01, "跑速对上步幅，脚不打滑")
	# 一个循环两步；步频过高会显得腿乱蹬（作者 2026-12-22 反馈，原来每秒约 9 步）
	var steps := pv.art.fps("char.player.run") * pv.anim_rate() * 2.0 / pv.art.frame_count("char.player.run")
	assert_true(steps < 5.0, "满速时每秒不超过 5 步")
	pv.velocity = Vector2(1, 0)
	assert_eq(pv.anim_rate(), PlayerView.RUN_RATE_MIN, "起步很慢时不低于下限")
	pv.on_floor = false
	pv.velocity = Vector2(0, 5)
	pv._advance(0.0)
	assert_eq(pv.anim_rate(), 1.0, "非跑步动画按原速")


func test_walk_below_walk_max_then_run() -> void:
	pv.on_floor = true
	pv.velocity = Vector2(2, 0)
	pv._advance(0.016)
	assert_eq(pv.anim, "walk")
	assert_true(absf(pv.anim_rate() - 32.0 / (PlayerView.WALK_STRIDE_PX * 8.0)) < 0.01, "走路按 4 像素步幅放慢或加快")
	pv.velocity = Vector2(8, 0)
	pv._advance(0.016)
	assert_eq(pv.anim, "run")


func test_land_once_and_move_cancels() -> void:
	pv.on_floor = false
	pv.velocity = Vector2(0, 5)
	pv._advance(0.016)
	assert_eq(pv.anim, "fall")
	pv.on_floor = true
	pv.velocity = Vector2.ZERO
	pv._advance(0.016)
	assert_eq(pv.anim, "land", "着地瞬间播落地")
	pv.velocity = Vector2(8, 0)
	pv._advance(0.016)
	assert_eq(pv.anim, "run", "移动立即打断落地")


func test_turn_on_ground_flip_only() -> void:
	pv.on_floor = true
	pv.velocity = Vector2(8, 0)
	pv._advance(0.2)
	pv.velocity = Vector2(-8, 0)
	pv._advance(0.016)
	assert_eq(pv.anim, "turn")
	assert_eq(pv.facing, -1)
	pv._advance(0.2)
	assert_eq(pv.anim, "run", "约 0.12 秒后回到跑")


func test_priority_hurt_over_cast() -> void:
	pv.on_floor = true
	pv._advance(0.0)
	pv.play_once("hurt")
	pv.play_once("cast")
	assert_eq(pv.anim, "hurt", "低优先级的出掌不打断受伤")
	pv.play_once("hurt_heavy")
	assert_eq(pv.anim, "hurt_heavy", "重伤打断受伤")


func test_jump_holds_last_until_fall() -> void:
	pv.on_floor = false
	pv.velocity = Vector2(0, -10)
	pv._advance(0.016)
	assert_eq(pv.anim, "jump")
	pv._advance(2.0)
	assert_eq(pv.frame, pv.art.frame_count("char.player.jump") - 1, "上升时停在末帧")
	pv.velocity = Vector2(0, 3)
	pv._advance(0.016)
	assert_eq(pv.anim, "fall")


func test_condense_loop_then_release() -> void:
	pv.on_floor = true
	pv.activity = "condense"
	pv._advance(0.016)
	assert_eq(pv.anim, "condense")
	for i in 30:
		pv._advance(0.05)
		assert_true(pv.frame <= 3, "按住时循环 0–3")
	pv.activity = ""
	pv._advance(0.016)
	assert_eq(pv.anim, "condense", "松手后先播完 4–5")
	assert_true(pv.frame >= 4)
	pv._advance(0.5)
	assert_eq(pv.anim, "idle")


func test_meditate_in_then_meditate() -> void:
	pv.on_floor = true
	pv._advance(0.016)
	pv.activity = "convert"
	pv._advance(0.016)
	assert_eq(pv.anim, "meditate_in")
	pv._advance(1.0)
	assert_eq(pv.anim, "meditate")


func test_feet_stay_on_ground_across_ground_anims() -> void:
	# 所有地面动作的脚底都对准碰撞盒底边（避免切换时脚底跳动）
	for name in ["idle", "walk", "run", "turn", "land", "lift", "cast", "guard", "hurt", "hurt_heavy", "absorb",
			"condense", "meditate_in", "meditate"]:
		assert_true(pv.is_ground_anim(name), name)
		var o := pv.frame_offset_of(name)
		var a := pv.art.vec2("char.player." + name, "anchor_px", Vector2.ZERO)
		assert_eq(o.y + a.y, pv.size_px.y, "%s 脚底对齐" % name)
	for name in ["jump", "fall", "fly", "fly_fast"]:
		assert_false(pv.is_ground_anim(name), name)
		var c := pv.art.vec2("char.player." + name, "body_center_px", Vector2.ZERO)
		var idle_c := pv.art.vec2("char.player.idle", "body_center_px", Vector2.ZERO)
		assert_eq(pv.frame_offset_of(name) + c, pv.frame_offset_of("idle") + idle_c, "%s 身体中心与地面动作一致，落地不跳" % name)


func test_attached_fx_follow_cast_hands_and_flip() -> void:
	pv.on_floor = true
	pv._advance(0.016)
	pv.facing = 1
	var right := pv.art_point("cast", "hands_px", Vector2.ZERO)
	pv.facing = -1
	var left := pv.art_point("cast", "hands_px", Vector2.ZERO)
	assert_eq(right.x - pv.size_px.x * 0.5, pv.size_px.x * 0.5 - left.x, "掌心随朝向镜像")
	pv.attach_fx("fx.condense")
	assert_true(pv.attached_ids().has("fx.condense"))
	pv.drop_fx("fx.condense")
	assert_false(pv.attached_ids().has("fx.condense"))
