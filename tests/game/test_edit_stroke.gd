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
	# 一帧之间光标横移 9 格
	var got := s.collect(true, Vector2i(9, 0))
	assert_eq(got.size(), 10, "起点到终点的 10 格都要处理")
	assert_eq(got[9], Vector2i(9, 0))


func test_hold_without_event_starts_at_cursor() -> void:
	var s := EditStroke.new()
	assert_eq(s.collect(true, Vector2i(3, 3)), [Vector2i(3, 3)])
	assert_eq(s.collect(true, Vector2i(5, 3)), [Vector2i(3, 3), Vector2i(4, 3), Vector2i(5, 3)])


func test_line_is_8_connected_and_symmetric() -> void:
	for b: Vector2i in [Vector2i(7, 3), Vector2i(-4, 9), Vector2i(0, -6), Vector2i(-5, -5)]:
		var line := EditStroke.cells_between(Vector2i.ZERO, b)
		assert_eq(line[0], Vector2i.ZERO)
		assert_eq(line[line.size() - 1], b)
		assert_eq(line.size(), maxi(absi(b.x), absi(b.y)) + 1)
		for i in range(1, line.size()):
			var d := line[i] - line[i - 1]
			assert_true(absi(d.x) <= 1 and absi(d.y) <= 1, "相邻两格必须相接")
