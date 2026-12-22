extends TestCase
## B2c2 材料产地（ADR 0017）：按地形生成（只放空气格、按种子确定、出生点附近保证一处韧草、不改地形）；
## 徒手收取（不耗灵机与额度，存量限制，包满不收，外层事务拒绝，物品守恒）；按世界时间再生（补满即停，
## 被方块/设施/岩匣占用时暂停，未加载区域照常补足）；世界档 v7 往返、严格校验与 v6 迁移后补生成。

const GROUND := 64
const GRASS := "source.tough_grass"
const DEW := "source.condensed_dew"
const PLUME := "source.wind_plume"

var reg: TileRegistry
var s: WorldSession
var a: Actor


func _session() -> WorldSession:
	var ws := WorldSession.new(SimFixture.data(), reg, FrameBudgetScheduler.new(100000))
	ws.creatures_enabled = false
	return ws


func before_each() -> void:
	reg = SimFixture.registry()
	s = _session()
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)


func _kind(id: String) -> WorldSources.Kind:
	return s.source_kinds[id]


func _flat_gen() -> Callable:
	return func(_seed: int, sh: WorldShape) -> ChunkGenerator:
		return FlatGenerator.new(sh, GROUND, reg.index_of("tile.dense_basalt"))


func _doc() -> Dictionary:
	return JSON.parse_string(JSON.stringify(WorldSave.serialize(s.grid, "", {}, s.containers, s.world_drops, s.zones,
		s.facilities, s.sources)))


func _load(d: Dictionary) -> WorldSave.LoadResult:
	return WorldSave.deserialize(d, reg, _flat_gen(), s.catalog, s.source_kinds)


# ---- 数据与生成 ----

func test_kinds_come_from_data() -> void:
	assert_eq(s.problems, PackedStringArray(), "数据没有问题")
	assert_eq(s.source_kinds.keys().size(), 4)
	assert_eq(_kind(GRASS).item, "item.tough_grass")
	assert_true(_kind(GRASS).safe_spawn)


func test_seeding_on_real_terrain() -> void:
	var w := _session()
	w.new_world(20261217, 200.0, SimFixture.small_shape())
	var gen := w.grid.generator as TerrainGenerator
	assert_true(w.sources.seeded)
	assert_true(w.sources.size() > 0, "生成了产地")
	assert_eq(w.grid.modified_chunks().size(), 0, "生成产地不改地形")
	var counts := {}
	var grass_near := false
	var sand := reg.index_of("tile.weathered_sand")
	var shale := reg.index_of("tile.red_shale")
	for e in w.sources.entries():
		counts[e.kind] = int(counts.get(e.kind, 0)) + 1
		assert_eq(Cell.fg(gen.cell_at(e.cell.x, e.cell.y)), TileRegistry.AIR, "%s 在空气格上" % e.id)
		assert_eq(e.stock, w.sources.kind_of(e).stock_max, "开局存量满")
		match e.kind:
			GRASS:
				assert_true(Cell.fg(gen.cell_at(e.cell.x, e.cell.y + 1)) in [sand, shale], "韧草长在砂岩或页岩上")
				if absf(w.grid.shape.delta_x(200.0, float(e.cell.x))) <= WorldSources.SAFE_RADIUS:
					grass_near = true
			DEW:
				assert_true(Cell.fg(gen.cell_at(e.cell.x, e.cell.y - 1)) != TileRegistry.AIR, "凝露在洞顶下")
				assert_true(e.cell.y > gen.surface_y(e.cell.x), "凝露在地下")
	assert_true(grass_near, "出生点附近保证有韧草")
	for k: String in [GRASS, DEW, PLUME]:
		assert_true(int(counts.get(k, 0)) > 0, "%s 至少一处（%s）" % [k, str(counts)])
	# 同一种子重复生成结果相同
	var again := _session()
	again.new_world(20261217, 200.0, SimFixture.small_shape())
	assert_eq(again.sources.to_array(), w.sources.to_array(), "按种子确定")


func test_seeding_skips_cells_with_player_blocks() -> void:
	var w := _session()
	w.new_world(7, 100.0, SimFixture.small_shape())
	var first := w.sources.entries()[0]
	# 换一个同种子的世界：在那一格先放块再生成，产地不会顶掉方块
	var w2 := _session()
	w2.install_grid(WorldGrid.new(w2.make_generator(7, SimFixture.small_shape()), reg))
	w2.spawn_x = 100.0
	w2.grid.place_cell(first.cell.x, first.cell.y, reg.index_of("tile.ruin_brick"))
	w2.ensure_sources()
	assert_eq(w2.sources.at(first.cell), null, "被方块占的格不生成产地")
	assert_eq(w2.grid.get_fg(first.cell.x, first.cell.y), reg.index_of("tile.ruin_brick"), "方块还在")


# ---- 收取 ----

func test_harvest_costs_nothing_and_conserves_items() -> void:
	var c := Vector2i(30, GROUND - 1)
	var e := s.sources.add(c, GRASS)
	a.cultivation.lingji = 5.0
	a.cultivation.quota.value = 0.0
	var before := int(s.sources.tally().get("item.tough_grass", 0))
	assert_eq(s.harvest(a, c), "")
	assert_eq(e.stock, 2)
	assert_eq(a.cultivation.inventory.count("item.tough_grass"), 1)
	assert_eq(int(s.sources.tally()["item.tough_grass"]) + 1, before, "物品守恒：产地 -1、包 +1")
	assert_eq(a.cultivation.lingji, 5.0, "不耗灵机")
	assert_eq(a.cultivation.quota.value, 0.0, "不占额度")
	assert_eq(a.behavior.count("gather." + GRASS), 1)
	assert_eq(s.harvest(a, c), "")
	assert_eq(s.harvest(a, c), "")
	assert_eq(s.harvest(a, c), "empty", "采空")
	assert_eq(a.cultivation.inventory.count("item.tough_grass"), 3)
	assert_eq(s.harvest(a, c + Vector2i(1, 0)), "nothing_here")


func test_harvest_refused_when_bag_full_or_in_transaction() -> void:
	var c := Vector2i(30, GROUND - 1)
	var e := s.sources.add(c, DEW)
	var inv := a.cultivation.inventory
	InventoryTx.run([inv], func() -> String:
		assert_eq(s.harvest(a, c), WorldSession.PLACE_IN_TX)
		return "cancel")
	assert_eq(e.stock, 2)
	for i in inv.carry.size():
		inv.carry.add("item.rock_brick", 99)
	assert_eq(s.harvest(a, c), "space")
	assert_eq(e.stock, 2, "包满不收，存量不动")
	assert_eq(inv.count("item.condensed_dew"), 0)


# ---- 再生 ----

func test_regen_over_world_time_and_caps() -> void:
	var c := Vector2i(30, GROUND - 1)
	var e := s.sources.add(c, GRASS)
	e.stock = 0
	var k := _kind(GRASS)
	s.sources.advance(k.regen_seconds * 0.5, s.source_blocked)
	assert_eq(e.stock, 0)
	assert_eq(e.progress, k.regen_seconds * 0.5)
	s.sources.advance(k.regen_seconds * 0.6, s.source_blocked)
	assert_eq(e.stock, 1, "满一份补一件，余下的进度保留")
	assert_true(absf(e.progress - k.regen_seconds * 0.1) < 1e-6)
	# 离区很久：补到上限为止
	s.sources.advance(k.regen_seconds * 100.0, s.source_blocked)
	assert_eq(e.stock, k.stock_max)
	assert_eq(e.progress, 0.0, "补满后进度清零")


func test_regen_through_session_step_ticks() -> void:
	var c := Vector2i(30, GROUND - 1)
	var e := s.sources.add(c, PLUME)
	e.stock = 0
	var k := _kind(PLUME)
	var steps := int(ceil(k.regen_seconds / 0.5)) + 4
	for i in steps:
		s.step(0.5, {})
	assert_eq(e.stock, 1, "随模拟步按世界时间再生")


func test_regen_pauses_while_occupied() -> void:
	var c := Vector2i(30, GROUND - 1)
	var e := s.sources.add(c, GRASS)
	e.stock = 0
	var k := _kind(GRASS)
	s.grid.place_cell(c.x, c.y, reg.index_of("tile.ruin_brick"))
	s.sources.advance(k.regen_seconds * 3.0, s.source_blocked)
	assert_eq(e.stock, 0, "被方块占用：暂停")
	assert_eq(e.progress, 0.0)
	assert_eq(s.harvest(a, c), "nothing_here", "被盖住时收不了")
	s.grid.set_cell(c.x, c.y, Cell.pack(TileRegistry.AIR))
	a.cultivation.inventory.add("item.spirit_lamp", 1)
	assert_eq(s.place_item(a, c, "item.spirit_lamp", "c_a"), "")
	s.sources.advance(k.regen_seconds * 3.0, s.source_blocked)
	assert_eq(e.stock, 0, "被设施占用：暂停")
	assert_eq(s.placer.dismantle(a, c), "")
	s.sources.advance(k.regen_seconds, s.source_blocked)
	assert_eq(e.stock, 1, "移开后继续")


func test_unloaded_area_still_regenerates() -> void:
	var w := s.grid.shape.width_cells
	var far := Vector2i(w / 2, GROUND - 1)
	var cs := WorldShape.CHUNK_SIZE
	assert_false(s.grid.is_loaded(far.x / cs, far.y / cs), "远处 chunk 没加载")
	var e := s.sources.add(far, DEW)
	e.stock = 0
	s.sources.advance(_kind(DEW).regen_seconds * 2.0, s.source_blocked)
	assert_eq(e.stock, 2, "离区按时间差补足")
	assert_false(s.grid.is_loaded(far.x / cs, far.y / cs), "再生不触发加载")


# ---- 存档 ----

func test_world_save_v7_round_trip_and_strict_checks() -> void:
	s.sources.seeded = true
	var e := s.sources.add(Vector2i(30, GROUND - 1), GRASS)
	e.stock = 1
	e.progress = 12.5
	s.sources.add(Vector2i(s.grid.shape.width_cells - 1, GROUND - 1), PLUME)
	var doc := _doc()
	assert_eq(int(doc["version"]), WorldSave.FORMAT_VERSION)
	_check_source_doc(doc)
	# 没有死亡堆和岩匣时，v7、v8 文档与当前版本格式相同，旧版也逐项检查。
	for v: int in [8, 7]:
		doc["version"] = v
		_check_source_doc(doc)


func _check_source_doc(doc: Dictionary) -> void:
	var r := _load(doc)
	assert_true(r.ok, r.error)
	assert_true(r.sources.seeded)
	assert_eq(r.sources.to_array(), s.sources.to_array())
	assert_eq(r.sources.add(Vector2i(40, GROUND - 1), DEW).id, "ws_3", "读档后新编号不重复")
	var bads: Array = []
	for mutate: Callable in [
		func(d: Dictionary) -> void: d["sources"][0]["kind"] = "source.nope",
		func(d: Dictionary) -> void: d["sources"][0]["stock"] = 4,
		func(d: Dictionary) -> void: d["sources"][0]["stock"] = -1,
		func(d: Dictionary) -> void: d["sources"][0]["stock"] = 1.5,
		func(d: Dictionary) -> void: d["sources"][0]["progress"] = 120,
		func(d: Dictionary) -> void: d["sources"][0]["progress"] = -1,
		func(d: Dictionary) -> void: d["sources"][0].erase("progress"),
		func(d: Dictionary) -> void: d["sources"][0]["id"] = "ws_0",
		func(d: Dictionary) -> void: d["sources"][1]["id"] = d["sources"][0]["id"],
		func(d: Dictionary) -> void: d["sources"][1]["cell"] = d["sources"][0]["cell"],
		func(d: Dictionary) -> void: d["sources"][0]["cell"] = [30, -1],
		func(d: Dictionary) -> void: d["sources"][0]["cell"] = [30.5, 10],
		func(d: Dictionary) -> void: d["sources"] = {},
		func(d: Dictionary) -> void: d.erase("sources"),
		func(d: Dictionary) -> void: d.erase("sources_seeded"),
		func(d: Dictionary) -> void: d["sources_seeded"] = 1,
	]:
		var d: Dictionary = doc.duplicate(true)
		mutate.call(d)
		bads.append(d)
	for d: Dictionary in bads:
		assert_false(_load(d).ok, "拒绝：%s / %s" % [JSON.stringify(d.get("sources")), str(d.get("sources_seeded"))])


func test_v6_world_migrates_and_seeds_on_entry() -> void:
	var w := _session()
	w.new_world(99, 120.0, SimFixture.small_shape())
	var want := w.sources.to_array()
	var doc: Dictionary = JSON.parse_string(JSON.stringify(WorldSave.serialize(w.grid, "", {}, w.containers, w.world_drops,
		w.zones, w.facilities, w.sources)))
	doc["version"] = 6
	doc.erase("sources")
	doc.erase("sources_seeded")
	var r := WorldSave.deserialize(doc, reg, w.make_generator, w.catalog, w.source_kinds)
	assert_true(r.ok, r.error)
	assert_false(r.sources.seeded, "v6 迁移：还没生成过")
	assert_eq(r.sources.size(), 0)
	var w2 := _session()
	w2.install_grid(r.grid, r.containers, r.drops, r.zones, r.facilities, r.sources)
	w2.spawn_x = 120.0
	w2.ensure_sources()
	assert_eq(w2.sources.to_array(), want, "进世界时按地形补生成，与新世界一致")
	w2.ensure_sources()
	assert_eq(w2.sources.to_array(), want, "只生成一次")
