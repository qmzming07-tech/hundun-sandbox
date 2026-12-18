extends TestCase
## 化尘与托举接上灵机池：凡俗零消耗、超凡按格扣、灵机不够不化尘、被挡下的出手只扣一次、灵石脉自动收取。

const GROUND := 64

var reg: TileRegistry
var grid: WorldGrid
var sched: FrameBudgetScheduler
var q: DissolveQueue
var cult: Cultivation
var rank := RankValue.new(1, 1)
var full := PowerTier.of(PowerTier.Tier.FULL)
var low := PowerTier.of(PowerTier.Tier.RESTRAINED)
var vein: int
var seal: int


func before_each() -> void:
	reg = SimFixture.registry()
	grid = SimFixture.flat_grid(GROUND)
	sched = FrameBudgetScheduler.new(100000)
	rank = RankValue.new(1, 1)
	cult = SimFixture.cultivation(rank)
	q = DissolveQueue.new(grid, sched, rank)
	q.cultivation = cult
	vein = reg.index_of("tile.lingshi_vein.low")
	seal = reg.index_of("tile.dimai_seal_rock")
	q.drops = {vein: "item.lingshi.low"}


func _put(c: Vector2i, tile: int) -> void:
	grid.set_cell(c.x, c.y, Cell.pack(tile, 0))


func test_mundane_is_free_even_with_empty_pool() -> void:
	cult.lingji = 0.0
	q.strike(Vector2i(40, GROUND + 12), full)
	q.flush()
	assert_true(q.dissolved > 100)
	assert_eq(cult.lingji, 0.0)
	assert_eq(q.starved, 0)


func test_supra_cells_cost_and_collect_stones() -> void:
	cult.lingji = 10.0
	var c := Vector2i(40, GROUND + 3)
	_put(c, vein)
	q.strike(c, low)
	q.flush()
	assert_eq(grid.get_fg(c.x, c.y), TileRegistry.AIR)
	assert_eq(cult.lingji, 10.0 - low.supra_cost)
	assert_eq(cult.item_count("item.lingshi.low"), 1, "化尘灵石脉自动收取下品灵石")


func test_supra_cell_refused_without_lingji() -> void:
	cult.lingji = 0.0
	var c := Vector2i(40, GROUND + 3)
	_put(c, vein)
	q.strike(c, low)
	q.flush()
	assert_eq(grid.get_fg(c.x, c.y), vein, "灵机不够就化不动超凡方块")
	assert_eq(q.starved, 1)
	assert_eq(cult.item_count("item.lingshi.low"), 0)


func test_blocked_strike_charges_once_not_per_cell() -> void:
	cult.lingji = 50.0
	for y in range(GROUND, GROUND + 30):
		for x in range(20, 60):
			_put(Vector2i(x, y), seal)
	q.strike(Vector2i(40, GROUND + 12), full)
	q.flush()
	assert_true(q.resisted > 100, "整片封岩都挡下")
	assert_eq(cult.lingji, 50.0 - full.blocked_cost, "这一次出手只扣一次")
	assert_eq(cult.blocked_spent_total, float(full.blocked_cost))
	q.strike(Vector2i(40, GROUND + 12), full)
	q.flush()
	assert_eq(cult.lingji, 50.0 - 2 * full.blocked_cost, "再出手一次再扣一次")


func test_blocked_cost_cannot_go_negative() -> void:
	cult.lingji = 2.0
	for y in range(GROUND, GROUND + 20):
		for x in range(25, 56):
			_put(Vector2i(x, y), seal)
	q.strike(Vector2i(40, GROUND + 6), full)
	q.flush()
	assert_eq(cult.lingji, 0.0)


func test_restrained_drag_on_seal_charges_per_click_cell() -> void:
	cult.lingji = 20.0
	for x in range(30, 35):
		_put(Vector2i(x, GROUND + 2), seal)
		q.strike(Vector2i(x, GROUND + 2), low)
	q.flush()
	assert_eq(cult.lingji, 20.0 - 5 * low.blocked_cost, "收敛每格就是一次出手")


func test_lift_pays_from_pool_and_blocked_once() -> void:
	var lift := TerrainLift.new(grid, rank)
	lift.cultivation = cult
	cult.lingji = 30.0
	var c := Vector2i(40, GROUND + 4)
	_put(c, vein)
	_put(c + Vector2i(1, 0), seal)
	_put(c + Vector2i(-1, 0), seal)
	var p := lift.grab(c, low)
	assert_true(p != null)
	assert_eq(cult.lingji, 30.0 - low.supra_cost, "部分成功：只付生效的成本，不扣被挡下的消耗（审查 0004 F4）")
	assert_eq(grid.get_fg(c.x + 1, c.y), seal)


func test_lift_fully_blocked_charges_once() -> void:
	var lift := TerrainLift.new(grid, rank)
	lift.cultivation = cult
	cult.lingji = 30.0
	var c := Vector2i(40, GROUND + 4)
	for dy in range(-5, 6):
		for dx in range(-5, 6):
			_put(c + Vector2i(dx, dy), seal)
	assert_true(lift.grab(c, low) == null, "全是封岩，什么也托不起")
	assert_eq(cult.lingji, 30.0 - low.blocked_cost, "完全挡下：这一次托举扣一次")


func test_mixed_full_strike_does_not_charge_blocked() -> void:
	# 全力一击打在封岩与灵石脉交界：有格子生效，就只付生效的成本，不扣被挡下的 6（审查 0004 F4）
	cult.lingji = 50.0
	var center := Vector2i(40, GROUND + 12)
	for y in range(GROUND, GROUND + 30):
		for x in range(20, 60):
			_put(Vector2i(x, y), seal)
	_put(center, vein)
	q.strike(center, full)
	q.flush()
	assert_true(q.resisted > 100)
	assert_eq(q.dissolved, 1)
	assert_eq(cult.lingji, 50.0 - full.supra_cost, "只扣化掉那一格灵石脉的成本")
	assert_eq(cult.blocked_spent_total, 0.0)
	assert_eq(cult.actions.open_count(), 0, "结算完的出手从账上移除")


func test_blocked_settles_only_after_last_cell_across_frames() -> void:
	# 化尘波跨帧推进：最后一格之前不结算；先挡后生效的顺序也不会提前扣费
	cult.lingji = 50.0
	var center := Vector2i(40, GROUND + 12)
	for y in range(GROUND, GROUND + 30):
		for x in range(20, 60):
			_put(Vector2i(x, y), seal)
	_put(center + Vector2i(8, 0), vein)   # 离圆心较远，较晚才到
	q.strike(center, full)
	q.advance(0.05)
	sched.run_frame()
	assert_true(q.resisted > 0, "近处的封岩已经挡下")
	assert_eq(cult.lingji, 50.0, "还有格子没结果，不能先扣")
	q.flush()
	assert_eq(cult.lingji, 50.0 - full.supra_cost)


func test_cleared_queue_does_not_charge() -> void:
	cult.lingji = 50.0
	for y in range(GROUND, GROUND + 30):
		for x in range(20, 60):
			_put(Vector2i(x, y), seal)
	q.strike(Vector2i(40, GROUND + 12), full)
	q.clear()
	assert_eq(cult.lingji, 50.0, "换世界清空队列：出手作废，不扣")
	assert_eq(cult.actions.open_count(), 0)


func test_empty_swing_does_not_charge() -> void:
	cult.lingji = 50.0
	q.strike(Vector2i(40, GROUND - 20), full)   # 空中，没有方块
	q.flush()
	assert_eq(cult.lingji, 50.0)


func test_rank_up_applies_to_queue_immediately() -> void:
	# 主角的位格只有一份：转化率推到中期，队列里的判定立刻按中期算
	cult.conversion = 0.9
	cult.convert_step(0.0)
	cult._update_rank()
	assert_eq(q.actor_rank.sub_rank, 2)
