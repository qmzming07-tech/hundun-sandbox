class_name SimFixture
extends RefCounted
## 测试用的公共构造：真实 world-data 的方块表 + 小尺寸世界。

static var _registry: TileRegistry


static func registry() -> TileRegistry:
	if _registry == null:
		var data := WorldData.new()
		data.load_from()
		_registry = TileRegistry.from_world_data(data)
	return _registry


## 小世界：8×6 个 chunk（256×192 格），用真实地形生成器。
static func small_shape() -> WorldShape:
	return WorldShape.new(8, 6)


static func terrain_grid(seed: int = 12345, shape: WorldShape = null) -> WorldGrid:
	var s := shape if shape != null else small_shape()
	return WorldGrid.new(TerrainGenerator.new(seed, s, registry()), registry())


static func make_terrain(seed: int, shape: WorldShape) -> ChunkGenerator:
	return TerrainGenerator.new(seed, shape, registry())


## 平地世界：ground 行以下为致密玄武岩。
static func flat_grid(ground: int = 64, shape: WorldShape = null) -> WorldGrid:
	var s := shape if shape != null else small_shape()
	var reg := registry()
	return WorldGrid.new(FlatGenerator.new(s, ground, reg.index_of("tile.dense_basalt")), reg)
