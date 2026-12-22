extends TestCase
## 审查 0046 F3：越界击杀与越界重伤的掉落要落在能走到或挖到的空格里，不埋进底部打不动的封岩。
## 用真实地形（种子 20261217），拾取用玩家真实的身体位置。

const SEED := 20261217
const STONE := "item.lingshi.low"

var s: WorldSession
var a: Actor
var full := PowerTier.of(PowerTier.Tier.FULL)


func before_each() -> void:
	s = WorldSession.new(SimFixture.data(), SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.new_world(SEED, 40.0)
	s.world_id = "w_1"
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	a.character_id = "c_1"
	s.add_actor(a)


func _load_around(x: int, y: int) -> void:
	var cs := WorldShape.CHUNK_SIZE
	for cy in s.grid.shape.height_chunks:
		if absi(cy * cs - y) <= 3 * cs:
			for cx in range(floori(float(x) / cs) - 2, floori(float(x) / cs) + 3):
				s.grid.ensure_chunk(cx, cy)


func _kill_at(feet: Vector2) -> CreatureField.Hit:
	a.cultivation.lingji = a.cultivation.capacity()
	var mob := s.creatures.spawn_at("creature.spirit_beast", feet)
	mob.hp = 1
	return s.creatures.strike(mob.body.center(), full.dissolve_radius, full, a.cultivation.rank, a.cultivation)[0]


func _fill_bag() -> void:
	a.cultivation.inventory.reset()
	var carry := a.cultivation.inventory.carry
	carry.add("item.rock_brick", carry.space_for("item.rock_brick"))


## 每一堆都不在实心格里，也不在封岩里；存读一次后走到那里能全部捡起。
func _assert_pickable(total: int) -> void:
	var drops := WorldDrops.new(s.catalog, s.grid.shape)
	assert_eq(drops.apply_array(JSON.parse_string(JSON.stringify(s.world_drops.to_array())), "w_1"), "")
	a.cultivation.inventory.reset()
	for e in drops.entries():
		assert_false(s.grid.is_solid(e.cell.x, e.cell.y), "落点是空格：%s" % e.cell)
		drops.pickup(Vector2(e.cell) + Vector2(0.5, 0.5), a.cultivation.inventory, "c_1", "w_1")
	assert_eq(drops.size(), 0)
	assert_eq(a.cultivation.inventory.count(STONE), total)


func test_kill_below_world_lands_in_open_cell_and_merges() -> void:
	var h := s.grid.shape.height_cells
	for x: int in [40, 0, s.grid.shape.width_cells - 1]:
		s.world_drops = WorldDrops.new(s.catalog, s.grid.shape)
		s.creatures.world_drops = s.world_drops
		s.creatures.clear()
		_load_around(x, h - 1)
		_fill_bag()
		assert_true(s.grid.is_solid(x, h - 1), "底部是封岩")
		var total := 0
		for i in 3:
			total += int(_kill_at(Vector2(x + 0.5, h + 2)).dropped.get(STONE, 0))
		assert_true(total > 0)
		assert_eq(s.world_drops.size(), 1, "落在同一处并成一堆")
		_assert_pickable(total)


## 顶部同列被方块封住：绕到旁边最近的空格。
func test_kill_above_sealed_top_lands_beside_it() -> void:
	var seal := s.registry.index_of("tile.dimai_seal_rock")
	_load_around(40, 0)
	_fill_bag()
	for x in range(37, 44):
		for y in 4:
			s.grid.set_cell(x, y, Cell.pack(seal, 0))
	var n := int(_kill_at(Vector2(40.5, 0.0)).dropped.get(STONE, 0))
	assert_true(n > 0)
	_assert_pickable(n)


## 附近一个空格都没有：不落地，进待领取。
func test_no_open_cell_goes_to_pending() -> void:
	var seal := s.registry.index_of("tile.dimai_seal_rock")
	s.install_grid(SimFixture.flat_grid(0))
	assert_eq(s.grid.open_cell_near(Vector2i(40, 5)), WorldGrid.NO_CELL, "没有加载的空格")
	for cy in s.grid.shape.height_chunks:
		for cx in s.grid.shape.width_chunks:
			s.grid.ensure_chunk(cx, cy)
	assert_true(seal > 0 and s.grid.is_solid(40, 5))
	_fill_bag()
	var h := _kill_at(Vector2(40.5, 5.0))
	assert_true(int(h.stashed.get(STONE, 0)) > 0)
	assert_eq(a.cultivation.inventory.pending.get(STONE, 0), int(h.stashed[STONE]))
	assert_eq(s.world_drops.size(), 0)


## 越底重伤的遗落同样落在空格里，只有原角色能取回。
func test_death_drop_below_world_is_pickable() -> void:
	var h := s.grid.shape.height_cells
	_load_around(40, h - 1)
	a.cultivation.inventory.add(STONE, 8)
	a.body.position = Vector2(40.0, h + 1.0)
	s.knockout(a, "test")
	assert_true(s.last_loss != null)
	_assert_pickable(4)


## 事务进行中：重伤不结算、模拟不推进；结束后照常。
func test_step_and_knockout_wait_for_tx() -> void:
	a.cultivation.inventory.add(STONE, 8)
	var t := s.world_time
	InventoryTx.run([SimFixture.cultivation().inventory], func() -> String:
		s.step(1.0, {})
		assert_eq(s.knockout(a, "test"), 0.0)
		return "")
	assert_eq(s.world_time, t)
	assert_true(s.fallen == null)
	assert_eq(a.cultivation.inventory.count(STONE), 8)
