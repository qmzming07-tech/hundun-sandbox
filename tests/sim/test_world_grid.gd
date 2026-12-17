extends TestCase
## 世界网格：环形读写、按需生成、卸载、位格判定后的破坏。

var grid: WorldGrid
var reg: TileRegistry
var changes: Array = []


func before_each() -> void:
	reg = SimFixture.registry()
	grid = SimFixture.terrain_grid(777)
	changes = []
	grid.cell_changed.connect(func(x: int, y: int) -> void: changes.append(Vector2i(x, y)))


func test_cells_match_generator() -> void:
	var g := grid.generator as TerrainGenerator
	for p: Vector2i in [Vector2i(0, 0), Vector2i(100, 80), Vector2i(255, 150), Vector2i(-1, 70)]:
		assert_eq(grid.get_cell(p.x, p.y), g.cell_at(p.x, p.y))


func test_seam_neighbours_read_same_cell() -> void:
	var w := grid.shape.width_cells
	assert_true(grid.set_cell(-1, 50, Cell.pack(reg.index_of("tile.red_shale"))))
	assert_eq(grid.get_cell(w - 1, 50), Cell.pack(reg.index_of("tile.red_shale")))
	assert_eq(changes, [Vector2i(w - 1, 50)], "信号里的 x 应已取模")
	assert_true(grid.get_chunk(-1, 1).modified)
	assert_true(grid.get_chunk(grid.shape.width_chunks - 1, 1) == grid.get_chunk(-1, 1))


func test_out_of_world_rows() -> void:
	assert_false(grid.is_solid(10, -5), "天空之上是空的")
	assert_true(grid.is_solid(10, grid.shape.height_cells + 3), "世界之下是实心的")
	assert_false(grid.set_cell(10, -1, 5))
	assert_eq(grid.break_cell(10, grid.shape.height_cells, RankValue.new(1, 1)), WorldGrid.BreakOutcome.OUT_OF_WORLD)


func test_break_mundane_tile() -> void:
	var g := grid.generator as TerrainGenerator
	var x := 40
	var y := g.surface_y(x) + 4
	assert_true(grid.registry.rank_of(grid.get_fg(x, y)).is_mundane())
	assert_eq(grid.break_cell(x, y, RankValue.new(1, 1)), WorldGrid.BreakOutcome.BROKEN)
	assert_eq(grid.get_fg(x, y), TileRegistry.AIR)
	assert_ne(Cell.wall(grid.get_cell(x, y)), 0, "破坏前景保留背景墙")
	assert_eq(grid.break_cell(x, y, RankValue.new(1, 1)), WorldGrid.BreakOutcome.EMPTY)


func test_break_respects_rank_lock() -> void:
	var g := grid.generator as TerrainGenerator
	var band := g.seal_band(5)
	var before := grid.get_cell(5, band.x)
	assert_eq(grid.break_cell(5, band.x, RankValue.new(1, 3)), WorldGrid.BreakOutcome.NULLIFIED)
	assert_eq(grid.get_cell(5, band.x), before, "位格不足时方块不受任何影响")
	assert_false(grid.get_chunk(0, floori(band.x / 32.0)).modified)


func test_mundane_actor_cannot_break_vein() -> void:
	var vein := reg.index_of("tile.lingshi_vein.low")
	grid.set_cell(3, 100, Cell.pack(vein))
	assert_eq(grid.break_cell(3, 100, RankValue.new(0, 0)), WorldGrid.BreakOutcome.NULLIFIED)
	assert_eq(grid.break_cell(3, 100, RankValue.new(1, 1)), WorldGrid.BreakOutcome.BROKEN, "同阶暂按可破坏处理")


func test_invalid_rank_is_rejected() -> void:
	grid.set_cell(3, 150, Cell.pack(reg.index_of("tile.dense_basalt")))
	assert_eq(grid.break_cell(3, 150, RankValue.new(1, 0)), WorldGrid.BreakOutcome.INVALID)


func test_place_only_into_empty() -> void:
	var shale := reg.index_of("tile.red_shale")
	assert_true(grid.place_cell(10, 2, shale))
	assert_eq(Cell.flags(grid.get_cell(10, 2)) & Cell.FLAG_PLACED, Cell.FLAG_PLACED)
	assert_false(grid.place_cell(10, 2, shale), "已有方块的格不能放置")
	assert_false(grid.place_cell(11, 2, 0), "不能放置空气")
	assert_false(grid.place_cell(11, 2, 9999))


func test_unload_keeps_modified_chunks() -> void:
	grid.ensure_chunk(2, 2)
	grid.ensure_chunk(3, 2)
	grid.set_cell(2 * 32 + 1, 2 * 32 + 1, 0)
	assert_false(grid.unload_chunk(2, 2), "改动过的 chunk 不卸载")
	assert_true(grid.unload_chunk(3, 2))
	assert_false(grid.is_loaded(3, 2))
	assert_true(grid.is_loaded(2, 2))


func test_unloaded_chunk_regenerates_identically() -> void:
	var c := grid.ensure_chunk(4, 3)
	var copy := c.cells.duplicate()
	grid.unload_chunk(4, 3)
	assert_eq(grid.ensure_chunk(4, 3).cells, copy)
