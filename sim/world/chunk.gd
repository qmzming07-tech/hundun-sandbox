class_name Chunk
extends RefCounted
## 一个 32×32 格的 chunk：只是数据，不含任何渲染节点。
##
## cells 按行优先排列，下标 = ly * 32 + lx，每格一个 Cell 编码的 int32。

var coord: Vector2i
var cells: PackedInt32Array
## 生成器是否已填满全部行（分帧生成时中途为 false）。
var generated: bool = false
## 生成后是否被改动过：只有改动过的 chunk 进存档，也不会被卸载。
var modified: bool = false
## 每次改动加一，表现层据此判断是否需要重绘。
var revision: int = 0


func _init(p_coord: Vector2i = Vector2i.ZERO) -> void:
	coord = p_coord
	cells = PackedInt32Array()
	cells.resize(WorldShape.CHUNK_CELLS)


func get_local(lx: int, ly: int) -> int:
	return cells[ly * WorldShape.CHUNK_SIZE + lx]


## 写入一格；值不变时返回 false 且不标记改动。
func set_local(lx: int, ly: int, value: int) -> bool:
	var i := ly * WorldShape.CHUNK_SIZE + lx
	if cells[i] == value:
		return false
	cells[i] = value
	modified = true
	revision += 1
	return true
