extends TestCase
## B2b 建造模式接进主场景：拖动矩形→预览→确认扣料；右键取消不扣；采集蓝图、保护区随存档往返（角色档、世界档）。

const STORE_ROOT := "user://test_store_build"
const MainScene := preload("res://game/main.tscn")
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


func _sky() -> Vector2i:
	return Vector2i(main.body.center().floor()) + Vector2i(3, -8)


func _tool(t: int) -> BuildMode:
	var bm: BuildMode = main._build
	if not bm.active():
		bm.toggle()
	while bm.tool != t:
		bm.cycle_tool()
	bm.item_index = bm.items.find(BRICK)
	return bm


func test_rect_drag_preview_confirm_and_cancel() -> void:
	var inv: Inventory = main.cultivation.inventory
	inv.reset()
	inv.add(BRICK, 6)
	var bm := _tool(BuildMode.T.RECT)
	var o := _sky()
	bm.press(o)
	bm.update(o + Vector2i(2, 1))
	bm.release(o + Vector2i(2, 1))
	assert_true(bm.pending != null and bm.pending.cost == {BRICK: 6}, "预览 6 格")
	assert_eq(inv.count(BRICK), 6, "预览不扣")
	bm.cancel_or_remove(o)
	assert_eq(bm.pending, null, "右键取消")
	assert_eq(main.grid.get_fg(o.x, o.y), TileRegistry.AIR)
	bm.press(o)
	bm.update(o + Vector2i(2, 1))
	bm.release(o + Vector2i(2, 1))
	bm.press(o)   # 再点一下确认
	assert_eq(inv.count(BRICK), 0)
	assert_eq(main.grid.get_fg(o.x + 2, o.y + 1), main.session.place_tiles[BRICK])
	_cleanup()


func test_blueprint_and_zone_survive_save_load() -> void:
	var o := _sky()
	main.grid.place_cell(o.x, o.y, main.session.place_tiles[BRICK])
	var bm := _tool(BuildMode.T.CAPTURE)
	bm.press(o)
	bm.release(o + Vector2i(1, 1))
	assert_eq(main.player.blueprints.size(), 1)
	bm.cycle_tool()   # 放置蓝图
	bm.cycle_tool()   # 保护区
	assert_eq(bm.tool, BuildMode.T.ZONE)
	bm.owner_id = main.character_id
	bm.press(o)
	bm.release(o + Vector2i(4, 4))
	assert_eq(main.session.zones.size(), 1)
	main._save_game()
	main.player.blueprints = BlueprintBook.new()
	main.session.zones.remove_at(o, main.character_id)
	assert_true(main._load_game())
	assert_eq(main.player.blueprints.size(), 1, "蓝图随角色档")
	assert_eq(main.session.zones.size(), 1, "保护区随世界档")
	assert_true(main.session.zones.protects(o + Vector2i(1, 1)))
	_cleanup()
