class_name WorldSources
extends RefCounted
## 材料产地点（B2c2，ADR 0017）：韧草、凝露、风翎这类“留根再生”的定点产出。随世界档保存（v7，sources）。
##
## 产地点不是方块：登记在一格空气上（与设施、世界容器同样独立于前景），徒手收取，只受每处存量限制。
## 每处有存量 stock（0..stock_max）与补足进度 progress（秒，0..regen_seconds）。再生按世界时间推进（advance），
## 与 chunk 是否加载无关，所以“离区按时间差补足”自然成立；所在格被方块、设施或岩匣占用时暂停（不顶掉方块）。
## 种类、存量与再生速度、生成位置都来自 draft-data/sources.json（material_sources 表），以后加产地只改表。

class Kind extends RefCounted:
	var id: String
	var item: String
	var stock_max: int
	var regen_seconds: float
	var placement: String
	var spacing: int
	var chance: float
	var min_depth := 3
	var max_depth := 40
	var min_step := 3
	var on_tiles: Array = []
	var safe_spawn := false


class Entry extends RefCounted:
	var id: String
	var kind: String
	var cell: Vector2i
	var stock: int
	var progress: float


const PLACEMENTS := ["surface", "ceiling", "cliff"]
const MAX_SOURCES := 8192
const MAX_SEQ := 2147483646
## 出生点附近保证有产地的范围（格，横向）
const SAFE_RADIUS := 48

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
		k.placement = str(d.get("placement", ""))
		k.spacing = int(d.get("spacing", 0))
		k.chance = float(d.get("chance", 0))
		k.min_depth = int(d.get("min_depth", 3))
		k.max_depth = int(d.get("max_depth", 40))
		k.min_step = int(d.get("min_step", 3))
		k.on_tiles = d.get("on_tiles", [])
		k.safe_spawn = bool(d.get("safe_spawn", false))
		if not k.id.begins_with("source.") or out.has(k.id):
			problems.append("产地 id 缺失或重复：%s" % k.id)
		elif not item_exists.call(k.item):
			problems.append("产地 %s 的物品 %s 不存在" % [k.id, k.item])
		elif k.stock_max < 1 or k.regen_seconds <= 0.0 or k.spacing < 1 or k.chance < 0.0 or k.chance > 1.0:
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
	e.progress = 0.0
	_entries.append(e)
	_by_cell[e.cell] = e
	return e


## 推进 dt 秒世界时间：每处未满、所在格没被占用的产地累积进度，满一份补一件，补满后进度清零。
## occupied(cell) -> bool 判断所在格是否被方块、设施或岩匣占用（占用时暂停，不累积）。
func advance(dt: float, occupied: Callable) -> void:
	if dt <= 0.0:
		return
	for e in _entries:
		var k: Kind = kinds.get(e.kind)
		if k == null or e.stock >= k.stock_max:
			continue
		if occupied.is_valid() and bool(occupied.call(e.cell)):
			continue
		e.progress += dt
		while e.progress >= k.regen_seconds and e.stock < k.stock_max:
			e.progress -= k.regen_seconds
			e.stock += 1
		if e.stock >= k.stock_max:
			e.progress = 0.0


## 收取前的数量账：世界里还在产地上的物品（守恒检查用）。
func tally() -> Dictionary:
	var out := {}
	for e in _entries:
		var k: Kind = kinds.get(e.kind)
		if k != null and e.stock > 0:
			out[k.item] = int(out.get(k.item, 0)) + e.stock
	return out


# ---- 生成 ----

## 按地形生成产地（新世界一次；旧世界读入后补一次）。probe(x, y) -> 前景方块序号；registry 用来认方块 id。
## 生成只放在空气格上（不顶掉方块），按世界种子确定，同一世界重复生成结果相同。spawn_x 附近保证每种
## safe_spawn 的产地至少一处。surface_y(x) 给出该列地表第一格实心的 y。
func seed_world(world_seed: int, probe: Callable, surface_y: Callable, registry: TileRegistry, spawn_x: float) -> void:
	seeded = true
	var w := shape.width_cells
	for id: String in _sorted_kinds():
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
		if k.safe_spawn and not _has_near(id, spawn_x):
			# 出生点附近保证一处：从出生点向两侧逐列找第一个合格的位置
			for d in SAFE_RADIUS:
				var placed := false
				for x: int in [floori(spawn_x) + d, floori(spawn_x) - d]:
					var c: Variant = _candidate(k, x, probe, surface_y, tiles)
					if c != null and add(c, id) != null:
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


func _has_near(id: String, x: float) -> bool:
	for e in _entries:
		if e.kind == id and absf(shape.delta_x(x, float(e.cell.x))) <= SAFE_RADIUS:
			return true
	return false


func _air(probe: Callable, x: int, y: int) -> bool:
	return y >= 0 and y < shape.height_cells and int(probe.call(x, y)) == TileRegistry.AIR


## 第 x 列按 k 的规则找一格产地位置；没有时返回 null。
func _candidate(k: Kind, x: int, probe: Callable, surface_y: Callable, tiles: Dictionary) -> Variant:
	var s := int(surface_y.call(x))
	match k.placement:
		"surface":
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
		out.append({"id": e.id, "kind": e.kind, "cell": [e.cell.x, e.cell.y], "stock": e.stock, "progress": e.progress})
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
				or float(prog) >= k.regen_seconds:
			return "产地 %s 的补足进度不合法" % id
		var e := Entry.new()
		e.id = id
		e.kind = k.id
		e.cell = cell
		e.stock = int(stock)
		e.progress = float(prog) if e.stock < k.stock_max else 0.0
		tmp._entries.append(e)
		tmp._by_cell[cell] = e
	_entries = tmp._entries
	_by_cell = tmp._by_cell
	_next = next
	seeded = p_seeded
	return ""
