class_name WorldSession
extends RefCounted
## 一个正在运行的世界：网格、调度器、流式加载、敌人、世界时钟与其中的修士（Actor）。
##
## 模拟统一从这里推进（step），地形修改（放置）与重伤处理也从这里走，表现层只把输入整理成意图交进来、
## 消费这里发出的信号（审查 0004 F7）。不依赖 game/。
## 暂未做（留边界，以免误以为做了）：敌人只追第一个 Actor；多人拾取仲裁、地形队列按 Actor 归属、联网同步。

## 修士即将被打成重伤（还在原地）：表现层先放下托举的地形等
signal knocking_out(actor: Actor)
## 敌人打中某位修士（含被位格挡下的）
signal attacked(actor: Actor, hit: CreatureField.Hit)
## 修士被打成重伤并回到出生点；lost 为损失的灵机
signal knocked_out(actor: Actor, by_id: String, lost: float)
## 待领取的物品有了空位、收回了随身包：claimed 为 物品 id -> 数量（审查 0010 F2）
signal pending_claimed(actor: Actor, claimed: Dictionary)
## 修士拾取了世界掉落：物品 id -> 数量
signal drops_picked(actor: Actor, picked: Dictionary)

## 默认的灵气浓度条目（地图数据在阶段 E 接入后由地图指定）
const DEFAULT_AURA := "aura.barren_star"

var data: WorldData
var registry: TileRegistry
var scheduler: FrameBudgetScheduler
var grid: WorldGrid
var streamer: ChunkStreamer
var creatures: CreatureField
## 物品定义（items 表）与留在这个世界的容器（岩匣等，随世界档保存，ADR 0012）
var catalog: ItemCatalog
var containers: WorldContainers
## 世界掉落（B1）：随世界档保存
var world_drops: WorldDrops
## 当前星球的灵气浓度条目（draft-data/aura.json）
var aura: Dictionary = {}
var actors: Array[Actor] = []
## 世界时间（秒）：本次运行中模拟推进的总时长。1c 起进世界档，3c 的昼夜与闭关以它为准
var world_time := 0.0
## 出生点 x（格）
var spawn_x := 0.0
## 方块序号 → 化尘时收取的物品 id
var drops: Dictionary = {}
## 可炼化的灵石脉方块序号（纳灵时计数）
var vein_tiles: Dictionary = {}
var creatures_enabled := true
## 自动绕星时修士无敌（攻击照常结算位格，只是不扣体魄）
var invulnerable := false


func _init(p_data: WorldData, p_registry: TileRegistry, p_scheduler: FrameBudgetScheduler) -> void:
	data = p_data
	registry = p_registry
	scheduler = p_scheduler
	catalog = ItemCatalog.from_data(data)
	for item: Dictionary in data.table("items"):
		var t := registry.index_of(str(item.get("from_tile", "")))
		if t > 0:
			drops[t] = str(item["id"])
	set_aura(DEFAULT_AURA)


## 换星球的灵气浓度条目：基准浓度倍数交给每位修士，局部来源方块决定“附近灵石脉”数哪些格。
func set_aura(aura_id: String) -> void:
	aura = data.entry(aura_id)
	vein_tiles.clear()
	for tid: Variant in aura.get("sources", []):
		var t := registry.index_of(str(tid))
		if t > 0:
			vein_tiles[t] = true
	for a in actors:
		a.aura_scale = aura_scale()
	if creatures != null:
		creatures.vein_tiles = vein_tiles


func aura_scale() -> float:
	return maxf(0.0, float(aura.get("base_scale", 1.0)))


func make_generator(seed: int, shape: WorldShape) -> ChunkGenerator:
	return TerrainGenerator.new(seed, shape, registry)


func add_actor(a: Actor) -> void:
	a.aura_scale = aura_scale()
	actors.append(a)


func find_actor(actor_id: String) -> Actor:
	for a in actors:
		if a.id == actor_id:
			return a
	return null


## 换上一张网格（新世界或读档）：清空调度器，重建流式加载与敌人。世界容器、世界掉落换成读档得到的
## p_containers / p_drops，没给时为空表（新世界）。
func install_grid(g: WorldGrid, p_containers: WorldContainers = null, p_drops: WorldDrops = null) -> void:
	scheduler.clear()
	grid = g
	if streamer == null:
		streamer = ChunkStreamer.new(grid, scheduler)
	else:
		streamer.reset()
		streamer.grid = grid
	creatures = CreatureField.new(grid, data.table("creatures"), grid.world_seed)
	creatures.vein_tiles = vein_tiles
	creatures.enabled = creatures_enabled
	creatures.player_invulnerable = invulnerable
	containers = p_containers if p_containers != null else WorldContainers.new(catalog, grid.shape)
	world_drops = p_drops if p_drops != null else WorldDrops.new(catalog, grid.shape)
	creatures.world_drops = world_drops
	world_time = 0.0


## 生成种子为 seed 的新世界，并把出生点设在 x。
func new_world(seed: int, x: float, shape: WorldShape = null) -> void:
	var gen := make_generator(seed, shape if shape != null else WorldShape.new()) as TerrainGenerator
	install_grid(WorldGrid.new(gen, registry))
	spawn_x = grid.shape.wrap_xf(x)


## 第 x 列自上而下第一个能站人的高度（身体宽 body_size.x）。
func spawn_y(x: int, body_size: Vector2) -> float:
	for y in grid.shape.height_cells:
		for dx in range(0, ceili(body_size.x) + 1):
			if grid.is_solid(x + dx, y):
				return float(y) - body_size.y - 0.01
	return 0.0


## 把修士放到出生点地面上，停下运动与修行动作。
func put_at_spawn(a: Actor) -> void:
	a.body.position = Vector2(spawn_x, spawn_y(floori(spawn_x), a.body.size))
	a.body.velocity = Vector2.ZERO
	a.body.flying = false


func set_invulnerable(on: bool) -> void:
	invulnerable = on
	if creatures != null:
		creatures.player_invulnerable = on


## 推进一个物理步。intents：actor.id → Actor.Intent（缺的按空意图）。frozen 为顿帧：修士与敌人都停住。
func step(dt: float, intents: Dictionary, frozen: bool = false) -> void:
	if grid == null:
		return
	world_time += dt
	for a in actors:
		a.behavior.advance(dt)
	if frozen:
		return
	for a in actors:
		var inv := a.cultivation.inventory if a.cultivation != null else null
		if inv != null and not inv.pending.is_empty():
			var got := inv.claim_pending()
			if not got.is_empty():
				pending_claimed.emit(a, got)
	for a in actors:
		var intent: Actor.Intent = intents.get(a.id, Actor.Intent.new())
		a.step_motion(intent, grid, dt, creatures.count_veins)
		if a.cultivation != null:
			# 瞬时额度只随模拟步恢复（不随面板、读档、渲染帧）
			a.cultivation.quota.advance(dt)
			var picked := world_drops.pickup(a.body.center(), a.cultivation.inventory)
			if not picked.is_empty():
				picked_any(a, picked)
	if actors.is_empty():
		return
	var target := actors[0]
	for h: CreatureField.Hit in creatures.step(dt, target.body, target.rank, target.cultivation):
		attacked.emit(target, h)
		if h.knocked_out:
			# 一步最多一次重伤：扣费、行为记录与重生只执行一次，之后的旧报告不再处理（审查 0008 F1）
			knockout(target, h.creature.id)
			break


func picked_any(a: Actor, picked: Dictionary) -> void:
	a.behavior.record("pickup.world_drop")
	drops_picked.emit(a, picked)


## 每帧推进修士的修行动作。allowed：actor.id → bool（缺省为 true）。返回 actor.id → 事件数组。
func update_activities(dt: float, intents: Dictionary, allowed: Dictionary = {}) -> Dictionary:
	var out := {}
	for a in actors:
		var intent: Actor.Intent = intents.get(a.id, Actor.Intent.new())
		out[a.id] = a.update_activity(dt, intent, bool(allowed.get(a.id, true)), creatures.count_veins)
	return out


## 重伤：损失一部分灵机，回到出生点，周围的敌人清空。返回损失的灵机。
## （日常死亡的完整处理与死亡掉落在第 2c 步做，审查 0004 F12。）
func knockout(a: Actor, by_id: String) -> float:
	knocking_out.emit(a)
	a.behavior.record("knockout.%s" % by_id)
	var lost := a.cultivation.knockout()
	a.stop_activity()
	put_at_spawn(a)
	creatures.clear()
	knocked_out.emit(a, by_id, lost)
	return lost


## cell 是否在修士的出手距离 reach（格）以内。按最短路计算 x，跨接缝也对。
func in_reach(a: Actor, cell: Vector2i, reach: float) -> bool:
	var d := Vector2(grid.shape.delta_x(a.body.center().x, cell.x + 0.5), cell.y + 0.5 - a.body.center().y)
	return d.length() <= reach


## 修士在 cell 放置方块 tile：地形修改的统一入口。不能放进任何修士的身体里（按最短路比较，接缝两侧都算）。
## 返回是否放下。（材料消耗、位格与保护区检查在第 3 步建造时加，审查 0004 F15。）
func place_block(_a: Actor, cell: Vector2i, tile: int) -> bool:
	var cell_rect := Rect2(Vector2(cell), Vector2.ONE)
	for other in actors:
		var b := other.body
		var body_rect := Rect2(Vector2(float(cell.x) + grid.shape.delta_x(float(cell.x), b.position.x), b.position.y), b.size)
		if cell_rect.intersects(body_rect):
			return false
	return grid.place_cell(cell.x, cell.y, tile)
