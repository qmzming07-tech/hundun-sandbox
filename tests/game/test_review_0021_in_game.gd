extends TestCase
## 审查 0021 F2 回归（主场景）：写档前查设施与世界容器、前景方块的跨表冲突，有冲突就拒写，上一次存档保持可读。

const STORE_ROOT := "user://test_store_review_0021"
const MainScene := preload("res://game/main.tscn")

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


func test_save_refused_on_cross_table_overlap() -> void:
	main._save_game()
	var before: Variant = main.store.read("worlds", main.world_id)
	assert_true(before != null)
	var w: int = main.grid.shape.width_cells
	var y := 10
	main.session.facilities.add(Vector2i(w - 1, y), "item.rest_altar", main.character_id)
	main.session.containers.create(Vector2i(0, y), "item.rock_chest")
	main._save_game()
	main.store.reload()
	assert_eq(main.store.read("worlds", main.world_id), before, "拒写：存档还是上一次的")
	assert_true(WorldSave.deserialize(main.store.read("worlds", main.world_id), main.registry, main.session.make_generator,
		main.session.catalog).ok, "上一次存档照样可读")
	_cleanup()
