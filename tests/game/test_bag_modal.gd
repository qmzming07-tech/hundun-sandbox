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
