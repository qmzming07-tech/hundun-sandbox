extends TestCase
## B2 制作面板与放置接进主场景：面板按库存显示原因、点击开始制作、取消不扣、完成入包；
## 放置只列可放置物品且消耗随身包；存档时进行中的制作不进档，读档后作业作废、材料都在。

const STORE_ROOT := "user://test_store_craft"
const MainScene := preload("res://game/main.tscn")
const SAND := "item.weathered_sand"
const BRICK := "item.rock_brick"

var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


func _steps(seconds: float) -> void:
	for i in ceili(seconds * 60.0) + 1:
		main.session.step(1.0 / 60.0, {})


func test_place_choices_are_items_and_panel_lists_all_recipes() -> void:
	# B2c1 起设施与岩匣也能放置；顺序按物品表
	var want: Array[String] = []
	for item: Dictionary in main.data.table("items"):
		var id := str(item["id"])
		if id in [SAND, BRICK, "item.rock_chest", "item.spirit_lamp", "item.rest_altar"]:
			want.append(id)
	assert_eq(main._place_choices, want, "只列可放置的物品（方块、设施、岩匣）")
	var panel: CraftPanel = main._craft_panel
	assert_eq(panel._rows.size(), main.session.recipes.ids().size())
	_cleanup()


func test_row_text_shows_reason() -> void:
	var r: RecipeBook.Recipe = main.session.recipes.get_recipe("recipe.r07")
	var inv: Inventory = main.cultivation.inventory
	inv.reset()
	inv.add(BRICK, 6)
	var t := CraftPanel.row_text(r, CraftRule.check(r, inv, main.player.rank), main.data)
	assert_true(t.contains("缺 2") and t.contains("缺料"), t)
	_cleanup()


func test_click_craft_cancel_and_finish() -> void:
	var inv: Inventory = main.cultivation.inventory
	inv.reset()
	inv.add(SAND, 2)
	main._on_craft_requested("recipe.r01")
	assert_true(main.player.craft != null, "开始制作")
	main._craft_panel.cancel_requested.emit()
	assert_eq(main.player.craft, null)
	_steps(2.0)
	assert_eq(inv.carry.tally(), {SAND: 2}, "取消不扣")
	main._on_craft_requested("recipe.r01")
	_steps(2.0)
	assert_eq(inv.carry.tally(), {SAND: 1, BRICK: 1})
	_cleanup()


func test_save_mid_craft_then_load_keeps_materials_and_drops_job() -> void:
	var inv: Inventory = main.cultivation.inventory
	inv.reset()
	inv.add(SAND, 3)
	main._on_craft_requested("recipe.r01")
	_steps(0.2)
	main._save_game()
	_steps(2.0)
	assert_eq(inv.count(BRICK), 1, "存档后继续做完")
	assert_true(main._load_game())
	assert_eq(main.player.craft, null, "读档后没有残留作业")
	assert_eq(inv.carry.tally(), {SAND: 3}, "回到存档时：材料都在，没有成品")
	_cleanup()
