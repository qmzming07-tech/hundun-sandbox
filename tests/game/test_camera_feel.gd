extends TestCase
## 打击感状态机：顿帧、震屏衰减、出手拉远后回位、高速飞行时镜头拉远。


func _step(f: CameraFeel, seconds: float, speed := 0.0, flying := false) -> void:
	var n := int(seconds * 60.0)
	for i in n:
		f.update(1.0 / 60.0, speed, flying)


func test_hitstop_counts_down_and_does_not_stack() -> void:
	var f := CameraFeel.new()
	f.hitstop(0.08)
	f.hitstop(0.05)
	assert_true(f.frozen())
	_step(f, 0.05)
	assert_true(f.frozen(), "取最长的一次，不被短的覆盖")
	_step(f, 0.05)
	assert_false(f.frozen())


func test_shake_decays_to_zero() -> void:
	var f := CameraFeel.new(3)
	f.shake(0.8)
	_step(f, 0.1)
	assert_true(f.offset.length() > 0.5, "刚出手时在震")
	assert_true(f.offset.length() <= CameraFeel.SHAKE_MAX_PX)
	_step(f, 1.0)
	assert_eq(f.trauma, 0.0)
	assert_eq(f.offset, Vector2.ZERO)
	f.shake(5.0)
	assert_eq(f.trauma, 1.0, "封顶 1")


func test_punch_zoom_goes_out_and_returns() -> void:
	var f := CameraFeel.new()
	f.punch_zoom(0.7, 0.3)
	_step(f, 0.2)
	assert_true(absf(f.zoom_mul - 0.7) < 0.02, "拉远到 0.7，实际 %f" % f.zoom_mul)
	_step(f, 2.0)
	assert_eq(f.zoom_mul, 1.0, "最后回到原缩放")


func test_fast_flight_pulls_camera_back() -> void:
	var f := CameraFeel.new()
	_step(f, 2.0, 100.0, true)
	assert_true(absf(f.zoom_mul - CameraFeel.SPEED_ZOOM) < 0.01, "全速飞行镜头拉远")
	_step(f, 2.0, 100.0, false)
	assert_eq(f.zoom_mul, 1.0, "落地后回来")
	_step(f, 1.0, 20.0, true)
	assert_eq(f.zoom_mul, 1.0, "慢飞不拉远")
