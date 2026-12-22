class_name CreatureField
extends RefCounted
## 主角周围的敌人：生成、行为、互相攻击的结算。不含渲染。
##
## - 生成：按数据里的 habitat 找地方。surface 在地表成群出现，vein_cave 在灵石脉附近的洞穴里单只出现；
##   只在已加载的 chunk 里找，离主角 MIN_SPAWN_DIST 格以外（屏幕外），每种有数量上限。
## - 离主角太远、或脚下 chunk 被卸载的敌人直接移除；敌人不进存档（阶段 3 第一段，ADR 0008）。
## - 敌人打主角、主角打敌人都先过 CombatRule：低位格的攻击被位格挡下，防守方不消耗灵机；
##   主角打在更高位格上被挡下：这一次出手的目标全部被挡下时扣一次 blocked_cost（汇总账见 ActionLedger）。
## - 敌人打主角生效时沿“护体 → 体魄”按多层防御方案 A 结算（Cultivation.take_attack），超凡打凡俗秒杀照旧。
##   给了 action 时由调用方在登记完全部目标后 seal。

## 一次攻击的结算报告（表现层据此放特效、震屏、提示）
class Hit extends RefCounted:
	var creature: Creature
	var result: CombatRule.Result
	## 主角出手生效但灵机不够付超凡目标的消耗：这一下没有打出去
	var starved := false
	## 主角被这一下打成重伤：只有体魄从正值降到零的那一下为 true（审查 0008 F1）
	var knocked_out := false
	## 敌人打主角：这一下实际作用到了主角（凡俗秒杀，或护体/体魄有实际损失）。表现层只看它决定
	## 受伤反馈与击退；位格允许作用但零效（如 attack_damage = 0）时为 false（审查 0008 F4）
	var affected := false
	## 敌人打主角：沿“护体 → 体魄”路径的结算（DefensePath）；没打到主角时为 null
	var path: DefensePath.Result
	var killed := false
	## 击杀后实际收进随身包的物品：物品 id -> 数量（表现层只按它提示“已收取”，审查 0010 F2）
	var drops: Dictionary = {}
	## 击杀掉落里随身包放不下、落在世界里（world_drops，B1）的部分：物品 id -> 数量
	var dropped: Dictionary = {}
	## 随身包放不下、又没有落点（附近没有空格，或测试里 world_drops 为 null）而进了待领取的部分
	var stashed: Dictionary = {}
	## 连待领取也到上限、只能消散的部分（正常游玩达不到；报告出来，不悄悄丢，审查 0046 F4）
	var discarded: Dictionary = {}

const SPAWN_INTERVAL := 1.5
const MIN_SPAWN_DIST := 44.0
const MAX_SPAWN_DIST := 72.0
const DESPAWN_DIST := 110.0
## 每种敌人同时存在的上限（按 habitat）
const CAPS := {"surface": 10, "vein_cave": 3}
## vein_cave：附近（半径 VEIN_RADIUS）至少要有这么多格灵石脉
const VEIN_MIN := 3
const VEIN_RADIUS := 6
const SPAWN_TRIES := 10

var spawn_x := INF
## 本次进入世界后是否见过赤脊甲兽。只用来推迟剪风鳐（先见地表单体，再见空中巡猎），不进存档；
## 不得拿它限制其他生灵，否则在地下读档会一直遇不到（审查 9004 F1）。
var seen_nest := false
var surface_at: Callable
var _safe_radius := 0.0
## 自然个体被主角打中后，多少秒内可以对安全带里的主角起手（审查 9004 F2，取数据里的 encounter.provoke）
var _provoke_time := 0.0
var _surface_zones := {}
var concealed := false
var boss_warning := false
var _cooldowns := {}
var grid: WorldGrid
var defs: Array[Dictionary] = []
var creatures: Array[Creature] = []
var enabled := true
## 主角无敌（自动绕星、演示用）：敌人的攻击照常结算位格，但同阶伤害不扣体魄
var player_invulnerable := false
## 能算作“灵石脉”的方块序号（纳灵与 vein_cave 生成用）
var vein_tiles: Dictionary = {}
## 世界掉落（B1）：击杀余物放不下时落在敌人所在格。为 null 时退回待领取（旧行为，测试用）
var world_drops: WorldDrops = null
## 统计
var spawned := 0
var killed := 0
var guarded := 0

var _rng := RandomNumberGenerator.new()
var _spawn_left := 0.5
var _serial := 0


func _init(p_grid: WorldGrid, p_defs: Array, seed: int = 1) -> void:
	grid = p_grid
	if grid.generator is TerrainGenerator:
		surface_at = (grid.generator as TerrainGenerator).surface_y
	grid.cell_changed.connect(_terrain_changed)
	for d: Variant in p_defs:
		if typeof(d) == TYPE_DICTIONARY:
			defs.append(d)
			if d.has("encounter"):
				_safe_radius = maxf(_safe_radius, float(d.encounter.safe_radius))
				_provoke_time = maxf(_provoke_time, float(d.encounter.provoke))
				if d.habitat == "nest":
					_surface_zones = d.encounter
	_rng.seed = seed


func clear() -> void:
	creatures.clear()
	_spawn_left = 0.5


func alive_count(id: String = "") -> int:
	var n := 0
	for c in creatures:
		if c.alive() and (id == "" or c.id == id):
			n += 1
	return n


func def_of(id: String) -> Dictionary:
	for d in defs:
		if str(d.get("id", "")) == id:
			return d
	return {}


## 在 feet（脚底中点，格）处放一只敌人（测试、演示用）。返回放下的敌人；没有这种敌人时返回 null。
func spawn_at(id: String, feet: Vector2, natural := false) -> Creature:
	var d := def_of(id)
	if d.is_empty():
		return null
	_serial += 1
	var c := Creature.from_def(d, _serial)
	c.natural = natural
	c.body.position = Vector2(grid.shape.wrap_xf(feet.x - c.body.size.x * 0.5), feet.y - c.body.size.y - 0.01)
	if d.has("encounter"):
		c.encounter = Encounter.new(d, c.body.center())
		if c.encounter.kind == "wall":
			c.encounter.side = 1 if Encounter.solid(grid, c.body.center() + Vector2.LEFT) else -1
			c.facing = c.encounter.side
	creatures.append(c)
	spawned += 1
	return c


## 每帧调用。player 为主角，player_rank 为主角位格，cultivation 为主角的灵机池与体魄。
## 返回本帧敌人对主角的攻击报告（含被位格挡下的）。
func step(dt: float, player: Body, player_rank: RankValue, cultivation: Cultivation) -> Array[Hit]:
	var out: Array[Hit] = []
	var target := Rect2(player.position, player.size)
	# 本步主角已被打成重伤：后续命中不再结算、不出报告（会话层只执行一次重伤，审查 0008 F1）
	var down := false
	var warnings := 0
	for mob in creatures:
		if _warning(mob) and _threatens(mob, player_rank):
			warnings += 1
	for key: String in _cooldowns.keys():
		_cooldowns[key] -= dt
		if _cooldowns[key] <= 0:
			_cooldowns.erase(key)
	var i := 0
	while i < creatures.size():
		var c := creatures[i]
		if c.finished() or _too_far(c, player) or not _chunk_loaded(c.body.center()):
			if c.encounter != null and c.alive():
				_cooldowns[c.id] = c.encounter.cfg.respawn
			creatures.remove_at(i)
			continue
		var attacked := false
		c.provoked_left = maxf(0.0, c.provoked_left - dt)
		# 两个起手名额只算伤得到主角的敌人；被位格挡下的攻击不占名额，也不受名额限制（审查 9004 F3）
		var threat := _threatens(c, player_rank)
		var was := threat and _warning(c)
		var sheltered := c.natural and c.provoked_left <= 0.0 and _safe(player.center().x)
		var available := (warnings < 2 or not threat) and not boss_warning and not sheltered
		if c.encounter == null:
			attacked = c.step(dt, target, grid, _rng, available)
		else:
			if c.encounter.kind == "nest" and not c.dead and Encounter.offset(grid, c.body.center(), player.center()).length() <= float(c.encounter.cfg.leash):
				seen_nest = true
			var alive := c.alive()
			attacked = c.encounter.tick(c, grid, player, dt, concealed, available)
			if alive and c.dead:
				_cooldowns[c.id] = c.encounter.cfg.respawn
		warnings += int(threat and _warning(c)) - int(was)
		if attacked and not down:
			var h := _attack_player(c, player, player_rank, cultivation)
			out.append(h)
			down = h.knocked_out
		i += 1
	if enabled:
		_spawn_left -= dt
		if _spawn_left <= 0.0:
			_spawn_left = SPAWN_INTERVAL
			_try_spawn(player)
	return out


func _attack_player(c: Creature, player: Body, player_rank: RankValue, cultivation: Cultivation) -> Hit:
	var h := Hit.new()
	h.creature = c
	h.result = CombatRule.resolve(c.rank, player_rank, int(c.def.get("attack_damage", 1)))
	if h.result.guarded():
		guarded += 1
	elif h.result.takes_effect() and cultivation != null and not player_invulnerable:
		var was_up := cultivation.vitality > 0.0
		if h.result.kill:
			cultivation.take_hit(1000000)
			h.affected = true
		else:
			h.path = cultivation.take_attack(c.rank, float(c.def.get("attack_damage", 1)))
			h.affected = h.path.any_effect()
		h.knocked_out = was_up and cultivation.vitality <= 0.0
	return h


## 主角出手打敌人：以 center（格，可视坐标）为圆心、radius 格以内的敌人（身体与圆相交）都算命中。
## radius <= 0 时只打身体覆盖 center 这一格的敌人。tier 为出手档位，action 为出手序号。
## 返回每只被命中的敌人的报告。有库存事务在进行时不出手（InventoryTx.busy）：掉落入包会被外层退回，敌人却活不过来。
func strike(center: Vector2, radius: float, tier: PowerTier, attacker_rank: RankValue,
		cultivation: Cultivation, action: int = 0, respect_immune: bool = false) -> Array[Hit]:
	var out: Array[Hit] = []
	if InventoryTx.busy():
		return out
	var auto_seal := action == 0
	if action == 0 and cultivation != null:
		action = cultivation.next_action()
	for c in creatures:
		if not c.alive() or (respect_immune and c.immune_left > 0.0):
			continue
		if not _hit_test(c, center, radius):
			continue
		var h := Hit.new()
		h.creature = c
		h.result = CombatRule.resolve(attacker_rank, c.rank, tier.hit_damage, tier)
		out.append(h)
		if h.result.guarded():
			if cultivation != null and h.result.blocked_cost > 0:
				cultivation.action_report(action, ActionLedger.Kind.BLOCKED, h.result.blocked_cost)
			c.immune_left = Creature.HIT_IMMUNE
			c.provoked_left = _provoke_time
			continue
		if not h.result.takes_effect():
			continue
		if cultivation != null and not cultivation.pay(h.result.cost):
			h.starved = true
			cultivation.action_report(action, ActionLedger.Kind.STARVED)
			continue
		if cultivation != null:
			cultivation.action_report(action, ActionLedger.Kind.EFFECTIVE)
		c.provoked_left = _provoke_time
		if not h.result.kill and h.result.damage <= 0:
			continue  # 零效目标不触发受伤（T03）
		var dead := true
		if h.result.kill:
			c.kill()
		else:
			dead = c.hurt(h.result.damage, center.x, grid.shape)
		if dead:
			if c.encounter != null:
				_cooldowns[c.id] = c.encounter.cfg.respawn
			h.killed = true
			killed += 1
			var rolled := _roll_drops(c)
			if cultivation == null:
				h.drops = rolled
			else:
				var cell := grid.open_cell_near(Vector2i(c.body.center().floor()))
				var land := func(id: String, k: int) -> bool:
					return world_drops != null and world_drops.add(cell, id, k) != null
				for item: String in rolled:
					var got := cultivation.receive_item(item, int(rolled[item]), land)
					for part: Array in [["bag", h.drops], ["landed", h.dropped], ["pending", h.stashed], ["left", h.discarded]]:
						if int(got[part[0]]) > 0:
							(part[1] as Dictionary)[item] = int(got[part[0]])
	if auto_seal and cultivation != null:
		cultivation.action_seal(action)
	return out


func _hit_test(c: Creature, center: Vector2, radius: float) -> bool:
	var dx := grid.shape.delta_x(c.body.center().x, center.x)
	var p := Vector2(c.body.center().x + dx, center.y)  # center 搬到敌人这一侧
	var rect := Rect2(c.body.position.x, c.body.position.y, c.body.size.x, c.body.size.y)
	if radius <= 0.0:
		return rect.grow(0.25).has_point(Vector2(p.x, center.y))
	var nearest := Vector2(clampf(p.x, rect.position.x, rect.end.x), clampf(center.y, rect.position.y, rect.end.y))
	return nearest.distance_to(Vector2(p.x, center.y)) <= radius


func _roll_drops(c: Creature) -> Dictionary:
	var out := {}
	for d: Variant in c.def.get("drops", []):
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var r: Array = d.get("count", [1, 1])
		var n := _rng.randi_range(int(r[0]), int(r[-1]))
		if n > 0:
			out[str(d.get("item", ""))] = int(out.get(str(d.get("item", "")), 0)) + n
	return out


func _too_far(c: Creature, player: Body) -> bool:
	var d := Vector2(grid.shape.delta_x(player.center().x, c.body.center().x), c.body.center().y - player.center().y)
	return d.length() > DESPAWN_DIST


func _chunk_loaded(p: Vector2) -> bool:
	var y := floori(p.y)
	if not grid.shape.in_bounds_y(y):
		return false
	var ch := grid.shape.chunk_of(floori(p.x), y)
	return grid.is_loaded(ch.x, ch.y)


func _cell_loaded(x: int, y: int) -> bool:
	if not grid.shape.in_bounds_y(y):
		return false
	var ch := grid.shape.chunk_of(x, y)
	return grid.is_loaded(ch.x, ch.y)


## 只在已加载的格子里查实心；未加载的当实心（不往那里放敌人）。
func _solid(x: int, y: int) -> bool:
	if not _cell_loaded(x, y):
		return true
	return grid.is_solid(x, y)


func _warning(c: Creature) -> bool:
	return c.encounter.warning() if c.encounter != null else c.state == Creature.State.ATTACK


## 这只敌人的攻击按位格能否真的伤到主角。
func _threatens(c: Creature, player_rank: RankValue) -> bool:
	var r := CombatRule.resolve(c.rank, player_rank, int(c.def.get("attack_damage", 1)))
	return r.kill or r.damage > 0


func _safe(x: float) -> bool:
	return is_finite(spawn_x) and absf(grid.shape.delta_x(spawn_x, x)) <= _safe_radius


func _try_spawn(player: Body) -> void:
	if _safe(player.center().x):
		return
	for d in defs:
		var habitat := str(d.get("habitat", ""))
		var id := str(d.get("id", ""))
		if d.has("encounter"):
			if not _cooldowns.has(id) and alive_count(id) < int(d.encounter.cap):
				_spawn_encounter(d, player)
			continue
		if alive_count(id) >= int(CAPS.get(habitat, 0)):
			continue
		match habitat:
			"surface":
				_spawn_surface(d, player)
			"vein_cave":
				_spawn_vein_cave(d, player)


func _spawn_surface(d: Dictionary, player: Body) -> void:
	var side := 1 if _rng.randf() < 0.5 else -1
	var x := floori(player.center().x + side * _rng.randf_range(MIN_SPAWN_DIST, MAX_SPAWN_DIST))
	var y0 := floori(player.center().y) - 60
	var y1 := floori(player.center().y) + 60
	# 从上往下找：先要是空气（天空），再遇到第一格实心就是地表
	var y := y0
	if _solid(x, y):
		return
	while y < y1 and not _solid(x, y + 1):
		y += 1
	if y >= y1 or not _cell_loaded(x, y + 1):
		return
	var g: Array = d.get("group", [1, 1])
	var n := _rng.randi_range(int(g[0]), int(g[-1]))
	n = mini(n, int(CAPS["surface"]) - alive_count(str(d["id"])))
	for k in n:
		var fx := float(x) + 0.5 + k * 2.6 * side
		var fy := _ground_below(floori(fx), y - 3, y + 6)
		if fy >= 0 and not _safe(fx):
			if is_finite(spawn_x) and not _surface_zones.is_empty():
				if not _active_zone(_surface_zones, grid.shape.wrap_x(floori(fx))):
					continue
				if surface_at.is_valid() and absi(fy - int(surface_at.call(floori(fx)))) > int(_surface_zones.max_depth):
					continue
			spawn_at(str(d["id"]), Vector2(fx, float(fy)), true)


## 在 [y0, y1] 里找 x 列的第一格地面，返回地面格的 y（敌人脚底贴在它上沿）；找不到返回 -1。
func _ground_below(x: int, y0: int, y1: int) -> int:
	for y in range(y0, y1):
		if not _solid(x, y) and not _solid(x, y - 1) and _solid(x, y + 1) and _cell_loaded(x, y + 1):
			return y + 1
	return -1


func _spawn_vein_cave(d: Dictionary, player: Body) -> void:
	var sz: Array = d.get("size", [1.0, 1.0])
	var w := ceili(float(sz[0]))
	var h := ceili(float(sz[1]))
	for t in SPAWN_TRIES:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(MIN_SPAWN_DIST * 0.8, MAX_SPAWN_DIST)
		var x := floori(player.center().x + cos(a) * r)
		var y := floori(player.center().y + sin(a) * r)
		var gy := _ground_below(x, y - 4, y + 8)
		if gy < 0:
			continue
		var fits := true
		for yy in range(gy - h, gy):
			for xx in range(x - w / 2, x - w / 2 + w):
				if _solid(xx, yy):
					fits = false
		# 按脚底中心判断安全带，与下面的生成点一致（审查 9005 F1）
		if _safe(x + 0.5) or not fits or count_veins(Vector2i(x, gy), VEIN_RADIUS, VEIN_MIN) < VEIN_MIN:
			continue
		spawn_at(str(d["id"]), Vector2(float(x) + 0.5, float(gy)), true)
		return


## 以 c 为中心、半径 radius 格内的灵石脉格数（只数已加载的格；数到 limit 就停，limit <= 0 表示不限）。
func count_veins(c: Vector2i, radius: int, limit: int = 0) -> int:
	if vein_tiles.is_empty():
		return 0
	var n := 0
	var r2 := radius * radius
	for dy in range(-radius, radius + 1):
		var y := c.y + dy
		if not grid.shape.in_bounds_y(y):
			continue
		for dx in range(-radius, radius + 1):
			if dx * dx + dy * dy > r2 or not _cell_loaded(c.x + dx, y):
				continue
			if vein_tiles.has(grid.get_fg(c.x + dx, y)):
				n += 1
				if limit > 0 and n >= limit:
					return n
	return n


func _terrain_changed(x: int, y: int) -> void:
	for mob in creatures:
		var ai := mob.encounter
		if ai != null and ai.kind == "wall" and grid.get_fg(x, y) == TileRegistry.AIR:
			if Encounter.offset(grid, ai.home, Vector2(x, y)).length() <= float(mob.def.aggro_range):
				ai.wave = float(ai.cfg.wake)


## 只扫描玩家附近已加载的列，避免整图寻路。附壁个体在岩壁的空侧生成。
func _spawn_encounter(d: Dictionary, player: Body) -> void:
	var size := Vector2(d.size[0], d.size[1])
	for attempt in SPAWN_TRIES:
		var side := 1 if _rng.randf() < 0.5 else -1
		var x := floori(player.center().x + side * _rng.randf_range(MIN_SPAWN_DIST, MAX_SPAWN_DIST))
		var y := floori(player.center().y)
		if d.habitat == "air":
			y += int(d.encounter.altitude)
		var base := _ground_below(x, y - 20, y + 20)
		if base < 0:
			continue
		if not _habitat(d, x, base):
			continue
		var feet := Vector2(x + 0.5, base)
		if d.habitat == "air":
			feet.y -= float(d.encounter.altitude)
		if d.habitat == "wall":
			if not _cell_loaded(x - 1, base - 1) or not _cell_loaded(x + 1, base - 1):
				continue
			if not _solid(x - 1, base - 1) and not _solid(x + 1, base - 1):
				continue
		var left := floori(feet.x - size.x * 0.5)
		var right := ceili(feet.x + size.x * 0.5)
		var free := true
		for col in range(left, right):
			for row in range(floori(feet.y - size.y - 0.01), int(feet.y)):
				if _solid(col, row):
					free = false
			if d.habitat in ["nest", "pool"] and (not _cell_loaded(col, base) or not _solid(col, base)):
				free = false
		if free:
			spawn_at(d.id, feet, true)
			return


## 同一列的栖息带固定，离开后重返不会重掷。平面测试世界默认露天。
func _active_zone(cfg: Dictionary, wx: int) -> bool:
	var zone := floori(float(wx) / float(cfg.zone_width))
	return ChunkGenerator.mix32(grid.world_seed, zone) % 100 < int(cfg.zone_chance)


func _habitat(d: Dictionary, x: int, base: int) -> bool:
	var cfg: Dictionary = d.encounter
	var wx := grid.shape.wrap_x(x)
	if _safe(wx + 0.5) or not _cell_loaded(wx, base):
		return false
	if not _active_zone(cfg, wx):
		return false
	var surface := int(surface_at.call(wx)) if surface_at.is_valid() else base
	return _suitable(d, wx, base, base - surface)


func _suitable(d: Dictionary, wx: int, base: int, depth: int) -> bool:
	var cfg: Dictionary = d.encounter
	match d.habitat:
		"nest":
			if absi(depth) > int(cfg.max_depth):
				return false
			for dir: int in [-1, 1]:
				var other := wx + dir * int(cfg.relief) * 2
				var y := _ground_below(other, base - 6, base + 7)
				if y >= 0 and _cell_loaded(other, y) and absi(y - base) >= int(cfg.relief):
					return true
		"air":
			return seen_nest and depth <= 0 and _cell_loaded(wx, base - int(cfg.altitude))
		"wall":
			return depth >= int(cfg.min_depth) and count_veins(Vector2i(wx, base), int(cfg.vein_radius), 1) > 0
		"pool":
			if depth < int(cfg.min_depth):
				return false
			for col in range(wx - int(cfg.water_radius), wx + int(cfg.water_radius) + 1):
				if not _cell_loaded(col, base) or not _solid(col, base) or _solid(col, base - 1):
					return false
			return true
	return false
