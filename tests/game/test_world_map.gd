extends TestCase
## 简版大地图（M 键，2026-12-22 试玩反馈第 5 条）：开关与暂停、取色、缩放与拖动、跨接缝、不记录也不生成地形。

const MainScene := preload("res://game/main.tscn")
var main: Node
var map: WorldMapPanel


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new("user://test_store_world_map")
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)
	map = main._map_panel


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


func _key(action: String) -> InputEventAction:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	return e


func _press(action: String) -> void:
	main._unhandled_input(_key(action))


func _paint_all() -> void:
	var guard := 0
	while map.pending() > 0 and guard < 10000:
		map.refresh()
		guard += 1


func test_m_and_esc_toggle_and_world_pauses() -> void:
	for close: String in ["world_map", "ui_cancel"]:
		_press("world_map")
		assert_true(main.map_open())
		assert_true(main._modal_open())
		var now: float = main.session.world_time
		main._physics_process(0.05)
		assert_eq(main.session.world_time, now, "开着地图时世界时间不走")
		# 其余按键不透传
		_press("toggle_fly")
		_press("craft_panel")
		assert_false(main.bag_open())
		_press(close)
		assert_false(main.map_open(), "%s 关闭" % close)
		main._physics_process(0.05)
		assert_true(main.session.world_time > now, "关闭后恢复")
	_cleanup()


func test_default_key_is_m() -> void:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_M
	e.pressed = true
	assert_true(e.is_action_pressed("world_map"))
	for action: String in InputMap.get_actions():
		if action != "world_map" and not action.begins_with("ui_"):
			assert_false(e.is_action_pressed(action), "M 与 %s 冲突" % action)
	_cleanup()


func test_other_hud_hides_and_comes_back() -> void:
	main._craft_panel.visible = true
	main._hud.visible = false
	var shown: bool = main._status_hud.visible
	_press("world_map")
	assert_false(main._status_hud.visible)
	assert_false(main._craft_panel.visible)
	_press("world_map")
	assert_eq(main._status_hud.visible, shown)
	assert_true(main._craft_panel.visible, "原来开着的制作面板恢复")
	assert_false(main._hud.visible, "原来关着的调试面板不会被打开")
	_cleanup()


func test_loaded_chunks_use_minimap_colors_without_generating() -> void:
	main._refresh_status_hud(0.0)   # 小地图接上网格
	var before: int = main.grid.loaded_count()
	_press("world_map")
	_paint_all()
	assert_eq(map.pending(), 0)
	assert_eq(main.grid.loaded_count(), before, "看地图不生成地形")
	assert_eq(map._tiles.size(), before)
	var key: Vector2i = main.grid.shape.chunk_of(floori(main.body.center().x), floori(main.body.center().y))
	var img: Image = (map._tiles[key]["tex"] as Texture2D).get_image()
	for p: Vector2i in [Vector2i(0, 0), Vector2i(5, 31), Vector2i(31, 17)]:
		var c: Vector2i = key * WorldShape.CHUNK_SIZE + p
		assert_eq(img.get_pixelv(p).to_rgba32(), main._status_hud._cell_color(c.x, c.y).to_rgba32(), "与小地图同色 %s" % p)
	_cleanup()


func test_reopen_repaints_only_what_changed_and_forgets_unloaded() -> void:
	_press("world_map")
	_paint_all()
	_press("world_map")
	_press("world_map")
	assert_eq(map.pending(), 0, "没有变化时直接沿用")
	_press("world_map")
	var c := Vector2i(main.body.center().floor())
	main.grid.set_cell(c.x, c.y, Cell.pack(main.registry.index_of("tile.dense_basalt")))
	var gone := Vector2i.ZERO
	for key: Vector2i in main.grid.loaded_coords():
		if main.grid.unload_chunk(key.x, key.y):
			gone = key
			break
	_press("world_map")
	assert_eq(map.pending(), 1, "只重画改动过的那一块")
	assert_false(map._tiles.has(gone), "卸载的 chunk 退回轮廓，不做记录")
	_cleanup()


func test_new_world_drops_old_pictures() -> void:
	_press("world_map")
	_paint_all()
	_press("world_map")
	main._new_world(99)
	_press("world_map")
	assert_true(map._tiles.is_empty() and map._outline.is_empty())
	_cleanup()


func test_zoom_keeps_anchor_and_stays_in_range() -> void:
	_press("world_map")
	var levels := map.zoom_levels()
	assert_true(levels.size() >= 4)
	map.center = Vector2(1000.0, 450.0)
	map.zoom = 4.0
	var anchor := map.map_rect().get_center() + Vector2(200, 60)
	var under := map.center + (anchor - map.map_rect().get_center()) / map.zoom
	map.step_zoom(1, anchor)
	assert_eq(map.zoom, 8.0)
	assert_true((map.center + (anchor - map.map_rect().get_center()) / map.zoom).distance_to(under) < 0.01, "鼠标下的那一格不动")
	for i in 10:
		map.step_zoom(1)
	assert_eq(map.zoom, levels[-1])
	for i in 10:
		map.step_zoom(-1)
	assert_eq(map.zoom, levels[0])
	assert_true(map.visible_cells().size.x <= main.grid.shape.width_cells + 0.01, "最多画一圈")
	_press("zoom_in")
	assert_eq(map.zoom, levels[1], "键盘 + 也能放大")
	_cleanup()


func test_drag_wraps_sideways_and_stops_at_top_and_bottom() -> void:
	_press("world_map")
	map.zoom = 4.0
	map.center = Vector2(10.0, 450.0)
	map.drag(Vector2(400, 0))
	assert_eq(map.center.x, -90.0, "左右循环，不被接缝挡住")
	map.drag(Vector2(0, 1.0e6))
	assert_true(absf(map.visible_cells().position.y) < 0.01)
	map.drag(Vector2(0, -1.0e6))
	assert_true(absf(map.visible_cells().end.y - main.grid.shape.height_cells) < 0.01)
	_cleanup()


func test_mouse_wheel_and_left_drag() -> void:
	_press("world_map")
	var at := map.map_rect().get_center()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = at
	map._on_gui_input(wheel)
	assert_eq(map.zoom, 4.0)
	var x := map.center.x
	var move := InputEventMouseMotion.new()
	move.position = at
	move.relative = Vector2(40, 0)
	map._on_gui_input(move)
	assert_eq(map.center.x, x, "没按住时不拖动")
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = at
	map._on_gui_input(down)
	map._on_gui_input(move)
	assert_true(absf(map.center.x - (x - 10.0)) < 0.01)
	# 关闭再打开：回到主角身上，也不会还粘着鼠标
	_press("world_map")
	_press("world_map")
	assert_eq(map.center.x, main.body.center().x)
	map._on_gui_input(move)
	assert_eq(map.center.x, main.body.center().x)
	_cleanup()


## 真实输入路径：按 M、滚轮、按住拖动、再按 M，都从视口走一遍；世界镜头不跟着缩放。
func test_real_input_path() -> void:
	var vp := main.get_viewport()
	var m := InputEventKey.new()
	m.physical_keycode = KEY_M
	m.pressed = true
	vp.push_input(m)
	assert_true(main.map_open())
	var world_zoom: int = main._zoom_index
	var at := map.map_rect().get_center()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = at
	wheel.global_position = at
	vp.push_input(wheel, true)
	assert_eq(map.zoom, 4.0, "滚轮缩放地图")
	assert_eq(main._zoom_index, world_zoom, "世界镜头不动")
	vp.push_input(m)
	assert_false(main.map_open())
	_cleanup()
