class_name WorldShape
extends RefCounted
## 环形世界的几何：尺寸、X 轴环绕取模、格坐标与 chunk 坐标换算。
##
## 坐标约定：x 向右、y 向下，单位为格。逻辑 x 的范围是 [0, width_cells)，
## 任何整数或浮点 x 都可以先 wrap 再使用；y 不环绕，[0, height_cells) 之外视为世界外。
## “可视坐标”指表现层使用的未取模坐标，同一逻辑格在接缝两侧各有一份（幽灵副本）。

const CHUNK_SIZE := 32
const CHUNK_CELLS := CHUNK_SIZE * CHUNK_SIZE

var width_chunks: int
var height_chunks: int
var width_cells: int
var height_cells: int


func _init(p_width_chunks: int = 75, p_height_chunks: int = 28) -> void:
	assert(p_width_chunks >= 3, "环形世界至少要 3 个 chunk 宽，否则接缝两侧会互相重叠")
	assert(p_height_chunks >= 1)
	width_chunks = p_width_chunks
	height_chunks = p_height_chunks
	width_cells = width_chunks * CHUNK_SIZE
	height_cells = height_chunks * CHUNK_SIZE


## 整数格 x 取模到 [0, width_cells)。
func wrap_x(x: int) -> int:
	return posmod(x, width_cells)


## 浮点格 x 取模到 [0, width_cells)。
func wrap_xf(x: float) -> float:
	var w := fposmod(x, float(width_cells))
	# fposmod 在 x 为极小负数时可能返回 width_cells 本身
	return 0.0 if w >= float(width_cells) else w


func wrap_chunk_x(cx: int) -> int:
	return posmod(cx, width_chunks)


func in_bounds_y(y: int) -> bool:
	return y >= 0 and y < height_cells


func chunk_in_bounds_y(cy: int) -> bool:
	return cy >= 0 and cy < height_chunks


## 格坐标所在的逻辑 chunk 坐标（x 已取模；y 不检查范围）。
func chunk_of(x: int, y: int) -> Vector2i:
	return Vector2i(floori(float(wrap_x(x)) / CHUNK_SIZE), floori(float(y) / CHUNK_SIZE))


## 格在其 chunk 内的线性下标（x 已取模；要求 y 在范围内）。
func local_index(x: int, y: int) -> int:
	return posmod(y, CHUNK_SIZE) * CHUNK_SIZE + posmod(wrap_x(x), CHUNK_SIZE)


## 从 a 到 b 的最短有符号 x 距离，结果在 [-width/2, width/2) 内。
func delta_x(a: float, b: float) -> float:
	var w := float(width_cells)
	return fposmod(b - a + w * 0.5, w) - w * 0.5


## 两个 chunk 列之间的最短有符号距离（以 chunk 计）。
func delta_chunk_x(a: int, b: int) -> int:
	return posmod(b - a + width_chunks / 2, width_chunks) - width_chunks / 2


## 逻辑 x 在可视区间 [lo, hi] 内的所有副本位置（未取模坐标）。
## 用于接缝处的幽灵副本：一个实体或 chunk 在接缝两侧都可能需要显示。
func aliases_in_range(x: float, lo: float, hi: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var w := float(width_cells)
	var base := wrap_xf(x)
	var k := floori((lo - base) / w)
	var p := base + k * w
	while p <= hi:
		if p >= lo:
			out.append(p)
		p += w
	return out
