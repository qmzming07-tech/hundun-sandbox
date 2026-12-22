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
## 岩层过渡与内角的叠加贴片（TileSetFactory 建好后写入）
var blend: TileBlend

## ---- 大图案（第三批 H 组，@macro3 / @macro2） ----
## 只铺在完整内部区：一个 n×n 块里每格都是同种方块、且每格的四邻都相连（掩码 15），否则退回普通内部块。
## 世界按 n×n 的固定格网分块（逻辑坐标，从 0 起），每块按“世界种子 + 方块 + 块坐标”的哈希决定铺不铺、铺哪一幅：
## 同一世界永远一样（稳定），换种子换布局；先判 3×3，再在没被 3×3 占的地方判 2×2，余处用原 9 张内部变体。
## 邻格读不到（chunk 未加载）时当作不完整，加载后由 ChunkRenderer 重画附近几格。
const MACRO_LEVELS := [3, 2]
## 每块铺大图案的概率（百分比）
const MACRO_CHANCE := {3: 30, 2: 35}
## 一格变化最多影响多远的大图案：3×3 块边长 3 + 外圈 1，再加上 3×3 有无对相邻 2×2 的排斥（2×2 多伸出 1 格），
## 共 4 格（审查 0035 F1：原来按 3 算，挖空后 4 格外的 2×2 没有重画，留下残片）
const MACRO_REACH := 4
## tile -> {n: [源 id, 幅数]}
var macro_src: Dictionary = {}
## 世界种子（ChunkRenderer 绑定网格时写入）
var macro_seed := 0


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


func has_macro(tile: int) -> bool:
	return macro_src.has(tile)


## 内部格 (x, y)（逻辑坐标，已取模）该画的大图案：返回 [源 id, 图集格]；不在大图案里返回空数组。
## read(x, y) 返回该格完整格值，读不到返回 UNKNOWN。memo 用于同一次绘制里复用块的判定结果。
func macro_cell(tile: int, x: int, y: int, width: int, read: Callable, memo: Dictionary = {}) -> Array:
	var spec: Dictionary = macro_src.get(tile, {})
	if spec.is_empty():
		return []
	for n: int in MACRO_LEVELS:
		if not spec.has(n):
			continue
		var bx := floori(float(x) / n)
		var by := floori(float(y) / n)
		var v := _macro_block(tile, n, bx, by, width, read, memo)
		if v < 0:
			continue
		if n == 2 and _covered_by_3(tile, x, y, width, read, memo):
			continue
		var src: Array = spec[n]
		return [int(src[0]), Vector2i(v * n + (x - bx * n), y - by * n)]
	return []


## 2×2 块里只要有一格已被 3×3 占用，这一格就不画 2×2（3×3 优先）。
func _covered_by_3(tile: int, x: int, y: int, width: int, read: Callable, memo: Dictionary) -> bool:
	var spec: Dictionary = macro_src.get(tile, {})
	if not spec.has(3):
		return false
	var bx := floori(float(x) / 2)
	var by := floori(float(y) / 2)
	for dy in 2:
		for dx in 2:
			var cx := bx * 2 + dx
			var cy := by * 2 + dy
			if _macro_block(tile, 3, floori(float(cx) / 3), floori(float(cy) / 3), width, read, memo) >= 0:
				return true
	return false


## 块 (bx, by)（边长 n）铺第几幅大图案；不铺返回 -1。
func _macro_block(tile: int, n: int, bx: int, by: int, width: int, read: Callable, memo: Dictionary) -> int:
	var key := Vector4i(tile, n, bx, by)
	if memo.has(key):
		return memo[key]
	var out := -1
	var src: Array = macro_src[tile][n]
	var h := ChunkGenerator.mix32(ChunkGenerator.mix32(ChunkGenerator.mix32(bx, by), tile * 131 + n), macro_seed)
	if h % 100 < int(MACRO_CHANCE[n]) and (bx + 1) * n <= width and by >= 0 and _block_complete(tile, n, bx * n, by * n, read):
		out = (h >> 8) % int(src[1])
	memo[key] = out
	return out


## 块内每格都是 tile，块外一圈（不含角）都与 tile 相连：块内每格的掩码都是 15。
func _block_complete(tile: int, n: int, x0: int, y0: int, read: Callable) -> bool:
	for dy in n:
		for dx in n:
			var v: int = read.call(x0 + dx, y0 + dy)
			if v == UNKNOWN or (v & Cell.INDEX_MASK) != tile:
				return false
	for i in n:
		for q: Vector2i in [Vector2i(x0 + i, y0 - 1), Vector2i(x0 + i, y0 + n), Vector2i(x0 - 1, y0 + i), Vector2i(x0 + n, y0 + i)]:
			var v: int = read.call(q.x, q.y)
			if v == UNKNOWN or not fg_connects(tile, v):
				return false
	return true


static func index_to_atlas(idx: int) -> Vector2i:
	return Vector2i(idx % ATLAS_COLS, idx / ATLAS_COLS)
