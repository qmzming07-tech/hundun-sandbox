extends TestCase
## 岩匣改为 2×1 格（作者 2026-12-20，按第三批美术 tile.rock_chest 32×16）：占地两格都算容器、放置与拆除的
## 原子提交、不能在右半格落块、存档写 size；此前放下的 1×1 岩匣读档后保持 1×1；存档里不合法的占地拒绝读入。

const GROUND := 64
const CHEST := "item.rock_chest"

var reg: TileRegistry
var s: WorldSession
var a: Actor


func before_each() -> void:
	reg = SimFixture.registry()
	s = WorldSession.new(SimFixture.data(), reg, FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)


func _floor(dx: int) -> Vector2i:
	return Vector2i(30 + dx, GROUND - 1)


func _gen() -> Callable:
	return func(_seed: int, sh: WorldShape) -> ChunkGenerator:
		return FlatGenerator.new(sh, GROUND, reg.index_of("tile.dense_basalt"))


func _doc() -> Dictionary:
	return JSON.parse_string(JSON.stringify(WorldSave.serialize(s.grid, "", {}, s.containers, s.world_drops, s.zones, s.facilities)))


func test_footprint_from_item_table() -> void:
	assert_eq(s.catalog.world_footprint(CHEST), Vector2i(2, 1))
	assert_eq(s.placer.footprint(_floor(0), CHEST), [_floor(0), _floor(1)] as Array[Vector2i])


func test_place_needs_both_cells_and_both_floors() -> void:
	a.cultivation.inventory.add(CHEST, 2)
	s.grid.place_cell(_floor(1).x, _floor(1).y, reg.index_of("tile.ruin_brick"))
	assert_eq(s.placer.check_place(a, _floor(0), CHEST), WorldSession.PLACE_OCCUPIED, "右半格有方块")
	s.grid.set_cell(_floor(11).x, GROUND, Cell.pack(TileRegistry.AIR))
	assert_eq(s.placer.check_place(a, _floor(10), CHEST), FacilityPlacer.NO_FLOOR, "右半格下方悬空")
	assert_eq(s.place_item(a, _floor(3), CHEST), "")
	assert_eq(a.cultivation.inventory.count(CHEST), 1, "扣一件")
	var e := s.containers.at(_floor(3))
	assert_true(e != null and e.size == Vector2i(2, 1))
	assert_true(s.containers.at(_floor(4)) == e, "右半格也是这个岩匣")
	assert_true(s.containers.at(_floor(5)) == null)
	assert_true(s.occupied(_floor(4)), "右半格不能落块")
	assert_eq(s.placer.check_place(a, _floor(4), CHEST), Builder.CONTAINER, "不能与已有岩匣重叠")


func test_cannot_build_into_right_half() -> void:
	a.cultivation.inventory.add(CHEST, 1)
	a.cultivation.inventory.add("item.rock_brick", 5)
	assert_eq(s.place_item(a, _floor(3), CHEST), "")
	assert_ne(s.place_item(a, _floor(4), "item.rock_brick"), "", "右半格放砖被拒绝")
	assert_eq(s.grid.get_fg(_floor(4).x, _floor(4).y), TileRegistry.AIR)


func test_dismantle_from_right_half_frees_both() -> void:
	a.cultivation.inventory.add(CHEST, 1)
	assert_eq(s.place_item(a, _floor(3), CHEST), "")
	assert_eq(s.placer.dismantle(a, _floor(4)), "")
	assert_eq(a.cultivation.inventory.count(CHEST), 1, "收回随身包")
	assert_true(s.containers.at(_floor(3)) == null and s.containers.at(_floor(4)) == null)
	assert_eq(s.placer.check_place(a, _floor(4), CHEST), "", "两格都空出来了")


func test_seam_wraps() -> void:
	var w := s.grid.shape.width_cells
	var e := s.containers.create(Vector2i(w - 1, GROUND - 1), CHEST)
	assert_true(e != null)
	assert_true(s.containers.at(Vector2i(0, GROUND - 1)) == e, "跨接缝的右半格")


func test_save_round_trip_writes_size() -> void:
	s.containers.create(_floor(3), CHEST).container.add("item.rock_brick", 4)
	var doc := _doc()
	assert_eq(doc["containers"][0]["size"], [2, 1])
	var r := WorldSave.deserialize(doc, reg, _gen(), s.catalog)
	assert_true(r.ok, r.error)
	assert_true(r.containers.at(_floor(4)) != null, "读回后仍占两格")
	assert_eq(r.containers.tally(), {"item.rock_brick": 4})


func test_v8_chests_migrate_to_1x1() -> void:
	s.containers.create(_floor(3), CHEST)
	var doc := _doc()
	doc["version"] = 8
	(doc["containers"][0] as Dictionary).erase("size")
	# 旧岩匣右边紧挨着另一个旧岩匣：都按 1×1 读入，不互相挤占
	var other: Dictionary = (doc["containers"][0] as Dictionary).duplicate(true)
	other["id"] = "wc_9"
	other["cell"] = [_floor(4).x, _floor(4).y]
	(doc["containers"] as Array).append(other)
	var r := WorldSave.deserialize(doc, reg, _gen(), s.catalog)
	assert_true(r.ok, r.error)
	assert_eq(r.containers.at(_floor(3)).size, Vector2i.ONE)
	assert_eq(r.containers.at(_floor(4)).id, "wc_9")
	# 再存一次：写成 1×1，读回仍然合法
	var again: Dictionary = JSON.parse_string(JSON.stringify(WorldSave.serialize(r.grid, "", {}, r.containers, r.drops, r.zones, r.facilities)))
	assert_eq(again["containers"][0]["size"], [1, 1])
	assert_true(WorldSave.deserialize(again, reg, _gen(), s.catalog).ok)


func test_bad_or_overlapping_size_rejected() -> void:
	s.containers.create(_floor(3), CHEST)
	for bad: Variant in [[3, 1], [0, 1], [1, 2], [1.5, 1], "2x1", [2], null]:
		var doc := _doc()
		doc["containers"][0]["size"] = bad
		assert_false(WorldSave.deserialize(doc, reg, _gen(), s.catalog).ok, "占地 %s 应拒绝" % str(bad))
	var doc2 := _doc()
	var other: Dictionary = (doc2["containers"][0] as Dictionary).duplicate(true)
	other["id"] = "wc_9"
	other["cell"] = [_floor(4).x, _floor(4).y]
	other["size"] = [1, 1]
	(doc2["containers"] as Array).append(other)
	assert_false(WorldSave.deserialize(doc2, reg, _gen(), s.catalog).ok, "与 2×1 岩匣的右半格重叠应拒绝")


func test_v6_fixture_chest_loads_as_legacy_1x1() -> void:
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/saves/world_v6.json"))
	var r := WorldSave.deserialize(doc, reg, SimFixture.make_terrain, s.catalog)
	assert_true(r.ok, r.error)
	var e := r.containers.at(Vector2i(20, 52))
	assert_true(e != null and e.size == Vector2i.ONE, "样本里 2×1 之前的岩匣保持 1×1")
	assert_true(r.containers.at(Vector2i(21, 52)) == null)


func test_right_half_pauses_source() -> void:
	# 与 B2c2 产地的交互：右半格压住的产地同样暂停再生、不能收，拆掉后恢复
	var grass := s.sources.add(_floor(4), "source.tough_grass")
	assert_false(s.source_blocked(grass.cell))
	a.cultivation.inventory.add(CHEST, 1)
	assert_eq(s.place_item(a, _floor(3), CHEST), "")
	assert_true(s.source_blocked(grass.cell), "右半格压住产地")
	assert_ne(s.harvest(a, grass.cell), "", "压住时不能收")
	assert_eq(s.placer.dismantle(a, _floor(3)), "")
	assert_false(s.source_blocked(grass.cell))
