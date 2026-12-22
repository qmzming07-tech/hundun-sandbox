class_name PowerController
extends RefCounted
## 把玩家的出手（收敛逐格化尘、全力一击、力场托举）接到模拟层（DissolveQueue、TerrainLift），
## 再把模拟层的结果接到表现（FxLayer、CameraFeel、LiftView、主角动作）。
## 不含规则：位格与消耗都在 core/power，逐格执行在 sim/power。

## 打击感参数（暂定，按试玩反馈调）
const FULL_HITSTOP := 0.075
const FULL_SHAKE := 0.65
const FULL_PUNCH_ZOOM := 0.7
const FULL_PUNCH_HOLD := 0.35
const EMPTY_SHAKE := 0.25
const CELL_SHAKE := 0.02
## 连续逐格化尘时震动的上限（trauma），避免越挖越晃
const CELL_SHAKE_CAP := 0.22
const RESIST_SHAKE := 0.1
const LIFT_SHAKE := 0.3
const LIFT_HITSTOP := 0.04
const DROP_SHAKE := 0.4
## 全力化尘时，有背景墙的格子留焦痕的概率：中心最高，向边缘线性降到 0（整片平均约 4%，
## 一击约 8–12 块）。试玩反馈：均匀撒开像脏点，不像爆炸烧出来的。
const SCORCH_CHANCE_CENTER := 0.12
## 托举时，地形中心离主角最远多少格
const LIFT_REACH := 22.0
## 托举的地形跟随光标的快慢（越大越跟手）
const LIFT_FOLLOW := 14.0

signal message(text: String)
## 出手打到了敌人（含被位格挡下的），表现层据此放特效
signal creatures_hit(hits: Array)

## 方块 id → 显示名（main 设为 WorldData.text）；未设置时显示 id
var describe: Callable

var tier := PowerTier.of(PowerTier.Tier.RESTRAINED)
var queue: DissolveQueue
var lift: TerrainLift
var feel: CameraFeel
var fx: FxLayer
var lift_view: LiftView
var tile_art: TileArt
var actor_rank: RankValue
var scheduler: FrameBudgetScheduler
var grid: WorldGrid
## 灵机池（阶段 3）：出手的消耗从这里扣；为 null 时只累计（阶段 2 的行为）
var cultivation: Cultivation
## 主角周围的敌人；为 null 时出手不打敌人
var creatures: CreatureField
## 化尘时自动收取的物品：方块序号 -> 物品 id
var drops: Dictionary = {}
## 物品表与采集预设（档位 id -> gather_presets 条目，B1）、世界掉落；换世界前由 main 设置
var catalog: ItemCatalog = null
var gather_presets: Dictionary = {}
var world_drops: WorldDrops = null

## 蓄力中剩余秒数；< 0 表示没有在蓄力
var windup_left := -1.0
var cooldown_left := 0.0
## 全力一击的统计（HUD 与测试用）
var strikes := 0
var last_strike_cells := 0

var _windup_cell := Vector2i.ZERO
var _strike_center_px := Vector2.ZERO
var _strike_seed := 1
## 托举中的地形左上角（像素，可视坐标，平滑跟随）
var _lift_px := Vector2.ZERO
var _lift_offset := Vector2i.ZERO
var _last_resist_msg_ms := -10000
var _last_deny_msg_ms := -10000
var _last_starve_msg_ms := -10000


## 自伤保护区（B2b）：交给化尘队列，全力出手跳过
var zones: ProtectZones = null


func _init(p_scheduler: FrameBudgetScheduler, p_rank: RankValue, p_feel: CameraFeel) -> void:
	scheduler = p_scheduler
	actor_rank = p_rank
	feel = p_feel


## 换世界：清空队列、丢弃托举中的地形（旧网格不再使用）。
func set_world(p_grid: WorldGrid, p_zones: ProtectZones = null, p_occupied: Callable = Callable()) -> void:
	zones = p_zones
	if queue != null:
		queue.clear()
	if lift != null:
		lift.discard()
	grid = p_grid
	queue = DissolveQueue.new(grid, scheduler, actor_rank)
	queue.cultivation = cultivation
	queue.drops = drops
	queue.catalog = catalog
	queue.presets = gather_presets
	queue.world_drops = world_drops
	queue.zones = zones
	queue.cell_dissolved.connect(_on_dissolved)
	queue.cell_refine_full.connect(_on_refine_full)
	queue.cell_resisted.connect(_on_resisted)
	queue.cell_starved.connect(_on_starved)
	queue.cell_bag_full.connect(_on_bag_full)
	lift = TerrainLift.new(grid, actor_rank)
	lift.cultivation = cultivation
	lift.occupied = p_occupied
	lift.cell_resisted.connect(_on_resisted.bind(PowerTier.Tier.RESTRAINED))
	lift.cell_starved.connect(_on_starved.bind(PowerTier.Tier.RESTRAINED))
	lift.cell_crushed.connect(_on_crushed)
	windup_left = -1.0
	if lift_view != null:
		lift_view.show_piece(null, tile_art)
	if fx != null:
		fx.clear()


## 出手累计消耗的灵机（按格 + 被挡下的出手），打敌人的消耗记在 cultivation.spent_total 里。
func spent() -> int:
	if queue == null:
		return 0
	var blocked := cultivation.blocked_spent_total if cultivation != null else 0.0
	return queue.spent + lift.spent + roundi(blocked)


func _next_action() -> int:
	return cultivation.next_action() if cultivation != null else 0


## 这次出手的方块与敌人都登记完了（完全挡下才扣 blocked_cost，审查 0004 F4）。
func _seal(action: int) -> void:
	if cultivation != null and action != 0:
		cultivation.action_seal(action)


func set_tier(t: PowerTier.Tier) -> void:
	tier = PowerTier.of(t)
	windup_left = -1.0
	if fx != null:
		fx.charge_progress = -1.0


func toggle_tier() -> void:
	set_tier(PowerTier.next(tier.tier))


## 出手失败（超出距离）：红圈 + 提示。
func deny_out_of_reach(cell: Vector2i) -> void:
	if fx != null:
		fx.deny(cell)
	var now := Time.get_ticks_msec()
	if now - _last_deny_msg_ms > 600:
		_last_deny_msg_ms = now
		message.emit("超出出手距离（%s档 %d 格以内）" % ["全力" if tier.is_area() else "收敛", int(tier.reach)])


## 收敛：化尘一格（拖动时每格调用一次）。
func restrained_break(cell: Vector2i) -> void:
	var low := PowerTier.of(PowerTier.Tier.RESTRAINED)
	var action := _next_action()
	queue.strike(cell, low, 0, action)
	if creatures != null:
		var hits := creatures.strike(Vector2(cell) + Vector2.ONE * 0.5, 0.0, low, actor_rank, cultivation, action, true)
		_report_hits(hits)
	_seal(action)


## 下一次以 t 档出手会用的边缘起伏种子（只读）。预览与真正出手共用它，所以预览的范围就是实际范围
## （审查 0014 F4）。全力档每击推进一次；收敛档逐格开采固定用 0。
func next_strike_seed(t: PowerTier) -> int:
	return _strike_seed + 1 if t.tier == PowerTier.Tier.FULL else 0


## 全力：开始蓄力。蓄力期间目标跟随光标（update 里传入），蓄满后自动出手。返回是否开始。
func begin_full(cell: Vector2i) -> bool:
	if windup_left >= 0.0 or cooldown_left > 0.0:
		return false
	_windup_cell = cell
	windup_left = tier.windup
	if windup_left <= 0.0:
		fire_full(cell)
	return true


## 全力一击立即出手（蓄力结束时调用；测试与演示也直接调用）。
func fire_full(cell: Vector2i) -> int:
	var full := PowerTier.of(PowerTier.Tier.FULL)
	windup_left = -1.0
	cooldown_left = full.cooldown
	# 用预览看到的同一个种子出手，出手后才推进（审查 0014 F4）
	var seed := next_strike_seed(full)
	_strike_seed = seed
	_strike_center_px = (Vector2(cell) + Vector2.ONE * 0.5) * TileSetFactory.TILE_PX
	var action := _next_action()
	var n := queue.strike(cell, full, seed, action)
	if creatures != null:
		var hits := creatures.strike(Vector2(cell) + Vector2.ONE * 0.5, full.dissolve_radius, full, actor_rank, cultivation, action)
		n += hits.size()
		_report_hits(hits)
	_seal(action)
	strikes += 1
	last_strike_cells = n
	if fx != null:
		fx.charge_progress = -1.0
		fx.shockwave(_strike_center_px, n > 0)
	if n > 0:
		feel.hitstop(FULL_HITSTOP)
		feel.shake(FULL_SHAKE)
		feel.punch_zoom(FULL_PUNCH_ZOOM, FULL_PUNCH_HOLD)
	else:
		feel.shake(EMPTY_SHAKE)
	return n


## 力场：没在托举时托起光标处的地形，正在托举时放下。avoid 为主角碰撞盒（格，可视坐标）。
func toggle_lift(cell: Vector2i, avoid: Rect2) -> void:
	if lift.holding():
		drop_lift(avoid)
		return
	var p := lift.grab(cell, tier)
	if p == null:
		message.emit("这里没有能托起的地形")
		return
	_lift_offset = cell - p.origin
	_lift_px = Vector2(p.origin * TileSetFactory.TILE_PX)
	feel.shake(LIFT_SHAKE)
	feel.hitstop(LIFT_HITSTOP)
	if fx != null:
		for l: Vector2i in p.filled():
			fx.lift_dust(p.origin + l, p.tile_at(l.x, l.y))
	if lift_view != null:
		lift_view.show_piece(p, tile_art)
		lift_view.position = _lift_px


func drop_lift(avoid: Rect2) -> Dictionary:
	if not lift.holding():
		return {}
	var at := lift_top_left()
	var size := lift.piece.size
	var r := lift.drop(at, avoid)
	feel.shake(DROP_SHAKE)
	if fx != null and int(r["crushed"]) > 0:
		fx.shockwave((Vector2(at) + Vector2(size) * 0.5) * TileSetFactory.TILE_PX, false)
	if lift_view != null:
		lift_view.show_piece(null, tile_art)
	return r


## 放回原处（右键取消、存档前）。
func cancel_lift() -> void:
	if lift != null and lift.holding():
		lift.cancel()
		if lift_view != null:
			lift_view.show_piece(null, tile_art)


## 托举中的地形当前对齐到的格（左上角）。
func lift_top_left() -> Vector2i:
	return Vector2i((_lift_px / TileSetFactory.TILE_PX).round())


## 存档前：只把已经到时的化尘格做完，未到时的留在队列里照常进行（审查 0014 F2：存档不能提前完成采集）；
## 托举中的地形放回原处，保证存档里不缺方块。存档写的额度要加回 save_quota_refund()。
func before_save() -> void:
	queue.process_due()
	cancel_lift()


## 队列里已扣额度、尚未执行的格数：存档按这些作业没发生写（额度退还、原块仍在），读档后不会凭空完成。
func save_quota_refund() -> float:
	return float(queue.reserved_quota()) if queue != null else 0.0


## 换角色或读档前（新状态都校验通过之后、覆盖当前角色之前）：丢弃队列与托举，额度退给还在的旧角色，
## 不会退到新读入的角色身上（审查 0014 F3）。
func discard_pending() -> void:
	if queue != null:
		queue.clear()
	if lift != null:
		lift.discard()
	windup_left = -1.0


## 每帧调用。hover 为光标所在格，body 为主角（用于托举距离与碰撞避让）。
func update(dt: float, hover: Vector2i, body: Body) -> void:
	cooldown_left = maxf(0.0, cooldown_left - dt)
	if windup_left >= 0.0:
		_windup_cell = hover
		windup_left -= dt
		if fx != null:
			fx.charge_center = (Vector2(hover) + Vector2.ONE * 0.5) * TileSetFactory.TILE_PX
			fx.charge_radius_px = tier.dissolve_radius * TileSetFactory.TILE_PX
			fx.charge_progress = 1.0 - maxf(0.0, windup_left) / maxf(0.001, tier.windup)
		if windup_left <= 0.0:
			fire_full(_windup_cell)
	if not feel.frozen():
		queue.advance(dt)
	if lift.holding():
		_follow(dt, hover, body)


func _follow(dt: float, hover: Vector2i, body: Body) -> void:
	var c := body.center()
	var h := Vector2(hover) + Vector2.ONE * 0.5
	var d := Vector2(grid.shape.delta_x(c.x, h.x), h.y - c.y)
	if d.length() > LIFT_REACH:
		d = d.normalized() * LIFT_REACH
	var target_center := c + d - Vector2.ONE * 0.5
	var target_px := (target_center - Vector2(_lift_offset)) * TileSetFactory.TILE_PX
	# 可视坐标不取模，主角穿过接缝后用最短路把目标挪到同一侧
	var w_px := float(grid.shape.width_cells * TileSetFactory.TILE_PX)
	target_px.x = _lift_px.x + wrapf(target_px.x - _lift_px.x, -w_px * 0.5, w_px * 0.5)
	_lift_px = _lift_px.lerp(target_px, 1.0 - exp(-LIFT_FOLLOW * dt))
	if lift_view != null:
		lift_view.position = _lift_px + Vector2(0, sin(Time.get_ticks_msec() / 260.0) * 1.5)
		var at := lift_top_left()
		var blocked: Array[Vector2i] = []
		var avoid := Rect2(body.position, body.size)
		for l: Vector2i in lift.piece.filled():
			var g := at + l
			if grid.get_fg(g.x, g.y) != TileRegistry.AIR or lift._overlaps(g, avoid) \
					or (lift.occupied.is_valid() and bool(lift.occupied.call(g))):
				blocked.append(l)
		lift_view.blocked = blocked


## 离全力一击中心 d 格处留焦痕的概率（范围半径 r 格）。
static func scorch_chance(d: float, r: float) -> float:
	if r <= 0.0:
		return 0.0
	return SCORCH_CHANCE_CENTER * clampf(1.0 - d / r, 0.0, 1.0)


func _on_dissolved(x: int, y: int, tile: int, t: int) -> void:
	var heavy := t == PowerTier.Tier.FULL
	if fx != null:
		var from := _strike_center_px if heavy else Vector2(x, y - 1) * TileSetFactory.TILE_PX
		fx.dissolve(Vector2i(x, y), tile, from, heavy)
		if heavy and ((grid.get_cell(x, y) >> Cell.WALL_SHIFT) & Cell.INDEX_MASK) != 0:
			var c := _strike_center_px / TileSetFactory.TILE_PX
			var d := Vector2(grid.shape.delta_x(c.x, x + 0.5), y + 0.5 - c.y).length()
			if randf() < scorch_chance(d, PowerTier.of(PowerTier.Tier.FULL).dissolve_radius):
				fx.scorch(Vector2i(x, y))
	if not heavy:
		feel.nudge(CELL_SHAKE, CELL_SHAKE_CAP)


func _on_resisted(x: int, y: int, tile: int, _t: int = 0) -> void:
	if fx != null:
		fx.resisted(Vector2i(x, y), tile)
	feel.nudge(RESIST_SHAKE, 0.35)
	var now := Time.get_ticks_msec()
	if now - _last_resist_msg_ms > 800:
		_last_resist_msg_ms = now
		var id := grid.registry.id_of(tile)
		var cost_note := "（这一下照样耗灵机）" if cultivation != null else ""
		message.emit("%s：位格不足，作用无效%s" % [describe.call(id) if describe.is_valid() else id, cost_note])


func _report_hits(hits: Array) -> void:
	if hits.is_empty():
		return
	creatures_hit.emit(hits)
	for h: CreatureField.Hit in hits:
		var name: String = describe.call(h.creature.id) if describe.is_valid() else h.creature.id
		if h.result.guarded():
			_say_throttled("resist", "%s：位格高于你，作用无效（这一下照样耗灵机）" % name)
		elif h.starved:
			_say_throttled("starve", "灵机不足：打%s要 %d 灵机" % [name, h.result.cost])


func _say_throttled(kind: String, text: String) -> void:
	var now := Time.get_ticks_msec()
	if kind == "resist":
		if now - _last_resist_msg_ms <= 800:
			return
		_last_resist_msg_ms = now
	else:
		if now - _last_starve_msg_ms <= 800:
			return
		_last_starve_msg_ms = now
	message.emit(text)


func _on_starved(x: int, y: int, tile: int, _t: int = 0) -> void:
	if fx != null:
		fx.deny(Vector2i(x, y))
	var id := grid.registry.id_of(tile)
	_say_throttled("starve", "灵机不足：化尘%s要灵机（按 C 纳灵、V 炼化灵石）" % (describe.call(id) if describe.is_valid() else id))


func _on_bag_full(x: int, y: int, tile: int, _t: int = 0) -> void:
	if fx != null:
		fx.deny(Vector2i(x, y))
	var id := grid.registry.id_of(tile)
	_say_throttled("starve", "随身包满了：%s留在原处（腾出空位再化尘）" % (describe.call(id) if describe.is_valid() else id))


func _on_refine_full(x: int, y: int, tile: int, _t: int = 0) -> void:
	if fx != null:
		fx.deny(Vector2i(x, y))
	var id := grid.registry.id_of(tile)
	_say_throttled("starve", "灵机满了：%s要炼化的灵机接不住，原块保留" % (describe.call(id) if describe.is_valid() else id))


## 光标处这一档出手的采集预览（DissolveQueue.preview 的字典），用下一击的种子，所以范围与真实出手一致
## （审查 0014 F4）。托举中或没有队列时为空字典。
func preview(cell: Vector2i) -> Dictionary:
	if queue == null or lift.holding():
		return {}
	return queue.preview(cell, tier, next_strike_seed(tier))


## 光标处这一档出手的采集预览（B1：分类总量、包内余位、预计灵机与去向），一行文字。
func preview_text(cell: Vector2i) -> String:
	return preview_text_of(preview(cell))


## 由一份已算好的预览生成提示文字（与逐格标记共用同一份预览，免得算两遍）。
func preview_text_of(p: Dictionary) -> String:
	if p.is_empty() or int(p["cells"]) == 0:
		return ""
	var name := func(id: String) -> String: return describe.call(id) if describe.is_valid() else id
	var parts: PackedStringArray = []
	for key: String in ["keep", "refine", "world_drop", "discard", "keep_block"]:
		var label: String = {"keep": "入包", "refine": "炼化", "world_drop": "落地", "discard": "消散", "keep_block": "包满留原块"}[key]
		var d: Dictionary = p[key]
		for id: String in d:
			parts.append("%s%s×%d" % [label, name.call(id), int(d[id])])
	if int(p["dissipate"]) > 0:
		parts.append("岩土化尘 %d 格" % int(p["dissipate"]))
	if int(p["blocked"]) > 0:
		parts.append("位格挡下 %d 格" % int(p["blocked"]))
	if float(p["refine_gain"]) > 0.0:
		parts.append("炼得灵机 %d" % roundi(float(p["refine_gain"])))
	if int(p["queued"]) > 0:
		parts.append("额度外 %d 格慢慢处理" % int(p["queued"]))
	return "预览：%s   预计耗灵机 %d / %d   包余 %d 格" % ["，".join(parts), ceili(float(p["cost"])), floori(float(p["lingji"])), int(p["bag_free"])]


func _on_crushed(x: int, y: int, tile: int) -> void:
	if fx != null:
		fx.crushed(Vector2i(x, y), tile)
