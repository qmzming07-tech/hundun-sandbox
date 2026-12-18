class_name StartScreen
extends CanvasLayer
## 开始页面（灰盒）：继续上次、选或新建角色、选或新建世界，然后进入。
##
## 角色与世界可以自由组合（设计总纲第 9 节）：同一个角色可以去不同世界，随身修为与物品跟着角色走；
## 第一次进入某个世界时站在该世界的出生点。正式美术与完整创角（天赋、经历）在第 3 步。
## 只发信号，不读写存档：main 收到 chosen 后去存档库读。

## character_id 为 "" 表示新建角色（名字 new_name）；world_id 为 "" 表示新建世界（种子 new_seed）
signal chosen(character_id: String, new_name: String, world_id: String, new_seed: int)

const BG := Color("#1f1a18")
const TEXT := Color("#c9bba9")
const GOLD := Color("#ffe6a0")

var _chars: ItemList
var _worlds: ItemList
var _name: LineEdit
var _seed: LineEdit
var _continue: Button
var _char_ids: PackedStringArray = []
var _world_ids: PackedStringArray = []
var _last := {}


func _init() -> void:
	layer = 50


## characters / worlds：SaveStore.list() 的结果；last：{"character", "world"}；warnings：存档库的提示。
func setup(characters: Array[Dictionary], worlds: Array[Dictionary], last: Dictionary, warnings: PackedStringArray) -> void:
	var root := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	root.add_theme_stylebox_override("panel", sb)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 48)
	margin.add_child(box)
	root.add_child(margin)

	var title := Label.new()
	title.text = "混沌七天 · 荒星"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", GOLD)
	box.add_child(title)
	for w in warnings:
		box.add_child(_label(w))

	_last = last
	_continue = Button.new()
	_continue.disabled = last.is_empty()
	_continue.text = "继续：%s · %s" % [_name_of(characters, str(last.get("character", ""))),
		_name_of(worlds, str(last.get("world", "")))] if not last.is_empty() else "继续（还没有存档）"
	_continue.pressed.connect(func() -> void: chosen.emit(str(_last["character"]), "", str(_last["world"]), 0))
	box.add_child(_continue)

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 24)
	box.add_child(cols)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)
	left.add_child(_label("角色"))
	_chars = ItemList.new()
	_chars.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chars.add_item("＋ 新角色")
	_char_ids.append("")
	for c in characters:
		_chars.add_item(str(c.get("name", c["id"])))
		_char_ids.append(str(c["id"]))
	_chars.select(0)
	left.add_child(_chars)
	_name = LineEdit.new()
	_name.text = CharacterSave.DEFAULT_NAME
	_name.placeholder_text = "新角色的名字"
	left.add_child(_name)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	right.add_child(_label("世界"))
	_worlds = ItemList.new()
	_worlds.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_worlds.add_item("＋ 新世界")
	_world_ids.append("")
	for w in worlds:
		_worlds.add_item(str(w.get("name", w["id"])))
		_world_ids.append(str(w["id"]))
	_worlds.select(0)
	right.add_child(_worlds)
	_seed = LineEdit.new()
	_seed.placeholder_text = "新世界的种子（留空随机）"
	right.add_child(_seed)

	var go := Button.new()
	go.text = "进入"
	go.pressed.connect(_on_go)
	box.add_child(go)
	box.add_child(_label("同一个角色可以去不同的世界：修为与随身物品跟着角色走，箱子与地形改动留在原来的世界。"))


func _on_go() -> void:
	var ci := _chars.get_selected_items()
	var wi := _worlds.get_selected_items()
	var cid := _char_ids[ci[0]] if not ci.is_empty() else ""
	var wid := _world_ids[wi[0]] if not wi.is_empty() else ""
	var seed := int(_seed.text) if _seed.text.strip_edges().is_valid_int() else (randi() & 0x7FFFFFFF)
	var nm := _name.text.strip_edges()
	chosen.emit(cid, nm if nm != "" else CharacterSave.DEFAULT_NAME, wid, seed)


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func _name_of(list: Array[Dictionary], id: String) -> String:
	for e in list:
		if str(e["id"]) == id:
			return str(e.get("name", id))
	return id
