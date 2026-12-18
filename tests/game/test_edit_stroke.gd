extends TestCase
## 挖掘 / 放置笔画：快速单击不丢、快速拖动不漏格（2026-12-17 试玩反馈第 2、3 条）。


func test_click_released_in_same_frame_is_kept() -> void:
	var s := EditStroke.new()
	s.press_at(Vector2i(5, 7))
	# 本帧处理时按键已经松开
	assert_eq(s.collect(false, Vector2i(5, 7)), [Vector2i(5, 7)])
	assert_eq(s.collect(false, Vector2i(5, 7)), [], "松开后不再产生格子")


func test_fast_drag_fills_every_cell() -> void:
	var s := EditStroke.new()
	s.press_at(Vector2i(0, 0))
	assert_eq(s.collect(true, Vector2i(0, 0)), [Vector2i(0, 0)])
	# 一帧之间光标横移 9 格：起点上一帧已处理，这一帧补上其余 9 格，两帧合计 10 格一格不漏
	var got := s.collect(true, Vector2i(9, 0))
	assert_eq(got.size(), 9, "起点之外的 9 格都要处理")
	assert_eq(got[0], Vector2i(1, 0))
	assert_eq(got[8], Vector2i(9, 0))


func test_hold_without_event_starts_at_cursor() -> void:
	var s := EditStroke.new()
	assert_eq(s.collect(true, Vector2i(3, 3)), [Vector2i(3, 3)])
	assert_eq(s.collect(true, Vector2i(5, 3)), [Vector2i(4, 3), Vector2i(5, 3)], "上一帧的终点不再交出")


func test_line_is_8_connected_and_symmetric() -> void:
	for b: Vector2i in [Vector2i(7, 3), Vector2i(-4, 9), Vector2i(0, -6), Vector2i(-5, -5)]:
		var line := EditStroke.cells_between(Vector2i.ZERO, b)
		assert_eq(line[0], Vector2i.ZERO)
		assert_eq(line[line.size() - 1], b)
		assert_eq(line.size(), maxi(absi(b.x), absi(b.y)) + 1)
		for i in range(1, line.size()):
			var d := line[i] - line[i - 1]
			assert_true(absi(d.x) <= 1 and absi(d.y) <= 1, "相邻两格必须相接")


func test_hold_on_one_cell_yields_it_once() -> void:
	# 阶段 3 试玩反馈 bug 1：按住不动不能每帧都算一次新的出手
	var s := EditStroke.new()
	s.press_at(Vector2i(4, 4))
	var total := 0
	for i in 60:
		total += s.collect(true, Vector2i(4, 4)).size()
	assert_eq(total, 1)


func test_drag_over_n_cells_yields_n_and_back_does_not_repeat() -> void:
	var s := EditStroke.new()
	s.press_at(Vector2i(0, 0))
	var total := s.collect(true, Vector2i(0, 0)).size()
	for x in range(1, 6):
		total += s.collect(true, Vector2i(x, 0)).size()
		total += s.collect(true, Vector2i(x, 0)).size()  # 停一帧
	assert_eq(total, 6, "拖过 6 格出手 6 次")
	assert_eq(s.collect(true, Vector2i(0, 0)).size(), 0, "同一笔画拖回去不重复")


func test_release_and_press_again_starts_new_stroke() -> void:
	var s := EditStroke.new()
	s.press_at(Vector2i(2, 2))
	assert_eq(s.collect(true, Vector2i(2, 2)).size(), 1)
	assert_eq(s.collect(false, Vector2i(2, 2)).size(), 0)
	s.press_at(Vector2i(2, 2))
	assert_eq(s.collect(true, Vector2i(2, 2)), [Vector2i(2, 2)], "再点一下就是新的一次出手")
	# 同一帧内按下又松开、紧接着又按下
	s.press_at(Vector2i(2, 2))
	assert_eq(s.collect(false, Vector2i(2, 2)), [Vector2i(2, 2)])
