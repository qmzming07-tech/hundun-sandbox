extends TestCase
## 审查 0035 F1：大图案的增量重画（改格、跨 chunk 编辑、邻 chunk 加载）必须与完整重画一致。
## 平地世界的地面以下整片换成地脉封岩，渲染两个相邻 chunk，在接缝附近随机挖格，逐格比较每个视图与重新绘制的结果。

const GROUND := 40
var reg: TileRegistry
var grid: WorldGrid
var renderer: ChunkRenderer
var sched: FrameBudgetScheduler
var art: TileArt


func before_each() -> void:
	reg = SimFixture.registry()
	var seal := reg.index_of("tile.dimai_seal_rock")
	grid = WorldGrid.new(FlatGenerator.new(SimFixture.small_shape(), GROUND, seal), reg)
	art = TileSetFactory.build(reg)
	sched = FrameBudgetScheduler.new(100000000)
	renderer = ChunkRenderer.new()
	renderer.setup(grid, sched, art)
	art.macro_seed = 725


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(renderer):
		renderer.free()


func _paint(rect_cells: Rect2) -> void:
	renderer.update_view(Rect2(rect_cells.position * 16.0, rect_cells.size * 16.0))
	sched.run_until_idle()


## 每个已画好的视图与“同一 chunk 重新完整绘制”的结果逐格一致。
func _assert_consistent(tag: String) -> void:
	for v: Vector2i in renderer._views:
		var view: ChunkView = renderer._views[v]
		var fresh := ChunkView.new(art)
		fresh.assign(view.visual, view.logical, grid)
		fresh.paint_rows(grid.get_chunk(view.logical.x, view.logical.y), 0, WorldShape.CHUNK_SIZE)
		for ly in WorldShape.CHUNK_SIZE:
			for lx in WorldShape.CHUNK_SIZE:
				var a := [view.fg_source_at(lx, ly), view.fg_atlas_at(lx, ly)]
				var b := [fresh.fg_source_at(lx, ly), fresh.fg_atlas_at(lx, ly)]
				if a != b:
					assert_eq(a, b, "%s：chunk %s 格 (%d,%d) 增量与完整重画不一致" % [tag, str(view.logical), lx, ly])
					fresh.free()
					return
		fresh.free()


func test_edits_near_chunk_border_match_full_redraw() -> void:
	# 两个横向相邻的 chunk（0、1），地面以下是封岩
	_paint(Rect2(8, GROUND + 4, 48, 20))
	assert_true(renderer.view_count() >= 2)
	_assert_consistent("初次绘制")
	var rng := RandomNumberGenerator.new()
	rng.seed = 35
	for k in 25:
		var x := 32 + rng.randi_range(-6, 5)   # 接缝 x = 32 两侧
		var y := GROUND + rng.randi_range(2, 20)
		grid.set_cell(x, y, 0)
		_assert_consistent("挖 (%d,%d)" % [x, y])
