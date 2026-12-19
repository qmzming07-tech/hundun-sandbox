extends TestCase
## B2c2 材料产地接进主场景：新世界出生点附近有韧草；左键收取一件（不化尘）；存量随世界档往返；
## v6 世界第一次进来时补生成产地；画面层拿到当前世界的产地表。

const STORE_ROOT := "user://test_store_sources"
const MainScene := preload("res://game/main.tscn")
const GRASS_ITEM := "item.tough_grass"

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


func _near_grass() -> WorldSources.Entry:
	for e: WorldSources.Entry in main.session.sources.entries():
		if e.kind == "source.tough_grass" and absf(main.grid.shape.delta_x(main.session.spawn_x, float(e.cell.x))) <= WorldSources.SAFE_RADIUS:
			return e
	return null


func test_spawn_grass_harvest_and_save_round_trip() -> void:
	var e := _near_grass()
	assert_true(e != null, "出生点附近有韧草")
	assert_eq(main._facility_view.sources, main.session.sources)
	var before: int = main.grid.get_cell(e.cell.x, e.cell.y)
	main._harvest(e.cell)
	assert_eq(main.cultivation.inventory.count(GRASS_ITEM), 1)
	assert_eq(main.grid.get_cell(e.cell.x, e.cell.y), before, "收取不改地形")
	var left := e.stock
	main._save_game()
	e.stock = 0
	assert_true(main._load_game())
	var back: WorldSources.Entry = main.session.sources.at(e.cell)
	assert_eq(back.stock, left, "存量随世界档")
	assert_eq(main._facility_view.sources, main.session.sources, "画面层换成读档后的产地表")
	_cleanup()


func test_v6_world_gets_sources_on_first_entry() -> void:
	main._save_game()
	var want: Array = main.session.sources.to_array()
	var doc: Dictionary = main.store.read("worlds", main.world_id)
	doc["version"] = 6
	doc.erase("sources")
	doc.erase("sources_seeded")
	assert_eq(main.store.commit({"worlds": {main.world_id: {"doc": doc, "name": "旧世界"}}}), "")
	assert_true(main._load_game())
	assert_true(main.session.sources.seeded)
	var got: Array = main.session.sources.to_array()
	assert_eq(got.size(), want.size(), "补生成的产地与新世界一样多")
	_cleanup()
