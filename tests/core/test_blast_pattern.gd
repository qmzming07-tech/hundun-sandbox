extends TestCase
## 范围几何：圆盘覆盖、由近及远的顺序与时刻、边缘起伏可复现。


func test_zero_radius_is_single_cell() -> void:
	var p := BlastPattern.disc(0.0, 40.0)
	assert_eq(p.offsets, [Vector2i.ZERO] as Array[Vector2i])
	assert_eq(p.delays[0], 0.0)


func test_disc_cells_within_radius_and_symmetric() -> void:
	var p := BlastPattern.disc(5.5)
	var seen := {}
	for o in p.offsets:
		assert_true(Vector2(o).length() <= 5.5 + 0.001, str(o))
		seen[o] = true
	assert_eq(seen.size(), p.size(), "不重复")
	for o in p.offsets:
		for m: Vector2i in [Vector2i(-o.x, o.y), Vector2i(o.x, -o.y), Vector2i(o.y, o.x)]:
			assert_true(seen.has(m), "圆盘应对称：%s 缺 %s" % [o, m])
	# 面积接近 πr²
	assert_true(absf(p.size() - PI * 5.5 * 5.5) < 12.0, "格数 %d" % p.size())


func test_order_is_near_to_far_and_delays_follow_speed() -> void:
	var p := BlastPattern.disc(8.0, 40.0)
	assert_eq(p.offsets[0], Vector2i.ZERO, "圆心最先")
	for i in range(1, p.size()):
		assert_true(Vector2(p.offsets[i]).length() >= Vector2(p.offsets[i - 1]).length() - 0.0001)
		assert_true(p.delays[i] >= p.delays[i - 1])
	assert_true(absf(p.duration() - 8.0 / 40.0) < 0.01, "最远一格在 r / 速度 秒后生效")


func test_no_wave_means_all_at_once() -> void:
	var p := BlastPattern.disc(4.0, 0.0)
	for d in p.delays:
		assert_eq(d, 0.0)


func test_jitter_is_deterministic_and_bounded() -> void:
	var a := BlastPattern.disc(10.0, 40.0, 0.15, 7)
	var b := BlastPattern.disc(10.0, 40.0, 0.15, 7)
	var c := BlastPattern.disc(10.0, 40.0, 0.15, 8)
	assert_eq(a.offsets, b.offsets, "同种子结果一致")
	assert_ne(a.offsets, c.offsets, "不同种子边缘不同")
	for o in a.offsets:
		assert_true(Vector2(o).length() <= 10.0 * 1.15 + 0.001)
	# 内圈（不受起伏影响的部分）一定全部覆盖
	var set := {}
	for o in a.offsets:
		set[o] = true
	for o in BlastPattern.disc(10.0 * 0.85 - 0.01).offsets:
		assert_true(set.has(o), "内圈 %s 应被覆盖" % o)


func test_radius_at_is_continuous_around_circle() -> void:
	var r0 := BlastPattern.radius_at(10.0, 0.15, 3, -PI)
	var r1 := BlastPattern.radius_at(10.0, 0.15, 3, PI)
	assert_true(absf(r0 - r1) < 0.0001, "±π 处应连续")
