class_name ChunkView
extends Node2D
## 一个 chunk 的渲染节点：背景墙与前景两个 TileMapLayer。由 ChunkRenderer 池化复用。
##
## visual 是可视（未取模）chunk 坐标，logical 是它显示的逻辑 chunk。
## 接缝附近同一个逻辑 chunk 会同时有两个 ChunkView（幽灵副本）。

const WALL_TINT := Color(0.42, 0.40, 0.44)

var visual := Vector2i.ZERO
var logical := Vector2i.ZERO
## 已绘制到第几行（32 表示绘制完毕）
var painted_rows := 0

var _wall: TileMapLayer
var _fg: TileMapLayer


func _init(tile_set: TileSet) -> void:
	_wall = _make_layer(tile_set)
	_wall.modulate = WALL_TINT
	_fg = _make_layer(tile_set)
	add_child(_wall)
	add_child(_fg)


func _make_layer(tile_set: TileSet) -> TileMapLayer:
	var l := TileMapLayer.new()
	l.tile_set = tile_set
	l.collision_enabled = false
	l.navigation_enabled = false
	l.occlusion_enabled = false
	return l


func assign(p_visual: Vector2i, p_logical: Vector2i) -> void:
	visual = p_visual
	logical = p_logical
	position = Vector2(p_visual * WorldShape.CHUNK_SIZE * TileSetFactory.TILE_PX)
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
	return painted_rows >= WorldShape.CHUNK_SIZE


## 绘制 [row_start, row_end) 行。
func paint_rows(chunk: Chunk, row_start: int, row_end: int) -> void:
	for ly in range(row_start, row_end):
		for lx in WorldShape.CHUNK_SIZE:
			_apply(lx, ly, chunk.cells[ly * WorldShape.CHUNK_SIZE + lx])
	painted_rows = maxi(painted_rows, row_end)


## 单格更新（破坏、放置时）。
func set_local(lx: int, ly: int, value: int) -> void:
	_apply(lx, ly, value)


func _apply(lx: int, ly: int, v: int) -> void:
	var p := Vector2i(lx, ly)
	var fg := Cell.fg(v)
	var wall := Cell.wall(v)
	if fg != 0:
		_fg.set_cell(p, fg, Vector2i.ZERO)
	else:
		_fg.erase_cell(p)
	# 前景挡住的背景墙不画，省一半绘制
	if wall != 0 and fg == 0:
		_wall.set_cell(p, wall, Vector2i.ZERO)
	else:
		_wall.erase_cell(p)
