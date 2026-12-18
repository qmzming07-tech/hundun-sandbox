class_name DissolveQueue
extends RefCounted
## 化尘队列：所有方块破坏（收敛的逐格开采、全力一击的大范围化尘）都从这里走，经统一的帧预算调度器执行。
##
## 出手时只把“哪一格、第几秒生效”登记下来；advance(dt) 推进时钟，把到时的格子放进待办，
## 待办由调度器分帧处理，每步最多 STEP_CELLS 格。所以一击削掉几百格也不会卡住一帧，
## 预算不够时化尘波会稍稍放慢，而不是掉帧。
##
## 每格处理时先过 PowerRule（位格判定 + 消耗），凡俗材质零消耗；位格不足的格子保持原样并发出 cell_resisted。
## 接上 cultivation（灵机池）后：超凡方块按格从池里扣，不够时这一格不化尘（cell_starved）；
## 被更高位格挡下：每格的结果按出手序号报给 cultivation 的出手汇总账（ActionLedger），
## 这次出手的所有目标都被挡下才扣一次 blocked_cost，部分成功不扣（审查 0004 F4）。
## drops 登记“化尘哪种方块自动收取哪种物品”（如灵石脉 → 下品灵石），收取进 cultivation。
## 物品守恒（审查 0010 F2）：会出物品的格子在真正执行时先查随身包放不放得下，放不下就保留原块、不扣费，
## 这一格按“落空”结账（cell_bag_full），所以满包化尘不会吞掉物品。
## 信号里的 x 保持出手时的可视坐标（不取模），表现层可以直接在原处放特效。

## 一格化尘完成。tile 为原前景方块序号。
signal cell_dissolved(x: int, y: int, tile: int, tier: int)
## 一格因位格不足没有被化尘。
signal cell_resisted(x: int, y: int, tile: int, tier: int)
## 一格超凡方块因灵机不足没有被化尘。
signal cell_starved(x: int, y: int, tile: int, tier: int)
## 一格会出物品的方块因随身包放不下没有被化尘（原块保留，不扣灵机）。
signal cell_bag_full(x: int, y: int, tile: int, tier: int)
## 化尘时收取了一件物品（只在实际入包后发出）。
signal item_collected(x: int, y: int, item_id: String)

const TASK_KEY := "dissolve"
## 比 chunk 绘制更先做：玩家眼前的反馈优先
const PRIORITY := -1
const STEP_CELLS := 24

var grid: WorldGrid
var scheduler: FrameBudgetScheduler
var actor_rank: RankValue

## 灵机池；为 null 时只累计消耗，不限制出手（阶段 2 的行为，测试用）
var cultivation: Cultivation = null
## 方块序号 -> 化尘时收取的物品 id
var drops: Dictionary = {}

## 累计统计
var spent := 0          ## 按格消耗的灵机（被挡下的出手消耗记在 cultivation.blocked_spent_total）
var dissolved := 0      ## 化尘的格数
var resisted := 0       ## 位格不足的格数
var starved := 0        ## 灵机不足没化尘的格数
var bag_full := 0       ## 随身包放不下产物、没化尘的格数

var _time := 0.0
## 尚未到时的格子：[到时时刻, x, y, 档位, 出手序号]，按到时时刻升序
var _scheduled: Array = []
## 已到时、等待调度器处理的格子
var _ready: Array = []
var _tiers: Dictionary = {}   # 档位 -> PowerTier
var _local_action := 0


func _init(p_grid: WorldGrid, p_scheduler: FrameBudgetScheduler, p_actor_rank: RankValue) -> void:
	grid = p_grid
	scheduler = p_scheduler
	actor_rank = p_actor_rank


## 以 center 为圆心按档位出手，返回登记的格数（含空气格以外的所有格，空气格直接略过）。
## seed 决定范围边缘的起伏。action 为出手序号（同一次出手只结算一次“被挡下”的消耗）。
## 不给 action 时自动编号并立即 seal（这次出手只有这些格子）；给了 action 时由调用方在登记完全部目标后
## 调用 cultivation.action_seal(action)。
func strike(center: Vector2i, tier: PowerTier, seed: int = 0, action: int = 0) -> int:
	var auto_seal := action == 0
	if action == 0:
		action = cultivation.next_action() if cultivation != null else _next_local_action()
	_tiers[tier.tier] = tier
	var pat := BlastPattern.disc(tier.dissolve_radius, tier.wave_speed, tier.edge_jitter, seed)
	var n := 0
	for i in pat.size():
		var c: Vector2i = center + pat.offsets[i]
		if not grid.shape.in_bounds_y(c.y) or grid.get_fg(c.x, c.y) == TileRegistry.AIR:
			continue
		_schedule(_time + pat.delays[i], c, tier.tier, action)
		n += 1
	if cultivation != null:
		cultivation.action_expect(action, n)
		if auto_seal:
			cultivation.action_seal(action)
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


## 丢弃全部（换世界时）。这些出手作废，不再扣“被挡下”的消耗。
func clear() -> void:
	if cultivation != null:
		for job: Array in _scheduled + _ready:
			cultivation.action_cancel(int(job[4]), 1)
	_scheduled.clear()
	_ready.clear()
	scheduler.cancel(TASK_KEY)


func _next_local_action() -> int:
	_local_action += 1
	return _local_action


func _schedule(at: float, c: Vector2i, tier: int, action: int) -> void:
	var job := [at, c.x, c.y, tier, action]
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
	var action := int(job[4])
	var fg := grid.get_fg(x, y)
	if fg == TileRegistry.AIR:
		_report(action, ActionLedger.Kind.VOID)
		return
	var tier: PowerTier = _tiers.get(int(job[3]))
	if tier == null:
		tier = PowerTier.of(int(job[3]) as PowerTier.Tier)
		_tiers[tier.tier] = tier
	var r := PowerRule.resolve(actor_rank, grid.registry.rank_of(fg), tier, "dissolve")
	if not r.takes_effect():
		resisted += 1
		_report(action, ActionLedger.Kind.BLOCKED if r.blocked_cost > 0 else ActionLedger.Kind.VOID, r.blocked_cost)
		cell_resisted.emit(x, y, fg, int(job[3]))
		return
	if cultivation != null and not cultivation.can_pay(r.cost):
		starved += 1
		_report(action, ActionLedger.Kind.STARVED)
		cell_starved.emit(x, y, fg, int(job[3]))
		return
	var drop := str(drops.get(fg, ""))
	if drop != "" and cultivation != null and cultivation.item_space(drop) < 1:
		bag_full += 1
		_report(action, ActionLedger.Kind.STARVED)
		cell_bag_full.emit(x, y, fg, int(job[3]))
		return
	if grid.break_cell(x, y, actor_rank) == WorldGrid.BreakOutcome.BROKEN:
		if cultivation != null:
			cultivation.pay(r.cost)
		spent += r.cost
		dissolved += 1
		_report(action, ActionLedger.Kind.EFFECTIVE)
		cell_dissolved.emit(x, y, fg, int(job[3]))
		if drop != "":
			if cultivation != null:
				# 上面已确认放得下；万一放不下（不应发生）也进待领取，不丢
				var left := cultivation.add_item(drop)
				if left > 0:
					cultivation.stash_item(drop, left)
					return
			item_collected.emit(x, y, drop)
	else:
		_report(action, ActionLedger.Kind.VOID)


func _report(action: int, kind: ActionLedger.Kind, blocked_cost: float = 0.0) -> void:
	if cultivation != null:
		cultivation.action_report(action, kind, blocked_cost, true)
