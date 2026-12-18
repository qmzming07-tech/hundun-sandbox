extends TestCase
## T08：满包、满瓶（灵机满）、额度耗尽、全力破坏落地与拾取；预览说明去向，不悄悄损失。

const GROUND := 64
const SAND := "item.weathered_sand"
const STONE := "item.lingshi.low"

var data: WorldData
var reg: TileRegistry
var grid: WorldGrid
var sched: FrameBudgetScheduler
var q: DissolveQueue
var cult: Cultivation
var drops: WorldDrops
var low := PowerTier.of(PowerTier.Tier.RESTRAINED)
var full := PowerTier.of(PowerTier.Tier.FULL)
var sand: int
var vein: int


func before_each() -> void:
	data = SimFixture.data()
	reg = SimFixture.registry()
	grid = SimFixture.flat_grid(GROUND)
	sched = FrameBudgetScheduler.new(100000)
	cult = SimFixture.cultivation(RankValue.new(1, 1))
	cult.lingji = cult.capacity()
	q = DissolveQueue.new(grid, sched, cult.rank)
	q.cultivation = cult
	q.catalog = cult.inventory.catalog
	sand = reg.index_of("tile.weathered_sand")
	vein = reg.index_of("tile.lingshi_vein.low")
	q.drops = {sand: SAND, vein: STONE}
	for p: Dictionary in data.table("gather_presets"):
		q.presets[str(p["tier"])] = p
	drops = WorldDrops.new(q.catalog, grid.shape)
	q.world_drops = drops


func _put(c: Vector2i, tile: int) -> void:
	grid.set_cell(c.x, c.y, Cell.pack(tile, 0))


func _fill_bag() -> void:
	for i in cult.inventory.carry.size():
		cult.inventory.carry.add("item.rock_brick", 99)


func _all_items() -> Dictionary:
	var t := cult.inventory.tally()
	for k: String in drops.tally():
		t[k] = int(t.get(k, 0)) + int(drops.tally()[k])
	return t


func test_session_maps_sand_tile_to_item() -> void:
	var s := WorldSession.new(data, reg, sched)
	assert_eq(s.drops.get(sand), SAND, "风化砂岩方块化尘得风化砂岩")
	assert_true(s.vein_tiles.has(vein), "灵石脉是局部浓度来源（aura.json）")
	assert_false(s.vein_tiles.has(sand))


func test_mining_keeps_sand_in_bag() -> void:
	var c := Vector2i(40, GROUND + 1)
	_put(c, sand)
	q.strike(c, low)
	q.flush()
	assert_eq(grid.get_fg(c.x, c.y), TileRegistry.AIR)
	assert_eq(cult.item_count(SAND), 1)
	assert_eq(q.collected, 1)


func test_full_bag_keeps_block_and_refunds_quota() -> void:
	_fill_bag()
	var c := Vector2i(40, GROUND + 1)
	_put(c, sand)
	var quota := cult.quota.value
	q.strike(c, low)
	q.flush()
	assert_eq(grid.get_fg(c.x, c.y), sand, "包满保留原块")
	assert_eq(q.bag_full, 1)
	assert_eq(cult.quota.value, quota, "没处理成的格子退还额度")
	assert_true(cult.inventory.pending.is_empty(), "不进待领取")
	assert_eq(drops.size(), 0, "主动采集不落地")


func test_refine_preset_with_full_lingji_keeps_block() -> void:
	q.presets["restrained"] = {"id": "test.refine", "mode": "gather", "refine": [STONE], "discard": []}
	cult.lingji = cult.capacity()
	var stones := cult.item_count(STONE)
	var c := Vector2i(40, GROUND + 1)
	_put(c, vein)
	q.strike(c, low)
	q.flush()
	assert_eq(grid.get_fg(c.x, c.y), vein, "灵机全满：要炼化的保留原块")
	assert_eq(q.refine_full, 1)
	var g := cult.refine_gain(data.entry(STONE))
	cult.lingji = cult.capacity() - g - 5.0
	q.strike(c, low)
	q.flush()
	assert_eq(grid.get_fg(c.x, c.y), TileRegistry.AIR)
	assert_eq(cult.lingji, cult.capacity() - 5.0 - low.supra_cost, "扣出手费，炼化所得入账")
	assert_eq(cult.item_count(STONE), stones, "炼掉了，没入包")


func test_explicit_discard_only_when_chosen() -> void:
	q.presets["restrained"] = {"id": "test.discard", "mode": "gather", "refine": [], "discard": ["category:material"]}
	var c := Vector2i(40, GROUND + 1)
	_put(c, sand)
	q.strike(c, low)
	q.flush()
	assert_eq(q.discarded, 1)
	assert_eq(cult.item_count(SAND), 0)


func test_quota_exhausted_continues_at_sustained_rate() -> void:
	var n := int(cult.quota.max_value) + 6
	for i in n:
		_put(Vector2i(10 + i, GROUND + 1), sand)
	for i in n:
		q.strike(Vector2i(10 + i, GROUND + 1), low)
	assert_eq(q.deferred, 6, "额度外 6 格排队")
	sched.run_until_idle()
	assert_eq(cult.item_count(SAND), int(cult.quota.max_value), "额度内立刻处理")
	var interval := cult.quota.sustain_interval()
	q.advance(interval * 3.0 + 1e-4)
	sched.run_until_idle()
	assert_eq(cult.item_count(SAND), int(cult.quota.max_value) + 3, "按持续速度逐格处理")
	q.advance(interval * 3.0)
	sched.run_until_idle()
	assert_eq(cult.item_count(SAND), n, "最终全部处理，不拒绝")


func test_quota_regenerates_only_with_world_time() -> void:
	cult.quota.value = 0.0
	var doc: Variant = JSON.parse_string(JSON.stringify(CharacterSave.serialize("c_1", "甲", cult, BehaviorLog.new())))
	var c2 := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(doc, c2, BehaviorLog.new()).error, "")
	assert_eq(c2.quota.value, 0.0, "读档不刷新额度")
	c2.quota.advance(1.0)
	assert_eq(c2.quota.value, c2.quota.regen_per_s)


func test_full_strike_drops_products_merged_by_category() -> void:
	var center := Vector2i(40, GROUND + 6)
	var placed := 0
	for dy in range(-2, 3):
		for dx in range(-3, 4):
			_put(center + Vector2i(dx, dy), sand if (dx + dy) % 2 == 0 else vein)
			placed += 1
	var before := _all_items()
	q.strike(center, full)
	q.flush()
	assert_eq(cult.inventory.tally().get(SAND, 0), 0, "破坏动作的产物不直接入包")
	var t := drops.tally()
	assert_eq(int(t.get(SAND, 0)) + int(t.get(STONE, 0)), placed, "每个产物都落在地上")
	assert_true(drops.size() < placed, "按类别合并：%d 堆" % drops.size())
	for e in drops.entries():
		for id: String in e.items:
			assert_eq(q.catalog.category(id), e.category, "一堆只有一个类别")
	assert_eq(before.get(SAND, 0), 0)


func test_pickup_takes_what_fits_and_leaves_rest() -> void:
	var cell := Vector2i(40, GROUND - 1)
	assert_true(drops.add(cell, SAND, 150) != null)
	for i in cult.inventory.carry.size() - 1:
		cult.inventory.carry.add("item.rock_brick", 99)
	var got := drops.pickup(Vector2(40.5, GROUND - 0.5), cult.inventory)
	assert_eq(got, {SAND: 99}, "只剩一格：收 99")
	assert_eq(drops.tally(), {SAND: 51}, "其余留在原地")
	assert_eq(int(_all_items().get(SAND, 0)), 150, "守恒")
	assert_eq(drops.pickup(Vector2(80.5, GROUND - 0.5), cult.inventory), {}, "离得远拾不到")


func test_preview_matches_actual_outcome() -> void:
	for i in cult.inventory.carry.size() - 1:
		cult.inventory.carry.add("item.rock_brick", 99)
	cult.inventory.carry.add(SAND, 97)
	var cells: Array[Vector2i] = []
	for i in 4:
		var c := Vector2i(30 + i, GROUND + 1)
		_put(c, sand)
		cells.append(c)
	var p := q.preview(cells[0], low)
	assert_eq(p["keep"], {SAND: 1})
	var lingji := cult.lingji
	var quota := cult.quota.value
	var bag := cult.inventory.to_dict()
	assert_eq(cult.lingji, lingji, "预览不扣灵机")
	assert_eq(cult.quota.value, quota, "预览不占额度")
	assert_eq(cult.inventory.to_dict(), bag, "预览不改包")
	var kept := 0
	var blocks := 0
	for c in cells:
		var pv := q.preview(c, low)
		kept += int(pv["keep"].get(SAND, 0))
		blocks += int(pv["keep_block"].get(SAND, 0))
		q.strike(c, low)
		q.flush()
	assert_eq(kept, 2, "预览：两格入包")
	assert_eq(blocks, 2, "预览：两格包满留原块")
	assert_eq(q.collected, 2)
	assert_eq(q.bag_full, 2)


func test_kill_overflow_falls_to_world_drop_not_pending() -> void:
	var g := SimFixture.flat_grid(GROUND)
	var field := CreatureField.new(g, data.table("creatures"), 7)
	field.world_drops = WorldDrops.new(q.catalog, g.shape)
	for i in cult.inventory.carry.size():
		cult.inventory.carry.add(STONE, 99)
	var b := field.spawn_at("creature.spirit_beast", Vector2(120, GROUND - 2))
	b.hp = 1
	var hits := field.strike(b.body.center(), full.dissolve_radius, full, cult.rank, cult)
	var h: CreatureField.Hit = hits[0]
	assert_true(h.killed)
	var n := int(h.dropped.get(STONE, 0))
	assert_true(n >= 1, "放不下的落地")
	assert_eq(field.world_drops.tally().get(STONE, 0), n)
	assert_true(cult.inventory.pending.is_empty(), "B1 起新产出不进待领取")
