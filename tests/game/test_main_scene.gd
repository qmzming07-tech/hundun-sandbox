extends TestCase

const STORE_ROOT := "user://test_store_game"
## 主场景的组装：新世界、接缝处破坏后 F5 存档 / F9 读档的完整链路（不跑帧，直接调用）。

const MainScene := preload("res://game/main.tscn")

var main: Node
var slot: SaveSlot


func before_each() -> void:
	slot = SaveSlot.new("test_main", "user://test_saves")
	slot.remove()
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	slot.remove()
	main.store.remove_all()


func test_new_world_spawns_on_ground_near_seam() -> void:
	var grid: WorldGrid = main.grid
	var body: Body = main.body
	assert_eq(grid.world_seed, main.DEFAULT_SEED)
	assert_true(grid.shape.delta_x(body.position.x, 0.0) > 0.0, "出生在接缝左侧")
	assert_false(BodyPhysics.overlaps(grid, body.position, body.size), "出生点不能卡在方块里")
	assert_true(main._renderer.view_count() > 0, "预热后已有可见 chunk")
	assert_eq(main._renderer.visible_unpainted(), 0, "预热后画面没有空洞")
	_cleanup()


func test_seam_edit_save_load_through_game() -> void:
	var grid: WorldGrid = main.grid
	var w := grid.shape.width_cells
	var gen := grid.generator as TerrainGenerator
	var spots: Array[Vector2i] = []
	for x: int in [w - 1, 0]:
		var y := gen.surface_y(x) + 3
		assert_eq(grid.break_cell(x, y, main.player_rank), WorldGrid.BreakOutcome.BROKEN)
		spots.append(Vector2i(x, y))
	main.body.position = Vector2(w - 0.5, 100.0)
	main._save_game()
	assert_eq(main.store.generation(), 1, "存档库发布了第一代清单")
	var snapshot: Dictionary = {}
	for cx: int in [grid.shape.width_chunks - 1, 0]:
		for cy in grid.shape.height_chunks:
			snapshot[Vector2i(cx, cy)] = grid.ensure_chunk(cx, cy).cells.duplicate()

	# 存档后继续乱挖、移动，再读档
	grid.break_cell(1, gen.surface_y(1) + 2, main.player_rank)
	main.body.position = Vector2(10.0, 10.0)
	assert_true(main._load_game())
	var g2: WorldGrid = main.grid
	assert_true(g2 != grid, "读档换成了新的网格")
	assert_eq(main.body.position, Vector2(w - 0.5, 100.0))
	for key: Vector2i in snapshot:
		assert_eq(g2.ensure_chunk(key.x, key.y).cells, snapshot[key], "chunk %s 读档后与存档时不一致" % str(key))
	for p in spots:
		assert_eq(g2.get_fg(p.x, p.y), TileRegistry.AIR)
	_cleanup()
