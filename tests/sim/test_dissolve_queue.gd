extends TestCase
## 化尘队列：经帧预算调度器分帧执行、按时刻由近及远推进、凡俗零消耗、位格不足的格子不动、接缝两侧一致。

const GROUND := 64

var reg: TileRegistry
var grid: WorldGrid
var now := 0
var sched: FrameBudgetScheduler
var q: DissolveQueue
var dissolved: Array = []
var resisted: Array = []
var full := PowerTier.of(PowerTier.Tier.FULL)
var low := PowerTier.of(PowerTier.Tier.RESTRAINED)


func before_each() -> void:
	reg = SimFixture.registry()
	grid = SimFixture.flat_grid(GROUND)
	now = 0
	# 每次调用时钟前进 10µs：预算 1000µs 的一帧大约能跑几十步
	sched = FrameBudgetScheduler.new(1000, func() -> int:
		now += 10
		return now)
	q = DissolveQueue.new(grid, sched, RankValue.new(1, 1))
	dissolved = []
	resisted = []
	q.cell_dissolved.connect(func(x: int, y: int, t: int, _tier: int) -> void: dissolved.append([Vector2i(x, y), t]))
	q.cell_resisted.connect(func(x: int, y: int, t: int, _tier: int) -> void: resisted.append([Vector2i(x, y), t]))


func _run(seconds: float, frames: int) -> void:
	for i in frames:
		q.advance(seconds / frames)
		sched.run_frame()


func test_restrained_breaks_one_cell_through_scheduler() -> void:
	var c := Vector2i(40, GROUND + 2)
	assert_eq(q.strike(c, low), 1)
	assert_ne(grid.get_fg(c.x, c.y), TileRegistry.AIR, "登记时还没有破坏，要等调度器")
	assert_true(sched.has(DissolveQueue.TASK_KEY))
	sched.run_frame()
	assert_eq(grid.get_fg(c.x, c.y), TileRegistry.AIR)
	assert_eq(dissolved.size(), 1)
	assert_eq(q.spent, 0, "凡俗零消耗")
	assert_eq(q.pending(), 0)
	assert_false(sched.has(DissolveQueue.TASK_KEY), "做完后任务退出队列")


func test_strike_on_air_registers_nothing() -> void:
	assert_eq(q.strike(Vector2i(40, 5), full), 0)
	assert_eq(q.pending(), 0)
	assert_false(sched.has(DissolveQueue.TASK_KEY))


func test_full_strike_spreads_outward_over_time() -> void:
	var c := Vector2i(100, GROUND + 14)
	var n := q.strike(c, full, 3)
	assert_true(n > 300, "全力一击在地下应削掉数百格，实际 %d" % n)
	sched.run_frame()
	assert_eq(grid.get_fg(c.x, c.y), TileRegistry.AIR, "圆心立即化尘")
	var far := c + Vector2i(10, 0)
	assert_ne(grid.get_fg(far.x, far.y), TileRegistry.AIR, "远处要等化尘波到达")
	_run(0.5, 30)
	assert_eq(q.pending(), 0)
	assert_eq(dissolved.size(), n)
	assert_eq(grid.get_fg(far.x, far.y), TileRegistry.AIR)
	# 化尘顺序由近及远
	var last := 0.0
	for d: Array in dissolved:
		var dist := Vector2(d[0] - c).length()
		assert_true(dist >= last - 1.5, "化尘顺序大致由近及远")
		last = maxf(last, dist)
	assert_eq(q.spent, 0, "全是凡俗玄武岩，零消耗")


func test_each_frame_respects_budget_step_size() -> void:
	# 换成慢时钟：每次读时钟前进 200µs，1000µs 的预算一帧只够几步
	sched = FrameBudgetScheduler.new(1000, func() -> int:
		now += 200
		return now)
	q = DissolveQueue.new(grid, sched, RankValue.new(1, 1))
	q.cell_dissolved.connect(func(x: int, y: int, t: int, _tier: int) -> void: dissolved.append([Vector2i(x, y), t]))
	q.strike(Vector2i(100, GROUND + 14), PowerTier.of(PowerTier.Tier.FULL), 1)
	q.advance(10.0)   # 一次放出全部
	var st := sched.run_frame()
	assert_true(st.steps >= 1)
	assert_true(dissolved.size() <= st.steps * DissolveQueue.STEP_CELLS, "每步最多 %d 格" % DissolveQueue.STEP_CELLS)
	assert_true(q.pending() > 0, "一帧做不完，留到后面几帧")


func test_seal_rock_resists_and_vein_costs() -> void:
	var seal := reg.index_of("tile.dimai_seal_rock")
	var vein := reg.index_of("tile.lingshi_vein.low")
	var c := Vector2i(60, GROUND + 10)
	grid.set_cell(c.x + 1, c.y, Cell.pack(seal))
	grid.set_cell(c.x - 1, c.y, Cell.pack(vein))
	q.strike(c, full, 2)
	q.flush()
	assert_eq(grid.get_fg(c.x + 1, c.y), seal, "二阶封岩，全力也打不动")
	assert_eq(grid.get_fg(c.x - 1, c.y), TileRegistry.AIR, "同阶灵石脉阶段 2 按生效")
	assert_eq(resisted.size(), 1)
	assert_eq(resisted[0], [Vector2i(c.x + 1, c.y), seal])
	assert_eq(q.spent, full.supra_cost, "只有灵石脉一格花了灵机")
	assert_eq(q.resisted, 1)


func test_walls_and_seam() -> void:
	var w := grid.shape.width_cells
	var y := GROUND + 3
	grid.set_cell(w - 1, y, Cell.pack(reg.index_of("tile.red_shale"), reg.index_of("tile.red_shale")))
	# 从接缝左侧的可视坐标 -1 出手，等价于 w - 1
	q.strike(Vector2i(-1, y), low)
	q.flush()
	var v := grid.get_cell(w - 1, y)
	assert_eq(Cell.fg(v), TileRegistry.AIR)
	assert_eq(Cell.wall(v), reg.index_of("tile.red_shale"), "化尘只去前景，背景墙保留")
	assert_eq(dissolved[0][0], Vector2i(-1, y), "信号保留出手时的可视坐标，特效画在原处")


func test_overlapping_strikes_do_not_double_count() -> void:
	var c := Vector2i(120, GROUND + 14)
	var a := q.strike(c, full, 1)
	q.advance(0.05)
	q.strike(c + Vector2i(3, 0), full, 2)
	_run(1.0, 60)
	var unique := {}
	for d: Array in dissolved:
		unique[d[0]] = true
	assert_eq(unique.size(), dissolved.size(), "同一格只化尘一次")
	assert_true(dissolved.size() > a)


func test_clear_and_flush() -> void:
	q.strike(Vector2i(100, GROUND + 14), full, 1)
	q.clear()
	assert_eq(q.pending(), 0)
	assert_false(sched.has(DissolveQueue.TASK_KEY))
	var n := q.strike(Vector2i(100, GROUND + 14), full, 1)
	q.flush()
	assert_eq(dissolved.size(), n, "flush 立即做完全部")
