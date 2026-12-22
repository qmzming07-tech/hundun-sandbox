extends TestCase
## 视差背景与缩放（2026-12-22 试玩反馈第 4 条）：出手、高速飞行的临时拉远不得移动或缩小背景；
## 滚轮换档时背景以屏幕中心为基准放大，不横移。离坐标 0 越远，旧写法错得越厉害，所以近处和很远处都测。

const MainScript := preload("res://game/main.gd")
const MainScene := preload("res://game/main.tscn")
const VIEW := Vector2(1920, 1080)
## 镜头 x（格）：0 附近、试玩存档处、绕行多圈后的累计值、反方向
const CAM_CELLS: Array[float] = [0.0, 3.0, 708.0, 9008.0, 120000.0, -9008.0]
const FX: Array[float] = [0.0, Backdrop.STARS_FX, Backdrop.NEB_FX, 0.10, 0.25, 0.45, Backdrop.CAVE_FX]

var main: Node


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(main):
		main.free()


func _backdrop(cells: float, zoom_mul: float, level: float) -> Backdrop:
	var b := Backdrop.new()
	b.horizon_y = 4000.0
	var base: float = level * MainScript.WORLD_PX_SCALE
	b.set_view(Vector2(cells * 16.0, 3200.0), base * zoom_mul, VIEW, base)
	return b


## 所有天空层的横向相位、竖直位置、放大倍数与日月位置。
func _sky_state(b: Backdrop) -> Array:
	var out: Array = [b.art_scale(), b.body_x(Backdrop.SUN_AT.x, b.art_scale()), b.body_x(Backdrop.MOON_AT.x, b.art_scale()),
		b.cave_v(VIEW.y), b.screen_y(b.horizon_y, Backdrop.SKY_FY)]
	for fx in FX:
		out.append(b.left_u(fx))
	for l: Array in Backdrop.SKY_LAYERS:
		out.append(b.screen_y(b.horizon_y, l[2]))
	return out


func test_temporary_zoom_does_not_touch_background() -> void:
	for cells in CAM_CELLS:
		for level: float in MainScript.ZOOM_LEVELS:
			var rest := _backdrop(cells, 1.0, level)
			var want := _sky_state(rest)
			for mul: float in [0.99, 0.9, CameraFeel.SPEED_ZOOM, 0.7, 0.5]:
				var b := _backdrop(cells, mul, level)
				assert_eq(_sky_state(b), want, "第 %.0f 格、滚轮 %.2f、临时缩放 %.2f" % [cells, level, mul])
				b.free()
			rest.free()


func test_wheel_zoom_keeps_screen_center() -> void:
	for cells in CAM_CELLS:
		for level: float in MainScript.ZOOM_LEVELS:
			var b := _backdrop(cells, 1.0, level)
			for fx in FX:
				var center := b.left_u(fx) + VIEW.x * 0.5 / b.art_scale()
				assert_true(absf(center - cells * 16.0 * fx) < 0.1, "屏幕中心对着的素材位置不变：第 %.0f 格、滚轮 %.2f" % [cells, level])
			# 日月：按“一轮走到几分之几”比较，换档只随屏外留边略微伸缩
			var s := b.art_scale()
			var frac := (b.body_x(Backdrop.SUN_AT.x, s) + 48.0 * s) / (VIEW.x + 96.0 * s)
			var want := fposmod(Backdrop.SUN_AT.x - cells * 16.0 * Backdrop.BODY_FX / Backdrop.BODY_PERIOD, 1.0)
			assert_true(absf(frac - want) < 0.001, "日月不跳到别处：第 %.0f 格、滚轮 %.2f" % [cells, level])
			b.free()


func test_background_still_scrolls_with_camera() -> void:
	var a := _backdrop(100.0, 1.0, 1.0)
	var b := _backdrop(110.0, 1.0, 1.0)
	assert_true(absf(b.left_u(0.25) - a.left_u(0.25) - 40.0) < 0.01, "走 10 格，台地移 160 × 0.25 个素材像素")
	assert_true(b.body_x(0.7, 2.0) < a.body_x(0.7, 2.0), "日月随镜头反向移动")
	a.free()
	b.free()


func test_cave_layers_stay_aligned_with_terrain() -> void:
	var b := _backdrop(100.0, 0.7, 1.0)
	assert_true(absf(b.world_screen_y(3300.0) - (540.0 + 100.0 * 1.4)) < 0.01, "地下远景的顶边仍随实际缩放对齐地形")
	b.free()


func test_main_passes_wheel_zoom_not_feel_zoom() -> void:
	main = MainScene.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)
	var pos: Vector2 = main.body.position
	main.feel.zoom_mul = 1.0
	main._update_camera(pos)
	main._update_backdrop(pos)
	var want := _sky_state(main._backdrop)
	var cam_zoom: float = main._camera.zoom.x
	main.feel.zoom_mul = 0.7
	main._update_camera(pos)
	main._update_backdrop(pos)
	assert_true(main._camera.zoom.x < cam_zoom, "地形镜头照常拉远")
	assert_eq(_sky_state(main._backdrop), want, "背景不动")
	main.get_parent().remove_child(main)
	main.free()
