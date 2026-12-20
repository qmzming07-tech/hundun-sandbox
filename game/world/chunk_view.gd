class_name ChunkView
extends Node2D
## 一个 chunk 的渲染节点：背景墙与前景两个 TileMapLayer。由 ChunkRenderer 池化复用。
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
## 大图案的块判定缓存（同一次绘制内复用）
var _macro_memo: Dictionary = {}
var _reader: Callable


func _init(art: TileArt) -> void:
	_art = art
	_wall = _make_layer(art.wall_set)
	_fg = _make_layer(art.fg_set)
	# 背景墙在最底（z -2），焦痕贴花（FxLayer，z -1）盖在墙上、被前景挡住
	_wall.z_index = -2
	add_child(_wall)
	add_child(_fg)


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
	visible = true


func release() -> void:
	visible = false
	_wall.clear()
	_fg.clear()
	painted_rows = 0


func is_painted() -> bool:
	return painted_rows >= SIZE


## 绘制 [row_start, row_end) 行。
func paint_rows(chunk: Chunk, row_start: int, row_end: int) -> void:
	_macro_memo.clear()
	for ly in range(row_start, row_end):
		for lx in SIZE:
			_apply(chunk.cells, lx, ly)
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
