extends TestCase
## 审查 0044 F1、0046：产物（化尘、击杀）任何一步失败、外层事务提交或回滚，总量都恰好一份。
## 事务进行中不化尘、不出手（InventoryTx.busy），来源原样留着；事务结束后再来一次，照常得到产物。
## 逐一组合：来源 × 落地结果 × 随身包有无空位 × 外层记下库存的哪一部分 × 提交或回滚 × 是否嵌套。

const GROUND := 64
const STONE := "item.lingshi.low"
const BRICK := "item.rock_brick"
const BAG := "item.storage_bag"
const CELL := Vector2i(40, GROUND + 3)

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


## 在外层事务里执行 fn。nested 时再套一层会提交的内层，内层结束后外层仍在进行。
func _in_tx(part: String, commit: bool, nested: bool, fn: Callable) -> void:
	var end := "" if commit else "abort"
	InventoryTx.run(_roots(part), func() -> String:
		if nested:
			InventoryTx.run([inv], func() -> String:
				return "")
			fn.call()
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


func _queue(landing: String) -> DissolveQueue:
	var vein := SimFixture.registry().index_of("tile.lingshi_vein.low")
	var q := DissolveQueue.new(SimFixture.flat_grid(GROUND), FrameBudgetScheduler.new(100000), cult.rank)
	q.cultivation = cult
	q.catalog = inv.catalog
	q.drops = {vein: STONE}
	for p: Dictionary in SimFixture.data().table("gather_presets"):
		q.presets[str(p["tier"])] = p
	q.world_drops = _landing(landing, q.grid.shape)
	q.grid.set_cell(CELL.x, CELL.y, Cell.pack(vein, 0))
	return q


func _field(landing: String, feet: Vector2, n: int = 3) -> CreatureField:
	var field := CreatureField.new(SimFixture.flat_grid(GROUND), SimFixture.data().table("creatures"), 99)
	for cy in field.grid.shape.height_chunks:
		for cx in field.grid.shape.width_chunks:
			field.grid.ensure_chunk(cx, cy)
	for i in field.defs.size():
		field.defs[i] = field.defs[i].duplicate()
	field.def_of("creature.spirit_beast")["drops"] = [{"item": STONE, "count": [n, n]}]
	field.world_drops = _landing(landing, field.grid.shape)
	field.spawn_at("creature.spirit_beast", feet).hp = 1
	return field


func _kill(field: CreatureField) -> Array[CreatureField.Hit]:
	cult.lingji = cult.capacity()
	return field.strike(field.creatures[0].body.center(), full.dissolve_radius, full, cult.rank, cult)


## 事务内新出手、或事务前已经排队：方块都不动、不花灵机；事务结束后化掉，恰好一枚。
func test_dissolve_waits_for_tx_then_yields_exactly_one() -> void:
	for tier: PowerTier in [low, full]:
		for queued: bool in [false, true]:
			_each_case(func(landing: String, part: String, commit: bool, nested: bool, label: String) -> void:
				var q := _queue(landing)
				var tile := q.grid.get_fg(CELL.x, CELL.y)
				if queued:
					q.strike(CELL, tier)
				var before := [inv.to_dict(), cult.lingji]
				_in_tx(part, commit, nested, func() -> void:
					if not queued:
						assert_eq(q.strike(CELL, tier), 0)
					q.advance(10.0)
					q.scheduler.run_until_idle()
					q.process_due()
					q.flush())
				assert_eq(q.grid.get_fg(CELL.x, CELL.y), tile, "事务里不动方块：" + label)
				assert_eq([inv.to_dict(), cult.lingji], before, label)
				if not queued:
					q.strike(CELL, tier)
				q.advance(10.0)
				q.scheduler.run_until_idle()
				var gone := q.grid.get_fg(CELL.x, CELL.y) != tile
				assert_eq(_total(q.world_drops), int(gone), label)
				assert_eq(gone, tier == full or inv.carry.space_for(STONE) > 0 or inv.count(STONE) > 0, "全力必化，收敛看有没有空位：" + label))


## 事务内出手打不到敌人；事务结束后击杀，掉落恰好一份。脚底在世界顶端、底端之外和正常位置。
func test_kill_waits_for_tx_then_drops_exactly_once() -> void:
	for feet: float in [0.0, float(GROUND), 132.0]:
		_each_case(func(landing: String, part: String, commit: bool, nested: bool, label: String) -> void:
			var field := _field(landing, Vector2(120, feet))
			_in_tx(part, commit, nested, func() -> void: assert_eq(_kill(field).size(), 0))
			assert_true(field.creatures[0].alive())
			assert_eq(_total(field.world_drops), 0, label)
			assert_true(_kill(field)[0].killed)
			assert_eq(_total(field.world_drops), 3, "脚底 %s，%s" % [feet, label]))


## 审查 0046 F4：待领取到上限时，放不下的部分都要报告出来，四处之和等于总数。
func test_pending_limit_reports_the_rest() -> void:
	for spare: int in [0, 1, 2, 3, 4]:
		_fresh(false)
		inv.pending[STONE] = Inventory.MAX_COUNT - spare
		var got := cult.receive_item(STONE, 3)
		assert_eq(got, {"bag": 0, "landed": 0, "pending": mini(3, spare), "left": maxi(0, 3 - spare)})
		assert_eq(inv.pending[STONE], Inventory.MAX_COUNT - spare + mini(3, spare))
		_fresh(false)
		inv.pending[STONE] = Inventory.MAX_COUNT - spare
		var h := _kill(_field("unbound", Vector2(120, GROUND)))[0]
		assert_eq(int(h.stashed.get(STONE, 0)) + int(h.discarded.get(STONE, 0)), 3, "击杀报告不漏")
		assert_eq(int(h.discarded.get(STONE, 0)), maxi(0, 3 - spare))
	# 能落地时根本用不到待领取
	_fresh(false)
	inv.pending[STONE] = Inventory.MAX_COUNT
	var field := _field("ok", Vector2(120, GROUND))
	assert_eq(_kill(field)[0].dropped, {STONE: 3})


func test_pending_limit_keeps_block_when_nowhere_to_go() -> void:
	_fresh(false)
	inv.pending[STONE] = Inventory.MAX_COUNT
	var q := _queue("unbound")
	var tile := q.grid.get_fg(CELL.x, CELL.y)
	q.strike(CELL, full)
	q.flush()
	assert_eq(q.grid.get_fg(CELL.x, CELL.y), tile, "没有去处就留着原块")
	assert_eq(inv.pending[STONE], Inventory.MAX_COUNT)
