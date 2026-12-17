extends TestCase
## chunk 流式加载：近处同步、远处分帧、跨接缝的窗口与卸载。

var grid: WorldGrid
var sched: FrameBudgetScheduler
var streamer: ChunkStreamer


func before_each() -> void:
	grid = SimFixture.terrain_grid(55, WorldShape.new(12, 6))
	sched = FrameBudgetScheduler.new(1_000_000)
	streamer = ChunkStreamer.new(grid, sched)
	streamer.radius = Vector2i(2, 1)
	streamer.unload_margin = 1


func test_near_ring_loaded_immediately() -> void:
	streamer.update(Vector2(5 * 32 + 3, 2 * 32 + 3))
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			assert_true(grid.is_loaded(5 + dx, 2 + dy), "(%d,%d) 应已同步生成" % [5 + dx, 2 + dy])
	assert_false(grid.is_loaded(7, 2), "外圈应排队而不是同步生成")
	assert_eq(streamer.pending_count(), 6, "5×3 的窗口减去近处 3×3")


func test_far_ring_generated_by_scheduler_matches_direct() -> void:
	streamer.update(Vector2(5 * 32, 2 * 32))
	sched.run_until_idle()
	assert_eq(streamer.pending_count(), 0)
	assert_true(grid.is_loaded(7, 2))
	var direct := grid.generator.generate(Vector2i(7, 2))
	assert_eq(grid.get_chunk(7, 2).cells, direct.cells, "分帧生成结果与直接生成一致")


func test_window_wraps_across_seam() -> void:
	streamer.update(Vector2(3, 2 * 32))   # 第 0 列 chunk
	sched.run_until_idle()
	assert_true(grid.is_loaded(11, 2), "接缝左侧的 chunk 也在窗口内")
	assert_true(grid.is_loaded(10, 2))
	assert_true(grid.is_loaded(2, 2))
	assert_false(grid.is_loaded(5, 2))


func test_moving_unloads_far_unmodified_chunks() -> void:
	streamer.update(Vector2(3, 2 * 32))
	sched.run_until_idle()
	grid.set_cell(11 * 32 + 1, 2 * 32 + 1, 0)   # 改动接缝左侧的 chunk
	streamer.update(Vector2(6 * 32, 2 * 32))
	sched.run_until_idle()
	assert_false(grid.is_loaded(0, 2), "远离后未改动的 chunk 被卸载")
	assert_true(grid.is_loaded(11, 2), "改动过的 chunk 不卸载")
	assert_true(grid.is_loaded(8, 2))


func test_pending_cancelled_when_out_of_window() -> void:
	streamer.update(Vector2(0, 2 * 32))
	var before := streamer.pending_count()
	assert_true(before > 0)
	streamer.update(Vector2(6 * 32, 2 * 32))
	# 旧窗口中没开始生成的任务全部取消，队列里只剩新窗口的
	for key: Vector2i in streamer._pending.keys():
		assert_true(absi(grid.shape.delta_chunk_x(6, key.x)) <= 3, "残留了窗口外的生成任务 %s" % str(key))
	sched.run_until_idle()
	assert_eq(sched.pending(), 0)
