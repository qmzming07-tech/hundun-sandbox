extends TestCase
## 审查 0033 F1：正式背包与岩匣界面（第三批 F 组）和 B3 的面板同一条模态规则：
## 打开时敌人、世界时间、采集额度都不推进，世界不接收输入；关闭后恢复。

const MainScene := preload("res://game/main.tscn")
var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new("user://test_store_bag_modal")
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


func _key(action: String) -> InputEventAction:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	return e


func test_bag_and_chest_pause_world_until_closed() -> void:
	assert_true(main._inv_panel.has_art())
	main.session.creatures_enabled = true
	var mob: Creature = main.creatures.spawn_at("creature.sand_crawler", main.body.center() + Vector2(4, 0))
	var cell := Vector2i(main.body.center().floor()) + Vector2i(1, 0)
	main.session.containers.create(cell, "item.rock_chest")
	for mode: String in ["bag", "chest"]:
		if mode == "bag":
			main._inv_panel.toggle()
		else:
			assert_true(main._try_open_chest(cell))
		assert_true(main.bag_open())
		assert_true(main._modal_open())
		var now: float = main.session.world_time
		mob.immune_left = 1.0
		main.cultivation.quota.value = 0.0
		main._physics_process(0.05)
		assert_eq(main.session.world_time, now, "%s：世界时间不走" % mode)
		assert_eq(mob.immune_left, 1.0, "%s：敌人不动" % mode)
		assert_eq(main.cultivation.quota.value, 0.0, "%s：额度不回" % mode)
		# 打开时世界不接收出手、跳跃等输入
		var before: int = main.grid.get_cell(cell.x, cell.y + 1)
		main._unhandled_input(_key("break_block"))
		main._unhandled_input(_key("toggle_fly"))
		main._physics_process(0.05)
		assert_eq(main.grid.get_cell(cell.x, cell.y + 1), before)
		assert_false(main.body.flying)
		# Esc 逐层关到底
		while main.bag_open():
			main._unhandled_input(_key("ui_cancel"))
		assert_false(main._modal_open())
		main._physics_process(0.05)
		assert_true(main.session.world_time > now, "%s：关闭后恢复" % mode)
		assert_true(mob.immune_left < 1.0)
		assert_true(main.cultivation.quota.value > 0.0)
	_cleanup()


func test_b_toggles_bag_off_while_open() -> void:
	main._unhandled_input(_key("craft_panel"))
	assert_true(main.bag_open())
	main._unhandled_input(_key("craft_panel"))
	assert_false(main.bag_open(), "背包开着时 B 仍能关掉它")
	_cleanup()


## 作者定（2026-12-22）：正式背包取代 B3 文字版行囊，I 与 B 同义，不再有第二套界面。
func test_i_and_b_open_the_same_bag() -> void:
	for open: String in ["toggle_pack", "craft_panel"]:
		for close: String in ["toggle_pack", "craft_panel"]:
			main._unhandled_input(_key(open))
			assert_true(main.bag_open(), "%s 打开正式背包" % open)
			assert_eq(main._journey, null)
			main._unhandled_input(_key(close))
			assert_false(main.bag_open(), "%s 关闭" % close)
	_cleanup()


func test_closing_by_button_folds_craft_panel_and_waits_for_mouse_release() -> void:
	main._inv_panel.toggle()
	main._craft_panel.visible = true
	main._wait_release = false
	main._inv_panel._click_button("equip_close")
	assert_false(main.bag_open())
	assert_false(main._craft_panel.visible, "点叉关闭时制作面板一起收起")
	assert_true(main._wait_release, "点叉的那次按住不会变成挖掘")
	_cleanup()


func test_open_chest_key_without_target_only_hints() -> void:
	main._unhandled_input(_key("open_chest"))
	assert_false(main._modal_open())
	_cleanup()
