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
## 一件制作到时并结算：reason 为 CraftRule 的原因码，"" 表示成品已入包（B2）
signal craft_finished(actor: Actor, recipe_id: String, reason: String)

## 放置结论原因码（规格书第 2 章 G 建造：不足、碰撞、位格不足与越界分开显示）
const PLACE_OK := ""
const PLACE_NOT_PLACEABLE := "not_placeable"   # 这种物品不能作为方块放置
const PLACE_NO_ITEM := "no_item"               # 随身包里没有（禁止负库存）
const PLACE_OUT_OF_WORLD := "out_of_world"     # 纵向越出世界
const PLACE_OCCUPIED := "occupied"             # 格子里已有方块
const PLACE_BODY := "body"                     # 会压进修士身体
const PLACE_RANK := "rank"                     # 位格不足以放置该方块
const PLACE_IN_TX := "in_transaction"          # 被外层库存事务包裹（地形不在事务里，退回会复制，审查 0016 F2）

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
## 配方表（B2）
var recipes: RecipeBook
## 放置：物品 id -> 方块序号，方块序号 -> 物品 id（place_tile，一一对应，见 items.json 说明）
var place_tiles: Dictionary = {}
var tile_items: Dictionary = {}
## 数据问题（配方、放置对应关系）；为空表示可用
var problems: PackedStringArray = []
var containers: WorldContainers
## 世界掉落（B1）：随世界档保存
var world_drops: WorldDrops
var world_id := ""
var fallen: Actor
var last_loss: WorldDrops.Entry
var _settling := false
## 自伤保护区（B2b，随世界档）
var zones: ProtectZones
## 建造（B2b）：计划与原子提交
var builder: Builder
## 设施（B2c1，随世界档 v6）与设施、世界容器的放置与拆除
var facilities: WorldFacilities
var placer: FacilityPlacer
## 材料产地点（B2c2，随世界档 v7）与种类表（draft-data/sources.json）
var sources: WorldSources
var source_kinds: Dictionary = {}
## 产地再生每隔多少秒世界时间结算一次（再生以分钟计，不必每帧算）
## 产地再生按整数毫秒逐步推进，不足 1 毫秒的零头留到下一步（审查 0024 F2：每步按当时的占用判断）
var _source_carry := 0.0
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
			# 一种方块只能有一种产物：重复声明报错，不按条目顺序覆盖（审查 0016 F4）
			if drops.has(t):
				problems.append("方块 %s 同时是 %s 与 %s 的化尘产物来源" % [registry.id_of(t), drops[t], str(item["id"])])
				continue
			drops[t] = str(item["id"])
	builder = Builder.new(self)
	placer = FacilityPlacer.new(self)
	var sk := WorldSources.kinds_from_table(data.table("material_sources"), catalog.has)
	source_kinds = sk[0]
	problems.append_array(sk[1])
	recipes = RecipeBook.from_data(data, catalog)
	problems.append_array(recipes.problems())
	_index_place_tiles()
	set_aura(DEFAULT_AURA)


## 放置对应关系：每种 place_tile 物品对应一种方块，且该方块化尘的产物必须正是这种物品
## （放下再拆得回原物，托举搬动也不会换出别的东西）。不满足的条目不登记并记进 problems。
func _index_place_tiles() -> void:
	for item: Dictionary in data.table("items"):
		if not item.has("place_tile"):
			continue
		var id := str(item["id"])
		var t := registry.index_of(str(item["place_tile"]))
		if t <= TileRegistry.AIR:
			problems.append("物品 %s 的 place_tile %s 不存在" % [id, str(item["place_tile"])])
		elif tile_items.has(t):
			problems.append("方块 %s 同时是 %s 与 %s 的放置结果" % [str(item["place_tile"]), tile_items[t], id])
		elif str(drops.get(t, "")) != id:
			problems.append("物品 %s 放置成 %s，但该方块化尘的产物不是它" % [id, str(item["place_tile"])])
		else:
			place_tiles[id] = t
			tile_items[t] = id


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
func install_grid(g: WorldGrid, p_containers: WorldContainers = null, p_drops: WorldDrops = null,
		p_zones: ProtectZones = null, p_facilities: WorldFacilities = null, p_sources: WorldSources = null) -> void:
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
	world_id = ""
	fallen = null
	last_loss = null
	world_drops = p_drops if p_drops != null else WorldDrops.new(catalog, grid.shape)
	creatures.world_drops = world_drops
	zones = p_zones if p_zones != null else ProtectZones.new(grid.shape)
	facilities = p_facilities if p_facilities != null else WorldFacilities.new(catalog, grid.shape)
	sources = p_sources if p_sources != null else WorldSources.new(source_kinds, grid.shape)
	_source_carry = 0.0
	world_time = 0.0
	# 换世界或读档：进行中的制作作废（材料从未预扣，见 CraftJob）
	for a in actors:
		a.craft = null


## 生成种子为 seed 的新世界，并把出生点设在 x。
func new_world(seed: int, x: float, shape: WorldShape = null) -> void:
	var gen := make_generator(seed, shape if shape != null else WorldShape.new()) as TerrainGenerator
	install_grid(WorldGrid.new(gen, registry))
	spawn_x = grid.shape.wrap_xf(x)
	ensure_sources()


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
	if grid == null or fallen != null:
		return
	world_time += dt
	for a in actors:
		a.behavior.advance(dt)
	_source_carry += dt * 1000.0
	var ms := floori(_source_carry)
	if ms > 0:
		_source_carry -= ms
		sources.advance_ms(ms, source_blocked)
	if frozen:
		return
	_step_crafts(dt)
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
			var picked := world_drops.pickup(a.body.center(), a.cultivation.inventory, a.character_id, world_id)
			if not picked.is_empty():
				picked_any(a, picked)
	if actors.is_empty():
		return
	var target := actors[0]
	creatures.spawn_x = spawn_x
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
## 有存档身份时进入待选状态，模拟暂停，只有一次重生机会。
func knockout(a: Actor, by_id: String) -> float:
	if fallen != null or _settling or InventoryTx.covering(a.cultivation.inventory):
		return 0.0
	_settling = true
	knocking_out.emit(a)
	last_loss = world_drops.leave_stones(Vector2i(a.body.center().floor()), a.cultivation.inventory, a.character_id, world_id)
	if not a.character_id.is_empty() and not world_id.is_empty():
		fallen = a
	a.behavior.record("knockout.%s" % by_id)
	var lost := a.cultivation.knockout()
	a.stop_activity()
	a.craft = null
	put_at_spawn(a)
	creatures.clear()
	_settling = false
	knocked_out.emit(a, by_id, lost)
	return lost


## 只按当前登记解析，设施失效、上方被封或脚下悬空时留在出生点。
func altar_position(a: Actor, e: WorldFacilities.Entry) -> Variant:
	var floor_y := e.cell.y + e.size.y
	if not grid.shape.in_bounds_y(floor_y):
		return null
	var x := e.cell.x + (e.size.x - a.body.size.x) * 0.5
	var pos := Vector2(grid.shape.wrap_xf(x), floor_y - a.body.size.y - 0.01)
	if pos.y < 0.0 or BodyPhysics.overlaps(grid, pos, a.body.size):
		return null
	for col in range(floori(x), ceili(x + a.body.size.x)):
		if not grid.is_solid(col, floor_y):
			return null
	return pos


func respawn(a: Actor, altar_id: String) -> bool:
	if fallen != a or a == null:
		return false
	fallen = null
	put_at_spawn(a)
	for e in facilities.respawn_points():
		if e.id == altar_id:
			var pos: Variant = altar_position(a, e)
			if pos != null:
				a.body.position = pos
				return true
			break
	return altar_id.is_empty()


func transfer_chest(a: Actor, box: WorldContainers.Entry, deposit: bool, index: int, reach: float) -> String:
	if box == null or containers.at(box.cell) != box or not in_reach(a, box.cell, reach) or fallen != null:
		return "unavailable"
	var inv := a.cultivation.inventory
	if InventoryTx.covering(inv) or InventoryTx.covering_container(box.container):
		return PLACE_IN_TX
	var src := inv.carry if deposit else box.container
	var dst := box.container if deposit else inv.carry
	return InventoryTx.run([src, dst], func() -> String:
		return Inventory.move(src, index, dst))


## cell 是否在修士的出手距离 reach（格）以内。按最短路计算 x，跨接缝也对。
func in_reach(a: Actor, cell: Vector2i, reach: float) -> bool:
	var d := Vector2(grid.shape.delta_x(a.body.center().x, cell.x + 0.5), cell.y + 0.5 - a.body.center().y)
	return d.length() <= reach


## 产地所在格被占用（再生暂停）：前景有方块（只看已加载的 chunk；没加载的 chunk 保持生成时的样子，产地格是空气），
## 或有设施、岩匣。
func source_blocked(cell: Vector2i) -> bool:
	if occupied(cell):
		return true
	var cs := WorldShape.CHUNK_SIZE
	return grid.is_loaded(floori(float(cell.x) / cs), floori(float(cell.y) / cs)) and grid.get_fg(cell.x, cell.y) != TileRegistry.AIR


## 这个世界还没生成过产地（新世界、或 v6 及更早的档）就按地形生成一次。出生点 spawn_x 要先设好。
## 已改过的地形按当前网格判断（产地只放在空气格上，不顶掉玩家放的方块）。
func ensure_sources() -> void:
	if sources.seeded:
		return
	var gen := grid.generator
	var probe := func(x: int, y: int) -> int:
		var cs := WorldShape.CHUNK_SIZE
		if gen is TerrainGenerator and not grid.is_loaded(floori(float(x) / cs), floori(float(y) / cs)):
			return Cell.fg((gen as TerrainGenerator).cell_at(x, y))
		return grid.get_fg(x, y)
	var surface := func(x: int) -> int:
		if gen is TerrainGenerator:
			return (gen as TerrainGenerator).surface_y(x)
		for y in grid.shape.height_cells:
			if grid.get_fg(x, y) != TileRegistry.AIR:
				return y
		return grid.shape.height_cells - 1
	sources.seed_world(grid.world_seed, probe, surface, registry, spawn_x, source_blocked)


## 从产地点 cell 徒手收取一件：不耗灵机、不占采集额度，只受存量限制。包里放不下就不收；被外层库存事务
## 包裹时拒绝（产地存量不在事务里）。返回原因码："" 收到、nothing_here、empty（采空，等再生）、space、in_transaction。
func harvest(a: Actor, cell: Vector2i) -> String:
	var e := sources.at(cell)
	if e == null:
		return "nothing_here"
	if source_blocked(cell):
		return "nothing_here"
	if e.stock <= 0:
		return "empty"
	var inv := a.cultivation.inventory if a.cultivation != null else null
	if inv == null:
		return "space"
	if InventoryTx.covering(inv):
		return PLACE_IN_TX
	var item := sources.kind_of(e).item
	var err := InventoryTx.run([inv], func() -> String:
		return "" if inv.add(item, 1) == 0 else "space")
	if err != "":
		return err
	e.stock -= 1
	a.behavior.record("gather." + e.kind)
	return ""


## 格子被世界容器或设施占用（前景为空，但不能落块、不能被托举放下的地形压住）。
func occupied(cell: Vector2i) -> bool:
	return (containers != null and containers.at(cell) != null) or (facilities != null and facilities.at(cell) != null)


## 修士 a 在 cell 放置一件 item_id（逐格建造）：地形修改的统一入口，走 Builder 的原子提交（B2b，ADR 0015）。
## 先判全部条件、再扣一件、再落块，任何一步不成都不动库存（禁止负库存）。被同一角色的外层库存事务包裹时
## 返回 PLACE_IN_TX，什么都不写（审查 0016 F2）。不能放进任何修士的身体里（按最短路比较，接缝两侧都算）。
## 出手距离由调用方判断。返回原因码（PLACE_*），"" 表示放下。
func place_item(a: Actor, cell: Vector2i, item_id: String, owner: String = "") -> String:
	# 设施与世界容器（引灵灯、归息台、岩匣）：以 cell 为左上角放下（B2c1）
	if catalog.world_footprint(item_id) != Vector2i.ZERO:
		return placer.place(a, cell, item_id, owner)
	var p := builder.plan_place(a, [cell] as Array[Vector2i], item_id)
	if p.writes.is_empty():
		return _single_reason(p)
	return builder.commit(a, p)


## 放置前的判定（不改任何东西），返回原因码。与 place_item 同一份计划。
func place_check(a: Actor, cell: Vector2i, item_id: String) -> String:
	if catalog.world_footprint(item_id) != Vector2i.ZERO:
		return placer.check_place(a, cell, item_id)
	var p := builder.plan_place(a, [cell] as Array[Vector2i], item_id)
	if p.writes.is_empty():
		return _single_reason(p)
	return p.error


## 单格计划没有可写的格子时，把那一格的原因换成逐格放置的原因码（已有同种块也算“已有方块”）。
static func _single_reason(p: BuildPlan) -> String:
	for k: Vector2i in p.cell_reasons:
		var why := str(p.cell_reasons[k])
		return PLACE_OCCUPIED if why in [Builder.SAME, Builder.CONTAINER, Builder.FACILITY] else why
	return PLACE_OUT_OF_WORLD


# ---- 制作（B2） ----

## 开始制作一件 recipe_id。先按 CraftRule.check 判定（位格、材料、空间），可以才开始计时；
## 已有作业时返回 "busy"。材料在完成时才扣（CraftJob）。返回原因码，"" 表示已开始。
func start_craft(a: Actor, recipe_id: String) -> String:
	if a.craft != null:
		return "busy"
	var r := recipes.get_recipe(recipe_id)
	var c := CraftRule.check(r, a.cultivation.inventory if a.cultivation != null else null, a.rank)
	if str(c["reason"]) != CraftRule.OK:
		return str(c["reason"])
	a.craft = CraftJob.new(recipe_id, r.seconds)
	return CraftRule.OK


## 取消进行中的制作：什么都不扣。返回是否取消了一件。
func cancel_craft(a: Actor) -> bool:
	if a.craft == null:
		return false
	a.craft = null
	return true


func _step_crafts(dt: float) -> void:
	for a in actors:
		if a.craft == null or not a.craft.advance(dt):
			continue
		var job := a.craft
		a.craft = null
		var reason := CraftRule.commit(recipes.get_recipe(job.recipe_id), a.cultivation.inventory, a.rank)
		if reason == CraftRule.OK:
			a.behavior.record("craft." + job.recipe_id)
		craft_finished.emit(a, job.recipe_id, reason)
