class_name TileArt
extends RefCounted
## 方块的显示资料：前景与背景墙两套 TileSet，以及按四邻选图集格子的规则（art/STYLE.md v1）。
##
## 图集格序号 = 四邻掩码：上方相连 +1、右 +2、下 +4、左 +8；0 孤立，15 四面被包围。
## 前景图集还有 8 张内部变体（序号 16–23），掩码为 15 时与 15 号一起按坐标哈希稳定选取（共 9 选 1）。
## 邻格值 UNKNOWN 表示所在 chunk 尚未加载：先当作相连，等它加载后由 ChunkRenderer 重画这一侧。

const ATLAS_COLS := 4
const MASK_CELLS := 16
const INNER_MASK := 15
const UNKNOWN := -1
const UP := 1
const RIGHT := 2
const DOWN := 4
const LEFT := 8

var fg_set: TileSet
var wall_set: TileSet
## 每种方块（按序号）的图集格数：1 = 单格占位图，16 = 只有掩码格，24 = 掩码 + 内部变体
var fg_cells := PackedInt32Array()
var wall_cells := PackedInt32Array()
## 每种方块的连接组，0 表示只与同种相连
var connect_group := PackedInt32Array()


func _init(tile_count: int = 0) -> void:
	fg_cells.resize(tile_count)
	wall_cells.resize(tile_count)
	connect_group.resize(tile_count)


## 前景方块 a 与邻格（完整格值或 UNKNOWN）是否相连。
func fg_connects(a: int, neighbor: int) -> bool:
	if neighbor == UNKNOWN:
		return true
	var b := Cell.fg(neighbor)
	if b == 0:
		return false
	if a == b:
		return true
	var g := connect_group[a] if a < connect_group.size() else 0
	return g != 0 and b < connect_group.size() and connect_group[b] == g


## 背景墙与邻格是否相连：邻格有墙或有前景方块（墙在前景后面延续）都算相连。
static func wall_connects(neighbor: int) -> bool:
	return neighbor == UNKNOWN or Cell.fg(neighbor) != 0 or Cell.wall(neighbor) != 0


func fg_mask(a: int, up: int, right: int, down: int, left: int) -> int:
	# 热路径：内联 fg_connects，避免每格四次函数调用
	var g := connect_group[a]
	var m := 0
	var b := up & Cell.INDEX_MASK
	if up == UNKNOWN or (b != 0 and (b == a or (g != 0 and connect_group[b] == g))):
		m |= UP
	b = right & Cell.INDEX_MASK
	if right == UNKNOWN or (b != 0 and (b == a or (g != 0 and connect_group[b] == g))):
		m |= RIGHT
	b = down & Cell.INDEX_MASK
	if down == UNKNOWN or (b != 0 and (b == a or (g != 0 and connect_group[b] == g))):
		m |= DOWN
	b = left & Cell.INDEX_MASK
	if left == UNKNOWN or (b != 0 and (b == a or (g != 0 and connect_group[b] == g))):
		m |= LEFT
	return m


static func wall_mask(up: int, right: int, down: int, left: int) -> int:
	return (UP if wall_connects(up) else 0) | (RIGHT if wall_connects(right) else 0) \
		| (DOWN if wall_connects(down) else 0) | (LEFT if wall_connects(left) else 0)


## 前景格在图集中的位置。x、y 为逻辑坐标（已取模），保证接缝两侧的幽灵副本选到同一格。
func fg_atlas(tile: int, mask: int, x: int, y: int) -> Vector2i:
	var n := fg_cells[tile]
	if n < MASK_CELLS:
		return Vector2i.ZERO
	var idx := mask
	if mask == INNER_MASK and n > MASK_CELLS:
		var h := ChunkGenerator.mix32(ChunkGenerator.mix32(x, y), tile)
		idx = INNER_MASK + h % (n - INNER_MASK)
	return index_to_atlas(idx)


func wall_atlas(tile: int, mask: int) -> Vector2i:
	return index_to_atlas(mask) if wall_cells[tile] >= MASK_CELLS else Vector2i.ZERO


static func index_to_atlas(idx: int) -> Vector2i:
	return Vector2i(idx % ATLAS_COLS, idx / ATLAS_COLS)
