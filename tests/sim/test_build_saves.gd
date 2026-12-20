extends TestCase
## B2b 存档与保护区：角色档 v6 → v7（蓝图）、世界档 v4 → v5（自伤保护区），往返、迁移、坏档拒绝且不改目标；
## 全力化尘跳过保护区（不扣花费），收敛档逐格化尘照常（主动改建）；保护区可跨接缝。

const GROUND := 64

var cat: ItemCatalog
var reg: TileRegistry


func before_each() -> void:
	cat = ItemCatalog.from_data(SimFixture.data())
	reg = SimFixture.registry()


func _json(d: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(d))


func _book() -> BlueprintBook:
	var bk := BlueprintBook.new()
	bk.put(Blueprint.capture("门", {Vector2i(3, 4): "tile.ruin_brick", Vector2i(3, 5): "tile.weathered_sand"}))
	return bk


func _char_doc(bk: BlueprintBook) -> Dictionary:
	return _json(CharacterSave.serialize("c_1", "甲", SimFixture.cultivation(), BehaviorLog.new(),
		CharacterSave.DEFAULT_DIFFICULTY, 0.0, bk))


func test_character_v7_round_trips_blueprints() -> void:
	var doc := _char_doc(_book())
	assert_eq(int(doc["version"]), CharacterSave.FORMAT_VERSION)
	var got := BlueprintBook.new()
	assert_eq(CharacterSave.apply(doc, SimFixture.cultivation(), BehaviorLog.new(), got, reg.has_id).error, "")
	assert_eq(got.size(), 1)
	assert_eq(got.items[0].cells, [[0, 0, "tile.ruin_brick"], [0, 1, "tile.weathered_sand"]])


func test_character_v6_migrates_to_empty_blueprints() -> void:
	var doc := _char_doc(null)
	doc["version"] = 6
	doc.erase("blueprints")
	var keep := doc.duplicate(true)
	var got := _book()
	assert_eq(CharacterSave.apply(doc, SimFixture.cultivation(), BehaviorLog.new(), got, reg.has_id).error, "")
	assert_eq(got.size(), 0)
	assert_eq(doc, keep, "迁移不改原文档")


func test_bad_blueprints_reject_load_and_leave_target_untouched() -> void:
	var good := _char_doc(_book())
	var bads: Array = []
	var missing := good.duplicate(true)
	missing.erase("blueprints")
	bads.append(missing)
	for mutate: Callable in [
		func(bp: Dictionary) -> void: bp["cells"] = [],
		func(bp: Dictionary) -> void: bp["cells"][0][2] = "tile.nope",
		func(bp: Dictionary) -> void: bp["cells"][0][0] = 99,
		func(bp: Dictionary) -> void: bp["cells"][1] = bp["cells"][0].duplicate(),
		func(bp: Dictionary) -> void: bp["w"] = 0,
		func(bp: Dictionary) -> void: bp["cells"][0][1] = 0.5,
	]:
		var d := good.duplicate(true)
		mutate.call(d["blueprints"][0])
		bads.append(d)
	var dup := good.duplicate(true)
	dup["blueprints"].append(dup["blueprints"][0].duplicate(true))
	bads.append(dup)
	for d: Dictionary in bads:
		var c := SimFixture.cultivation()
		c.add_item("item.rock_brick", 2)
		var target := _book()
		var err := CharacterSave.apply(d, c, BehaviorLog.new(), target, reg.has_id).error
		assert_true(err != "", "拒绝：%s" % JSON.stringify(d.get("blueprints")))
		assert_eq(target.size(), 1, "蓝图不动")
		assert_eq(c.item_count("item.rock_brick"), 2, "角色不动")


func _world_doc(zones: ProtectZones) -> Dictionary:
	return _json(WorldSave.serialize(SimFixture.terrain_grid(), "", {"id": "w_1"}, null, null, zones))


func test_world_v5_round_trips_zones_across_seam() -> void:
	var shape := SimFixture.terrain_grid().shape
	var z := ProtectZones.new(shape)
	assert_eq(z.add(Vector2i(-3, 70), Vector2i(2, 75), "c_1"), "")
	var doc := _world_doc(z)
	assert_eq(int(doc["version"]), WorldSave.FORMAT_VERSION)
	var r := WorldSave.deserialize(doc, reg, SimFixture.make_terrain, cat)
	assert_true(r.ok, r.error)
	assert_true(r.zones.protects(Vector2i(shape.width_cells - 1, 72)), "接缝左侧")
	assert_true(r.zones.protects(Vector2i(2, 75)), "接缝右侧")
	assert_false(r.zones.protects(Vector2i(3, 72)))
	assert_eq(r.zones.add(Vector2i(10, 10), Vector2i(11, 11), "c_1"), "")
	assert_eq(r.zones.zones()[1].id, "pz_2", "读档后新 ID 不与旧的重复")


func test_world_v4_migrates_to_empty_zones_and_bad_zones_rejected() -> void:
	var doc := _world_doc(null)
	doc["version"] = 4
	doc.erase("zones")
	var r := WorldSave.deserialize(doc, reg, SimFixture.make_terrain, cat)
	assert_true(r.ok, r.error)
	assert_eq(r.zones.size(), 0)
	var cur := _world_doc(null)
	cur.erase("zones")
	assert_true(WorldSave.deserialize(cur, reg, SimFixture.make_terrain, cat).error.contains("zones"), "当前版本缺 zones 拒绝")
	for bad: Variant in [
		{"id": "pz_1", "owner": "c", "x": 0, "y": -1, "w": 2, "h": 2},
		{"id": "pz_1", "owner": "c", "x": 0, "y": 0, "w": 0, "h": 2},
		{"id": "pz_1", "owner": "c", "x": 0.5, "y": 0, "w": 2, "h": 2},
		{"id": "x", "owner": "c", "x": 0, "y": 0, "w": 2, "h": 2},
		{"id": "pz_1", "x": 0, "y": 0, "w": 2, "h": 2},
		{"id": "pz_1", "owner": "c", "x": 0, "y": 0, "w": 999, "h": 2},
	]:
		var d := _world_doc(null)
		d["zones"] = [bad]
		assert_true(WorldSave.deserialize(d, reg, SimFixture.make_terrain, cat).error != "", JSON.stringify(bad))


func test_full_strike_skips_protected_cells_but_restrained_breaks() -> void:
	var grid := SimFixture.flat_grid(GROUND)
	var sched := FrameBudgetScheduler.new(100000)
	var q := DissolveQueue.new(grid, sched, RankValue.new(1, 1))
	q.zones = ProtectZones.new(grid.shape)
	var c := Vector2i(-1, GROUND + 4)   # 跨接缝出手
	assert_eq(q.zones.add(c - Vector2i(20, 20), c + Vector2i(20, 20), "c_1"), "")
	var full := PowerTier.of(PowerTier.Tier.FULL)
	assert_eq(int(q.preview(c, full, 1)["cells"]), 0, "预览：保护区内没有可作用格")
	assert_eq(q.strike(c, full, 1), 0, "全力出手不排队")
	assert_true(q.protected > 0)
	assert_eq(q.strike(c, PowerTier.of(PowerTier.Tier.RESTRAINED)), 1, "逐格化尘是主动改建，照常")
	for i in 30:
		q.advance(0.1)
		sched.run_frame()
	assert_eq(grid.get_fg(c.x, c.y), TileRegistry.AIR)
	assert_eq(grid.get_fg(c.x + 1, c.y), reg.index_of("tile.dense_basalt"), "旁边的格子没被波及")


func test_zone_owner_only_removes_own() -> void:
	var z := ProtectZones.new(SimFixture.small_shape())
	z.add(Vector2i(5, 5), Vector2i(8, 8), "c_1")
	assert_false(z.remove_at(Vector2i(6, 6), "c_2"))
	assert_true(z.remove_at(Vector2i(6, 6), "c_1"))
	for i in ProtectZones.MAX_ZONES:
		assert_eq(z.add(Vector2i(i * 3, 1), Vector2i(i * 3 + 1, 2), "c"), "")
	assert_true(z.add(Vector2i(0, 50), Vector2i(1, 51), "c") != "", "超过上限")
