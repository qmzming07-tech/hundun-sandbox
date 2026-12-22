extends TestCase
## 审查 0043 回归（世界容器）：F1 占地里有方块的岩匣拒绝读档与存档（按实例占地、跨接缝）；
## F2 容器序号只认规范正整数且有上限，分配与读档同一范围，用尽时在扣物前拒绝。

const GROUND := 64
const CHEST := "item.rock_chest"
const SAND := "item.weathered_sand"

var reg: TileRegistry
var s: WorldSession
var a: Actor
var rock: int
var w: int


func before_each() -> void:
	reg = SimFixture.registry()
	rock = reg.index_of("tile.dense_basalt")
	s = WorldSession.new(SimFixture.data(), reg, FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	w = s.grid.shape.width_cells
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)


func _doc() -> Dictionary:
	return JSON.parse_string(JSON.stringify(WorldSave.serialize(s.grid, "", {}, s.containers, s.world_drops, s.zones, s.facilities)))


func _load(doc: Dictionary) -> WorldSave.LoadResult:
	var gen := func(_seed: int, sh: WorldShape) -> ChunkGenerator:
		return FlatGenerator.new(sh, GROUND, rock)
	return WorldSave.deserialize(doc, reg, gen, s.catalog)


func _install(doc: Dictionary) -> void:
	var r := _load(doc)
	assert_true(r.ok, r.error)
	if r.ok:
		s.install_grid(r.grid, r.containers, r.drops, r.zones, r.facilities)


## 把两个岩匣的 ID 换成给定值
func _two_ids(first: Variant, second: Variant) -> Dictionary:
	var doc := _doc()
	doc["containers"][0]["id"] = first
	doc["containers"][1]["id"] = second
	return doc


# ---- F1 ----

func test_solid_in_any_covered_cell_is_rejected() -> void:
	# 锚点格、普通右格、跨接缝右格
	for row: Array in [[Vector2i(30, GROUND - 1), Vector2i(30, GROUND - 1)],
			[Vector2i(30, GROUND - 1), Vector2i(31, GROUND - 1)],
			[Vector2i(w - 1, GROUND - 1), Vector2i(0, GROUND - 1)]]:
		before_each()
		var box := s.containers.create(row[0], CHEST)
		box.container.add(SAND, 3)
		assert_eq(s.containers.world_error(s.grid), "")
		assert_true(_load(_doc()).ok, "占地为空可读")
		s.grid.place_cell(row[1].x, row[1].y, rock)
		assert_true(s.containers.world_error(s.grid) != "", "写档前同一条检查报出 %s" % str(row))
		var doc := _doc()
		var before := doc.duplicate(true)
		var r := _load(doc)
		assert_false(r.ok, "占地有方块拒绝 %s" % str(row))
		assert_true("方块" in r.error, r.error)
		assert_eq(doc, before, "传入文档不变")


func test_chest_buried_in_generated_ground_is_rejected() -> void:
	# 没有地形差分的 chunk：方块来自生成器，同样要查
	s.containers.create(Vector2i(30, GROUND - 1), CHEST)
	var doc := _doc()
	doc["containers"][0]["cell"] = [30, GROUND]
	assert_false(_load(doc).ok)


func test_legacy_1x1_next_to_solid_still_loads() -> void:
	s.containers.create(Vector2i(30, GROUND - 1), CHEST).container.add(SAND, 3)
	s.grid.place_cell(31, GROUND - 1, rock)
	var doc := _doc()
	doc["version"] = 8
	doc["containers"][0].erase("size")
	var r := _load(doc)
	assert_true(r.ok, "旧岩匣只占一格，右边有方块照样可读：" + r.error)
	if r.ok:
		assert_eq(r.containers.world_error(r.grid), "")
		assert_eq(r.containers.at(Vector2i(30, GROUND - 1)).container.count(SAND), 3)


func test_unsupported_chest_still_loads() -> void:
	s.containers.create(Vector2i(30, GROUND - 1), CHEST)
	for x in [30, 31]:
		s.grid.set_cell(x, GROUND, Cell.pack(TileRegistry.AIR))
	assert_true(_load(_doc()).ok, "失去承托悬浮，照样可读")


# ---- F2 ----

func test_bad_ids_are_rejected() -> void:
	s.containers.create(Vector2i(30, GROUND - 1), CHEST)
	s.containers.create(Vector2i(34, GROUND - 1), CHEST)
	assert_true(_load(_two_ids("wc_7", "wc_3")).ok, "规范 ID 可读")
	for bad: Variant in ["wc_bad", "wc_", "wc_0", "wc_01", "wc_-1", "wc_+1", "wc_1.0", "wc_ 1", "wf_1", "", 1, null,
			"wc_%d" % (WorldContainers.MAX_SEQ + 1), "wc_9223372036854775807", "wc_99999999999999999999"]:
		assert_false(_load(_two_ids("wc_1", bad)).ok, "ID %s 拒绝" % str(bad))
		assert_false(_load(_two_ids(bad, "wc_1")).ok, "ID %s 在前也拒绝" % str(bad))
	assert_false(_load(_two_ids("wc_9223372036854775806", "wc_9223372036854775807")).ok, "审查 0043 的复现")
	assert_false(_load(_two_ids("wc_1", "wc_1")).ok, "重复")


func test_new_chest_after_unordered_ids_saves() -> void:
	s.containers.create(Vector2i(30, GROUND - 1), CHEST)
	s.containers.create(Vector2i(34, GROUND - 1), CHEST)
	_install(_two_ids("wc_%d" % (WorldContainers.MAX_SEQ - 1), "wc_5"))
	a.cultivation.inventory.add(CHEST, 2)
	assert_eq(s.place_item(a, Vector2i(38, GROUND - 1), CHEST), "")
	assert_eq(s.containers.at(Vector2i(38, GROUND - 1)).id, "wc_%d" % WorldContainers.MAX_SEQ, "乱序时仍从最大序号往后")
	assert_eq(s.containers.validate(), "")
	assert_true(_load(_doc()).ok, "建匣后可存可读")
	# 用尽：预判与放置都在扣物前拒绝，世界仍可保存
	var before := s.containers.to_array()
	assert_eq(s.placer.check_place(a, Vector2i(42, GROUND - 1), CHEST), FacilityPlacer.IDS_EXHAUSTED)
	assert_eq(s.place_item(a, Vector2i(42, GROUND - 1), CHEST), FacilityPlacer.IDS_EXHAUSTED)
	assert_eq(a.cultivation.inventory.count(CHEST), 1, "不扣物")
	assert_eq(a.behavior.count("build.facility." + CHEST), 1, "只记成功的那次")
	assert_true(s.containers.create(Vector2i(42, GROUND - 1), CHEST) == null, "底层登记同样拒绝")
	assert_eq(s.containers.to_array(), before)
	assert_true(_load(_doc()).ok)


func test_failed_read_keeps_current_table() -> void:
	s.containers.create(Vector2i(30, GROUND - 1), CHEST)
	var before := s.containers.to_array()
	assert_ne(s.containers.apply_array([{"id": "wc_bad", "cell": [5, 5], "size": [2, 1], "kind": CHEST, "items": {}}]), "")
	assert_eq(s.containers.to_array(), before)
	assert_true(s.containers.at(Vector2i(31, GROUND - 1)) != null)
