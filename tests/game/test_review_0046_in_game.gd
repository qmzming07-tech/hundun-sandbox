extends TestCase
## 审查 0046 F1、F2（主场景）：库存事务进行中不化尘、不存档、不读档、不换世界，事务结束后全部照常，物品恰好一份。

const STORE_ROOT := "user://test_store_review_0046"
const BRICK := "item.rock_brick"
const MainScene := preload("res://game/main.tscn")

var main: Node
var cell: Vector2i
var brick_tile: int


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)
	brick_tile = main.registry.index_of("tile.ruin_brick")
	cell = Vector2i(main.body.center().floor()) + Vector2i(3, -3)
	main.grid.set_cell(cell.x, cell.y, Cell.pack(brick_tile, 0))
	main.cultivation.inventory.reset()
	main.cultivation.lingji = main.cultivation.capacity()


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


## 方块、包、待领取、地上，合计。
func _total() -> int:
	return int(main.grid.get_fg(cell.x, cell.y) == brick_tile) + int(main.cultivation.inventory.tally().get(BRICK, 0)) \
		+ int(main.session.world_drops.tally().get(BRICK, 0))


func test_save_in_tx_is_refused_and_nothing_is_lost() -> void:
	for commit: bool in [true, false]:
		for bound: bool in [true, false]:
			main.grid.set_cell(cell.x, cell.y, Cell.pack(brick_tile, 0))
			main.cultivation.inventory.reset()
			main.power.queue.world_drops = main.session.world_drops if bound else null
			assert_true(main._save_game())
			var before: Variant = main.store.read("worlds", main.world_id)
			InventoryTx.run([main.cultivation.inventory], func() -> String:
				main.power.restrained_break(cell)
				main.power.queue.flush()
				assert_false(main._save_game(), "事务里不存档")
				return "" if commit else "abort")
			main.store.reload()
			assert_eq(main.store.read("worlds", main.world_id), before)
			assert_eq(_total(), 1)
			main.power.restrained_break(cell)
			main.power.queue.flush()
			assert_true(main.grid.get_fg(cell.x, cell.y) != brick_tile, "事务结束后照常化尘")
			assert_eq(_total(), 1)
			assert_true(main._save_game())
			assert_true(main._load_game())
			assert_eq(_total(), 1, "存读之后还是一份")
	_cleanup()


func test_load_and_world_change_in_tx_are_refused() -> void:
	assert_true(main._save_game())
	var wid: String = main.world_id
	var grid: WorldGrid = main.grid
	var epoch: int = main.cultivation.load_epoch
	InventoryTx.run([main.cultivation.inventory], func() -> String:
		main.power.restrained_break(cell)
		main.power.queue.flush()
		assert_false(main._load_game())
		assert_false(main._enter(main.character_id, wid))
		assert_false(main._load_character_only(main.character_id))
		main._new_world(99)
		return "")
	assert_eq(main.world_id, wid)
	assert_true(main.grid == grid, "世界没换")
	assert_eq(main.cultivation.load_epoch, epoch, "角色没换")
	assert_eq(_total(), 1)
	assert_true(main._load_game())
	assert_eq(_total(), 1, "读回后不会再补发一份")
	_cleanup()
