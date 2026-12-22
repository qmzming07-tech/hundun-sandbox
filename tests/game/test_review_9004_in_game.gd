extends TestCase
## 审查 9004 F1：在地下矿洞存档、读档后，不用先回地表见甲兽，灵化兽也会出现。

const MainScene := preload("res://game/main.tscn")
const BEAST := "creature.spirit_beast"
const STEP := 1.0 / 60.0

var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new("user://test_store_9004")
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


func _load_around(at: Vector2i) -> void:
	var shape: WorldShape = main.grid.shape
	var c := shape.chunk_of(at.x, at.y)
	for cy in range(maxi(0, c.y - 3), mini(shape.height_chunks, c.y + 4)):
		for cx in range(c.x - 3, c.x + 4):
			main.grid.ensure_chunk(posmod(cx, shape.width_chunks), cy)


## 生成距离内有多少个“能站住、附近有矿脉”的落点（每 4 列抽一列）。
func _beast_spots(at: Vector2i) -> int:
	var field: CreatureField = main.session.creatures
	var n := 0
	for dx in range(-68, 69, 4):
		if absi(dx) < 36:
			continue
		for y in range(at.y - 40, at.y + 40, 8):
			var base := field._ground_below(at.x + dx, y, y + 8)
			if base >= 0 and not field._safe(at.x + dx) and field.count_veins(Vector2i(at.x + dx, base), 6, 3) >= 3:
				n += 1
	return n


## 在安全带外的地下找一处能站人、周围有矿洞的位置。
func _find_cave() -> Vector2i:
	var g: WorldGrid = main.grid
	var field: CreatureField = main.session.creatures
	field.spawn_x = main.session.spawn_x
	for x in range(0, g.shape.width_cells, 96):
		if field._safe(x):
			continue
		for depth: int in [60, 120, 200]:
			var y: int = int(field.surface_at.call(x)) + depth
			_load_around(Vector2i(x, y))
			var base := field._ground_below(x, y - 30, y + 30)
			if base >= 0 and _beast_spots(Vector2i(x, base)) >= 4:
				return Vector2i(x, base)
	return Vector2i(-1, -1)


func test_f1_beast_appears_after_loading_underground() -> void:
	main._new_world(20261217)
	var at := _find_cave()
	assert_true(at.x >= 0, "真实地形里有带矿脉的洞穴")
	main.body.position = Vector2(at.x, at.y - main.body.size.y - 0.01)
	assert_true(main._save_game())
	assert_true(main._enter(main.character_id, main.world_id))
	var field: CreatureField = main.session.creatures
	assert_true(absf(main.grid.shape.delta_x(main.body.position.x, at.x)) < 1.0, "读档后仍在洞里")
	assert_eq(field.creatures.size(), 0)
	_load_around(at)
	field.enabled = true
	field.player_invulnerable = true
	field.spawn_x = main.session.spawn_x
	var seen := false
	for i in roundi(120.0 / STEP):
		field.step(STEP, main.body, main.player.rank, main.cultivation)
		if field.alive_count(BEAST) > 0:
			seen = true
			break
	assert_false(field.seen_nest, "全程没有见过甲兽")
	assert_true(seen, "两分钟内出现灵化兽")
	_cleanup()
