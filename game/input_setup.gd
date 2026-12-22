class_name InputSetup
extends RefCounted
## 运行时注册输入动作（灰盒期不改 project.godot 的输入映射，避免编辑器重排文件造成冲突）。
## 已存在的动作不覆盖，所以以后在编辑器里改键也能生效。

const KEYS := {
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"move_up": [KEY_W, KEY_UP],
	"move_down": [KEY_S, KEY_DOWN],
	"jump": [KEY_SPACE],
	"toggle_fly": [KEY_F],
	"boost": [KEY_SHIFT],
	"conceal": [KEY_H],
	"bestiary": [KEY_J],
	"world_map": [KEY_M],
	"cycle_tile": [KEY_Q],
	"save_game": [KEY_F5],
	"load_game": [KEY_F9],
	"new_world": [KEY_F7],
	"toggle_hud": [KEY_F3],
	"autopilot": [KEY_F10],
	"zoom_in": [KEY_EQUAL, KEY_KP_ADD],
	"zoom_out": [KEY_MINUS, KEY_KP_SUBTRACT],
	"switch_power": [KEY_R],
	"power_restrained": [KEY_1],
	"power_full": [KEY_2],
	"lift_terrain": [KEY_E],
	"cycle_shake": [KEY_F4],
	"absorb": [KEY_C],
	"refine": [KEY_V],
	"cultivate": [KEY_X],
	"condense": [KEY_Z],
	"stone_grade": [KEY_N],
	"debug_lingji": [KEY_F6],
	"debug_materials": [KEY_F8],
	"craft_panel": [KEY_B],
	"build_mode": [KEY_G],
	"build_tool": [KEY_T],
	"build_mirror": [KEY_Y],
}
const MOUSE := {
	"break_block": [MOUSE_BUTTON_LEFT],
	"place_block": [MOUSE_BUTTON_RIGHT],
	"lift_terrain": [MOUSE_BUTTON_MIDDLE],
	"zoom_in": [MOUSE_BUTTON_WHEEL_UP],
	"zoom_out": [MOUSE_BUTTON_WHEEL_DOWN],
}


static func ensure_actions() -> void:
	var created := {}
	for action: String in KEYS.keys() + MOUSE.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			created[action] = true
	for action: String in KEYS:
		if not created.has(action):
			continue
		for k: int in KEYS[action]:
			var e := InputEventKey.new()
			e.physical_keycode = k as Key
			InputMap.action_add_event(action, e)
	for action: String in MOUSE:
		if not created.has(action):
			continue
		for b: int in MOUSE[action]:
			var e := InputEventMouseButton.new()
			e.button_index = b as MouseButton
			InputMap.action_add_event(action, e)

