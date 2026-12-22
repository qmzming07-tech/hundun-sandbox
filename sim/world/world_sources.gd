class_name WorldSources
extends RefCounted
## 材料产地点（B2c2，ADR 0017）：韧草、凝露、风翎这类“留根再生”的定点产出。随世界档保存（v7，sources）。
##
## 产地点不是方块：登记在一格空气上（与设施、世界容器同样独立于前景），徒手收取，只受每处存量限制。
## 每处有存量 stock（0..stock_max）与补足进度（内部按整数毫秒 progress_ms 记，0..regen_ms-1；存档写成秒，
## 毫秒精度，存读前后一致，审查 0024 F1）。再生按世界时间逐步推进（advance_ms，每个模拟步都按当时的占用判断，F2），
## 与 chunk 是否加载无关，所以“离区按时间差补足”自然成立；所在格被方块、设施或岩匣占用时暂停（不顶掉方块）。
## 种类、存量与再生速度、生成位置都来自 draft-data/sources.json（material_sources 表），以后加产地只改表。

class Kind extends RefCounted:
	var id: String
	var item: String
	var stock_max: int
	var regen_seconds: float
	## 一份的再生时长（整数毫秒，计时与校验都用它）
	var regen_ms: int
	var placement: String
	var spacing: int
	var chance: float
	var min_depth := 3
	var max_depth := 40
	var min_step := 3
	var min_relief := 0
	var on_tiles: Array = []
	var safe_spawn := false


class Entry extends RefCounted:
	var id: String
	var kind: String
	var cell: Vector2i
	var stock: int
	## 补足进度（整数毫秒，0 ≤ progress_ms < regen_ms）
	var progress_ms: int
	## 补足进度（秒）：progress_ms 的秒数视图
	var progress: float:
		get:
			return progress_ms / 1000.0
		set(v):
			progress_ms = roundi(v * 1000.0)


const PLACEMENTS := ["surface", "ceiling", "cliff"]
const MAX_SOURCES := 8192
const MAX_SEQ := 2147483646
## 出生点附近保证有产地的范围（格，横向）
const SAFE_RADIUS := 48
## 量坡度（min_relief）时向两侧各看多少格，与 TerrainGenerator.SLOPE_SPAN 一致
const RELIEF_SPAN := TerrainGenerator.SLOPE_SPAN

var shape: WorldShape
var kinds: Dictionary = {}       # id -> Kind
## 这个世界是否已经按地形生成过产地（v6 及更早的档读入后为 false，进世界时补生成一次）
var seeded := false
var _entries: Array[Entry] = []
var _by_cell: Dictionary = {}
var _next := 1


func _init(p_kinds: Dictionary, p_shape: WorldShape) -> void:
	kinds = p_kinds
	shape = p_shape


## 从 material_sources 表读种类。返回 [kinds 字典, 问题列表]。
static func kinds_from_table(rows: Array, item_exists: Callable) -> Array:
	var out := {}
	var problems: PackedStringArray = []
	for r: Variant in rows:
		if typeof(r) != TYPE_DICTIONARY:
			problems.append("产地表条目格式错误")
			continue
		var d: Dictionary = r
		var k := Kind.new()
		k.id = str(d.get("id", ""))
		k.item = str(d.get("item", ""))
		k.stock_max = int(d.get("stock_max", 0))
		k.regen_seconds = float(d.get("regen_seconds", 0))
		k.regen_ms = roundi(k.regen_seconds * 1000.0) if is_finite(k.regen_seconds) else 0
		k.placement = str(d.get("placement", ""))
		k.spacing = int(d.get("spacing", 0))
		k.chance = float(d.get("chance", 0))
		k.min_depth = int(d.get("min_depth", 3))
		k.max_depth = int(d.get("max_depth", 40))
		k.min_step = int(d.get("min_step", 3))
		k.min_relief = int(d.get("min_relief", 0))
		k.on_tiles = d.get("on_tiles", [])
		k.safe_spawn = bool(d.get("safe_spawn", false))
		if not k.id.begins_with("source.") or out.has(k.id):
			problems.append("产地 id 缺失或重复：%s" % k.id)
		elif not item_exists.call(k.item):
			problems.append("产地 %s 的物品 %s 不存在" % [k.id, k.item])
		elif k.stock_max < 1 or k.regen_ms < 1 or k.spacing < 1 or k.chance < 0.0 or k.chance > 1.0 \
				or k.min_relief < 0:
			problems.append("产地 %s 的数值不合法" % k.id)
		elif not (k.placement in PLACEMENTS):
			problems.append("产地 %s 的 placement 不认识：%s" % [k.id, k.placement])
		else:
			out[k.id] = k
	return [out, problems]


func _key(c: Vector2i) -> Vector2i:
	return Vector2i(shape.wrap_x(c.x), c.y)


func size() -> int:
	return _entries.size()


func entries() -> Array[Entry]:
	return _entries.duplicate()


func at(cell: Vector2i) -> Entry:
	return _by_cell.get(_key(cell))


func kind_of(e: Entry) -> Kind:
	return kinds.get(e.kind)


## 登记一处产地（存量满）。位置越界、已有产地、种类不认识、编号用尽或数量超限时返回 null。
func add(cell: Vector2i, kind: String) -> Entry:
	var k: Kind = kinds.get(kind)
	if k == null or cell.y < 0 or cell.y >= shape.height_cells or _by_cell.has(_key(cell)) \
			or _entries.size() >= MAX_SOURCES or _next > MAX_SEQ:
		return null
	var e := Entry.new()
	e.id = "ws_%d" % _next
	_next += 1
	e.kind = kind
	e.cell = _key(cell)
	e.stock = k.stock_max
	e.progress_ms = 0
	_entries.append(e)
	_by_cell[e.cell] = e
	return e


## 推进 dt 秒世界时间（换算成整数毫秒，见 advance_ms）。
func advance(dt: float, occupied: Callable) -> void:
	if dt > 0.0 and is_finite(dt):
		advance_ms(roundi(dt * 1000.0), occupied)


## 推进 ms 毫秒世界时间：每处未满、所在格此刻没被占用的产地累积进度，满一份补一件，补满后进度清零。
## occupied(cell) -> bool 判断所在格是否被方块、设施或岩匣占用（占用时暂停，不累积）。占用只在这一刻判断，
## 所以调用方要按模拟步逐步推进（WorldSession.step 每步都调），不能攒一大段再一次结算（审查 0024 F2）。
func advance_ms(ms: int, occupied: Callable) -> void:
	if ms <= 0:
		return
	for e in _entries:
		var k: Kind = kinds.get(e.kind)
		if k == null or e.stock >= k.stock_max:
			continue
		if occupied.is_valid() and bool(occupied.call(e.cell)):
			continue
		var total := e.progress_ms + ms
		var gained := mini(total / k.regen_ms, k.stock_max - e.stock)
		e.stock += gained
		e.progress_ms = 0 if e.stock >= k.stock_max else total - gained * k.regen_ms


## 收取前的数量账：世界里还在产地上的物品（守恒检查用）。
func tally() -> Dictionary:
	var out := {}
	for e in _entries:
		var k: Kind = kinds.get(e.kind)
		if k != null and e.stock > 0:
			out[k.item] = int(out.get(k.item, 0)) + e.stock
	return out


# ---- 生成 ----

## 还没有任何产地的种类。新世界是全部；旧世界是后来才加进产地表的种类（采空的产地条目仍在，不会算作缺）。
func missing_kinds() -> Array:
	var have := {}
	for e in _entries:
		have[e.kind] = true
	return _sorted_kinds().filter(func(id: String) -> bool: return not have.has(id))


## 按地形生成产地，只生成 missing_kinds()：新世界生成全部；旧世界补上后来新加的种类，已有的产地与存量不动。
## probe(x, y) -> 前景方块序号；registry 用来认方块 id。
## 生成只放在空气格上（不顶掉方块），按世界种子确定，同一世界重复生成结果相同。spawn_x 附近保证每种
## safe_spawn 的产地至少一处，而且这一处此刻能收（blocked(cell) 为 false：没被设施、岩匣或方块压住，审查 0024 F3；
## 旧档迁移时箱下的产地照常登记，只是暂停，不算保底）。surface_y(x) 给出该列地表第一格实心的 y。
func seed_world(world_seed: int, probe: Callable, surface_y: Callable, registry: TileRegistry, spawn_x: float,
		blocked: Callable = Callable()) -> void:
	seeded = true
	var w := shape.width_cells
	for id: String in missing_kinds():
		var k: Kind = kinds[id]
		var tiles := {}
		for t: Variant in k.on_tiles:
			tiles[registry.index_of(str(t))] = true
		for x0 in range(0, w, k.spacing):
			var r := _rand(world_seed, id, x0)
			if r.randf() >= k.chance:
				continue
			var c: Variant = null
			if k.placement == "cliff":
				# 落差稀少：在这一段里从随机起点找第一处够高的落差
				var off := r.randi_range(0, k.spacing - 1)
				for i in k.spacing:
					c = _candidate(k, x0 + (off + i) % k.spacing, probe, surface_y, tiles)
					if c != null:
						break
			else:
				c = _candidate(k, x0 + r.randi_range(0, k.spacing - 1), probe, surface_y, tiles)
			if c != null:
				add(c, id)
		if k.safe_spawn and not _has_near(id, spawn_x, blocked):
			# 出生点附近保证一处：从出生点向两侧逐列找第一个合格的位置
			for d in SAFE_RADIUS:
				var placed := false
				for x: int in [floori(spawn_x) + d, floori(spawn_x) - d]:
					var c: Variant = _candidate(k, x, probe, surface_y, tiles)
					if c != null and not _blocked(blocked, c) and add(c, id) != null:
						placed = true
						break
				if placed:
					break


func _sorted_kinds() -> Array:
	var ids := kinds.keys()
	ids.sort()
	return ids


func _rand(world_seed: int, id: String, x0: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([world_seed, id, x0])
	return r


func _has_near(id: String, x: float, blocked: Callable) -> bool:
	for e in _entries:
		if e.kind == id and absf(shape.delta_x(x, float(e.cell.x))) <= SAFE_RADIUS and not _blocked(blocked, e.cell):
			return true
	return false


static func _blocked(blocked: Callable, c: Vector2i) -> bool:
	return blocked.is_valid() and bool(blocked.call(c))


func _air(probe: Callable, x: int, y: int) -> bool:
	return y >= 0 and y < shape.height_cells and int(probe.call(x, y)) == TileRegistry.AIR


## 第 x 列按 k 的规则找一格产地位置；没有时返回 null。
func _candidate(k: Kind, x: int, probe: Callable, surface_y: Callable, tiles: Dictionary) -> Variant:
	var s := int(surface_y.call(x))
	match k.placement:
		"surface":
			if k.min_relief > 0 and absi(int(surface_y.call(x + RELIEF_SPAN)) - int(surface_y.call(x - RELIEF_SPAN))) < k.min_relief:
				return null
			var under := int(probe.call(x, s))
			if _air(probe, x, s - 1) and (tiles.is_empty() or tiles.has(under)):
				return _key(Vector2i(x, s - 1))
		"ceiling":
			for y in range(s + k.min_depth, s + k.max_depth):
				if _air(probe, x, y) and not _air(probe, x, y - 1) and y - 1 >= s:
					return _key(Vector2i(x, y))
		"cliff":
			var sr := int(surface_y.call(x + 1))
			if s - sr >= k.min_step and _air(probe, x, sr):
				return _key(Vector2i(x, sr))       # 右侧高、x 列低：贴着右边岩壁
			if sr - s >= k.min_step and _air(probe, x + 1, s):
				return _key(Vector2i(x + 1, s))    # 左侧高：贴着左边岩壁
	return null


# ---- 存档 ----

func to_array() -> Array:
	var out: Array = []
	for e in _entries:
		out.append({"id": e.id, "kind": e.kind, "cell": [e.cell.x, e.cell.y], "stock": e.stock, "progress": e.progress_ms / 1000.0})
	return out


func validate() -> String:
	var probe := WorldSources.new(kinds, shape)
	return probe.apply_array(to_array(), seeded)


static func _seq(id: Variant) -> int:
	if typeof(id) != TYPE_STRING or not (id as String).begins_with("ws_"):
		return -1
	var n := (id as String).trim_prefix("ws_")
	if n.is_empty() or n.length() > 10 or not n.is_valid_int() or n.begins_with("0") or n.begins_with("+") or n.begins_with("-"):
		return -1
	var v := n.to_int()
	return v if v >= 1 and v <= MAX_SEQ else -1


static func _int_value(v: Variant) -> Variant:
	if not (typeof(v) in [TYPE_INT, TYPE_FLOAT]):
		return null
	var f := float(v)
	if not is_finite(f) or f != floorf(f) or absf(f) > 2147483647.0:
		return null
	return int(f)


## 从世界档读入（先读进临时表，全部合法才替换）。返回错误，"" 表示成功。
func apply_array(list: Variant, p_seeded: bool) -> String:
	if typeof(list) != TYPE_ARRAY:
		return "产地格式错误"
	if (list as Array).size() > MAX_SOURCES:
		return "产地数量超过上限 %d" % MAX_SOURCES
	if not p_seeded and not (list as Array).is_empty():
		# 未生成标记只用于新世界与旧档迁移（空表），之后补生成一次；非空却标未生成会被补出满存量的重复产地（审查 0024 F4）
		return "产地未标记已生成，列表却不为空"
	var tmp := WorldSources.new(kinds, shape)
	var next := 1
	var ids := {}
	for d: Variant in list:
		if typeof(d) != TYPE_DICTIONARY:
			return "产地条目格式错误"
		var id: Variant = d.get("id")
		var seq := _seq(id)
		if seq < 1 or ids.has(id):
			return "产地 ID 缺失、格式错误或重复：%s" % str(id)
		ids[id] = true
		next = maxi(next, seq + 1)
		var k: Kind = kinds.get(str(d.get("kind", "")))
		if k == null:
			return "产地 %s 的种类 %s 在当前数据中不存在" % [id, str(d.get("kind", ""))]
		var c: Variant = d.get("cell")
		if typeof(c) != TYPE_ARRAY or (c as Array).size() != 2:
			return "产地 %s 的位置格式错误" % id
		var cx: Variant = _int_value(c[0])
		var cy: Variant = _int_value(c[1])
		if cx == null or cy == null or int(cy) < 0 or int(cy) >= shape.height_cells:
			return "产地 %s 的位置不合法：%s" % [id, str(c)]
		var cell := tmp._key(Vector2i(int(cx), int(cy)))
		if tmp._by_cell.has(cell):
			return "产地 %s 与另一处产地重叠" % id
		var stock: Variant = _int_value(d.get("stock"))
		if stock == null or int(stock) < 0 or int(stock) > k.stock_max:
			return "产地 %s 的存量不合法（0–%d）" % [id, k.stock_max]
		var prog: Variant = d.get("progress")
		if not (typeof(prog) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(prog)) or float(prog) < 0.0 \
				or float(prog) > 2147483.0:
			return "产地 %s 的补足进度不合法" % id
		# 存档写毫秒精度的秒数；读回按毫秒取整再判断范围（与 to_array 同一精度，写得出就读得回，审查 0024 F1）
		var prog_ms := roundi(float(prog) * 1000.0)
		if prog_ms >= k.regen_ms:
			return "产地 %s 的补足进度不合法" % id
		var e := Entry.new()
		e.id = id
		e.kind = k.id
		e.cell = cell
		e.stock = int(stock)
		e.progress_ms = prog_ms if e.stock < k.stock_max else 0
		tmp._entries.append(e)
		tmp._by_cell[cell] = e
	_entries = tmp._entries
	_by_cell = tmp._by_cell
	_next = next
	seeded = p_seeded
	return ""
