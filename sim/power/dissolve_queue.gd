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
## drops 登记“化尘哪种方块出哪种产物”（如灵石脉 → 下品灵石、风化砂岩 → 风化砂岩）。
## 产物去向（B1，GatherRule）：按档位套用采集预设（draft-data/gather.json），每格在真正执行时决定：
## - 主动采集（收敛档 gather.mine）：保留的入包，炼化的成灵机；包放不下或灵机接不住时保留原块、不扣费，
##   这一格按“落空”结账（cell_bag_full / cell_refine_full），所以满包化尘不会吞掉物品（审查 0010 F2）；
## - 破坏动作（全力档 gather.blast）：产物不入包，按类别合并为世界掉落（item_dropped），靠近拾取；
## - 明确消散只来自预设的 discard；没有产物的普通岩土化尘即消散。
## 瞬时额度（BurstQuota，B1）：主动采集中有产物的格子登记时各用掉 1 格额度立刻处理；额度用尽后
## 按每秒 sustain_per_s 格的持续速度排队，不拒绝。没有产物的格子与破坏动作不占额度。
## preview() 给出一次出手的分类总量、包内余位、预计灵机与去向，不改任何状态。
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
## 一格的产物炼化成了灵机（gain 为实际存入的量）。
signal item_refined(x: int, y: int, item_id: String, gain: float)
## 一格的产物落成了世界掉落（破坏动作，或入包失败的兜底）。
signal item_dropped(x: int, y: int, item_id: String)
## 一格的产物按预设明确消散。
signal item_discarded(x: int, y: int, item_id: String)
## 一格要炼化的产物因灵机接不住没有化尘（原块保留，不扣灵机）。
signal cell_refine_full(x: int, y: int, tile: int, tier: int)

const TASK_KEY := "dissolve"
## 比 chunk 绘制更先做：玩家眼前的反馈优先
const PRIORITY := -1
const STEP_CELLS := 24

var grid: WorldGrid
var scheduler: FrameBudgetScheduler
var actor_rank: RankValue

## 灵机池；为 null 时只累计消耗，不限制出手（阶段 2 的行为，测试用）
var cultivation: Cultivation = null
## 方块序号 -> 化尘时的产物物品 id
var drops: Dictionary = {}
## 物品表（产物的类别、炼化所得）；为 null 时产物一律按“保留”处理（测试用）
var catalog: ItemCatalog = null
## 档位 id（PowerTier.IDS）-> 采集预设条目；缺的档位按主动采集、全部保留
var presets: Dictionary = {}
## 世界掉落；为 null 时破坏动作的产物退回入包（放不下进待领取，测试用）
var world_drops: WorldDrops = null
## 自伤保护区（B2b）：范围出手（全力档）跳过保护区内的格子；逐格化尘是主动改建，照常作用。null 表示没有
var zones: ProtectZones = null

## 累计统计
var spent := 0          ## 按格消耗的灵机（被挡下的出手消耗记在 cultivation.blocked_spent_total）
var dissolved := 0      ## 化尘的格数
var resisted := 0       ## 位格不足的格数
var starved := 0        ## 灵机不足没化尘的格数
var bag_full := 0       ## 随身包放不下产物、没化尘的格数
var refine_full := 0    ## 灵机接不住炼化所得、没化尘的格数
var collected := 0      ## 产物入包的个数
var protected := 0      ## 全力出手因自伤保护区跳过的格数
var refined := 0        ## 产物炼化的个数
var dropped := 0        ## 产物落成世界掉落的个数
var discarded := 0      ## 产物明确消散的个数
var deferred := 0       ## 瞬时额度用尽、按持续速度排队的格数
var retargeted := 0     ## 登记后格子被换成别的方块（移动、替换、托举放下），作业作废的格数

var _time := 0.0
## 尚未到时的格子：[到时时刻, x, y, 档位, 出手序号, 是否用了瞬时额度, 登记时 cultivation.load_epoch]，按到时时刻升序
var _scheduled: Array = []
## 已到时、等待调度器处理的格子
var _ready: Array = []
var _tiers: Dictionary = {}   # 档位 -> PowerTier
var _local_action := 0
## 额度用尽后下一格按持续速度可以处理的时刻
var _sustain_next := 0.0


func _init(p_grid: WorldGrid, p_scheduler: FrameBudgetScheduler, p_actor_rank: RankValue) -> void:
	grid = p_grid
	scheduler = p_scheduler
	actor_rank = p_actor_rank


## 以 center 为圆心按档位出手，返回登记的格数（含空气格以外的所有格，空气格直接略过）。
## seed 决定范围边缘的起伏。action 为出手序号（同一次出手只结算一次“被挡下”的消耗）。
## 不给 action 时自动编号并立即 seal（这次出手只有这些格子）；给了 action 时由调用方在登记完全部目标后
## 调用 cultivation.action_seal(action)。
## 有库存事务在进行时不出手；已经排队的格子也等事务结束再处理（InventoryTx.busy）：产物入包会被外层退回，原块却回不来。
func strike(center: Vector2i, tier: PowerTier, seed: int = 0, action: int = 0) -> int:
	if InventoryTx.busy():
		return 0
	var auto_seal := action == 0
	if action == 0:
		action = cultivation.next_action() if cultivation != null else _next_local_action()
	_tiers[tier.tier] = tier
	var pat := BlastPattern.disc(tier.dissolve_radius, tier.wave_speed, tier.edge_jitter, seed)
	var gather := not GatherRule.is_destroy(preset_for(tier))
	var n := 0
	for i in pat.size():
		var c: Vector2i = center + pat.offsets[i]
		if not grid.shape.in_bounds_y(c.y):
			continue
		var fg := grid.get_fg(c.x, c.y)
		if fg == TileRegistry.AIR:
			continue
		if _shielded(c, tier):
			protected += 1
			continue
		var at := _time + pat.delays[i]
		var took := false
		if gather and cultivation != null and str(drops.get(fg, "")) != "" \
				and PowerRule.resolve(actor_rank, grid.registry.rank_of(fg), tier, "dissolve").takes_effect():
			took = cultivation.quota.take()
			if not took:
				# 瞬时额度用尽：按持续速度排队（不拒绝）
				_sustain_next = maxf(_sustain_next, _time) + cultivation.quota.sustain_interval()
				at = maxf(at, _sustain_next)
				deferred += 1
		_schedule(at, c, tier.tier, action, took, fg)
		n += 1
	if cultivation != null:
		cultivation.action_expect(action, n)
		if auto_seal:
			cultivation.action_seal(action)
	_release_due()
	return n


## 范围出手（全力档）落在自伤保护区里的格子不处理：不排队、不扣额度、不计花费（规格书“免费划定自伤保护区”）。
func _shielded(c: Vector2i, tier: PowerTier) -> bool:
	return zones != null and tier.is_area() and zones.protects(c)


## 推进时钟，把到时的格子交给调度器。
func advance(dt: float) -> void:
	_time += dt
	_release_due()


## 等待处理的格数（含未到时与已到时）。
func pending() -> int:
	return _scheduled.size() + _ready.size()


## 立即处理已经到时的格子（存档前），不经过调度器。未到时的格子留在队列里照常等待：
## 存档不得提前完成未来的采集，否则保存一下就能绕过持续速度（审查 0014 F2）。
func process_due() -> void:
	_release_due()
	_drain()


func _drain() -> void:
	while not _ready.is_empty() and not InventoryTx.busy():
		_process_one(_ready.pop_front())
	if _ready.is_empty():
		scheduler.cancel(TASK_KEY)


## 还在队列里、已经扣了瞬时额度的格数。存档写的是“这些作业都没发生”的状态：额度按退还后写，
## 原块还在网格里；读档后这些作业不存在（审查 0014 F2）。
func reserved_quota() -> int:
	var n := 0
	for job: Array in _scheduled + _ready:
		if _owns(job) and bool(job[5]):
			n += 1
	return n


## 立即处理全部，不管到没到时（只给测试用；存档用 process_due）。
func flush() -> void:
	for job: Array in _scheduled:
		_ready.append(job)
	_scheduled.clear()
	_drain()


## 丢弃全部（换世界时）。这些出手作废，不再扣“被挡下”的消耗。
func clear() -> void:
	if cultivation != null:
		for job: Array in _scheduled + _ready:
			if _owns(job):
				cultivation.action_cancel(int(job[4]), 1)
			_refund(job)
	_scheduled.clear()
	_ready.clear()
	scheduler.cancel(TASK_KEY)


## 该档位套用的采集预设。
func preset_for(tier: PowerTier) -> Dictionary:
	return presets.get(PowerTier.IDS[tier.tier], {"id": "", "mode": "gather"})


## 一个产物炼化一个所得的灵机（没有物品表或修行时为 0）。
func _refine_gain(item_id: String) -> float:
	if catalog == null or cultivation == null or item_id == "" or not catalog.has(item_id):
		return 0.0
	var d := catalog.def(item_id)
	return cultivation.refine_gain(d) if cultivation.can_refine_rank(d) else 0.0


func _category(item_id: String) -> String:
	return catalog.category(item_id) if catalog != null else ""


## 预览一次出手（不改任何状态）：范围内可作用对象的分类总量、包内余位、预计灵机与去向。
## 返回 GatherRule.preview 的字典，另加 "preset"（预设 id）、"cells"（范围内非空格数）、"cost"（预计灵机花费）、
## "lingji"（当前灵机），"cost" 不含保留原块的格、"instant"（瞬时额度能立刻处理的格数）、"queued"（要按持续速度排队的格数）。
func preview(center: Vector2i, tier: PowerTier, seed: int = 0) -> Dictionary:
	var preset := preset_for(tier)
	var pat := BlastPattern.disc(tier.dissolve_radius, tier.wave_speed, tier.edge_jitter, seed)
	var products := {}
	var no_product := 0
	var blocked := 0
	var cells := 0
	var cost := 0.0          # 没有产物的格：化尘就扣
	var costs := {}          # 产物 id → 每格花费；按去向决定扣不扣（审查 0014 F5）
	var with_product := 0
	var shielded := 0
	var cell_kind: Array = []   # [格, 产物 id 或 "" / "#blocked"]，按出手图案顺序
	for i in pat.size():
		var c: Vector2i = center + pat.offsets[i]
		if not grid.shape.in_bounds_y(c.y):
			continue
		var fg := grid.get_fg(c.x, c.y)
		if fg == TileRegistry.AIR:
			continue
		if _shielded(c, tier):
			shielded += 1
			continue
		cells += 1
		var r := PowerRule.resolve(actor_rank, grid.registry.rank_of(fg), tier, "dissolve")
		if not r.takes_effect():
			blocked += 1
			cell_kind.append([c, "#blocked"])
			continue
		var item := str(drops.get(fg, ""))
		cell_kind.append([c, item])
		if item == "":
			cost += r.cost
			no_product += 1
		else:
			products[item] = int(products.get(item, 0)) + 1
			if not costs.has(item):
				costs[item] = []
			(costs[item] as Array).append(r.cost)
			with_product += 1
	var bag: ItemContainer = cultivation.inventory.carry.clone() if cultivation != null and cultivation.inventory != null else null
	var room := cultivation.lingji_room() if cultivation != null else 0.0
	var out := GatherRule.preview(preset, products, no_product, blocked, bag, room, _refine_gain, _category, costs)
	out["preset"] = str(preset.get("id", ""))
	out["cells"] = cells
	out["protected"] = shielded
	# 只计会真正化掉原块的格：保留原块（包满、灵机接不住）的格结算时不扣费（审查 0014 F5）
	out["cost"] = cost + float(out["product_cost"])
	out["lingji"] = cultivation.lingji if cultivation != null else 0.0
	var instant := with_product
	if not GatherRule.is_destroy(preset) and cultivation != null:
		instant = mini(with_product, floori(cultivation.quota.value + 1e-9))
	out["instant"] = instant
	out["queued"] = with_product - instant
	out["cells_routes"] = cell_routes(cell_kind, out["routes"], instant)
	return out


## 逐格去向（表现层的采集标记，第三批 C 组）：产物格按出手图案顺序依次领取该产物的去向；
## 位格挡下 "blocked"、没有产物的岩土 "dust"；产物格超出瞬时额度（会按持续速度排队）的标 "queued"，包满留原块的除外。
## 只是把 GatherRule.preview 的分类计数分配到格子上，不另做判定。返回 [[格, 去向 id], …]。
static func cell_routes(cell_kind: Array, routes: Dictionary, instant: int) -> Array:
	var out: Array = []
	var used := {}
	var n_product := 0
	for ck: Array in cell_kind:
		var item: String = ck[1]
		var key := "dust"
		if item == "#blocked":
			key = "blocked"
		elif item != "":
			var k := int(used.get(item, 0))
			used[item] = k + 1
			var list: Array = routes.get(item, [])
			key = str(list[k]) if k < list.size() else "keep"
			n_product += 1
			if n_product > instant and key != "keep_block":
				key = "queued"
		out.append([ck[0], key])
	return out


func _next_local_action() -> int:
	_local_action += 1
	return _local_action


## 作业：[到时, x, y, 档位, 动作, 是否占了瞬时额度, 角色读档纪元, 登记时的前景方块]。
## 登记时的方块决定了额度怎么扣、该不该按持续速度排队；结算时格子若已换成别的方块，作业作废（审查 0019 F1）。
func _schedule(at: float, c: Vector2i, tier: int, action: int, took_quota: bool = false, fg: int = -1) -> void:
	var job := [at, c.x, c.y, tier, action, took_quota, cultivation.load_epoch if cultivation != null else 0, fg]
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
	if n > 0:
		_ready.append_array(_scheduled.slice(0, n))
		_scheduled = _scheduled.slice(n)
	if not _ready.is_empty() and not scheduler.has(TASK_KEY):
		scheduler.add(_step, PRIORITY, TASK_KEY)


func _step() -> bool:
	if InventoryTx.busy():
		return true   # 让出调度器；格子留在 _ready，下次 advance 重新登记
	var n := mini(STEP_CELLS, _ready.size())
	for i in n:
		_process_one(_ready[i])
	_ready = _ready.slice(n)
	return _ready.is_empty()


## 作业登记之后 cultivation 读过档或重置过，就不再属于当前角色（审查 0014 F3）。
func _owns(job: Array) -> bool:
	return cultivation != null and (job.size() <= 6 or int(job[6]) == cultivation.load_epoch)


## 这一格用了瞬时额度却没有处理成（落空、挡下、保留原块、取消）：退还那 1 格额度。
## 只退给登记作业时的那个角色状态。
func _refund(job: Array) -> void:
	if _owns(job) and job.size() > 5 and bool(job[5]):
		cultivation.quota.value = minf(cultivation.quota.max_value, cultivation.quota.value + 1.0)
		job[5] = false


func _process_one(job: Array) -> void:
	var x := int(job[1])
	var y := int(job[2])
	var action := int(job[4])
	var fg := grid.get_fg(x, y)
	if fg == TileRegistry.AIR:
		_refund(job)
		_report(action, ActionLedger.Kind.VOID)
		return
	# 登记后这一格被换成了别的方块（整体移动、替换、托举放下）：旧作业作废，退还额度、按落空结账。
	# 不能按新方块结算，否则把矿脉移到已排队的玄岩格上就能绕过采集额度与持续速度（审查 0019 F1）。
	if job.size() > 7 and int(job[7]) >= 0 and int(job[7]) != fg:
		_refund(job)
		retargeted += 1
		_report(action, ActionLedger.Kind.VOID)
		return
	var tier: PowerTier = _tiers.get(int(job[3]))
	if tier == null:
		tier = PowerTier.of(int(job[3]) as PowerTier.Tier)
		_tiers[tier.tier] = tier
	var r := PowerRule.resolve(actor_rank, grid.registry.rank_of(fg), tier, "dissolve")
	if not r.takes_effect():
		_refund(job)
		resisted += 1
		_report(action, ActionLedger.Kind.BLOCKED if r.blocked_cost > 0 else ActionLedger.Kind.VOID, r.blocked_cost)
		cell_resisted.emit(x, y, fg, int(job[3]))
		return
	if cultivation != null and not cultivation.can_pay(r.cost):
		_refund(job)
		starved += 1
		_report(action, ActionLedger.Kind.STARVED)
		cell_starved.emit(x, y, fg, int(job[3]))
		return
	var drop := str(drops.get(fg, ""))
	var gain := _refine_gain(drop)
	var bag_room := cultivation == null or drop == "" or cultivation.item_space(drop) >= 1
	var refine_room := cultivation == null or gain <= cultivation.lingji_room() + 1e-6
	var route := GatherRule.route(preset_for(tier), drop, _category(drop), bag_room, refine_room)
	if route == GatherRule.Route.WORLD_DROP and world_drops == null and cultivation != null and not cultivation.can_hold(drop):
		route = GatherRule.Route.KEEP_BLOCK   # 没有世界掉落（测试用）、包与待领取都满：留着原块（审查 0046 F4）
	if route == GatherRule.Route.KEEP_BLOCK:
		_refund(job)
		_report(action, ActionLedger.Kind.STARVED)
		if GatherRule.intent(preset_for(tier), drop, _category(drop)) == GatherRule.Route.REFINE:
			refine_full += 1
			cell_refine_full.emit(x, y, fg, int(job[3]))
		else:
			bag_full += 1
			cell_bag_full.emit(x, y, fg, int(job[3]))
		return
	if grid.break_cell(x, y, actor_rank) != WorldGrid.BreakOutcome.BROKEN:
		_refund(job)
		_report(action, ActionLedger.Kind.VOID)
		return
	if cultivation != null:
		cultivation.pay(r.cost)
	spent += r.cost
	dissolved += 1
	_report(action, ActionLedger.Kind.EFFECTIVE)
	cell_dissolved.emit(x, y, fg, int(job[3]))
	match route:
		GatherRule.Route.KEEP:
			_keep(x, y, drop)
		GatherRule.Route.REFINE:
			# 上面已确认接得住整份所得
			var got := cultivation.store_lingji(gain) if cultivation != null else 0.0
			if cultivation != null:
				cultivation.refined_total += got
			refined += 1
			item_refined.emit(x, y, drop, got)
		GatherRule.Route.WORLD_DROP:
			_drop(x, y, drop)
		GatherRule.Route.DISCARD:
			discarded += 1
			item_discarded.emit(x, y, drop)


## 产物入包。化掉原块之前已确认放得下；万一放不下（不应发生）依次落地、进待领取，都不行才报告消散。
func _keep(x: int, y: int, item: String) -> void:
	var land := func(id: String, n: int) -> bool:
		return world_drops != null and world_drops.add(Vector2i(x, y), id, n) != null
	var got := cultivation.receive_item(item, 1, land) if cultivation != null else {"bag": 1, "landed": 0, "left": 0}
	if int(got["bag"]) > 0:
		collected += 1
		item_collected.emit(x, y, item)
	elif int(got["landed"]) > 0:
		dropped += 1
		item_dropped.emit(x, y, item)
	elif int(got["left"]) > 0:
		discarded += 1
		item_discarded.emit(x, y, item)


## 产物落成世界掉落（破坏动作）。没有世界掉落时退回入包。
func _drop(x: int, y: int, item: String) -> void:
	if world_drops != null and world_drops.add(Vector2i(x, y), item, 1) != null:
		dropped += 1
		item_dropped.emit(x, y, item)
		return
	_keep(x, y, item)


func _report(action: int, kind: ActionLedger.Kind, blocked_cost: float = 0.0) -> void:
	if cultivation != null:
		cultivation.action_report(action, kind, blocked_cost, true)
