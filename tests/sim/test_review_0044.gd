extends TestCase
## 审查 0044 F1：产物（化尘、击杀）从来源消失到有着落，任何一步失败、外层事务提交或回滚，总量都恰好一份。
## 逐一组合：来源 × 落地结果 × 随身包有无空位 × 外层记下库存的哪一部分 × 提交或回滚 × 是否嵌套。

const GROUND := 64
const STONE := "item.lingshi.low"
const BRICK := "item.rock_brick"
const BAG := "item.storage_bag"

var cult: Cultivation
var inv: Inventory
var low := PowerTier.of(PowerTier.Tier.RESTRAINED)
var full := PowerTier.of(PowerTier.Tier.FULL)


## 落地总被拒绝的世界掉落。
class RefusingDrops extends WorldDrops:
	func add(_cell: Vector2i, _item_id: String, _n: int) -> Entry:
		return null


func _fresh(room: bool) -> void:
	cult = SimFixture.cultivation(RankValue.new(1, 1))
	cult.lingji = cult.capacity()
	inv = cult.inventory
	inv.reset()
	inv.add(BAG, 1)
	assert_eq(inv.equip_from(inv.carry, 0), "")
	if not room:
		assert_eq(inv.add(BRICK, inv.carry.space_for(BRICK)), 0)


func _landing(kind: String, shape: WorldShape) -> WorldDrops:
	match kind:
		"ok":
			return WorldDrops.new(inv.catalog, shape)
		"refused":
			return RefusingDrops.new(inv.catalog, shape)
	return null


func _roots(part: String) -> Array:
	match part:
		"inventory":
			return [inv]
		"carry":
			return [inv.carry]
		"equip":
			return [inv.equip["storage"]]
	return [inv.bags()[0]]


## 在外层事务里执行 fn。nested 时再套一层会提交的内层，产物要等最外层结束才入包。
func _in_tx(part: String, commit: bool, nested: bool, fn: Callable) -> void:
	var end := "" if commit else "abort"
	InventoryTx.run(_roots(part), func() -> String:
		if nested:
			InventoryTx.run([inv], func() -> String:
				fn.call()
				return "")
		else:
			fn.call()
		return end)


func _each_case(fn: Callable) -> void:
	for landing: String in ["ok", "refused", "unbound"]:
		for room: bool in [true, false]:
			for part: String in ["inventory", "carry", "equip", "bag"]:
				for commit: bool in [true, false]:
					for nested: bool in [false, true]:
						_fresh(room)
						fn.call(landing, part, commit, nested, "落地 %s，空位 %s，外层 %s，提交 %s，嵌套 %s" % [landing, room, part, commit, nested])


func _total(drops: WorldDrops) -> int:
	return int(inv.tally().get(STONE, 0)) + (int(drops.tally().get(STONE, 0)) if drops != null else 0)


## 收敛（入包）与全力（落地）化一格灵石脉：方块还在就没有产物，方块没了就恰好一枚。
func test_dissolve_product_is_never_lost_or_doubled() -> void:
	var reg := SimFixture.registry()
	var vein := reg.index_of("tile.lingshi_vein.low")
	for tier: PowerTier in [low, full]:
		var broken := [0]
		_each_case(func(landing: String, part: String, commit: bool, nested: bool, label: String) -> void:
			var grid := SimFixture.flat_grid(GROUND)
			var q := DissolveQueue.new(grid, FrameBudgetScheduler.new(100000), cult.rank)
			q.cultivation = cult
			q.catalog = inv.catalog
			q.drops = {vein: STONE}
			for p: Dictionary in SimFixture.data().table("gather_presets"):
				q.presets[str(p["tier"])] = p
			q.world_drops = _landing(landing, grid.shape)
			var cell := Vector2i(40, GROUND + 3)
			grid.set_cell(cell.x, cell.y, Cell.pack(vein, 0))
			_in_tx(part, commit, nested, func() -> void:
				q.strike(cell, tier)
				q.flush())
			var gone := grid.get_fg(cell.x, cell.y) != vein
			broken[0] += int(gone)
			assert_eq(_total(q.world_drops), int(gone), label))
		assert_true(broken[0] > 0, "确实化掉过方块")


## 击杀：脚底在世界最上沿（身体中心越界）和正常位置，掉落都恰好一份。
func test_kill_drops_are_never_lost_or_doubled() -> void:
	for feet: float in [0.0, float(GROUND)]:
		_each_case(func(landing: String, part: String, commit: bool, nested: bool, label: String) -> void:
			var grid := SimFixture.flat_grid(GROUND)
			var field := CreatureField.new(grid, SimFixture.data().table("creatures"), 99)
			for i in field.defs.size():
				field.defs[i] = field.defs[i].duplicate()
			field.def_of("creature.spirit_beast")["drops"] = [{"item": STONE, "count": [3, 3]}]
			field.world_drops = _landing(landing, grid.shape)
			var mob := field.spawn_at("creature.spirit_beast", Vector2(120, feet))
			mob.hp = 1
			var hit := [null]
			_in_tx(part, commit, nested, func() -> void:
				hit[0] = field.strike(mob.body.center(), full.dissolve_radius, full, cult.rank, cult)[0])
			assert_true((hit[0] as CreatureField.Hit).killed)
			assert_eq(_total(field.world_drops), 3, "脚底 %s，%s" % [feet, label]))


## 越界的尸身：掉落规整到世界内最近的一行，能存档、能拾取。
func test_out_of_bounds_kill_lands_inside_world() -> void:
	_fresh(false)
	var grid := SimFixture.flat_grid(GROUND)
	for feet: float in [0.0, float(grid.shape.height_cells + 4)]:
		var field := CreatureField.new(grid, SimFixture.data().table("creatures"), 99)
		field.world_drops = WorldDrops.new(inv.catalog, grid.shape)
		var mob := field.spawn_at("creature.spirit_beast", Vector2(120, feet))
		mob.hp = 1
		cult.lingji = cult.capacity()
		var h: CreatureField.Hit = field.strike(mob.body.center(), full.dissolve_radius, full, cult.rank, cult)[0]
		assert_true(int(h.dropped.get(STONE, 0)) > 0)
		assert_true(inv.pending.is_empty())
		assert_eq(field.world_drops.validate(), "")


## 没有落点时产物等最外层事务结束再入包；期间库存不变，之后只入一次。
func test_deferred_receive_waits_for_outermost_and_runs_once() -> void:
	for commit: bool in [true, false]:
		_fresh(true)
		InventoryTx.run([inv.carry], func() -> String:
			InventoryTx.run([inv], func() -> String:
				assert_eq(cult.receive_item(STONE, 5), 0, "此刻还没入包")
				return "")
			assert_eq(inv.count(STONE), 0, "内层结束不算，外层仍可能退回")
			return "" if commit else "abort")
		assert_eq(inv.count(STONE), 5)
		InventoryTx.run([inv], func() -> String: return "")
		assert_eq(inv.count(STONE), 5, "只入一次")


## 别的角色的事务不影响这名角色当场入包。
func test_other_inventory_tx_does_not_defer() -> void:
	_fresh(true)
	var other := SimFixture.cultivation().inventory
	InventoryTx.run([other], func() -> String:
		assert_eq(cult.receive_item(STONE, 2), 2)
		return "abort")
	assert_eq(inv.count(STONE), 2)
