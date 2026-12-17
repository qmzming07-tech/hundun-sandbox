class_name ChunkStreamer
extends RefCounted
## chunk 流式加载：按焦点（玩家）位置维持一个活跃窗口。
##
## - 焦点周围 1 个 chunk 内立即同步生成（物理马上要用）。
## - 窗口内其余 chunk 交给帧预算调度器分帧生成，越近越先。
## - 窗口外再留 unload_margin 个 chunk 的缓冲，超出后卸载；改动过的 chunk 永不卸载。
## 窗口的 x 方向按环形距离计算，接缝两侧一视同仁。

const TASK_PREFIX := "gen:"
## 生成任务的基础优先级：低于绘制任务（绘制用 0 起的距离），让屏幕上的东西先画出来。
const PRIORITY_BASE := 100
const ROWS_PER_STEP := 8

var grid: WorldGrid
var scheduler: FrameBudgetScheduler
## 窗口半径（以 chunk 计）：x 为左右，y 为上下。
var radius := Vector2i(3, 2)
var unload_margin := 2

var _pending: Dictionary = {}   # Vector2i -> Chunk（生成中）
var _focus_chunk := Vector2i(-99999, -99999)


func _init(p_grid: WorldGrid, p_scheduler: FrameBudgetScheduler) -> void:
	grid = p_grid
	scheduler = p_scheduler


## 焦点所在的 chunk 变化时重算窗口；同一 chunk 内移动只做廉价检查。force 用于读档、换世界后。
func update(focus_cell: Vector2, force: bool = false) -> void:
	var shape := grid.shape
	var fc := shape.chunk_of(floori(focus_cell.x), clampi(floori(focus_cell.y), 0, shape.height_cells - 1))
	if fc == _focus_chunk and not force:
		return
	_focus_chunk = fc

	# 1. 近处立即生成
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var cy := fc.y + dy
			if shape.chunk_in_bounds_y(cy):
				_cancel_pending(Vector2i(shape.wrap_chunk_x(fc.x + dx), cy))
				grid.ensure_chunk(fc.x + dx, cy)

	# 2. 窗口内排队生成
	for dy in range(-radius.y, radius.y + 1):
		for dx in range(-radius.x, radius.x + 1):
			var cy := fc.y + dy
			if not shape.chunk_in_bounds_y(cy):
				continue
			var key := Vector2i(shape.wrap_chunk_x(fc.x + dx), cy)
			if grid.is_loaded(key.x, key.y):
				continue
			var prio := PRIORITY_BASE + absi(dx) + absi(dy)
			if _pending.has(key):
				scheduler.reprioritize(_task_key(key), prio)
			else:
				_enqueue(key, prio)

	# 3. 卸载窗口外的 chunk、取消窗口外的生成任务
	var keep := radius + Vector2i(unload_margin, unload_margin)
	for key: Vector2i in grid.loaded_coords():
		if not _in_window(key, fc, keep):
			grid.unload_chunk(key.x, key.y)
	for key: Vector2i in _pending.keys():
		if not _in_window(key, fc, keep):
			_cancel_pending(key)


func pending_count() -> int:
	return _pending.size()


## 换世界或读档后调用：丢弃所有进行中的生成任务。
func reset() -> void:
	for key: Vector2i in _pending.keys():
		_cancel_pending(key)
	_focus_chunk = Vector2i(-99999, -99999)


func _in_window(key: Vector2i, fc: Vector2i, r: Vector2i) -> bool:
	return absi(grid.shape.delta_chunk_x(fc.x, key.x)) <= r.x and absi(key.y - fc.y) <= r.y


func _task_key(key: Vector2i) -> String:
	return "%s%d,%d" % [TASK_PREFIX, key.x, key.y]


func _enqueue(key: Vector2i, prio: int) -> void:
	var c := Chunk.new(key)
	_pending[key] = c
	var state := {"row": 0}
	scheduler.add(func() -> bool:
		if grid.is_loaded(key.x, key.y):   # 已被同步生成抢先
			_pending.erase(key)
			return true
		var r0: int = state["row"]
		var r1 := mini(r0 + ROWS_PER_STEP, WorldShape.CHUNK_SIZE)
		grid.generator.fill_rows(c, r0, r1)
		state["row"] = r1
		if r1 < WorldShape.CHUNK_SIZE:
			return false
		_pending.erase(key)
		grid.add_chunk(c)
		return true, prio, _task_key(key))


func _cancel_pending(key: Vector2i) -> void:
	if _pending.erase(key):
		scheduler.cancel(_task_key(key))
