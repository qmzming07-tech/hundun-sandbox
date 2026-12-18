class_name FlatGenerator
extends ChunkGenerator
## 测试替身：y >= ground 的格子为 tile 号方块，其余为空气。可用 pillars 在指定列立柱。

var ground: int
var tile: int
## x（逻辑列）-> 柱顶 y
var pillars: Dictionary = {}


func _init(p_shape: WorldShape, p_ground: int, p_tile: int, p_seed: int = 7) -> void:
	super(p_seed, p_shape)
	ground = p_ground
	tile = p_tile


func generator_id() -> String:
	return "test.flat"


func generator_version() -> int:
	return 1


func fill_rows(chunk: Chunk, row_start: int, row_end: int) -> void:
	for ly in range(row_start, row_end):
		for lx in WorldShape.CHUNK_SIZE:
			var x := chunk.coord.x * WorldShape.CHUNK_SIZE + lx
			var y := chunk.coord.y * WorldShape.CHUNK_SIZE + ly
			var top: int = pillars.get(x, ground)
			chunk.cells[ly * WorldShape.CHUNK_SIZE + lx] = Cell.pack(tile, tile) if y >= mini(top, ground) else 0
