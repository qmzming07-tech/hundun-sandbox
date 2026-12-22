extends TestCase
## 审查 0043 F1 回归（主场景）：岩匣占地（跨接缝的右格）里有方块时拒写，上一次存档不变且可读；清掉方块后恢复保存。

const STORE_ROOT := "user://test_store_review_0043"
const MainScene := preload("res://game/main.tscn")

var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func test_save_refused_when_chest_overlaps_solid() -> void:
	var w: int = main.grid.shape.width_cells
	assert_true(main.session.containers.create(Vector2i(w - 1, 10), "item.rock_chest") != null)
	assert_true(main._save_game())
	var before: Variant = main.store.read("worlds", main.world_id)
	main.grid.place_cell(0, 10, main.registry.index_of("tile.ruin_brick"))
	assert_false(main._save_game(), "右格有方块：拒写")
	main.store.reload()
	assert_eq(main.store.read("worlds", main.world_id), before, "存档还是上一次的")
	main.grid.set_cell(0, 10, Cell.pack(TileRegistry.AIR))
	assert_true(main._save_game())
	assert_true(main._load_game(), "清掉后可存可读")
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()
