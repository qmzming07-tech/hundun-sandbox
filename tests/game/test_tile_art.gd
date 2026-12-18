extends TestCase
## 方块按四邻选图集格子（art/STYLE.md v1）：掩码规则、内部变体、背景墙借用，以及邻接 chunk 加载后的重画。

var reg: TileRegistry
var art: TileArt
var basalt := 0
var sand := 0
var brick := 0


func before_each() -> void:
	reg = SimFixture.registry()
	art = TileSetFactory.build(reg)
	basalt = reg.index_of("tile.dense_basalt")
	sand = reg.index_of("tile.weathered_sand")
	brick = reg.index_of("tile.ruin_brick")


func test_formal_atlases_loaded() -> void:
	for id: String in ["tile.weathered_sand", "tile.red_shale", "tile.dense_basalt", "tile.lingshi_vein.low",
			"tile.dimai_seal_rock", "tile.ruin_brick"]:
		assert_eq(art.fg_cells[reg.index_of(id)], 24, id + " 应载入 64×96 正式图集")
	assert_eq(art.wall_cells[basalt], 16, "玄岩应有正式墙图集")
	assert_eq(art.wall_cells[reg.index_of("tile.dimai_seal_rock")], 16, "封岩没有墙图，应借用玄岩墙")


func test_mask_bits() -> void:
	var b := Cell.pack(basalt)
	assert_eq(art.fg_mask(basalt, 0, 0, 0, 0), 0)
	assert_eq(art.fg_mask(basalt, b, 0, 0, 0), TileArt.UP)
	assert_eq(art.fg_mask(basalt, 0, b, b, b), TileArt.RIGHT | TileArt.DOWN | TileArt.LEFT)
	assert_eq(art.fg_mask(basalt, TileArt.UNKNOWN, TileArt.UNKNOWN, TileArt.UNKNOWN, TileArt.UNKNOWN), 15,
		"未加载的邻格先当作相连")


func test_connect_groups() -> void:
	assert_true(art.fg_connects(sand, Cell.pack(basalt)), "砂土与玄岩同属地层组，相接处不画边")
	assert_false(art.fg_connects(brick, Cell.pack(basalt)), "古砖只与古砖相连")
	assert_false(art.fg_connects(basalt, Cell.pack(brick)))


func test_wall_mask() -> void:
	var wall_only := Cell.pack(0, basalt)
	assert_eq(TileArt.wall_mask(0, wall_only, Cell.pack(basalt), 0), TileArt.RIGHT | TileArt.DOWN)


func test_atlas_index_layout() -> void:
	assert_eq(TileArt.index_to_atlas(0), Vector2i(0, 0))
	assert_eq(TileArt.index_to_atlas(5), Vector2i(1, 1))
	assert_eq(TileArt.index_to_atlas(14), Vector2i(2, 3))
	assert_eq(TileArt.index_to_atlas(23), Vector2i(3, 5))
	assert_eq(art.fg_atlas(basalt, 6, 10, 10), Vector2i(2, 1), "非内部格直接按掩码取格")


func test_inner_variants_stable_and_varied() -> void:
	var seen := {}
	for x in 64:
		var a := art.fg_atlas(basalt, 15, x, 300)
		var idx := a.y * 4 + a.x
		assert_true(idx >= 15 and idx <= 23, "内部格应在 15–23：%d" % idx)
		assert_eq(art.fg_atlas(basalt, 15, x, 300), a, "同一格每次选到同一张")
		seen[idx] = true
	assert_true(seen.size() >= 6, "64 格里应用到多种内部变体，实际 %d 种" % seen.size())


func test_view_masks_and_neighbor_chunk_load() -> void:
	var shape := SimFixture.small_shape()
	var gen := FlatGenerator.new(shape, 64, basalt)
	gen.pillars[32] = 60   # 第 32 列（chunk 1 的第 0 列）从 y=60 起立柱，左侧 31 列是空气
	var grid := WorldGrid.new(gen, reg)
	var renderer := ChunkRenderer.new()
	renderer.margin = 0
	var sched := FrameBudgetScheduler.new(100000)
	renderer.setup(grid, sched, art)
	# 镜头只看 chunk (1,1) 内部，左侧 chunk (0,1) 不加载
	renderer.update_view(Rect2(Vector2(36, 40) * 16, Vector2(20, 16) * 16))
	sched.run_until_idle()
	assert_false(grid.is_loaded(0, 1), "前提：左侧 chunk 尚未加载")
	var view: ChunkView = renderer._views[Vector2i(1, 1)]
	# (32, 62)：上下是柱子，右侧空气，左侧未加载 → 先当作相连
	assert_eq(view.fg_atlas_at(0, 30), TileArt.index_to_atlas(TileArt.UP | TileArt.DOWN | TileArt.LEFT))
	grid.ensure_chunk(0, 1)
	assert_eq(view.fg_atlas_at(0, 30), TileArt.index_to_atlas(TileArt.UP | TileArt.DOWN),
		"左侧 chunk 加载后应按真实内容重画")
	# 挖掉柱子下一格（63）：上面那格失去“下”
	grid.set_cell(32, 63, 0)
	assert_eq(view.fg_atlas_at(0, 30), TileArt.index_to_atlas(TileArt.UP), "邻格变化后应重画")
	renderer.free()
