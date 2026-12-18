class_name DissolveQueue
extends RefCounted
## 化尘队列：所有方块破坏（收敛的逐格开采、全力一击的大范围化尘）都从这里走，经统一的帧预算调度器执行。
##
## 出手时只把“哪一格、第几秒生效”登记下来；advance(dt) 推进时钟，把到时的格子放进待办，
## 待办由调度器分帧处理，每步最多 STEP_CELLS 格。所以一击削掉几百格也不会卡住一帧，
## 预算不够时化尘波会稍稍放慢，而不是掉帧。
##
## 每格处理时先过 PowerRule（位格判定 + 消耗），凡俗材质零消耗；位格不足的格子保持原样并发出 cell_resisted。
## 信号里的 x 保持出手时的可视坐标（不取模），表现层可以直接在原处放特效。

## 一格化尘完成。tile 为原前景方块序号。
signal cell_dissolved(x: int, y: int, tile: int, tier: int)
## 一格因位格不足没有被化尘。
signal cell_resisted(x: int, y: int, tile: int, tier: int)

const TASK_KEY := "dissolve"
## 比 chunk 绘制更先做：玩家眼前的反馈优先
const PRIORITY := -1
const STEP_CELLS := 24

var grid: WorldGrid
var scheduler: FrameBudgetScheduler
var actor_rank: RankValue

## 累计统计
var spent := 0          ## 消耗的灵机
var dissolved := 0      ## 化尘的格数
var resisted := 0       ## 位格不足的格数

var _time := 0.0
## 尚未到时的格子：[到时时刻, x, y, 档位]，按到时时刻升序
var _scheduled: Array = []
## 已到时、等待调度器处理的格子
var _ready: Array = []
var _tiers: Dictionary = {}   # 档位 -> PowerTier


func _init(p_grid: WorldGrid, p_scheduler: FrameBudgetScheduler, p_actor_rank: RankValue) -> void:
	grid = p_grid
	scheduler = p_scheduler
	actor_rank = p_actor_rank


## 以 center 为圆心按档位出手，返回登记的格数（含空气格以外的所有格，空气格直接略过）。
## seed 决定范围边缘的起伏。
func strike(center: Vector2i, tier: PowerTier, seed: int = 0) -> int:
	_tiers[tier.tier] = tier
	var pat := BlastPattern.disc(tier.dissolve_radius, tier.wave_speed, tier.edge_jitter, seed)
	var n := 0
	for i in pat.size():
		var c: Vector2i = center + pat.offsets[i]
		if not grid.shape.in_bounds_y(c.y) or grid.get_fg(c.x, c.y) == TileRegistry.AIR:
			continue
		_schedule(_time + pat.delays[i], c, tier.tier)
		n += 1
	_release_due()
	return n


## 推进时钟，把到时的格子交给调度器。
func advance(dt: float) -> void:
	_time += dt
	_release_due()


## 等待处理的格数（含未到时与已到时）。
func pending() -> int:
	return _scheduled.size() + _ready.size()


## 立即处理全部（存档前、测试用），不经过调度器。
func flush() -> void:
	for job: Array in _scheduled:
		_ready.append(job)
	_scheduled.clear()
	while not _ready.is_empty():
		_process_one(_ready.pop_front())
	scheduler.cancel(TASK_KEY)


## 丢弃全部（换世界时）。
func clear() -> void:
	_scheduled.clear()
	_ready.clear()
	scheduler.cancel(TASK_KEY)


func _schedule(at: float, c: Vector2i, tier: int) -> void:
	var job := [at, c.x, c.y, tier]
	# 大多数情况是按时间顺序追加；偶尔两次出手交错，才需要插入
	if _scheduled.is_empty() or float(_scheduled[-1][0]) <= at:
		_scheduled.append(job)
		return
	var i := _scheduled.bsearch_custom(job, func(a: Array, b: Array) -> bool: return float(a[0]) <= float(b[0]))
	_scheduled.insert(i, job)


func _release_due() -> void:
	var n := 0
	while n < _scheduled.size() and float(_scheduled[n][0]) <= _time + 0.000001:
		n += 1
	if n == 0:
		return
	_ready.append_array(_scheduled.slice(0, n))
	_scheduled = _scheduled.slice(n)
	if not scheduler.has(TASK_KEY):
		scheduler.add(_step, PRIORITY, TASK_KEY)


func _step() -> bool:
	var n := mini(STEP_CELLS, _ready.size())
	for i in n:
		_process_one(_ready[i])
	_ready = _ready.slice(n)
	return _ready.is_empty()


func _process_one(job: Array) -> void:
	var x := int(job[1])
	var y := int(job[2])
	var fg := grid.get_fg(x, y)
	if fg == TileRegistry.AIR:
		return
	var tier: PowerTier = _tiers.get(int(job[3]))
	if tier == null:
		tier = PowerTier.of(int(job[3]) as PowerTier.Tier)
		_tiers[tier.tier] = tier
	var r := PowerRule.resolve(actor_rank, grid.registry.rank_of(fg), tier, "dissolve")
	if not r.takes_effect():
		resisted += 1
		cell_resisted.emit(x, y, fg, int(job[3]))
		return
	if grid.break_cell(x, y, actor_rank) == WorldGrid.BreakOutcome.BROKEN:
		spent += r.cost
		dissolved += 1
		cell_dissolved.emit(x, y, fg, int(job[3]))
