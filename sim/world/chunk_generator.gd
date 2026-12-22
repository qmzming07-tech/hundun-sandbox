class_name ChunkGenerator
extends RefCounted
## chunk 生成器接口。生成必须是世界种子与坐标的纯函数：同样的输入永远得到同样的格子，
## 差分存档只存与生成结果不同的格子，依赖的就是这一点。
##
## 子类覆盖 generator_id()、generator_version() 与 fill_rows()。

var world_seed: int = 0
var shape: WorldShape


func _init(p_seed: int = 0, p_shape: WorldShape = null) -> void:
	world_seed = p_seed
	shape = p_shape if p_shape != null else WorldShape.new()


func generator_id() -> String:
	return "base"


## 生成算法改动后加一；写入存档，读档时用于提示未改动区域的地形会变化。
func generator_version() -> int:
	return 0


## 填充 chunk 的 [row_start, row_end) 行（局部行号）。分帧生成时每帧只填几行。
func fill_rows(_chunk: Chunk, _row_start: int, _row_end: int) -> void:
	pass


## 某列的岩层轮廓，自上而下的 [起始 y, 方块序号, …]，每段到下一段（或世界底）为止，第一段之上是天空。
## 只有大层，不含洞穴、矿床、灵石脉与遗迹；给大地图画没有实况的远处用。返回空数组表示没有轮廓可画。
func column_strata(_x: int) -> PackedInt32Array:
	return PackedInt32Array()


## 一次性生成整个 chunk。
func generate(coord: Vector2i) -> Chunk:
	var c := Chunk.new(coord)
	fill_rows(c, 0, WorldShape.CHUNK_SIZE)
	c.generated = true
	return c


## 32 位整数混合（与平台无关的确定性哈希），用于由种子派生子种子与离散随机。
static func mix32(a: int, b: int) -> int:
	var h := (a ^ (b * 0x27d4eb2d)) & 0xFFFFFFFF
	h = ((h ^ (h >> 15)) * 0x2c1b3c6d) & 0xFFFFFFFF
	h = ((h ^ (h >> 12)) * 0x297a2d39) & 0xFFFFFFFF
	h = (h ^ (h >> 15)) & 0xFFFFFFFF
	return h
