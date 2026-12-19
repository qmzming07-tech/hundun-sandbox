extends TestCase
## 审查 0019 F1 回归：化尘作业绑定登记时的方块。登记后格子被整体移动、替换或托举换成别的方块，
## 旧作业作废（退还额度、按落空结账），不能按新方块结算，否则把矿脉移到已排队的无产物格上就能绕过采集额度与持续速度。
## 对照：零额度、部分额度、跨接缝移动、存档前 process_due、重复处理不重复退款。

const GROUND := 64
const BRICK := "item.rock_brick"
const STONE := "item.lingshi.low"

var reg: TileRegistry
var s: WorldSession
var b: Builder
var a: Actor
var q: DissolveQueue
var sched: FrameBudgetScheduler
var cult: Cultivation
var low := PowerTier.of(PowerTier.Tier.RESTRAINED)
var vein: int
var basalt: int


func before_each() -> void:
	reg = SimFixture.registry()
	sched = FrameBudgetScheduler.new(100000)
	s = WorldSession.new(SimFixture.data(), reg, sched)
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	cult = SimFixture.cultivation(rank)
	a = Actor.new("actor.a", rank, cult)
	s.add_actor(a)
	s.put_at_spawn(a)
	b = s.builder
	q = DissolveQueue.new(s.grid, sched, rank)
	q.cultivation = cult
	q.catalog = cult.inventory.catalog
	q.drops = s.drops
	for p: Dictionary in SimFixture.data().table("gather_presets"):
		q.presets[str(p["tier"])] = p
	vein = reg.index_of("tile.lingshi_vein.low")
	basalt = reg.index_of("tile.dense_basalt")


## 头顶一行：偶数格矿脉、奇数格玄岩（共 2n 格），返回最左格
func _row(o: Vector2i, n: int) -> void:
	for i in 2 * n:
		s.grid.set_cell(o.x + i, o.y, Cell.pack(vein if i % 2 == 0 else basalt))


func _sky() -> Vector2i:
	return Vector2i(a.body.center().floor()) + Vector2i(-3, -10)


func _row_cells(o: Vector2i, n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for i in 2 * n:
		out.append(o + Vector2i(i, 0))
	return out


func _strike_basalt(o: Vector2i, n: int) -> void:
	for i in n:
		assert_eq(q.strike(o + Vector2i(2 * i + 1, 0), low), 1)


func test_moving_veins_onto_queued_basalt_yields_nothing() -> void:
	var o := _sky()
	_row(o, 4)
	cult.quota.value = 0.0
	cult.lingji = 10.0
	_strike_basalt(o, 4)
	# 调度器执行前整行右移一格：矿脉落到已登记的玄岩位置
	assert_eq(b.commit(a, b.plan_move(a, _row_cells(o, 4), Vector2i(1, 0))), "")
	sched.run_until_idle()
	assert_eq(cult.item_count(STONE), 0, "不立即收取新移入的矿物")
	assert_eq(q.pending(), 0)
	assert_eq(q.retargeted, 4)
	assert_eq(cult.lingji, 10.0, "作废的作业不扣灵机")
	assert_eq(cult.quota.value, 0.0, "玄岩没占额度，也不退出额度")
	for i in 4:
		assert_eq(s.grid.get_fg(o.x + 2 * i + 1, o.y), vein, "矿格保留")
	# 对照：直接登记矿脉，零额度只能按持续速度排队
	q.strike(o + Vector2i(1, 0), low)
	sched.run_until_idle()
	assert_eq(cult.item_count(STONE), 0)
	assert_eq(q.pending(), 1, "零额度时矿脉照常排队等持续速度")


func test_partial_quota_is_refunded_once_when_target_changes() -> void:
	var o := _sky()
	_row(o, 2)
	cult.quota.value = 2.0
	cult.lingji = 10.0
	# 两格矿脉占了 2 格额度
	q.strike(o, low)
	q.strike(o + Vector2i(2, 0), low)
	assert_eq(cult.quota.value, 0.0)
	# 整行左移一格前先把左边腾空：矿脉换成玄岩
	assert_eq(b.commit(a, b.plan_move(a, _row_cells(o, 2), Vector2i(-1, 0))), "")
	sched.run_until_idle()
	assert_eq(cult.item_count(STONE), 0, "原矿格已换成玄岩：不按玄岩化尘、也不收矿")
	assert_eq(cult.quota.value, 2.0, "两格额度都退回")
	assert_eq(q.retargeted, 2)
	q.flush()
	assert_eq(cult.quota.value, 2.0, "重复处理不重复退款")


func test_move_across_seam_is_handled() -> void:
	var w := s.grid.shape.width_cells
	var y := _sky().y
	var o := Vector2i(w - 3, y)   # 第二格玄岩用接缝右侧的可视写法 w（= 0）登记
	_row(o, 2)
	cult.quota.value = 0.0
	_strike_basalt(o, 2)
	assert_eq(b.commit(a, b.plan_move(a, _row_cells(o, 2), Vector2i(1, 0))), "")
	sched.run_until_idle()
	assert_eq(cult.item_count(STONE), 0)
	assert_eq(q.retargeted, 2)
	assert_eq(s.grid.get_fg(0, y), vein, "跨过接缝移到已登记格的矿脉保留")
	assert_eq(s.grid.get_fg(w - 2, y), vein)


func test_process_due_before_save_does_not_collect_moved_veins() -> void:
	var o := _sky()
	_row(o, 3)
	cult.quota.value = 0.0
	_strike_basalt(o, 3)
	assert_eq(b.commit(a, b.plan_move(a, _row_cells(o, 3), Vector2i(1, 0))), "")
	q.process_due()
	assert_eq(cult.item_count(STONE), 0, "存档前处理到时格也不收新移入的矿物")
	assert_eq(q.pending(), 0)


func test_unchanged_targets_still_dissolve() -> void:
	var o := _sky()
	_row(o, 2)
	cult.quota.value = 5.0
	cult.lingji = 10.0
	q.strike(o, low)
	q.strike(o + Vector2i(1, 0), low)
	# 同种方块原地重放（化尘前换成同一种方块）不算换目标
	s.grid.set_cell(o.x, o.y, Cell.pack(vein))
	sched.run_until_idle()
	assert_eq(cult.item_count(STONE), 1, "原目标照常化尘入包")
	assert_eq(s.grid.get_fg(o.x + 1, o.y), TileRegistry.AIR, "玄岩照常化尘")
	assert_eq(q.retargeted, 0)
