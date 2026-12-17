extends TestCase
## 环形几何：取模、chunk 换算、最短距离、幽灵副本。

var s: WorldShape


func before_each() -> void:
	s = WorldShape.new(75, 28)


func test_default_planet_size() -> void:
	assert_eq(s.width_cells, 2400)
	assert_eq(s.height_cells, 896)


func test_wrap_x_int() -> void:
	assert_eq(s.wrap_x(0), 0)
	assert_eq(s.wrap_x(-1), 2399)
	assert_eq(s.wrap_x(2400), 0)
	assert_eq(s.wrap_x(2401), 1)
	assert_eq(s.wrap_x(-4800 - 5), 2395)


func test_wrap_x_float_stays_in_range() -> void:
	for x: float in [-0.0000001, -2400.0, 2400.0, 2399.9999999, -1e-12, 1e9]:
		var w := s.wrap_xf(x)
		assert_true(w >= 0.0 and w < 2400.0, "wrap_xf(%f) = %f" % [x, w])
	assert_eq(s.wrap_xf(-0.5), 2399.5)


func test_chunk_of_across_seam() -> void:
	assert_eq(s.chunk_of(-1, 0), Vector2i(74, 0))
	assert_eq(s.chunk_of(2400, 33), Vector2i(0, 1))
	assert_eq(s.chunk_of(31, 31), Vector2i(0, 0))
	assert_eq(s.chunk_of(32, 32), Vector2i(1, 1))
	assert_eq(s.local_index(-1, 0), 31)
	assert_eq(s.local_index(2400 + 33, 34), 2 * 32 + 1)


func test_delta_x_takes_short_way() -> void:
	assert_eq(s.delta_x(2390.0, 10.0), 20.0)
	assert_eq(s.delta_x(10.0, 2390.0), -20.0)
	assert_eq(s.delta_x(100.0, 300.0), 200.0)
	assert_eq(s.delta_chunk_x(74, 0), 1)
	assert_eq(s.delta_chunk_x(0, 74), -1)
	assert_eq(s.delta_chunk_x(3, 5), 2)


func test_aliases_near_seam() -> void:
	# 可视区间跨过接缝：逻辑 x=2395 在左侧以 -5 出现，在右侧以 2395 出现
	assert_eq(Array(s.aliases_in_range(2395.0, -20.0, 20.0)), [-5.0])
	assert_eq(Array(s.aliases_in_range(5.0, 2380.0, 2420.0)), [2405.0])
	assert_eq(Array(s.aliases_in_range(1200.0, 0.0, 2399.0)), [1200.0])
	# 极端缩放：区间比一圈还宽时会出现两份
	assert_eq(Array(s.aliases_in_range(10.0, -2400.0, 100.0)), [-2390.0, 10.0])
