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


func test_closing_by_button_waits_for_mouse_release() -> void:
	main._inv_panel.toggle()
	main._wait_release = false
	main._inv_panel._click_button("equip_close")
	assert_false(main.bag_open())
	assert_true(main._wait_release, "点叉的那次按住不会变成挖掘")
	_cleanup()


## 审查 0039 F1：从背包点“制作”到产出，全程不用反复开关背包；背包开着时世界（连同制作）仍然暂停。
func test_craft_from_bag_runs_to_finish_and_repeats() -> void:
	var inv: Inventory = main.cultivation.inventory
	var r: RecipeBook.Recipe = main.session.recipes.get_recipe("recipe.r01")
	inv.reset()
	for id in r.input_order:
		inv.add(id, int(r.inputs[id]) * 3)
	main._unhandled_input(_key("craft_panel"))
	main._inv_panel._click_button("craft")
	assert_false(main.bag_open(), "点制作即关背包")
	assert_true(main._craft_panel.visible)
	assert_false(main._modal_open(), "制作面板不暂停世界")
	var b: Button = main._craft_panel._rows["recipe.r01"]["craft"]
	b.pressed.emit()
	main._physics_process(0.05)
	var done: float = main.player.craft.elapsed
	assert_true(done > 0.0)
	# 中途开背包：暂停但不丢作业，两个面板不同时出现
	main._unhandled_input(_key("toggle_pack"))
	assert_false(main._craft_panel.visible)
	main._physics_process(0.05)
	assert_eq(main.player.craft.elapsed, done, "背包开着不推进")
	main._inv_panel._click_button("craft")
	_run_craft(r.seconds)
	assert_eq(inv.count(r.output_item), r.output_count, "做完一件")
	assert_eq(main.player.craft, null, "没勾连续制作就停下")
	# 连续制作：点一次做到材料用完
	main._craft_panel._repeat.button_pressed = true
	b.pressed.emit()
	_run_craft(r.seconds)
	assert_true(main.player.craft != null, "自动接着做")
	_run_craft(r.seconds)
	assert_eq(inv.count(r.output_item), r.output_count * 3)
	assert_eq(main.player.craft, null, "材料用完停下")
	main._unhandled_input(_key("ui_cancel"))
	assert_false(main._craft_panel.visible, "Esc 收起制作面板")
	_cleanup()


## 推进到刚好做完当前这一件。
func _run_craft(seconds: float) -> void:
	var job: CraftJob = main.player.craft
	for i in ceili(seconds / 0.05) + 2:
		if main.player.craft != job:
			return
		main._physics_process(0.05)


func test_open_chest_key_without_target_only_hints() -> void:
	main._unhandled_input(_key("open_chest"))
	assert_false(main._modal_open())
	_cleanup()
