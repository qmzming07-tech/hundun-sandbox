class_name ChunkRenderer
extends Node2D
## 只渲染可见的 chunk：按镜头矩形计算需要的可视 chunk，分帧绘制，离开视野后回收到池里。
##
## 接缝处理（幽灵副本）：可视坐标不取模，镜头矩形跨过接缝时，接缝另一侧的 chunk 以未取模坐标
## 再画一份；并且镜头离接缝不到一个窗口宽时，提前把“平移一整圈后”的窗口也画好。
## 这样主角穿过接缝、镜头瞬移一整圈时，新位置的画面早已就绪，不会闪烁。

const TASK_PREFIX := "paint:"
const ROWS_PER_STEP := 8
## 视野外多保留几圈 chunk（格数 = margin × 32）
var margin := 1

var grid: WorldGrid
var scheduler: FrameBudgetScheduler

var _art: TileArt
var _views: Dictionary = {}          # 可视坐标 Vector2i -> ChunkView
var _by_logical: Dictionary = {}     # 逻辑坐标 Vector2i -> Array[ChunkView]
var _pool: Array[ChunkView] = []
var _core: Array[Vector2i] = []      # 镜头矩形本身覆盖的可视 chunk（不含 margin）


func setup(p_grid: WorldGrid, p_scheduler: FrameBudgetScheduler, art: TileArt) -> void:
	_art = art
	scheduler = p_scheduler
	bind_grid(p_grid)


## 换世界（读档、新种子）时调用：回收全部视图并改为监听新的网格。
func bind_grid(p_grid: WorldGrid) -> void:
	if grid != null and grid.cell_changed.is_connected(_on_cell_changed):
		grid.cell_changed.disconnect(_on_cell_changed)
		grid.chunk_loaded.disconnect(_on_chunk_loaded)
	for v: Vector2i in _views.keys():
		_release(v)
	grid = p_grid
	if _art != null:
		_art.macro_seed = grid.world_seed
	grid.cell_changed.connect(_on_cell_changed)
	grid.chunk_loaded.connect(_on_chunk_loaded)


## view_rect_px：镜头可见范围（像素，可视坐标）。
func update_view(view_rect_px: Rect2) -> void:
	var cells := Rect2(view_rect_px.position / TileSetFactory.TILE_PX, view_rect_px.size / TileSetFactory.TILE_PX)
	var center := Vector2i((cells.get_center() / WorldShape.CHUNK_SIZE).floor())
	var needed := compute_needed(cells, grid.shape, margin)
	_core = compute_needed(cells, grid.shape, 0)
	var keep := {}
	for v in compute_needed(cells, grid.shape, margin + 1):
		keep[v] = true
	for v: Vector2i in needed:
		var prio := absi(v.x - center.x) + absi(v.y - center.y)
		if not _views.has(v):
			_acquire(v, prio)
		else:
			scheduler.reprioritize(_task_key(v), prio)
	for v: Vector2i in _views.keys():
		if not keep.has(v):
			_release(v)


## 需要的可视 chunk 坐标（静态，可单测）。cells 为可视格坐标矩形。
static func compute_needed(cells: Rect2, shape: WorldShape, p_margin: int) -> Array[Vector2i]:
	var a := floori(cells.position.x / WorldShape.CHUNK_SIZE) - p_margin
	var b := floori(cells.end.x / WorldShape.CHUNK_SIZE) + p_margin
	var ya := maxi(0, floori(cells.position.y / WorldShape.CHUNK_SIZE) - p_margin)
	var yb := mini(shape.height_chunks - 1, floori(cells.end.y / WorldShape.CHUNK_SIZE) + p_margin)
	var span := b - a + 1
	var ranges: Array[Vector2i] = [Vector2i(a, b)]
	if a < span:
		ranges.append(Vector2i(a + shape.width_chunks, b + shape.width_chunks))
	if b >= shape.width_chunks - span:
		ranges.append(Vector2i(a - shape.width_chunks, b - shape.width_chunks))
	var seen := {}
	var out: Array[Vector2i] = []
	for r in ranges:
		for cx in range(r.x, r.y + 1):
			for cy in range(ya, yb + 1):
				var v := Vector2i(cx, cy)
				if not seen.has(v):
					seen[v] = true
					out.append(v)
	return out


func view_count() -> int:
	return _views.size()


## 镜头内尚未画完的 chunk 数（大于 0 说明画面上有空洞）。
func visible_unpainted() -> int:
	var n := 0
	for v in _core:
		var view: ChunkView = _views.get(v)
		if view == null or not view.is_painted():
			n += 1
	return n


func _task_key(v: Vector2i) -> String:
	return "%s%d,%d" % [TASK_PREFIX, v.x, v.y]


func _acquire(v: Vector2i, prio: int) -> void:
	var view: ChunkView
	if _pool.is_empty():
		view = ChunkView.new(_art)
		add_child(view)
	else:
		view = _pool.pop_back()
	var logical := Vector2i(grid.shape.wrap_chunk_x(v.x), v.y)
	view.assign(v, logical, grid)
	_views[v] = view
	if not _by_logical.has(logical):
		_by_logical[logical] = []
	_by_logical[logical].append(view)
	scheduler.add(func() -> bool:
		var chunk := grid.ensure_chunk(logical.x, logical.y)
		var r0 := view.painted_rows
		view.paint_rows(chunk, r0, mini(r0 + ROWS_PER_STEP, WorldShape.CHUNK_SIZE))
		return view.is_painted(), prio, _task_key(v))


func _release(v: Vector2i) -> void:
	var view: ChunkView = _views.get(v)
	if view == null:
		return
	scheduler.cancel(_task_key(v))
	_views.erase(v)
	var list: Array = _by_logical.get(view.logical, [])
	list.erase(view)
	if list.is_empty():
		_by_logical.erase(view.logical)
	view.release()
	_pool.append(view)


## 一格变化影响到的格子：自己与周围八格（掩码看四邻，过渡贴片与内角还看斜角，见 TileBlend）
const AROUND: Array[Vector2i] = [Vector2i.ZERO, Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT,
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)]


## 一格变了：它自己和周围八格的图集格子、叠加贴片都可能要换（邻格可能在别的 chunk 里）。
## 附近有能铺大图案的方块时，大图案块可能整块变成普通内部块（或反之），重画 MACRO_REACH 以内的格子。
func _on_cell_changed(x: int, y: int) -> void:
	if _near_macro_tile(x, y):
		var r := TileArt.MACRO_REACH
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				_refresh_cell(x + dx, y + dy)
		return
	for d in AROUND:
		_refresh_cell(x + d.x, y + d.y)


func _near_macro_tile(x: int, y: int) -> bool:
	if _art == null or _art.macro_src.is_empty():
		return false
	for d: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		var yy := y + d.y
		if not grid.shape.in_bounds_y(yy):
			continue
		var wx := grid.shape.wrap_x(x + d.x)
		var c := grid.get_chunk(floori(float(wx) / WorldShape.CHUNK_SIZE), floori(float(yy) / WorldShape.CHUNK_SIZE))
		if c != null and _art.has_macro(c.cells[grid.shape.local_index(wx, yy)] & Cell.INDEX_MASK):
			return true
	return false


## 一个 chunk 刚加载：相邻 chunk（含斜邻，过渡贴片与内角看斜角）朝向它的那一排格子此前把它当作“相连”画的，要按真实内容重画。
func _on_chunk_loaded(coord: Vector2i) -> void:
	# 只处理有视图的相邻 chunk，没有就什么都不用做（大多数加载都是这样）
	if _art == null or _art.macro_src.is_empty():
		_refresh_band(coord, 1)
		return
	# 大图案跨 chunk：块可能跨进对角的 chunk（3×3 块的外圈落在斜邻 chunk 里），所以八个相邻 chunk 里
	# 离新 chunk 不超过 MACRO_REACH + 1 格的格子都要重画（审查 0035 F1：原来只重画上下左右四边）
	_refresh_band(coord, TileArt.MACRO_REACH + 1)


## 重画新加载的 chunk 周围 depth 格宽的一圈（含四角），只处理有视图的相邻 chunk。
func _refresh_band(coord: Vector2i, depth: int) -> void:
	var n := WorldShape.CHUNK_SIZE
	var x0 := coord.x * n
	var y0 := coord.y * n
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			if not _by_logical.has(Vector2i(grid.shape.wrap_chunk_x(coord.x + dx), coord.y + dy)):
				continue
			# 该相邻 chunk 里贴着新 chunk 的那一段
			var xs := range(x0 - depth, x0) if dx < 0 else (range(x0 + n, x0 + n + depth) if dx > 0 else range(x0, x0 + n))
			var ys := range(y0 - depth, y0) if dy < 0 else (range(y0 + n, y0 + n + depth) if dy > 0 else range(y0, y0 + n))
			for y: int in ys:
				for x: int in xs:
					_refresh_cell(x, y)


func _refresh_cell(x: int, y: int) -> void:
	if not grid.shape.in_bounds_y(y):
		return
	var wx := grid.shape.wrap_x(x)
	var logical := grid.shape.chunk_of(wx, y)
	var views: Array = _by_logical.get(logical, [])
	if views.is_empty():
		return
	for view: ChunkView in views:
		view.refresh_local(wx % WorldShape.CHUNK_SIZE, y % WorldShape.CHUNK_SIZE)
