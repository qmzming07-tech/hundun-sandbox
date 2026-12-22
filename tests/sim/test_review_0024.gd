extends TestCase
## 审查 0024 回归（B2c2 材料产地）：
## F1 再生进度按整数毫秒记，写出的进度读得回（实际 SaveStore 提交、重载、继续再生，三种周期临界值）；
## F2 再生每个模拟步按当时的占用判断（反复遮挡、只在结算瞬间遮挡、临近结算才首次收取、存读后续算）；
## F3 出生点保底产地必须此刻能收（旧档岩匣压住、归息台跨接缝压住时另找空地）；
## F4 未生成标记与非空产地表互斥（读写共用校验拒绝，当前世界不变）。

const ROOT := "user://test_review_0024"
const GROUND := 64
const GRASS := "source.tough_grass"
const DEW := "source.condensed_dew"
const PLUME := "source.wind_plume"
const LAMP := "item.spirit_lamp"
const CHEST := "item.rock_chest"
const ALTAR := "item.rest_altar"

var reg: TileRegistry
var s: WorldSession
var a: Actor
var store: SaveStore


func _session() -> WorldSession:
	var ws := WorldSession.new(SimFixture.data(), reg, FrameBudgetScheduler.new(100000))
	ws.creatures_enabled = false
	return ws


func _actor(ws: WorldSession) -> Actor:
	var rank := RankValue.new(1, 1)
	var x := Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	ws.add_actor(x)
	ws.put_at_spawn(x)
	return x


func before_each() -> void:
	reg = SimFixture.registry()
	s = _session()
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	a = _actor(s)
	store = SaveStore.new(ROOT)
	store.remove_all()
	store = SaveStore.new(ROOT)


func after_each() -> void:
	store.remove_all()


func _kind(ws: WorldSession, id: String) -> WorldSources.Kind:
	return ws.source_kinds[id]


func _flat_gen() -> Callable:
	return func(_seed: int, sh: WorldShape) -> ChunkGenerator:
		return FlatGenerator.new(sh, GROUND, reg.index_of("tile.dense_basalt"))


func _serialize(ws: WorldSession) -> Dictionary:
	return WorldSave.serialize(ws.grid, "", {}, ws.containers, ws.world_drops, ws.zones, ws.facilities, ws.sources)


## 实际经 SaveStore 提交、重载、读出后反序列化
func _store_round_trip(ws: WorldSession, gen: Callable) -> WorldSave.LoadResult:
	assert_eq(ws.sources.validate(), "", "提交前校验通过")
	assert_eq(store.commit({"worlds": {"w_1": {"doc": _serialize(ws), "name": "w_1"}}}), "", "提交成功")
	store.reload()
	return WorldSave.deserialize(store.read("worlds", "w_1"), reg, gen, ws.catalog, ws.source_kinds)


# ---- F1 ----

func test_f1_codex_variable_step_repro_saves_and_loads() -> void:
	var w := _session()
	w.new_world(20261217, 200.0, SimFixture.small_shape())
	var wa := _actor(w)
	var first: WorldSources.Entry = null
	var best := INF
	for e in w.sources.entries():
		var d := absf(w.grid.shape.delta_x(200.0, float(e.cell.x)))
		if e.kind == GRASS and d < best:
			best = d
			first = e
	assert_true(first != null, "出生点附近有韧草")
	assert_eq(w.harvest(wa, first.cell), "")
	for i in 2568:
		w.step(0.043, {}, true)
	for i in 126:
		w.step(0.076, {}, true)
	var r := _store_round_trip(w, w.make_generator)
	assert_true(r.ok, r.error)
	assert_eq(r.sources.to_array(), w.sources.to_array(), "存读前后一致")


func test_f1_period_edges_save_reload_and_continue_for_each_kind() -> void:
	s.sources.seeded = true
	var made := {}
	var x := 20
	for id: String in [GRASS, DEW, PLUME]:
		var k := _kind(s, id)
		var e := s.sources.add(Vector2i(x, GROUND - 1), id)
		e.stock = k.stock_max - 1
		e.progress_ms = k.regen_ms - 1          # 离补足只差 1 毫秒
		made[id] = e
		x += 3
	var r := _store_round_trip(s, _flat_gen())
	assert_true(r.ok, r.error)
	assert_eq(r.sources.to_array(), s.sources.to_array())
	s.install_grid(r.grid, r.containers, r.drops, r.zones, r.facilities, r.sources)
	var before := s.sources.tally()
	s.sources.advance_ms(1, s.source_blocked)
	for e in s.sources.entries():
		var k := _kind(s, e.kind)
		assert_eq(e.stock, k.stock_max, "%s 补足一件，不多不少" % e.kind)
		assert_eq(e.progress_ms, 0)
	var after := s.sources.tally()
	for item: String in after:
		assert_eq(int(after[item]) - int(before.get(item, 0)), 1, "%s 只多发一件" % item)


func test_f1_arbitrary_float_steps_always_round_trip() -> void:
	s.sources.seeded = true
	var e := s.sources.add(Vector2i(30, GROUND - 1), GRASS)
	e.stock = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 24
	for i in 4000:
		s.step(rng.randf_range(0.001, 0.2), {}, true)
		if i % 97 == 0:
			var doc: Dictionary = JSON.parse_string(JSON.stringify(_serialize(s), "\t", true))
			var probe := WorldSources.new(s.source_kinds, s.grid.shape)
			assert_eq(probe.apply_array(doc["sources"], true), "", "第 %d 步写出的进度读得回" % i)
			assert_eq(probe.to_array(), s.sources.to_array())
			# 非全精度写法（SaveSlot）也一样
			doc = JSON.parse_string(JSON.stringify(_serialize(s), "\t"))
			assert_eq(probe.apply_array(doc["sources"], true), "")


func test_f1_out_of_range_progress_still_rejected() -> void:
	s.sources.seeded = true
	s.sources.add(Vector2i(30, GROUND - 1), GRASS).stock = 0
	var k := _kind(s, GRASS)
	for bad: Variant in [k.regen_seconds, k.regen_seconds - 0.0004, -0.001, INF, 1e300, "1"]:
		var list: Array = s.sources.to_array()
		list[0]["progress"] = bad
		var probe := WorldSources.new(s.source_kinds, s.grid.shape)
		assert_ne(probe.apply_array(list, true), "", "拒绝进度 %s" % str(bad))
	var ok: Array = s.sources.to_array()
	ok[0]["progress"] = k.regen_seconds - 0.001
	assert_eq(WorldSources.new(s.source_kinds, s.grid.shape).apply_array(ok, true), "", "差 1 毫秒仍合法")


# ---- F2 ----

func test_f2_repeated_cover_counts_only_uncovered_time() -> void:
	var c := Vector2i(30, GROUND - 1)
	var e := s.sources.add(c, GRASS)
	e.stock = 2
	a.cultivation.inventory.add(LAMP, 1)
	for i in 120:
		assert_eq(s.place_item(a, c, LAMP, "c_a"), "")
		for j in 3:
			s.step(0.33, {}, true)
		assert_eq(s.placer.dismantle(a, c), "")
		s.step(0.01, {}, true)
	assert_eq(e.stock, 2, "空置合计只有 1.2 秒，补不出一件")
	assert_true(e.progress_ms >= 1100 and e.progress_ms <= 1300, "进度约 1.2 秒：%d" % e.progress_ms)


func test_f2_cover_at_settle_moment_keeps_earlier_progress() -> void:
	var c := Vector2i(30, GROUND - 1)
	var e := s.sources.add(c, GRASS)
	e.stock = 2
	var k := _kind(s, GRASS)
	for i in 60:
		s.step(0.99, {}, true)
		a.cultivation.inventory.add(LAMP, 1)
		assert_eq(s.place_item(a, c, LAMP, "c_a"), "")
		s.step(0.01, {}, true)
		assert_eq(s.placer.dismantle(a, c), "")
	assert_true(absf(e.progress - 59.4) < 0.2, "空置的 59.4 秒没被结算瞬间的遮挡抹掉：%f" % e.progress)
	for i in int(ceil((k.regen_seconds - 59.4) / 0.5)) + 2:
		s.step(0.5, {}, true)
	assert_eq(e.stock, 3)


func test_f2_full_time_before_first_harvest_not_credited() -> void:
	var c := Vector2i(30, GROUND - 1)
	var e := s.sources.add(c, GRASS)
	assert_eq(e.stock, _kind(s, GRASS).stock_max)
	for i in 9:
		s.step(0.1, {}, true)
	assert_eq(s.harvest(a, c), "")
	s.step(0.2, {}, true)
	assert_true(e.progress_ms <= 250, "收取前满存量的时间不算：%d" % e.progress_ms)


func test_f2_progress_continues_after_save_load() -> void:
	s.sources.seeded = true
	var c := Vector2i(30, GROUND - 1)
	var e := s.sources.add(c, GRASS)
	e.stock = 0
	var k := _kind(s, GRASS)
	for i in 100:
		s.step(0.5, {}, true)
	var r := WorldSave.deserialize(JSON.parse_string(JSON.stringify(_serialize(s))), reg, _flat_gen(), s.catalog, s.source_kinds)
	assert_true(r.ok, r.error)
	s.install_grid(r.grid, r.containers, r.drops, r.zones, r.facilities, r.sources)
	var e2 := s.sources.at(c)
	assert_eq(e2.progress_ms, 50000)
	for i in int(ceil((k.regen_seconds - 50.0) / 0.5)):
		s.step(0.5, {}, true)
	assert_eq(e2.stock, 1, "读档后接着算")


# ---- F3 ----

func _near_harvestable(ws: WorldSession, id: String, x: float) -> Array:
	var out: Array = []
	for e in ws.sources.entries():
		if e.kind == id and absf(ws.grid.shape.delta_x(x, float(e.cell.x))) <= WorldSources.SAFE_RADIUS \
				and not ws.source_blocked(e.cell):
			out.append(e)
	return out


func test_f3_v6_chest_over_safe_grass_seeds_another() -> void:
	var w := _session()
	w.new_world(20261217, 200.0, SimFixture.small_shape())
	var wa := _actor(w)
	var near := _near_harvestable(w, GRASS, 200.0)
	assert_true(near.size() >= 1)
	# v6 当时的岩匣只占一格、条目没有 size；现在放下的是 2×1（右边可能是山壁），所以按 v6 的格式直接写进文档
	var covered: Array = []
	var chests: Array = []
	for e: WorldSources.Entry in near:
		covered.append(e.cell)
		chests.append({"id": "wc_%d" % covered.size(), "cell": [e.cell.x, e.cell.y], "kind": CHEST,
			"items": ItemContainer.from_spec(w.catalog, w.catalog.world_container_spec(CHEST)).to_dict()})
	var doc: Dictionary = JSON.parse_string(JSON.stringify(_serialize(w)))
	doc["version"] = 6
	doc["containers"] = chests
	doc.erase("sources")
	doc.erase("sources_seeded")
	var r := WorldSave.deserialize(doc, reg, w.make_generator, w.catalog, w.source_kinds)
	assert_true(r.ok, r.error)
	var w2 := _session()
	w2.install_grid(r.grid, r.containers, r.drops, r.zones, r.facilities, r.sources)
	w2.spawn_x = 200.0
	w2.ensure_sources()
	var wa2 := _actor(w2)
	var free := _near_harvestable(w2, GRASS, 200.0)
	assert_true(free.size() >= 1, "出生点附近仍有一处能收的韧草")
	assert_eq(w2.harvest(wa2, (free[0] as WorldSources.Entry).cell), "")
	for c: Vector2i in covered:
		var under := w2.sources.at(c)
		assert_true(under != null and w2.source_blocked(c), "箱下的产地照常登记、暂停")
		assert_eq(w2.containers.at(c).size, Vector2i.ONE, "迁移来的岩匣仍占一格")


func test_f3_altar_across_seam_over_safe_spot() -> void:
	var sand := reg.index_of("tile.weathered_sand")
	var shape := SimFixture.small_shape()
	var w := _session()
	w.install_grid(WorldGrid.new(FlatGenerator.new(shape, GROUND, sand), reg))
	w.spawn_x = 0.0
	_kind(w, GRASS).chance = 0.0       # 只剩保底这一处，看它落在哪
	var wa := _actor(w)
	var width := shape.width_cells
	wa.cultivation.inventory.add(ALTAR, 1)
	assert_eq(w.place_item(wa, Vector2i(width - 1, GROUND - 1), ALTAR, "c_a"), "", "归息台跨接缝（占 w-1 与 0 列）")
	assert_true(w.source_blocked(Vector2i(0, GROUND - 1)))
	w.ensure_sources()
	var free := _near_harvestable(w, GRASS, 0.0)
	assert_eq(free.size(), 1, "保底韧草落在没被压住的地方")
	assert_eq(w.harvest(wa, (free[0] as WorldSources.Entry).cell), "")


# ---- F4 ----

func test_f4_unseeded_with_entries_rejected_and_world_unchanged() -> void:
	s.sources.seeded = true
	s.sources.add(Vector2i(30, GROUND - 1), GRASS)
	var doc: Dictionary = JSON.parse_string(JSON.stringify(_serialize(s)))
	doc["sources_seeded"] = false
	assert_false(WorldSave.deserialize(doc, reg, _flat_gen(), s.catalog, s.source_kinds).ok, "未生成却有产地：拒绝")
	var before := s.sources.to_array()
	assert_ne(s.sources.apply_array(doc["sources"], false), "")
	assert_eq(s.sources.to_array(), before, "当前世界不变")
	assert_true(s.sources.seeded)
	s.sources.seeded = false
	assert_ne(s.sources.validate(), "", "写前校验也拒绝")
	var empty := WorldSources.new(s.source_kinds, s.grid.shape)
	assert_eq(empty.apply_array([], false), "", "正常 v6 迁移：空表加未生成")
