extends TestCase
## B2c1 设施接进主场景：建造模式逐格工具放灯、右键拆回；放下的灯、归息台、岩匣随世界档往返；
## 换世界后新世界没有旧世界的设施；设施画面层拿到当前世界的设施表。

const STORE_ROOT := "user://test_store_facilities"
const MainScene := preload("res://game/main.tscn")
const LAMP := "item.spirit_lamp"
const ALTAR := "item.rest_altar"
const CHEST := "item.rock_chest"

var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)
	main.cultivation.inventory.reset()


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


## 主角脚边地面上方一格（向右 dx 格）
func _ground(dx: int) -> Vector2i:
	var x := int(main.body.center().x) + dx
	var y := 0
	while y < main.grid.shape.height_cells - 1 and main.grid.get_fg(x, y + 1) == TileRegistry.AIR:
		y += 1
	return Vector2i(x, y)


func _single(item: String) -> BuildMode:
	var bm: BuildMode = main._build
	if not bm.active():
		bm.toggle()
	while bm.tool != BuildMode.T.SINGLE:
		bm.cycle_tool()
	bm.item_index = bm.items.find(item)
	assert_true(bm.item_index >= 0, "%s 在 Q 列表里" % item)
	return bm


func test_place_and_dismantle_in_build_mode() -> void:
	main.cultivation.inventory.add(LAMP, 1)
	var bm := _single(LAMP)
	var at := _ground(3)
	bm.press(at)
	assert_eq(main.cultivation.inventory.count(LAMP), 0)
	var e: WorldFacilities.Entry = main.session.facilities.at(at)
	assert_true(e != null and e.owner == main.character_id, "放置者是当前角色")
	assert_eq(main._facility_view.facilities, main.session.facilities)
	bm.cancel_or_remove(at)
	assert_eq(main.cultivation.inventory.count(LAMP), 1, "右键拆回")
	assert_eq(main.session.facilities.size(), 0)
	_cleanup()


func test_facilities_survive_save_load_and_stay_in_their_world() -> void:
	var inv: Inventory = main.cultivation.inventory
	inv.add(LAMP, 1)
	inv.add(ALTAR, 1)
	inv.add(CHEST, 1)
	assert_eq(main.session.place_item(main.player, _ground(2), LAMP, main.character_id), "")
	assert_eq(main.session.place_item(main.player, _ground(5), ALTAR, main.character_id), "")
	assert_eq(main.session.place_item(main.player, _ground(9), CHEST, main.character_id), "")
	main._save_game()
	var wid: String = main.world_id
	main._new_world(4242)
	assert_eq(main.session.facilities.size(), 0, "新世界没有旧世界的设施")
	assert_eq(main.session.containers.size(), 0)
	main.world_id = wid
	assert_true(main._load_game())
	assert_eq(main.session.facilities.tally(), {LAMP: 1, ALTAR: 1}, "设施随世界档")
	assert_eq(main.session.containers.size(), 1, "岩匣随世界档")
	assert_eq(main.session.facilities.respawn_points().size(), 1)
	assert_eq(main._facility_view.facilities, main.session.facilities, "画面层换成读档后的设施表")
	_cleanup()
