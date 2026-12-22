class_name ChunkView
extends Node2D
## 一个 chunk 的渲染节点：背景墙、前景，以及叠在前景上的岩层过渡与内角（TileBlend），各一个 TileMapLayer。
## 由 ChunkRenderer 池化复用。
##
## visual 是可视（未取模）chunk 坐标，logical 是它显示的逻辑 chunk。
## 接缝附近同一个逻辑 chunk 会同时有两个 ChunkView（幽灵副本）。
## 每格按四邻选图集格子（见 TileArt）；邻格在别的 chunk 时从 grid 读，那个 chunk 还没加载就先当作相连。

const SIZE := WorldShape.CHUNK_SIZE

var visual := Vector2i.ZERO
var logical := Vector2i.ZERO
## 已绘制到第几行（32 表示绘制完毕）
var painted_rows := 0

var _art: TileArt
var _grid: WorldGrid
var _wall: TileMapLayer
var _fg: TileMapLayer
var _blend: TileMapLayer
var _corner: TileMapLayer
## 大图案的块判定缓存（同一次绘制内复用）
var _macro_memo: Dictionary = {}
var _reader: Callable
var _fresh := false


func _init(art: TileArt) -> void:
	_art = art
	_wall = _make_layer(art.wall_set)
	_fg = _make_layer(art.fg_set)
	_blend = _make_layer(art.blend.blend_set)
	_corner = _make_layer(art.blend.corner_set)
	# 背景墙在最底（z -2），焦痕贴花（FxLayer，z -1）盖在墙上、被前景挡住
	_wall.z_index = -2
	add_child(_wall)
	add_child(_fg)
	add_child(_blend)
	add_child(_corner)


func _make_layer(tile_set: TileSet) -> TileMapLayer:
	var l := TileMapLayer.new()
	l.tile_set = tile_set
	l.collision_enabled = false
	l.navigation_enabled = false
	l.occlusion_enabled = false
	return l


func assign(p_visual: Vector2i, p_logical: Vector2i, grid: WorldGrid) -> void:
	visual = p_visual
	logical = p_logical
	_grid = grid
	position = Vector2(p_visual * SIZE * TileSetFactory.TILE_PX)
	painted_rows = 0
	_wall.clear()
	_fg.clear()
	_blend.clear()
	_corner.clear()
	visible = true


func release() -> void:
	visible = false
	_wall.clear()
	_fg.clear()
	_blend.clear()
	_corner.clear()
	painted_rows = 0


func is_painted() -> bool:
	return painted_rows >= SIZE


## 绘制 [row_start, row_end) 行。
func paint_rows(chunk: Chunk, row_start: int, row_end: int) -> void:
	_macro_memo.clear()
	# 第一次画到的行，叠加层必是空的，不用逐格擦除
	_fresh = row_start >= painted_rows
	for ly in range(row_start, row_end):
		for lx in SIZE:
			_apply(chunk.cells, lx, ly)
	_fresh = false
	painted_rows = maxi(painted_rows, row_end)


## 单格重画（该格或它的邻格变了、邻接 chunk 刚加载时）。还没画到的行跳过，稍后绘制时会读到新值。
func refresh_local(lx: int, ly: int) -> void:
	if ly >= painted_rows:
		return
	var chunk := _grid.get_chunk(logical.x, logical.y)
	if chunk != null:
		_macro_memo.clear()
		_apply(chunk.cells, lx, ly)


## 邻格的完整格值：本 chunk 内直接读，其余从 grid 读；所在 chunk 未加载时返回 TileArt.UNKNOWN。
## 世界顶部以上是空气，底部以下视为相连（底部封岩不露边）。
func _neighbor(cells: PackedInt32Array, lx: int, ly: int) -> int:
	if lx >= 0 and lx < SIZE and ly >= 0 and ly < SIZE:
		return cells[ly * SIZE + lx]
	var y := logical.y * SIZE + ly
	if y < 0:
		return 0
	if y >= _grid.shape.height_cells:
		return TileArt.UNKNOWN
	var x := logical.x * SIZE + lx
	var c := _grid.get_chunk(floori(float(x) / SIZE), floori(float(y) / SIZE))
	if c == null:
		return TileArt.UNKNOWN
	return c.cells[_grid.shape.local_index(x, y)]


func _apply(cells: PackedInt32Array, lx: int, ly: int) -> void:
	var p := Vector2i(lx, ly)
	var i := ly * SIZE + lx
	var v := cells[i]
	var fg := v & Cell.INDEX_MASK
	var wall := (v >> Cell.WALL_SHIFT) & Cell.INDEX_MASK
	if fg == 0 and not _fresh:
		_clear_overlay(p)
	if fg == 0 and wall == 0:
		_fg.erase_cell(p)
		_wall.erase_cell(p)
		return
	# 热路径：chunk 内部的格子直接按下标读邻格，只有边上的格子才去 grid 查
	var up: int
	var right: int
	var down: int
	var left: int
	if lx > 0 and lx < SIZE - 1 and ly > 0 and ly < SIZE - 1:
		up = cells[i - SIZE]
		right = cells[i + 1]
		down = cells[i + SIZE]
		left = cells[i - 1]
	else:
		up = _neighbor(cells, lx, ly - 1)
		right = _neighbor(cells, lx + 1, ly)
		down = _neighbor(cells, lx, ly + 1)
		left = _neighbor(cells, lx - 1, ly)
	if fg != 0:
		_apply_overlay(cells, lx, ly, fg, up, right, down, left)
		var mask := _art.fg_mask(fg, up, right, down, left)
		var macro: Array = []
		if mask == TileArt.INNER_MASK and _art.has_macro(fg):
			macro = _art.macro_cell(fg, _grid.shape.wrap_x(logical.x * SIZE + lx), logical.y * SIZE + ly,
				_grid.shape.width_cells, _world_reader(), _macro_memo)
		if not macro.is_empty():
			_fg.set_cell(p, int(macro[0]), macro[1])
		elif _art.fg_cells[fg] > 1:
			_fg.set_cell(p, fg, _art.fg_atlas(fg, mask, _grid.shape.wrap_x(logical.x * SIZE + lx), logical.y * SIZE + ly))
		else:
			_fg.set_cell(p, fg, Vector2i.ZERO)
		# 被四面包围的前景格完全挡住背景墙，不画，省一半绘制；边缘格可能有风化缺口，墙要垫在后面
		if wall != 0 and mask != TileArt.INNER_MASK:
			_wall.set_cell(p, wall, _art.wall_atlas(wall, TileArt.INNER_MASK))
		else:
			_wall.erase_cell(p)
	else:
		_fg.erase_cell(p)
		_wall.set_cell(p, wall, _art.wall_atlas(wall, TileArt.wall_mask(up, right, down, left)))


func _clear_overlay(p: Vector2i) -> void:
	_blend.erase_cell(p)
	_corner.erase_cell(p)


## 岩层过渡与内角：看周围八格。八格全是同种方块（岩层内部，占绝大多数）时什么都不叠。
func _apply_overlay(cells: PackedInt32Array, lx: int, ly: int, fg: int, up: int, right: int, down: int, left: int) -> void:
	var b := _art.blend
	if b.active[fg] == 0:
		if not _fresh:
			_clear_overlay(Vector2i(lx, ly))
		return
	var ul: int
	var ur: int
	var dr: int
	var dl: int
	if lx > 0 and lx < SIZE - 1 and ly > 0 and ly < SIZE - 1:
		var i := ly * SIZE + lx
		ul = cells[i - SIZE - 1]
		ur = cells[i - SIZE + 1]
		dr = cells[i + SIZE + 1]
		dl = cells[i + SIZE - 1]
		# 八格的前景序号都等于 fg 时，按位“异或 fg 后取前景位”全为 0
		if ((up ^ fg) | (right ^ fg) | (down ^ fg) | (left ^ fg) | (ul ^ fg) | (ur ^ fg) | (dr ^ fg) | (dl ^ fg)) & Cell.INDEX_MASK == 0:
			if not _fresh:
				_clear_overlay(Vector2i(lx, ly))
			return
	else:
		ul = _neighbor(cells, lx - 1, ly - 1)
		ur = _neighbor(cells, lx + 1, ly - 1)
		dr = _neighbor(cells, lx + 1, ly + 1)
		dl = _neighbor(cells, lx - 1, ly + 1)
	var p := Vector2i(lx, ly)
	b.select(fg, up, right, down, left, ul, ur, dr, dl, _grid.shape.wrap_x(logical.x * SIZE + lx), logical.y * SIZE + ly)
	if b.blend_src >= 0:
		_blend.set_cell(p, b.blend_src, b.blend_at)
	elif not _fresh:
		_blend.erase_cell(p)
	if b.corner_src >= 0:
		_corner.set_cell(p, b.corner_src, b.corner_at)
	elif not _fresh:
		_corner.erase_cell(p)


## 按逻辑世界坐标读格值（横向取模）；所在 chunk 未加载或越界返回 UNKNOWN。不触发生成。
func _world_reader() -> Callable:
	if not _reader.is_valid():
		_reader = func(x: int, y: int) -> int:
			if not _grid.shape.in_bounds_y(y):
				return TileArt.UNKNOWN
			var wx := _grid.shape.wrap_x(x)
			var c := _grid.get_chunk(floori(float(wx) / SIZE), floori(float(y) / SIZE))
			return TileArt.UNKNOWN if c == null else c.cells[_grid.shape.local_index(wx, y)]
	return _reader


## 测试与调试用：前景格当前用的图集源与格子
func fg_source_at(lx: int, ly: int) -> int:
	return _fg.get_cell_source_id(Vector2i(lx, ly))


## 测试与调试用：前景格当前用的图集格子（没有前景时为 (-1, -1)）。
func fg_atlas_at(lx: int, ly: int) -> Vector2i:
	return _fg.get_cell_atlas_coords(Vector2i(lx, ly))


## 测试与调试用：叠加贴片 [过渡源, 过渡格, 内角源, 内角格]，没有时源为 -1。
func overlay_at(lx: int, ly: int) -> Array:
	var p := Vector2i(lx, ly)
	return [_blend.get_cell_source_id(p), _blend.get_cell_atlas_coords(p),
		_corner.get_cell_source_id(p), _corner.get_cell_atlas_coords(p)]
