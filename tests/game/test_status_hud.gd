extends TestCase
## 正式状态区（第三批 E/G 组）：境界环档位、快捷格状态、损失段追赶、图标与能力索引、逻辑坐标贴边。

var hud: StatusHud


func before_each() -> void:
	hud = StatusHud.new()
	hud.art = ArtManifest.load_default()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(hud):
		hud.free()


func test_has_art() -> void:
	assert_true(hud.has_art())


func test_ring_steps() -> void:
	assert_eq(StatusHud.ring_step(0.0), 0, "零进度为空环（ui.realm_ring_fill 第 0 帧留空）")
	assert_eq(StatusHud.ring_step(0.5), 8)
	assert_eq(StatusHud.ring_step(1.0), 16)
	assert_eq(StatusHud.ring_step(1.7), 16)
	assert_eq(hud.art.frame_count("ui.realm_ring_fill") - 1, 16)


func test_slot_states_follow_state() -> void:
	hud.tier = PowerTier.Tier.RESTRAINED
	assert_eq(hud.slot_state(0), 1, "收敛档选中")
	hud.tier = PowerTier.Tier.FULL
	assert_eq(hud.slot_state(1), 1)
	hud.tier = PowerTier.Tier.RESTRAINED
	hud.full_ready = false
	assert_eq(hud.slot_state(1), 2, "全力冷却中不可用")
	hud.stones = 0
	assert_eq(hud.slot_state(4), 2, "没有灵石不能炼化")
	hud.stones = 3
	hud.activity = "refine"
	assert_eq(hud.slot_state(4), 1)
	hud.holding = true
	assert_eq(hud.slot_state(2), 1)
	assert_eq(hud.selected_ability_text(), "化尘 · 收敛")


func test_ability_slots_map_to_atlas_order() -> void:
	for s: Dictionary in StatusHud.HOTBAR:
		if s.has("ability"):
			assert_true(hud.art.name_index("ui.ability", "order", str(s["ability"])) >= 0, "ui.ability 里应有 %s" % s["ability"])


func test_item_icons_exist_for_all_g_items() -> void:
	for id in ["item.lingshi.low", "item.lingshi.mid", "item.lingshi.high", "item.weathered_sand", "item.rock_brick",
			"item.xingyun_robe", "item.storage_bag", "item.rock_chest"]:
		assert_true(hud.art.has(id), id)
		assert_eq(hud.art.frame_size(id), Vector2i(24, 24))


func test_lost_segment_lags_then_catches_up() -> void:
	hud.max_guard = 100.0
	hud.guard = 100.0
	hud._canvas = Control.new()
	hud.refresh(0.0)
	hud.guard = 40.0
	hud.refresh(0.1)
	assert_true(hud.lost_ratio(0) > 0.9, "刚损失的长度先保留")
	for i in 20:
		hud.refresh(0.1)
	assert_eq(hud.lost_ratio(0), 0.4, "追上当前值")
	hud.guard = 80.0
	hud.refresh(0.1)
	assert_eq(hud.lost_ratio(0), 0.8, "回升时直接跟上")
	hud._canvas.free()
