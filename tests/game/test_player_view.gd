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
	pv.velocity = Vector2(PlayerView.RUN_STRIDE_PX * 12.0 / 16.0, 0)   # 倍率正好 1
	pv._advance(0.0)
	assert_eq(pv.anim, "run")
	pv._advance(1.0 / 12.0 * 9.5)   # 8 帧 12 fps，循环后回到第 1 帧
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
	# 满速 14 格/秒 = 224 像素/秒，着地脚每帧后移 9 像素 → 约 24.9 帧/秒，是 12 FPS 的约 2.07 倍
	assert_true(absf(pv.anim_rate() - 224.0 / 108.0) < 0.01, "跑速对上步幅，脚不打滑")
	pv.velocity = Vector2(1, 0)
	assert_eq(pv.anim_rate(), PlayerView.RUN_RATE_MIN, "起步很慢时不低于下限")
	pv.on_floor = false
	pv.velocity = Vector2(0, 5)
	pv._advance(0.0)
	assert_eq(pv.anim_rate(), 1.0, "非跑步动画按原速")
