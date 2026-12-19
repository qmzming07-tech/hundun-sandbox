class_name StartScreen
extends CanvasLayer
## 所有页面复用同一组草稿控件。这里只读摘要，最后确认才通知主场景。
signal chosen(character_id: String, new_name: String, world_id: String, new_seed: int)

var rules: Dictionary
var store: SaveStore
var _pages: Array[VBoxContainer] = []
var _chars := ItemList.new()
var _worlds := ItemList.new()
var _name := LineEdit.new()
var _seed := LineEdit.new()
var _size := OptionButton.new()
var _talent := OptionButton.new()
var _past := OptionButton.new()
var _traits: Array[CheckBox] = []
var _points := Label.new()
var _summary := Label.new()
var _error := Label.new()
var _char_ids := [""]
var _world_ids := [""]
var _cid := ""
var _wid := ""
var _number := 0
var _back := 2


func _button(box: Control, title: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size.y = 34
	b.pressed.connect(action)
	box.add_child(b)
	return b


func _page(title: String, box: Control) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 9)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(col)
	var h := Label.new()
	h.text = title
	h.add_theme_font_size_override("font_size", 26)
	h.add_theme_color_override("font_color", Color("#f3d79e"))
	col.add_child(h)
	_pages.append(col)
	return col


func _show(i: int) -> void:
	for j in _pages.size():
		_pages[j].visible = j == i
	_error.text = ""


func fail(msg: String) -> void:
	_error.text = msg


func _list(page: Control, list: ItemList, entries: Array[Dictionary], ids: Array, title: String) -> void:
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size.y = 76
	page.add_child(list)
	list.add_item("＋  新建" + title)
	for row in entries:
		ids.append(row.id)
		list.add_item("%s    ·    %s" % [row.name, str(row.id).right(8)])
	list.select(0)


func setup(db: SaveStore, options: Dictionary) -> void:
	store = db
	rules = options
	layer = 50
	var bg := ColorRect.new()
	bg.color = Color("#121c23")
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var layout := VBoxContainer.new()
	bg.add_child(layout)
	layout.set_anchor_and_offset(SIDE_LEFT, 0.16, 0)
	layout.set_anchor_and_offset(SIDE_RIGHT, 0.84, 0)
	layout.set_anchor_and_offset(SIDE_TOP, 0.07, 0)
	layout.set_anchor_and_offset(SIDE_BOTTOM, 0.93, 0)
	var home := _page("混沌七天    /    荒星", layout)
	home.alignment = BoxContainer.ALIGNMENT_CENTER
	var last: Dictionary = db.manifest.get("last", {})
	if db.has("characters", last.get("character", "")) and db.has("worlds", last.get("world", "")):
		_button(home, "继续上次组合", func() -> void: _confirm(last.character, last.world, 0))
	_button(home, "选择角色与世界", func() -> void: _show(1))
	_button(home, "默认散修  ·  新世界", func() -> void:
		_defaults()
		_chars.select(0)
		_chars.item_selected.emit(0)
		_worlds.select(0)
		_worlds.item_selected.emit(0)
		_name.text = CharacterSave.DEFAULT_NAME
		_seed.clear()
		_size.select(0)
		_confirm("", "", 0))
	var hint := Label.new()
	hint.text = "I 行囊    ·    O 岩匣    ·    P 采集    ·    F5 保存    ·    F2 保存并返回此页"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	home.add_child(hint)
	var role := _page("01    选择角色", layout)
	_list(role, _chars, db.list("characters"), _char_ids, "角色")
	var options_box := VBoxContainer.new()
	role.add_child(options_box)
	_name.placeholder_text = "姓名（留空为散修）"
	_name.max_length = 24
	options_box.add_child(_name)
	for id: String in OriginPlan.APTITUDE:
		_talent.add_item("资质    " + _title(id))
	for id: String in OriginPlan.PAST:
		_past.add_item("过往    " + _title(id))
	for select: OptionButton in [_talent, _past]:
		options_box.add_child(select)
		select.item_selected.connect(func(_i: int) -> void: _refresh())
	var row := HFlowContainer.new()
	options_box.add_child(row)
	for id: String in OriginPlan.TRAITS:
		var b := CheckBox.new()
		b.text = _title(id)
		b.toggled.connect(func(_on: bool) -> void: _refresh())
		row.add_child(b)
		_traits.append(b)
	options_box.add_child(_points)
	_chars.item_selected.connect(func(i: int) -> void: options_box.visible = i == 0)
	_button(role, "选择世界    →", func() -> void:
		_cid = _char_ids[_chars.get_selected_items()[0]]
		if _cid != "" or _refresh():
			_show(2))
	_button(role, "返回主菜单", func() -> void: _show(0))
	var worlds := _page("02    选择世界", layout)
	_list(worlds, _worlds, db.list("worlds"), _world_ids, "世界")
	_seed.placeholder_text = "种子（整数，留空随机）"
	worlds.add_child(_seed)
	_size.add_item("中型    2400 × 896")
	_size.add_item("大型    4800 × 896")
	worlds.add_child(_size)
	_worlds.item_selected.connect(func(i: int) -> void:
		_seed.visible = i == 0
		_size.visible = i == 0)
	_button(worlds, "核对组合    →", func() -> void: _confirm(_cid, _world_ids[_worlds.get_selected_items()[0]], 2))
	_button(worlds, "返回角色", func() -> void: _show(1))
	var final_page := _page("03    确认启程", layout)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	final_page.add_child(_summary)
	_button(final_page, "确认并进入", func() -> void: chosen.emit(_cid, role_name(), _wid, _number))
	_button(final_page, "返回修改", func() -> void: _show(_back))
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.add_theme_color_override("font_color", Color("#ffb395"))
	layout.add_child(_error)
	_defaults()
	_show(0)
	fail("\n".join(db.warnings))


func _defaults() -> void:
	_talent.select(0)
	_past.select(0)
	for b in _traits:
		b.button_pressed = false
	_refresh()


func _title(id: String) -> String:
	return "%s (%+d)" % [rules.options[id][0], rules.options[id][1]]


func plan() -> Array:
	var ids := [OriginPlan.APTITUDE[_talent.selected], OriginPlan.PAST[_past.selected]]
	for i in _traits.size():
		if _traits[i].button_pressed:
			ids.append(OriginPlan.TRAITS[i])
	return ids


func _refresh() -> bool:
	var err := OriginPlan.check(plan(), rules)
	_points.text = err if err != "" else "剩余 %d 点    /    可留点启程" % [int(rules.budget) - OriginPlan.cost(plan(), rules)]
	return err == ""


func role_name() -> String:
	return CharacterSave.DEFAULT_NAME if _name.text.strip_edges().is_empty() else _name.text.strip_edges()


func shape() -> WorldShape:
	return WorldShape.new(150 if _size.selected == 1 else 75, 28)


func _confirm(cid: String, wid: String, back: int) -> void:
	var seed_text := _seed.text.strip_edges()
	if wid == "" and seed_text != "" and (not seed_text.is_valid_int() or seed_text.length() > 11 or absi(int(seed_text)) > 2147483647):
		fail("种子请填写 ±2147483647 范围内的整数")
		return
	var c: Variant = store.read("characters", cid) if cid != "" else {}
	var w: Variant = store.read("worlds", wid) if wid != "" else {}
	if not c is Dictionary or not w is Dictionary:
		fail("存档读取失败，请检查存档库")
		return
	_cid = cid
	_wid = wid
	_back = back
	if w.has("seed") and not typeof(w.seed) in [TYPE_INT, TYPE_FLOAT]:
		fail("世界种子损坏")
		return
	_number = int(w.get("seed", int(seed_text) if seed_text != "" else randi() & 0x7fffffff))
	var sh := shape()
	var dims: Variant = w.get("shape", {})
	var stats: Variant = c.get("cultivation", {})
	if not dims is Dictionary or not stats is Dictionary:
		fail("存档摘要损坏")
		return
	for field: String in ["width_chunks", "height_chunks"]:
		if dims.has(field) and not typeof(dims[field]) in [TYPE_INT, TYPE_FLOAT]:
			fail("世界大小数据损坏")
			return
	var width := int(dims.get("width_chunks", sh.width_chunks)) * WorldShape.CHUNK_SIZE
	var height := int(dims.get("height_chunks", sh.height_chunks)) * WorldShape.CHUNK_SIZE
	var raw: Variant = stats.get("conversion_bp", 5000)
	if not typeof(raw) in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(raw)):
		fail("修为数据损坏")
		return
	var bp := int(raw)
	_summary.text = "%s  %s    ·    蜕凡 %s\n\n%s  %s    ·    %d × %d\n种子    %d\n\n死亡时损失当前灵机的一半，随身各品灵石各掉一半，均向下取整。独立袋保留。仅原角色可在原世界取回。" % [c.get("name", role_name()), cid.right(8), Cultivation.format_bp(bp), w.get("name", WorldSave.DEFAULT_NAME), wid.right(8), width, height, _number]
	_show(3)
