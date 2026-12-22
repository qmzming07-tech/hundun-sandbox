extends TestCase
## 岩层过渡贴片与内角（TileBlend）：规则、图集内容，以及改格、跨 chunk、邻 chunk 加载后的重画与完整重画一致。

const GROUND := 40
var reg: TileRegistry
var art: TileArt
var b: TileBlend
var sand: int
var shale: int
var basalt: int
var vein: int
var seal: int
var renderer: ChunkRenderer
var sched: FrameBudgetScheduler
var grid: WorldGrid


func before_each() -> void:
	reg = SimFixture.registry()
	art = TileSetFactory.build(reg)
	b = art.blend
	sand = reg.index_of("tile.weathered_sand")
	shale = reg.index_of("tile.red_shale")
	basalt = reg.index_of("tile.dense_basalt")
	vein = reg.index_of("tile.lingshi_vein.low")
	seal = reg.index_of("tile.dimai_seal_rock")


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(renderer):
		renderer.free()


## 3×3 邻域（行优先，中间是被画的格）
func _select(n: Array, x: int = 5, y: int = 5) -> void:
	b.select(n[4], n[1], n[5], n[7], n[3], n[0], n[2], n[8], n[6], x, y)


func _pixel(ts: TileSet, src: int, at: Vector2i, px: Vector2i) -> Color:
	var s := ts.get_source(src) as TileSetAtlasSource
	assert_true(s.has_tile(at), "图集里有这一格 %s" % str(at))
	return s.texture.get_image().get_pixelv(at * 16 + px)


func test_blend_only_on_lower_layer() -> void:
	_select([sand, sand, sand, shale, shale, shale, shale, shale, shale])
	assert_eq(b.blend_src, sand, "砂土伸进页岩格")
	assert_true(_pixel(b.blend_set, b.blend_src, b.blend_at, Vector2i(8, 0)).a > 0.0, "从上沿进入")
	assert_eq(_pixel(b.blend_set, b.blend_src, b.blend_at, Vector2i(8, 15)).a, 0.0, "不到下沿")
	assert_eq(b.corner_src, -1)
	_select([sand, sand, sand, sand, sand, sand, shale, shale, shale])
	assert_eq(b.blend_src, -1, "砂土格自己不画过渡")
	_select([shale, shale, shale, shale, basalt, basalt, basalt, basalt, basalt])
	assert_eq(b.blend_src, shale, "页岩伸进玄岩格")
	_select([shale, shale, shale, vein, vein, vein, vein, vein, vein])
	assert_eq(b.blend_src, -1, "矿脉不被盖住")
	_select([seal, seal, seal, shale, shale, shale, shale, shale, shale])
	assert_eq(b.blend_src, -1, "封岩保持明确边界")


func test_each_side_enters_from_that_side() -> void:
	var edge := [Rect2i(0, 0, 16, 1), Rect2i(15, 0, 1, 16), Rect2i(0, 15, 16, 1), Rect2i(0, 0, 1, 16)]
	var at := [1, 5, 7, 3]
	for s in 4:
		var n := [shale, shale, shale, shale, shale, shale, shale, shale, shale]
		n[at[s]] = sand
		for x in 12:
			_select(n, x, 3)
			var atlas := (b.blend_set.get_source(b.blend_src) as TileSetAtlasSource).texture.get_image()
			var cell := atlas.get_region(Rect2i(b.blend_at * 16, Vector2i(16, 16)))
			assert_true(cell.get_region(edge[s]).detect_alpha() == Image.ALPHA_NONE, "侧 %d 贴着砂土的一边铺满" % s)
			assert_true(cell.get_region(edge[(s + 2) % 4]).is_invisible(), "侧 %d 的对边不碰" % s)


func test_open_side_keeps_own_edge() -> void:
	# 上面是砂土、右边是空气：贴片让出右侧 2 像素
	_select([sand, sand, 0, shale, shale, 0, shale, shale, 0])
	assert_eq(_pixel(b.blend_set, b.blend_src, b.blend_at, Vector2i(15, 1)).a, 0.0)
	assert_true(_pixel(b.blend_set, b.blend_src, b.blend_at, Vector2i(12, 1)).a > 0.0)


func test_corners() -> void:
	# 左上斜角是空气：画自身内角
	_select([0, shale, shale, shale, shale, shale, shale, shale, shale])
	assert_eq(b.blend_src, -1)
	assert_true(b.corner_src >= 0)
	assert_true(_pixel(b.corner_set, b.corner_src, b.corner_at, Vector2i(0, 0)).a > 0.0)
	assert_eq(_pixel(b.corner_set, b.corner_src, b.corner_at, Vector2i(15, 15)).a, 0.0)
	# 左上斜角是砂土、两边是页岩：补上两段过渡之间的转角，与贴片端头同深
	_select([sand, shale, shale, shale, shale, shale, shale, shale, shale])
	assert_true(_pixel(b.corner_set, b.corner_src, b.corner_at, Vector2i(0, 0)).a > 0.0)
	# 正交邻格空着时不是内角
	_select([0, 0, shale, shale, shale, shale, shale, shale, shale])
	assert_eq(b.corner_src, -1)
	# 四周同种或未加载：什么都不叠
	var u := TileArt.UNKNOWN
	_select([u, u, u, shale, shale, shale, shale, shale, shale])
	assert_eq([b.blend_src, b.corner_src], [-1, -1])


## 任意邻域算出的格子在图集里都存在（否则 TileMapLayer 会画不出来）
func test_every_combination_has_a_tile() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var pool := [0, sand, shale, basalt, vein, seal, TileArt.UNKNOWN]
	for k in 6000:
		var n := []
		for i in 9:
			n.append(pool[rng.randi_range(0, 6)])
		n[4] = pool[rng.randi_range(1, 4)]
		_select(n, k, k / 7)
		if b.blend_src >= 0 and not (b.blend_set.get_source(b.blend_src) as TileSetAtlasSource).has_tile(b.blend_at):
			assert_true(false, "缺过渡格：%s" % str(n))
			return
		if b.corner_src >= 0 and not (b.corner_set.get_source(b.corner_src) as TileSetAtlasSource).has_tile(b.corner_at):
			assert_true(false, "缺内角格：%s" % str(n))
			return
	assert_true(true)


# ---- 重画 ----

func _setup_world() -> void:
	grid = WorldGrid.new(FlatGenerator.new(SimFixture.small_shape(), GROUND, shale), reg)
	sched = FrameBudgetScheduler.new(100000000)
	renderer = ChunkRenderer.new()
	renderer.setup(grid, sched, art)


func _paint(cells: Rect2) -> void:
	renderer.update_view(Rect2(cells.position * 16.0, cells.size * 16.0))
	sched.run_until_idle()


func _assert_consistent(tag: String) -> void:
	for v: Vector2i in renderer._views:
		var view: ChunkView = renderer._views[v]
		var fresh := ChunkView.new(art)
		fresh.assign(view.visual, view.logical, grid)
		fresh.paint_rows(grid.get_chunk(view.logical.x, view.logical.y), 0, WorldShape.CHUNK_SIZE)
		for ly in WorldShape.CHUNK_SIZE:
			for lx in WorldShape.CHUNK_SIZE:
				if view.overlay_at(lx, ly) != fresh.overlay_at(lx, ly):
					assert_eq(view.overlay_at(lx, ly), fresh.overlay_at(lx, ly),
						"%s：chunk %s 格 (%d,%d) 与完整重画不一致" % [tag, str(view.logical), lx, ly])
					fresh.free()
					return
		fresh.free()


func test_edits_across_chunk_border_and_seam_match_full_redraw() -> void:
	_setup_world()
	var width := grid.shape.width_cells
	var rng := RandomNumberGenerator.new()
	rng.seed = 51
	var pool := [0, 0, sand, basalt, shale, vein]
	# chunk 边界 x = 32、y = 64 的交点附近，以及绕星接缝 x = 0 附近
	for center: int in [32, 0]:
		_paint(Rect2(center - 8, GROUND + 14, 16, 16))
		for k in 60:
			var x := posmod(center + rng.randi_range(-3, 2), width)
			grid.set_cell(x, 64 + rng.randi_range(-3, 2), pool[rng.randi_range(0, 5)])
			if k % 6 == 5:
				_assert_consistent("中心 %d 第 %d 次" % [center, k])


func test_diagonal_chunk_loading_later_refreshes_corner() -> void:
	# chunk (1,2) 先画好，斜邻 (0,1) 后加载且贴角的一格是空的（读档带来的改动）：左上角要补画内角。
	# 有没有大图案走不同的重画深度，两种都查。
	for with_macro: bool in [true, false]:
		if not with_macro:
			art.macro_src.clear()
		_setup_world()
		var at := Vector2i(1, 2)
		var view := ChunkView.new(art)
		renderer.add_child(view)
		view.assign(at, at, grid)
		renderer._views[at] = view
		renderer._by_logical[at] = [view]
		view.paint_rows(grid.ensure_chunk(1, 2), 0, WorldShape.CHUNK_SIZE)
		assert_eq(view.overlay_at(0, 0)[2], -1, "未加载时当作相连")
		var late := grid.generator.generate(Vector2i(0, 1))
		late.cells[31 * WorldShape.CHUNK_SIZE + 31] = 0
		grid.add_chunk(late)
		assert_true(view.overlay_at(0, 0)[2] >= 0, "加载后画内角（大图案 %s）" % with_macro)
		renderer.free()
