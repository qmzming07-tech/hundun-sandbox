extends TestCase
## 审查 0016 F1 回归：制作面板的按钮不取键盘焦点；点过按钮后按空格（跳跃，也是 ui_accept）不会再发出制作请求。

const STORE_ROOT := "user://test_store_0016"
const MainScene := preload("res://game/main.tscn")
const SAND := "item.weathered_sand"

var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


func _key(code: Key, pressed: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	return e


func test_panel_buttons_take_no_keyboard_focus() -> void:
	var panel: CraftPanel = main._craft_panel
	panel.toggle()
	var buttons: Array = [panel._cancel]
	for rid: String in panel._rows:
		buttons.append(panel._rows[rid]["craft"])
		buttons.append(panel._rows[rid]["fetch"])
	for b: Button in buttons:
		assert_eq(b.focus_mode, Control.FOCUS_NONE, b.text)
	_cleanup()


func test_space_after_click_does_not_craft_again() -> void:
	var inv: Inventory = main.cultivation.inventory
	inv.reset()
	inv.add(SAND, 2)
	var panel: CraftPanel = main._craft_panel
	panel.toggle()
	var requests: Array = []
	panel.craft_requested.connect(func(rid: String) -> void: requests.append(rid))
	var b: Button = panel._rows["recipe.r01"]["craft"]
	# 模拟“鼠标点过”：按钮若能取焦点，点击后就会留着焦点
	b.grab_focus()
	assert_true(b.get_viewport().gui_get_focus_owner() != b, "按钮拿不到焦点")
	b.pressed.emit()
	assert_eq(requests, ["recipe.r01"])
	for i in 130:
		main.session.step(1.0 / 60.0, {})
	assert_eq(inv.carry.tally(), {SAND: 1, "item.rock_brick": 1})
	panel.refresh()
	# 面板开着按空格（跳跃）
	var vp := b.get_viewport()
	vp.push_input(_key(KEY_SPACE, true))
	vp.push_input(_key(KEY_SPACE, false))
	assert_eq(requests, ["recipe.r01"], "空格没有再次请求制作")
	assert_eq(main.player.craft, null)
	assert_eq(inv.carry.tally(), {SAND: 1, "item.rock_brick": 1}, "材料没被多耗")
	_cleanup()
