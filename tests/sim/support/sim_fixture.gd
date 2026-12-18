class_name SimFixture
extends RefCounted
## 测试用的公共构造：真实 world-data 的方块表 + 小尺寸世界。

static var _registry: TileRegistry
static var _data: WorldData


static func registry() -> TileRegistry:
	if _registry == null:
		var data := WorldData.new()
		data.load_from()
		_registry = TileRegistry.from_world_data(data)
	return _registry


## 设定数据 + 游戏草稿数据（敌人、物品、修行参数）。
static func data() -> WorldData:
	if _data == null:
		_data = WorldData.new()
		_data.load_from()
		_data.load_overlay()
	return _data


## 蜕凡初期、开局状态的修行（灵机池），rank 就地更新。
static func cultivation(rank: RankValue = null) -> Cultivation:
	return Cultivation.from_data(data(), "cultivation.tuifan", rank if rank != null else RankValue.new(1, 1))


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
