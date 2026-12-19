extends TestCase
## B1 存档：角色档 v5 → v6（瞬时额度）、世界档 v3 → v4（世界掉落），往返、迁移与坏档拒绝。

const STONE := "item.lingshi.low"
const SAND := "item.weathered_sand"

var cat: ItemCatalog


func before_each() -> void:
	cat = ItemCatalog.from_data(SimFixture.data())


func _json(d: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(d))


func test_character_v6_round_trips_quota() -> void:
	var c := SimFixture.cultivation()
	c.quota.value = 7.5
	var doc: Dictionary = _json(CharacterSave.serialize("c_1", "甲", c, BehaviorLog.new()))
	assert_eq(int(doc["version"]), CharacterSave.FORMAT_VERSION, "按当前版本写（B2b 起 v7）")
	var c2 := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(doc, c2, BehaviorLog.new()).error, "")
	assert_eq(c2.quota.value, 7.5)


func test_character_v5_migrates_with_full_quota() -> void:
	var c := SimFixture.cultivation()
	c.add_item(STONE, 3)
	var doc: Dictionary = _json(CharacterSave.serialize("c_1", "甲", c, BehaviorLog.new()))
	doc["version"] = 5
	(doc["cultivation"] as Dictionary).erase("gather_quota")
	var keep := doc.duplicate(true)
	var c2 := SimFixture.cultivation()
	c2.quota.value = 0.0
	assert_eq(CharacterSave.apply(doc, c2, BehaviorLog.new()).error, "")
	assert_eq(doc, keep, "迁移不改原文档")
	assert_eq(c2.quota.value, c2.quota.max_value, "v5 没有额度：按满额")
	assert_eq(c2.item_count(STONE), 3)


func test_current_character_missing_or_bad_quota_rejected() -> void:
	var c := SimFixture.cultivation()
	var good: Dictionary = _json(CharacterSave.serialize("c_1", "甲", c, BehaviorLog.new()))
	var missing := good.duplicate(true)
	(missing["cultivation"] as Dictionary).erase("gather_quota")
	var probe := SimFixture.cultivation()
	probe.quota.value = 3.0
	assert_true(CharacterSave.apply(missing, probe, BehaviorLog.new()).error.contains("gather_quota"))
	assert_eq(probe.quota.value, 3.0, "失败时不改")
	for bad: Variant in ["x", null, [1]]:
		var d := good.duplicate(true)
		d["cultivation"]["gather_quota"] = bad
		assert_true(CharacterSave.apply(d, SimFixture.cultivation(), BehaviorLog.new()).error != "", "额度 %s 拒绝" % str(bad))
	var over := good.duplicate(true)
	over["cultivation"]["gather_quota"] = 1e9
	var c3 := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(over, c3, BehaviorLog.new()).error, "")
	assert_eq(c3.quota.value, c3.quota.max_value, "越界截到上限")


func _world_doc(drops: WorldDrops) -> Dictionary:
	var grid := SimFixture.terrain_grid()
	return _json(WorldSave.serialize(grid, "", {"id": "w_1"}, null, drops))


func test_world_drops_round_trip() -> void:
	var grid := SimFixture.terrain_grid()
	var d := WorldDrops.new(cat, grid.shape)
	d.add(Vector2i(5, 80), SAND, 12)
	d.add(Vector2i(6, 80), SAND, 3)
	d.add(Vector2i(-1, 80), STONE, 2)
	assert_eq(d.size(), 2, "同类别相邻合并、不同类别分开")
	var doc := _world_doc(d)
	assert_eq(int(doc["version"]), WorldSave.FORMAT_VERSION, "按当前版本写（B2b 起 v5）")
	var r := WorldSave.deserialize(doc, SimFixture.registry(), SimFixture.make_terrain, cat)
	assert_true(r.ok, r.error)
	assert_eq(r.drops.tally(), {SAND: 15, STONE: 2})
	assert_eq(r.drops.entries()[1].cell.x, grid.shape.width_cells - 1, "横向按环绕规整")
	assert_eq(r.drops.add(Vector2i(500, 10), SAND, 1).id, "wd_3", "读档后新 ID 不与旧的重复")


func test_world_v3_migrates_to_empty_drops() -> void:
	var doc := _world_doc(null)
	doc["version"] = 3
	doc.erase("drops")
	var r := WorldSave.deserialize(doc, SimFixture.registry(), SimFixture.make_terrain, cat)
	assert_true(r.ok, r.error)
	assert_eq(r.drops.size(), 0)


func test_bad_world_drops_rejected() -> void:
	var missing := _world_doc(null)
	missing.erase("drops")
	assert_true(WorldSave.deserialize(missing, SimFixture.registry(), SimFixture.make_terrain, cat).error.contains("drops"), "当前版本缺 drops 拒绝")
	var cases := {
		"unknown_item": {"id": "wd_1", "cell": [1, 1], "category": "material", "items": {"item.nope": 1}},
		"zero": {"id": "wd_1", "cell": [1, 1], "category": "material", "items": {SAND: 0}},
		"fraction": {"id": "wd_1", "cell": [1, 1], "category": "material", "items": {SAND: 1.5}},
		"empty": {"id": "wd_1", "cell": [1, 1], "category": "material", "items": {}},
		"wrong_category": {"id": "wd_1", "cell": [1, 1], "category": "lingshi", "items": {SAND: 1}},
		"bad_cell": {"id": "wd_1", "cell": [1.5, 1], "category": "material", "items": {SAND: 1}},
		"out_of_world": {"id": "wd_1", "cell": [1, -1], "category": "material", "items": {SAND: 1}},
		"bad_id": {"id": "x", "cell": [1, 1], "category": "material", "items": {SAND: 1}},
	}
	for k: String in cases:
		var doc := _world_doc(null)
		doc["drops"] = [cases[k]]
		assert_false(WorldSave.deserialize(doc, SimFixture.registry(), SimFixture.make_terrain, cat).ok, k)
	var dup := _world_doc(null)
	dup["drops"] = [cases["bad_id"].duplicate(), cases["bad_id"].duplicate()]
	dup["drops"][0]["id"] = "wd_1"
	dup["drops"][1]["id"] = "wd_1"
	assert_false(WorldSave.deserialize(dup, SimFixture.registry(), SimFixture.make_terrain, cat).ok, "ID 重复")


func test_session_install_keeps_loaded_drops_and_actor_picks_up() -> void:
	var data := SimFixture.data()
	var s := WorldSession.new(data, SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	var grid := SimFixture.flat_grid(64)
	var d := WorldDrops.new(cat, grid.shape)
	s.install_grid(grid, null, d)
	assert_true(s.world_drops == d)
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	var a := Actor.new("actor.t", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)
	s.step(1.0 / 60.0, {})
	var cell := Vector2i(a.body.center().floor())
	d.add(cell, SAND, 4)
	var picked := []
	s.drops_picked.connect(func(_a: Actor, got: Dictionary) -> void: picked.append(got))
	s.step(1.0 / 60.0, {})
	assert_eq(picked, [{SAND: 4}])
	assert_eq(a.cultivation.item_count(SAND), 4)
	assert_eq(d.size(), 0, "拾取和移除同一步完成")
