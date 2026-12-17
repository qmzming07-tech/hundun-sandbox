extends TestCase
## 荒星地形生成：确定性、分层、接缝连续。

var reg: TileRegistry
var shape: WorldShape


func before_each() -> void:
	reg = SimFixture.registry()
	shape = SimFixture.small_shape()


func _gen(seed: int) -> TerrainGenerator:
	return TerrainGenerator.new(seed, shape, reg)


func test_all_required_tiles_exist() -> void:
	var g := _gen(1)
	assert_true(g.errors.is_empty(), "\n".join(g.errors))


func test_same_seed_same_chunk() -> void:
	var a := _gen(42).generate(Vector2i(3, 2))
	var b := _gen(42).generate(Vector2i(3, 2))
	assert_eq(a.cells, b.cells)


func test_different_seed_different_terrain() -> void:
	var a := _gen(1)
	var b := _gen(2)
	var differ := 0
	for x in shape.width_cells:
		if a.surface_y(x) != b.surface_y(x):
			differ += 1
	assert_true(differ > shape.width_cells / 4, "不同种子的地表几乎一样：%d 列不同" % differ)


func test_row_slices_equal_whole_chunk() -> void:
	var g := _gen(7)
	var whole := g.generate(Vector2i(5, 1))
	var sliced := Chunk.new(Vector2i(5, 1))
	for r in range(0, 32, 8):
		g.fill_rows(sliced, r, r + 8)
	assert_eq(sliced.cells, whole.cells, "分帧生成与一次生成结果必须一致")


func test_layers_in_order() -> void:
	var g := _gen(99)
	var sand := reg.index_of(TerrainGenerator.TILE_SAND)
	var seal := reg.index_of(TerrainGenerator.TILE_SEAL)
	for x in range(0, shape.width_cells, 7):
		var s := g.surface_y(x)
		assert_true(s > 0 and s < shape.height_cells / 2, "地表高度异常：x=%d y=%d" % [x, s])
		assert_eq(Cell.fg(g.cell_at(x, 0)), TileRegistry.AIR, "顶部应为天空")
		var top := Cell.fg(g.cell_at(x, s))
		var is_ruin := top == reg.index_of(TerrainGenerator.TILE_BRICK)
		assert_true(top == sand or top == reg.index_of(TerrainGenerator.TILE_SHALE) or is_ruin, "x=%d 地表第一格应为风化砂" % x)
		var band := g.seal_band(x)
		assert_true(band.x > s + 20 and band.y > band.x, "地脉封层位置异常 x=%d" % x)
		for y in range(band.x, band.y):
			assert_eq(Cell.fg(g.cell_at(x, y)), seal, "封层必须连续，x=%d y=%d" % [x, y])
		assert_eq(Cell.fg(g.cell_at(x, shape.height_cells - 1)), seal, "底部必须封死")


func test_seal_band_is_a_rank_lock() -> void:
	# 地脉封层是蜕凡的第一道位格锁：蜕凡后期也打不动
	var seal := reg.index_of(TerrainGenerator.TILE_SEAL)
	var r := RankCheck.resolve(RankValue.new(1, 3), reg.rank_of(seal))
	assert_eq(r.outcome, RankCheck.Outcome.NULLIFIED)


func test_seam_is_continuous() -> void:
	# 接缝两侧相邻列的地表高度差，不应比地图内部相邻列的最大高度差更大
	for seed: int in [1, 2, 3, 4, 5]:
		var g := _gen(seed)
		var w := shape.width_cells
		var max_inner := 0
		for x in range(1, w):
			max_inner = maxi(max_inner, absi(g.surface_y(x) - g.surface_y(x - 1)))
		var seam := absi(g.surface_y(0) - g.surface_y(w - 1))
		assert_true(seam <= maxi(max_inner, 1), "种子 %d 接缝高差 %d 超过内部最大 %d" % [seed, seam, max_inner])


func test_cell_at_wraps() -> void:
	var g := _gen(3)
	for y in range(0, shape.height_cells, 13):
		assert_eq(g.cell_at(-1, y), g.cell_at(shape.width_cells - 1, y))
		assert_eq(g.cell_at(shape.width_cells, y), g.cell_at(0, y))


func test_has_caves_and_veins() -> void:
	var g := _gen(2024)
	var vein := reg.index_of(TerrainGenerator.TILE_VEIN)
	var air_underground := 0
	var veins := 0
	for x in range(0, shape.width_cells, 2):
		for y in range(g.surface_y(x) + 12, shape.height_cells - 4):
			var fg := Cell.fg(g.cell_at(x, y))
			if fg == TileRegistry.AIR:
				air_underground += 1
			elif fg == vein:
				veins += 1
	assert_true(air_underground > 200, "地下几乎没有洞穴：%d" % air_underground)
	assert_true(veins > 10, "几乎没有灵石脉：%d" % veins)


func test_full_size_planet_generates_quickly() -> void:
	# 默认荒星尺寸下构建列缓存并生成一个地下 chunk，主要防止性能意外退化
	var big := WorldShape.new()
	var t0 := Time.get_ticks_usec()
	var g := TerrainGenerator.new(5, big, reg)
	var t1 := Time.get_ticks_usec()
	g.generate(Vector2i(10, 12))
	var t2 := Time.get_ticks_usec()
	print("    （构建列缓存 %.1f ms，生成一个地下 chunk %.1f ms）" % [(t1 - t0) / 1000.0, (t2 - t1) / 1000.0])
	assert_true(t1 - t0 < 500_000, "列缓存过慢")
	assert_true(t2 - t1 < 200_000, "单个 chunk 生成过慢")


func test_ruins_have_walk_through_doorways() -> void:
	# 2026-12-17 试玩反馈第 5 条：遗迹外墙不应挡住步行路线
	var brick := reg.index_of(TerrainGenerator.TILE_BRICK)
	var checked := 0
	for seed: int in range(1, 30):
		var g := TerrainGenerator.new(seed, WorldShape.new(), reg)
		for x in g.shape.width_cells:
			if g._ruin_top[x] < 0 or g._ruin_edge[x] == 0:
				continue
			var base: int = g._ruin_base[x]
			for y in range(base - TerrainGenerator.RUIN_DOOR_HEIGHT, base):
				assert_ne(Cell.fg(g.cell_at(x, y)), brick, "种子 %d 遗迹外墙 x=%d y=%d 没有门洞" % [seed, x, y])
			checked += 1
		if checked >= 6:
			break
	assert_true(checked >= 6, "样本里遗迹太少：%d" % checked)
