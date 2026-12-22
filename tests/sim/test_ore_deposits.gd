extends TestCase
## 凡俗矿床与硬棘（ADR 0020）：矿只替换原本的实心岩土（旧世界里的建筑、设施、产地不受影响）、各在规定的地貌、
## 每个种子都够用；旧世界读入后补生成硬棘而不动原有产地；从真实世界只靠采集做出原先缺料的 8 个配方。

const IRON := "item.red_iron_ore"
const XUAN := "item.xuan_sand"
const AMETHYST := "item.amethyst"
const THORN := "item.hard_thorn"
const THORN_SOURCE := "source.hard_thorn"
const DT := 1.0 / 60.0
## 原先只能靠 F8 的 8 个配方，按依赖顺序（R02、R03 先出中间材料）
const BLOCKED := ["recipe.r02", "recipe.r03", "recipe.r08", "recipe.r09", "recipe.r11", "recipe.r13", "recipe.r14", "recipe.r15"]

var reg: TileRegistry


func before_each() -> void:
	reg = SimFixture.registry()


func _gen(seed: int, shape: WorldShape = null) -> TerrainGenerator:
	return TerrainGenerator.new(seed, shape if shape != null else WorldShape.new(), reg)


func _session() -> WorldSession:
	var s := WorldSession.new(SimFixture.data(), reg, FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	return s


func _actor(s: WorldSession) -> Actor:
	var rank := RankValue.new(1, 1)
	var a := Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	return a


# ---- 生成 ----

func test_every_ore_tile_yields_its_item() -> void:
	var s := _session()
	assert_eq(s.problems, PackedStringArray())
	for pair: Array in [["tile.red_iron_ore", IRON], ["tile.xuan_sand", XUAN], ["tile.amethyst", AMETHYST]]:
		var t := reg.index_of(pair[0])
		assert_true(t > 0, "%s 已登记" % pair[0])
		assert_eq(str(s.drops.get(t, "")), pair[1])
		assert_eq(reg.rank_of(t).rank, 0, "凡俗矿物，蜕凡初期就能采")
	assert_eq(_gen(1, SimFixture.small_shape()).errors, PackedStringArray())


func test_deposits_only_replace_host_rock_in_their_landform() -> void:
	var g := _gen(20261217)
	var plain := _gen(20261217)
	plain._deposits = {}      # 去掉矿床就是上一版（v2）地形
	var ores := {}
	for row in TerrainGenerator.DEPOSITS:
		ores[reg.index_of(str(row["tile"]))] = 0
	var hosts := [reg.index_of("tile.weathered_sand"), reg.index_of("tile.red_shale"), reg.index_of("tile.dense_basalt")]
	var bad := 0
	for x in range(0, 2400, 7):
		var top := g.surface_y(x)
		for y in range(top - 12, g.shape.height_cells):
			var now := g.cell_at(x, y)
			var was := plain.cell_at(x, y)
			if now == was:
				continue
			var fg := Cell.fg(now)
			if not ores.has(fg) or not (Cell.fg(was) in hosts) or Cell.wall(now) != Cell.wall(was) or y == top:
				bad += 1
				continue
			ores[fg] = int(ores[fg]) + 1
			if fg == reg.index_of("tile.red_iron_ore") and g.slope_at(x) < 5:
				bad += 1
	assert_eq(bad, 0, "只把实心岩土换成矿，地表第一格、空气、背景墙、封岩、灵石脉都不变")
	for t: int in ores:
		assert_true(int(ores[t]) > 0, "%s 有产出" % reg.id_of(t))


func test_every_seed_has_enough_ore_above_the_seal() -> void:
	for seed: int in [1, 2, 99]:
		var g := _gen(seed)
		var n := {}
		for x in range(0, 2400, 5):
			for y in range(g.surface_y(x), g.seal_band(x).x):
				var id := reg.id_of(Cell.fg(g.cell_at(x, y)))
				n[id] = int(n.get(id, 0)) + 1
		# 抽样五分之一的列；8 个配方各做一件约需赤铁矿 12、玄砂 7、紫晶 3
		for id: String in ["tile.red_iron_ore", "tile.xuan_sand", "tile.amethyst"]:
			assert_true(int(n.get(id, 0)) >= 60, "种子 %d 的 %s 太少：%d" % [seed, id, int(n.get(id, 0))])


func test_deposits_wrap_across_the_seam() -> void:
	var g := _gen(3)
	for x in range(-20, 20):
		assert_eq(g.slope_at(x), g.slope_at(x + g.shape.width_cells))
		assert_eq(g._bed[g.shape.wrap_x(x)], g._bed[g.shape.wrap_x(x + g.shape.width_cells)])


func test_thorns_grow_only_on_gravel_slopes() -> void:
	var s := _session()
	s.new_world(20261217, 2360.0)
	var g := s.grid.generator as TerrainGenerator
	var n := 0
	for e in s.sources.entries():
		if e.kind == THORN_SOURCE:
			n += 1
			assert_true(g.slope_at(e.cell.x) >= 5, "硬棘在坡上")
			assert_eq(Cell.fg(g.cell_at(e.cell.x, e.cell.y)), TileRegistry.AIR)
	assert_true(n >= 5, "全星至少 5 丛：%d" % n)


# ---- 旧世界 ----

func test_old_world_gets_thorns_and_keeps_its_sources() -> void:
	var s := _session()
	s.new_world(20261217, 2360.0)
	# 仿造加入硬棘之前存的档：没有硬棘条目，地形版本 2，一处韧草已采空
	var old := s.sources.to_array().filter(func(d: Dictionary) -> bool: return d["kind"] != THORN_SOURCE)
	old[0]["stock"] = 0
	var doc: Dictionary = JSON.parse_string(JSON.stringify(WorldSave.serialize(s.grid, "", {"spawn_x": 2360.0},
		s.containers, s.world_drops, s.zones, s.facilities, s.sources)))
	doc["sources"] = JSON.parse_string(JSON.stringify(old))
	doc["generator"]["version"] = 2
	var r := WorldSave.deserialize(doc, reg, s.make_generator, s.catalog, s.source_kinds)
	assert_eq(r.error, "")
	assert_eq(r.sources.missing_kinds(), [THORN_SOURCE])
	var s2 := _session()
	s2.install_grid(r.grid, r.containers, r.drops, r.zones, r.facilities, r.sources)
	s2.spawn_x = 2360.0
	s2.ensure_sources()
	var after := s2.sources.to_array()
	assert_eq(JSON.stringify(after.slice(0, old.size())), JSON.stringify(old), "原有产地与存量不动，采空的不回填")
	assert_true(after.size() > old.size(), "补上了硬棘")
	for d: Dictionary in after.slice(old.size()):
		assert_eq(d["kind"], THORN_SOURCE)
	assert_eq(s2.sources.validate(), "")
	s2.ensure_sources()
	assert_eq(s2.sources.size(), after.size(), "再读一次不重复补")


# ---- 不靠调试键做出 8 个配方 ----

## 所有配方摊到原料的总需求（中间产物按配方展开）。
func _raw_needs(s: WorldSession) -> Dictionary:
	var need := {}
	var todo: Array = BLOCKED.map(func(rid: String) -> Array: return [rid, 1])
	while not todo.is_empty():
		var job: Array = todo.pop_back()
		var rec := s.recipes.get_recipe(job[0])
		for id: String in rec.input_order:
			var n := int(rec.inputs[id]) * int(job[1])
			var makers := s.recipes.makers_of(id)
			if makers.is_empty():
				need[id] = int(need.get(id, 0)) + n
			else:
				todo.append([makers[0], n])
	return need


## 在出生点附近由近到远找某种方块，逐格化尘直到够数。
func _mine(s: WorldSession, a: Actor, item: String, want: int) -> void:
	var tile := int(s.drops.find_key(item))
	var g := s.grid.generator as TerrainGenerator
	var power := DissolveQueue.new(s.grid, FrameBudgetScheduler.new(100000), a.rank)
	power.cultivation = a.cultivation
	power.drops = s.drops
	for d in range(0, 1200):
		for x: int in [2360 + d, 2360 - d]:
			for y in range(g.surface_y(x), g.seal_band(x).x):
				if a.cultivation.item_count(item) >= want:
					return
				if Cell.fg(g.cell_at(x, y)) != tile:
					continue
				var c := s.grid.shape.wrap_x(x)
				s.grid.ensure_chunk(floori(float(c) / WorldShape.CHUNK_SIZE), floori(float(y) / WorldShape.CHUNK_SIZE))
				a.cultivation.quota.value = a.cultivation.quota.max_value
				power.strike(Vector2i(c, y), PowerTier.of(PowerTier.Tier.RESTRAINED))
				power.flush()


func _harvest(s: WorldSession, a: Actor, item: String, want: int) -> void:
	for e in s.sources.entries():
		if s.sources.kind_of(e).item != item:
			continue
		while a.cultivation.item_count(item) < want and s.harvest(a, e.cell) == "":
			pass


func test_blocked_recipes_can_be_made_without_debug_items() -> void:
	var s := _session()
	s.new_world(20261217, 2360.0)
	var a := _actor(s)
	s.put_at_spawn(a)
	var got: Array = []
	s.craft_finished.connect(func(_who: Actor, rid: String, reason: String) -> void: got.append([rid, reason]))
	var need := _raw_needs(s)
	for id: String in [IRON, XUAN, AMETHYST, THORN]:
		assert_true(need.has(id), "%s 在需求里" % id)
	for id: String in need:
		if s.drops.values().has(id):
			_mine(s, a, id, int(need[id]))
		else:
			_harvest(s, a, id, int(need[id]))
		assert_true(a.cultivation.item_count(id) >= int(need[id]), "%s 采到 %d / %d" % [id, a.cultivation.item_count(id), int(need[id])])
	for rid: String in BLOCKED:
		_make(s, a, rid, got)
		assert_eq(got[-1] if not got.is_empty() else null, [rid, ""], "%s 做成" % rid)


## 先补齐中间材料，再做 rid。
func _make(s: WorldSession, a: Actor, rid: String, got: Array) -> void:
	var rec := s.recipes.get_recipe(rid)
	for id: String in rec.input_order:
		var makers := s.recipes.makers_of(id)
		while not makers.is_empty() and a.cultivation.item_count(id) < int(rec.inputs[id]):
			var before := a.cultivation.item_count(id)
			_make(s, a, makers[0], got)
			if a.cultivation.item_count(id) <= before:
				fail("%s 的中间材料 %s 没做出来" % [rid, id])
				return
	assert_eq(s.start_craft(a, rid), "", "%s 可以开始" % rid)
	for i in ceili(rec.seconds / DT) + 1:
		s.step(DT, {})
