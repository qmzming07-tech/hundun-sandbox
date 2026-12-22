extends TestCase
## 历代存档固定样本（审查 0018 F1）：tests/fixtures/saves/ 里每个版本一份真实写出的档，只增不改。
## 逐个读入核对关键数值；严格版本（v5 起）逐项删除当时的必填修行字段，必须拒绝，且传入的修行状态、
## 储物、蓝图、行为记录都不变、不发信号。未登记必填表的严格版本不能自动降为宽松解析。

const DIR := "res://tests/fixtures/saves/"
const CHAR_VERSIONS := [5, 6, 7, 8, 9, 10]
const WORLD_VERSIONS := [3, 4, 5, 6, 7, 8, 9]

var reg: TileRegistry
var cat: ItemCatalog


func before_each() -> void:
	reg = SimFixture.registry()
	cat = ItemCatalog.from_data(SimFixture.data())


func _source_kinds() -> Dictionary:
	return WorldSources.kinds_from_table(SimFixture.data().table("material_sources"), cat.has)[0]


func _load(name: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(DIR + name)
	var d: Variant = JSON.parse_string(text)
	assert_true(typeof(d) == TYPE_DICTIONARY, "样本 %s 可解析" % name)
	return d if typeof(d) == TYPE_DICTIONARY else {}


## 一个和样本不同的目标修行状态，用来确认失败时没被改动
func _target() -> Cultivation:
	var c := SimFixture.cultivation()
	c.set_conversion_bp(6100)
	c.lingji = 3.0
	c.inventory.add("item.rock_brick", 2)
	return c


func _target_book() -> BlueprintBook:
	var bk := BlueprintBook.new()
	bk.put(Blueprint.capture("原有", {Vector2i(0, 0): "tile.ruin_brick"}))
	return bk


func test_every_character_fixture_loads_with_its_values() -> void:
	for v: int in CHAR_VERSIONS:
		var doc := _load("character_v%d.json" % v)
		assert_eq(int(doc.get("version")), v, "文件名与版本一致")
		var c := SimFixture.cultivation()
		var log := BehaviorLog.new()
		var bk := BlueprintBook.new()
		var r := CharacterSave.apply(doc, c, log, bk, reg.has_id)
		assert_eq(r.error, "", "v%d 样本可读" % v)
		assert_eq(r.id, "c_fixture")
		assert_eq(r.name, "样本散修")
		assert_eq(c.conversion_bp, 8200, "v%d 修为基点" % v)
		assert_eq(c.lingji, 37.5)
		assert_eq(c.item_count("item.weathered_sand"), 12)
		assert_eq(c.item_count("item.rock_brick"), 5)
		assert_eq(c.item_count("item.lingshi.low"), 3)
		assert_eq(log.count("dissolve.mundane"), 4)
		if v >= 6:
			assert_eq(c.quota.value, 0.25, "v%d 瞬时额度" % v)
		if v >= 7:
			assert_eq(bk.size(), 1)
			assert_eq(bk.items[0].name, "门洞")
			assert_eq(bk.items[0].cells.size(), 3)
		else:
			assert_eq(bk.size(), 0, "v%d 迁移补空蓝图表" % v)
		if v >= 10:
			assert_eq(r.look, {"outfit": "yuebai", "hair": "frost_white", "skin": "honey", "cloth": "lotus"})
		else:
			assert_eq(r.look, Look.DEFAULT, "v%d 迁移补默认外观" % v)


func test_strict_fixtures_reject_each_missing_cultivation_key() -> void:
	for v: int in CHAR_VERSIONS:
		var good := _load("character_v%d.json" % v)
		var keys: Variant = CharacterSave.required_cultivation_keys(v)
		assert_true(keys is Array and not (keys as Array).is_empty(), "v%d 登记了必填表" % v)
		if not (keys is Array):
			continue
		for k: String in keys:
			assert_true((good["cultivation"] as Dictionary).has(k), "v%d 样本本身带 %s" % [v, k])
			var d := good.duplicate(true)
			(d["cultivation"] as Dictionary).erase(k)
			var c := _target()
			var before := c.to_dict()
			var before_inv := c.inventory.to_dict()
			var log := BehaviorLog.new()
			log.record("craft", 1)
			var before_log := log.to_dict()
			var bk := _target_book()
			var signals := [0]
			c.sub_rank_changed.connect(func(_o: int, _n: int) -> void: signals[0] += 1)
			var err := CharacterSave.apply(d, c, log, bk, reg.has_id).error
			assert_true(err != "", "v%d 缺 %s 必须拒绝" % [v, k])
			assert_eq(c.to_dict(), before, "v%d 缺 %s：修行状态不变" % [v, k])
			assert_eq(c.inventory.to_dict(), before_inv, "储物不变")
			assert_eq(log.to_dict(), before_log, "行为记录不变")
			assert_eq(bk.size(), 1, "蓝图不变")
			assert_eq(bk.items[0].name, "原有")
			assert_eq(signals[0], 0, "不发信号")


func test_v6_keeps_its_own_nine_keys() -> void:
	# 审查 0018 F1：v6 的必填表固定为当时的九项，不随当前版本的 SAVE_KEYS 变化
	assert_eq(CharacterSave.required_cultivation_keys(6), ["realm", "conversion_bp", "lingji", "guard", "vitality",
		"guard_slow_left", "body_slow_left", "rebuild_left", "gather_quota"])
	assert_eq(CharacterSave.required_cultivation_keys(5).size(), 8)


func test_every_strict_version_is_registered_and_current_matches_save_keys() -> void:
	for v in range(CharacterSave.STRICT_STRUCTURE_SINCE, CharacterSave.FORMAT_VERSION + 1):
		assert_true(CharacterSave.required_cultivation_keys(v) is Array,
			"角色档 v%d 必须登记必填表（升版本时在 _KEYS_BY_VERSION 加一行，并在 fixtures 加一份样本）" % v)
	assert_eq(CharacterSave.required_cultivation_keys(CharacterSave.FORMAT_VERSION), Cultivation.SAVE_KEYS,
		"当前版本的必填表与 Cultivation.SAVE_KEYS 一致")
	assert_eq(CharacterSave.required_cultivation_keys(CharacterSave.FORMAT_VERSION + 1), null, "未登记的严格版本不给表")
	for v in CHAR_VERSIONS:
		assert_true(FileAccess.file_exists(DIR + "character_v%d.json" % v))
	assert_true(FileAccess.file_exists(DIR + "character_v%d.json" % CharacterSave.FORMAT_VERSION), "当前角色档版本有样本")
	assert_true(FileAccess.file_exists(DIR + "world_v%d.json" % WorldSave.FORMAT_VERSION), "当前世界档版本有样本")


func test_every_world_fixture_loads_with_its_values() -> void:
	for v: int in WORLD_VERSIONS:
		var doc := _load("world_v%d.json" % v)
		assert_eq(int(doc.get("version")), v)
		var r := WorldSave.deserialize(doc, reg, SimFixture.make_terrain, cat, _source_kinds())
		assert_true(r.ok, "世界 v%d 样本可读：%s" % [v, r.error])
		if not r.ok:
			continue
		assert_eq(r.id, "w_fixture")
		assert_eq(r.world_time, 12.5)
		assert_eq(float(r.spawn_x), 30.0)
		assert_eq(r.grid.shape.width_chunks, 8)
		assert_eq(r.grid.modified_chunks().size(), 1, "改过的 chunk 原样恢复")
		assert_eq(r.containers.size(), 2 if v >= 9 else 1)
		var chest := r.containers.at(Vector2i(20, 52))
		assert_eq(chest.size, Vector2i.ONE, "v%d：2×1 之前放下的岩匣保持一格" % v)
		assert_true(r.containers.at(Vector2i(21, 52)) == null)
		if v >= 9:
			var wide := r.containers.at(Vector2i(0, 40))
			assert_true(wide != null and wide.size == Vector2i(2, 1) and wide.cell == Vector2i(255, 40), "跨接缝的 2×1 岩匣")
			assert_eq(wide.container.count("item.weathered_sand"), 4)
		assert_eq(chest.kind, "item.rock_chest")
		assert_eq(chest.container.count("item.rock_brick"), 7)
		if v >= 8:
			assert_eq(r.drops.size(), 2)
			assert_eq(r.drops.tally(), {"item.weathered_sand": 9, "item.lingshi.low": 3})
			assert_eq(r.drops.entries()[1].owner, "c_fixture")
		elif v >= 4:
			assert_eq(r.drops.size(), 1)
			assert_eq(r.drops.tally(), {"item.weathered_sand": 9})
		else:
			assert_eq(r.drops.size(), 0, "v3 迁移补空掉落")
		if v >= 5:
			assert_eq(r.zones.size(), 1)
			var z: ProtectZones.Zone = r.zones.zones()[0]
			assert_eq(z.owner, "c_fixture")
			assert_true(r.zones.protects(Vector2i(0, z.y)), "跨接缝的保护区")
		else:
			assert_eq(r.zones.size(), 0, "v%d 迁移补空保护区" % v)
		if v >= 6:
			assert_eq(r.facilities.tally(), {"item.spirit_lamp": 1, "item.rest_altar": 1})
			assert_eq(r.facilities.at(Vector2i(0, 51)).kind, "item.rest_altar", "跨接缝的归息台占到 0 列")
			assert_eq(r.facilities.respawn_points().size(), 1)
			assert_eq(r.facilities.at(Vector2i(22, 52)).owner, "c_fixture")
		else:
			assert_eq(r.facilities.size(), 0, "v%d 迁移补空设施" % v)
		if v >= 7:
			assert_true(r.sources.seeded)
			assert_eq(r.sources.size(), 2)
			var g := r.sources.at(Vector2i(40, 70))
			assert_true(g != null and g.kind == "source.tough_grass" and g.stock == 1 and g.progress == 30.5)
			assert_eq(r.sources.at(Vector2i(-2, 53)).kind, "source.wind_plume", "跨接缝写法")
		else:
			assert_false(r.sources.seeded, "v%d 迁移：进世界时补生成产地" % v)
			assert_eq(r.sources.size(), 0)


func test_world_fixtures_reject_missing_structures() -> void:
	var required := {3: ["containers"], 4: ["containers", "drops"], 5: ["containers", "drops", "zones"],
		6: ["containers", "drops", "zones", "facilities"],
		7: ["containers", "drops", "zones", "facilities", "sources", "sources_seeded"]}
	required[8] = required[7]
	required[9] = required[7]
	for v: int in required:
		var good := _load("world_v%d.json" % v)
		for k: String in required[v]:
			var d := good.duplicate(true)
			d.erase(k)
			var r := WorldSave.deserialize(d, reg, SimFixture.make_terrain, cat, _source_kinds())
			assert_false(r.ok, "v%d 缺 %s 拒绝" % [v, k])


func test_world_legacy_rejects_death_fields_and_v7_roundtrip() -> void:
	for v: int in range(1, 8):
		for field: Dictionary in [{"category": WorldDrops.DEATH}, {"owner": "c_fixture"}, {"world": "w_fixture"}]:
			var bad := _load("world_v7.json")
			bad.version = v
			bad.drops[0].merge(field, true)
			var before := bad.duplicate(true)
			var rejected := WorldSave.deserialize(bad, reg, SimFixture.make_terrain, cat, _source_kinds())
			assert_false(rejected.ok)
			assert_eq(bad, before)
	var doc := _load("world_v7.json")
	var expected := doc.duplicate(true)
	expected.version = 9
	expected.containers[0].size = [1, 1]
	# 重新写档时按当前生成器版本与当前方块表写出（ADR 0020 起生成器为 3、方块表多三种矿）；其余字段必须原样
	expected.generator.version = TerrainGenerator.VERSION
	expected.palette = Array(reg.palette())
	for i in range(2):
		var r := WorldSave.deserialize(doc, reg, SimFixture.make_terrain, cat, _source_kinds())
		assert_true(r.ok)
		doc = WorldSave.serialize(r.grid, doc.data_version, doc, r.containers, r.drops, r.zones, r.facilities, r.sources)
		assert_eq(JSON.parse_string(JSON.stringify(doc)), JSON.parse_string(JSON.stringify(expected)))


func test_v9_container_size_is_versioned() -> void:
	# 审查 0034 F1：当前版本缺 size 拒绝（不当成一格）；旧版本带 size 拒绝（不悄悄改成一格）；传入文档不变
	for i in 2:
		var missing := _load("world_v9.json")
		(missing.containers[i] as Dictionary).erase("size")
		assert_false(WorldSave.deserialize(missing, reg, SimFixture.make_terrain, cat, _source_kinds()).ok, "v9 缺 size")
	for v: int in range(3, 9):
		for sz: Array in [[1, 1], [2, 1]]:
			var bad := _load("world_v%d.json" % v)
			bad.containers[0].size = sz
			var before := bad.duplicate(true)
			var r := WorldSave.deserialize(bad, reg, SimFixture.make_terrain, cat, _source_kinds())
			assert_false(r.ok, "v%d 带 size 拒绝" % v)
			assert_true("占地" in r.error, r.error)
			assert_eq(bad, before)


func test_v9_round_trip_is_stable() -> void:
	var doc := _load("world_v9.json")
	var r := WorldSave.deserialize(doc, reg, SimFixture.make_terrain, cat, _source_kinds())
	assert_true(r.ok, r.error)
	var again := WorldSave.serialize(r.grid, doc.data_version, doc, r.containers, r.drops, r.zones, r.facilities, r.sources)
	var expected := doc.duplicate(true)
	expected.generator.version = TerrainGenerator.VERSION
	expected.palette = Array(reg.palette())
	assert_eq(JSON.parse_string(JSON.stringify(again)), JSON.parse_string(JSON.stringify(expected)))
