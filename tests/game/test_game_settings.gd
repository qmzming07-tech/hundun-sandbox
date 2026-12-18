extends TestCase
## 玩家设置：震屏强度可调并能存盘；关掉震屏、顿帧、镜头拉远后打击感状态机确实不再产生对应效果。

const PATH := "user://test_settings.cfg"


func before_each() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func test_defaults_are_moderate() -> void:
	var s := GameSettings.new(PATH)
	s.load_file()
	assert_eq(s.shake, 0.75, "默认震屏 75%（阶段 2 试玩嫌 100% 太强，第二批美术试玩认为 50% 不够明显）")
	assert_true(s.hitstop)
	assert_true(s.camera_zoom)


func test_cycle_and_persist() -> void:
	var s := GameSettings.new(PATH)
	var seen: Array[float] = []
	for i in GameSettings.SHAKE_STEPS.size():
		seen.append(s.cycle_shake())
	assert_eq(seen, [1.0, 0.0, 0.25, 0.5, 0.75] as Array[float], "从 75% 起依次切换，到头后回到 0")
	s.cycle_shake()
	s.hitstop = false
	assert_eq(s.save_file(), OK)
	var t := GameSettings.new(PATH)
	t.load_file()
	assert_eq(t.shake, 1.0)
	assert_false(t.hitstop)


func test_shake_off_means_no_offset() -> void:
	var f := CameraFeel.new(3)
	var s := GameSettings.new(PATH)
	s.shake = 0.0
	s.apply(f)
	f.shake(1.0)
	for i in 10:
		f.update(1.0 / 60.0)
		assert_eq(f.offset, Vector2.ZERO)


func test_shake_scale_scales_offset() -> void:
	var a := CameraFeel.new(3)
	var b := CameraFeel.new(3)
	b.shake_scale = 0.5
	a.shake(0.8)
	b.shake(0.8)
	a.update(0.05)
	b.update(0.05)
	assert_true(a.offset.length() > 0.1)
	assert_true(absf(b.offset.length() - a.offset.length() * 0.5) < 0.001)


func test_hitstop_and_zoom_can_be_disabled() -> void:
	var f := CameraFeel.new()
	f.hitstop_enabled = false
	f.zoom_enabled = false
	f.hitstop(0.1)
	assert_false(f.frozen())
	f.punch_zoom(0.7, 0.3)
	for i in 12:
		f.update(1.0 / 60.0, 100.0, true)
	assert_eq(f.zoom_mul, 1.0)


func test_nudge_is_capped() -> void:
	var f := CameraFeel.new()
	for i in 100:
		f.nudge(0.02, 0.22)
	assert_true(absf(f.trauma - 0.22) < 0.0001, "连续逐格化尘不会越挖越晃")
