class_name WorldGrid
extends RefCounted
## 世界网格：按需生成、持有并卸载 chunk，提供环形的逐格读写。
##
## 只是数据与规则的组合，不含渲染。表现层通过 cell_changed / chunk_loaded / chunk_unloaded 信号得知变化。
## 所有 x 都可以是任意整数（会先取模）。y 越界时读格返回 0，碰撞上方视为空气、下方视为实心（世界底部封死）。

## 逻辑格 (x, y) 的内容变了（x 已取模）。
signal cell_changed(x: int, y: int)
signal chunk_loaded(coord: Vector2i)
signal chunk_unloaded(coord: Vector2i)

## 破坏结果
enum BreakOutcome {
	BROKEN,      ## 已破坏
	EMPTY,       ## 该格没有前景方块
	NULLIFIED,   ## 位格不足，作用无效
	OUT_OF_WORLD,
	INVALID,     ## 位格值不合法
}

var shape: WorldShape
var generator: ChunkGenerator
var registry: TileRegistry
var world_seed: int:
	get:
		return generator.world_seed

var _chunks: Dictionary = {}   # Vector2i（逻辑坐标）-> Chunk


func _init(p_generator: ChunkGenerator, p_registry: TileRegistry) -> void:
	generator = p_generator
	shape = p_generator.shape
	registry = p_registry


# ---- chunk 管理 ----

## 已加载（且已生成完毕）的 chunk；没有时返回 null。cx 会取模。
func get_chunk(cx: int, cy: int) -> Chunk:
	return _chunks.get(Vector2i(shape.wrap_chunk_x(cx), cy))


func is_loaded(cx: int, cy: int) -> bool:
	return _chunks.has(Vector2i(shape.wrap_chunk_x(cx), cy))


## 取得 chunk，没有就立即同步生成。cy 越界返回 null。
func ensure_chunk(cx: int, cy: int) -> Chunk:
	if not shape.chunk_in_bounds_y(cy):
		return null
	var key := Vector2i(shape.wrap_chunk_x(cx), cy)
	var c: Chunk = _chunks.get(key)
	if c == null:
		c = generator.generate(key)
		add_chunk(c)
	return c


## 放入一个已生成好的 chunk（分帧生成完成时、读档时调用）。已存在同坐标的 chunk 时保留旧的并返回 false。
func add_chunk(c: Chunk) -> bool:
	var key := Vector2i(shape.wrap_chunk_x(c.coord.x), c.coord.y)
	if _chunks.has(key):
		return false
	c.coord = key
	c.generated = true
	_chunks[key] = c
	chunk_loaded.emit(key)
	return true


## 卸载 chunk。改动过的 chunk 不卸载（差分存档需要它们），返回 false。
func unload_chunk(cx: int, cy: int) -> bool:
	var key := Vector2i(shape.wrap_chunk_x(cx), cy)
	var c: Chunk = _chunks.get(key)
	if c == null or c.modified:
		return false
	_chunks.erase(key)
	chunk_unloaded.emit(key)
	return true


func loaded_coords() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.assign(_chunks.keys())
	return out


func loaded_count() -> int:
	return _chunks.size()


func modified_chunks() -> Array[Chunk]:
	var out: Array[Chunk] = []
	for c: Chunk in _chunks.values():
		if c.modified:
			out.append(c)
	return out


# ---- 逐格读写 ----

## 读格（必要时同步生成所在 chunk）。y 越界返回 0；碰撞请用 is_solid()，它把世界下方视为实心。
func get_cell(x: int, y: int) -> int:
	if not shape.in_bounds_y(y):
		return 0
	var c := ensure_chunk(floori(float(x) / WorldShape.CHUNK_SIZE), floori(float(y) / WorldShape.CHUNK_SIZE))
	return c.cells[shape.local_index(x, y)]


func get_fg(x: int, y: int) -> int:
	return Cell.fg(get_cell(x, y))


## 物理碰撞用：该格是否实心。世界下方越界永远实心。
func is_solid(x: int, y: int) -> bool:
	if y < 0:
		return false
	if y >= shape.height_cells:
		return true
	return registry.is_solid(Cell.fg(get_cell(x, y)))


## 写格。y 越界返回 false。
func set_cell(x: int, y: int, value: int) -> bool:
	if not shape.in_bounds_y(y):
		return false
	var c := ensure_chunk(floori(float(x) / WorldShape.CHUNK_SIZE), floori(float(y) / WorldShape.CHUNK_SIZE))
	var wx := shape.wrap_x(x)
	if c.set_local(wx % WorldShape.CHUNK_SIZE, y % WorldShape.CHUNK_SIZE, value):
		cell_changed.emit(wx, y)
		return true
	return false


## 破坏前景方块。任何作用先过位格判定：位格不足时无效，不是打折。
##
## 阶段 1 尚无数值层：同阶（CONTEST）暂按破坏成功处理，阶段 3 接入出力与数值结算后再细分。
func break_cell(x: int, y: int, actor_rank: RankValue) -> BreakOutcome:
	if not shape.in_bounds_y(y):
		return BreakOutcome.OUT_OF_WORLD
	var v := get_cell(x, y)
	var fg := Cell.fg(v)
	if fg == TileRegistry.AIR:
		return BreakOutcome.EMPTY
	var r := RankCheck.resolve(actor_rank, registry.rank_of(fg))
	match r.outcome:
		RankCheck.Outcome.INVALID:
			return BreakOutcome.INVALID
		RankCheck.Outcome.NULLIFIED:
			return BreakOutcome.NULLIFIED
	set_cell(x, y, Cell.pack(TileRegistry.AIR, Cell.wall(v), Cell.flags(v) & ~Cell.FLAG_PLACED))
	return BreakOutcome.BROKEN


## 放置前景方块（只能放在空的格子上），标记为玩家放置。
func place_cell(x: int, y: int, tile: int) -> bool:
	if not shape.in_bounds_y(y) or tile <= TileRegistry.AIR or tile >= registry.size():
		return false
	var v := get_cell(x, y)
	if Cell.fg(v) != TileRegistry.AIR:
		return false
	return set_cell(x, y, Cell.pack(tile, Cell.wall(v), Cell.flags(v) | Cell.FLAG_PLACED))
