extends TestCase


func test_conceal_input_with_boost_and_jump() -> void:
	InputSetup.ensure_actions()
	for key: Key in [KEY_SHIFT, KEY_SPACE]:
		var other := InputEventKey.new()
		other.physical_keycode = key
		other.pressed = true
		var h := InputEventKey.new()
		h.physical_keycode = KEY_H
		h.shift_pressed = key == KEY_SHIFT
		h.pressed = true
		assert_true(h.is_action_pressed("conceal"))
		assert_true(other.is_action_pressed("boost" if key == KEY_SHIFT else "jump"))
		assert_false(other.is_action_pressed("conceal"))
	assert_false(KEY_CTRL in InputSetup.KEYS.conceal)
