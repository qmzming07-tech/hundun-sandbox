class_name JourneyPanel
extends CanvasLayer
## 独立于背包美术的模态页，操作仅发请求。列表可滚动，不随世界镜头缩放。

var retrying_save := false
var _revive_button: Button

signal revive(id: String)
signal transfer(deposit: bool, index: int)
signal closed

var _list := ItemList.new()
var _other := ItemList.new()
var _note := Label.new()
var _ids: Array[String] = [""]
var _box := VBoxContainer.new()
var zoom := 1.0


func _fit() -> void:
	var size := _box.size
	if size.x <= 0 or size.y <= 0:
		return
	var bounds := (_box.get_parent() as Control).size
	var use_scale := minf(zoom, minf((bounds.x - 20) / size.x, (bounds.y - 20) / size.y))
	_box.pivot_offset = size * 0.5
	_box.scale = Vector2.ONE * maxf(0.1, use_scale)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.ctrl_pressed and event.keycode in [KEY_MINUS, KEY_EQUAL]:
		zoom = clampf(zoom + (0.25 if event.keycode == KEY_EQUAL else -0.25), 0.75, 1.25)
		_fit()
		get_viewport().set_input_as_handled()


func _init() -> void:
	layer = 55
	var shade := ColorRect.new()
	shade.color = Color("#0e161dec")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(_box)
	_box.resized.connect(_fit)
	_box.set_anchor_and_offset(SIDE_LEFT, 0.14, 0)
	_box.set_anchor_and_offset(SIDE_RIGHT, 0.86, 0)
	_box.set_anchor_and_offset(SIDE_TOP, 0.12, 0)
	_box.set_anchor_and_offset(SIDE_BOTTOM, 0.88, 0)
	_box.add_theme_constant_override("separation", 12)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_color_override("font_color", Color("#ffe3a8"))
	_box.add_child(_note)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_other.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _button(label: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size.y = 38
	b.pressed.connect(action)
	_box.add_child(b)
	return b


func death(s: WorldSession, a: Actor, data: WorldData, world: String, loss: float) -> void:
	_other.free()
	_note.text = "重生    /    %s\n损失灵机 %d" % [world, int(loss)]
	var e := s.last_loss
	if e == null:
		_note.text += "    ·    无灵石遗落"
	else:
		var parts: PackedStringArray = []
		for item: String in e.items:
			parts.append("%s ×%d" % [data.text(item), e.items[item]])
		_note.text += "    ·    遗落于 %s    %s" % [str(e.cell), "、".join(parts)]
	_box.add_child(_list)
	_list.add_item("初始安全点")
	for point in s.facilities.respawn_points():
		var ok := s.altar_position(a, point) != null
		var i := _list.add_item("归息台    %s%s" % [str(point.cell), "" if ok else "    ·    落脚处受阻"])
		_ids.append(point.id)
		_list.set_item_disabled(i, not ok)
	_list.select(0)
	_revive_button = _button("在选定位置重生", func() -> void:
		if retrying_save:
			revive.emit("")
			return
		var sel := _list.get_selected_items()
		if not sel.is_empty():
			revive.emit(_ids[sel[0]]))


func show_save_retry() -> void:
	retrying_save = true
	_list.hide()
	_note.text = "重生存档失败，死亡结算已保留在内存中。请重试，关闭游戏将丢失本次进度。"
	_revive_button.text = "重试存档"


func chest() -> void:
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_box.add_child(row)
	row.add_child(_list)
	row.add_child(_other)
	_list.item_activated.connect(_move.bind(true))
	_other.item_activated.connect(_move.bind(false))
	_button("关闭岩匣    Esc", func() -> void: closed.emit())


func _move(i: int, deposit: bool) -> void:
	var list := _list if deposit else _other
	transfer.emit(deposit, int(list.get_item_metadata(i)))


func refresh(inv: Inventory, box: ItemContainer, data: WorldData, msg: String = "") -> void:
	_note.text = "随身包    →    岩匣    /    双击或回车转移整叠    " + msg
	_fill(_list, inv.carry, data)
	_fill(_other, box, data)


func _fill(list: ItemList, container: ItemContainer, data: WorldData) -> void:
	list.clear()
	for i in container.size():
		var st := container.at(i)
		if st != null:
			var row := list.add_item("%02d    %s   ×%d" % [i + 1, data.text(st.id), st.count])
			list.set_item_metadata(row, i)
	if list.item_count == 0:
		list.add_item("空")
		list.set_item_disabled(0, true)

## B3 的独立操作页。使用文字占位，后续正式背包沿用相同规则接口。
signal slot_action(kind: String, index: int, command: String)
var _selection := ""
var _index := -1
var _detail: Label
var _grids: HBoxContainer
var _actions: HBoxContainer
var _bag_page := false


func pack(c: Cultivation, data: WorldData) -> void:
	_list.free()
	_other.free()
	_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	_box.custom_minimum_size = Vector2(784, 356)
	(_box.get_parent() as Control).resized.connect(_fit)
	_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_grids = HBoxContainer.new()
	_grids.alignment = BoxContainer.ALIGNMENT_CENTER
	_grids.add_theme_constant_override("separation", 12)
	_box.add_child(_grids)
	_detail = Label.new()
	_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail.add_theme_color_override("font_color", Color("#96d6c7"))
	_box.add_child(_detail)
	_actions = HBoxContainer.new()
	_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_box.add_child(_actions)
	refresh_pack(c, data)


func _action(title: String, cb: Callable, disabled := false) -> void:
	var b := Button.new()
	b.text = title
	b.disabled = disabled
	b.pressed.connect(cb)
	_actions.add_child(b)


func _column(title: String, width: int, columns: int) -> GridContainer:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = width
	_grids.add_child(col)
	var h := Label.new()
	h.text = title
	col.add_child(h)
	var g := GridContainer.new()
	g.columns = columns
	col.add_child(g)
	return g


func _cell(g: GridContainer, c: ItemContainer, i: int, kind: String, data: WorldData) -> void:
	var b := Button.new()
	b.custom_minimum_size = Vector2(44, 44)
	b.clip_text = true
	b.add_theme_constant_override("outline_size", 0)
	b.add_theme_font_size_override("font_size", 13)
	var st := c.at(i)
	var title := "空格"
	if st != null:
		title = "%s  × %d" % [data.text(st.id), st.count]
		b.text = data.text(st.id).left(2) + ("\n%d" % st.count if st.count > 1 else "")
		b.add_theme_color_override("font_color", Color("#f9dda0"))
	else:
		b.text = "·"
		b.disabled = true
	b.tooltip_text = title
	b.mouse_entered.connect(func() -> void:
		if _index < 0:
			_detail.text = title)
	b.pressed.connect(func() -> void:
		_selection = kind
		_index = i
		_detail.text = "已选    " + title)
	g.add_child(b)


func refresh_pack(c: Cultivation, data: WorldData, msg := "") -> void:
	for node: Control in [_grids, _actions]:
		for child in node.get_children():
			node.remove_child(child)
			child.queue_free()
	_index = -1
	_selection = ""
	var inv := c.inventory
	var bags := inv.bags()
	_bag_page = _bag_page and not bags.is_empty()
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.text = "行囊    /    体魄 %d · 护体 %d · 灵机 %d    /    待领 %d 类" % [c.max_vitality(), c.max_guard(), c.lingji, inv.pending.size()]
	var src: ItemContainer = bags[0] if _bag_page else inv.carry
	var left := _column("储物袋" if _bag_page else "随身包", 500, 10)
	for i in src.size():
		_cell(left, src, i, "bag" if _bag_page else "carry", data)
	var right := _column("穿戴    /    法器    /    储物", 272, 4)
	for k: String in inv.equip_kinds:
		var group: ItemContainer = inv.equip[k]
		for i in group.size():
			_cell(right, group, i, k, data)
	_detail.text = msg if msg != "" else "悬停查看    ·    单击选定    ·    Ctrl 加减缩放"
	_action("随身包" if _bag_page else "储物袋", func() -> void:
		_bag_page = not _bag_page
		refresh_pack(c, data), bags.is_empty())
	_action("穿戴 / 服用", func() -> void: slot_action.emit(_selection, _index, "use"), _bag_page)
	_action("卸下", func() -> void: slot_action.emit(_selection, _index, "off"))
	_action("取出" if _bag_page else "存入", func() -> void: slot_action.emit(_selection, _index, "move"), bags.is_empty())
	_action("关闭  I", func() -> void: closed.emit())


signal route_changed(refine: bool)


func gather(preview: String, refine: bool, busy: bool) -> void:
	_list.free()
	_other.free()
	_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_note.text = "采集    /    当前指向\n\n" + (preview if preview != "" else "没有可预览的目标")
	_note.text += "\n\n收敛档    ·    " + ("灵石就地炼化，灵机满时留原块" if refine else "灵石收入随身包，包满留原块")
	if busy:
		show_busy()
	else:
		_button("改为收入随身包" if refine else "改为就地炼化灵石", func() -> void: route_changed.emit(not refine))
	_button("关闭    Esc", func() -> void: closed.emit())


func show_busy() -> void:
	const BUSY := "作业未清，暂不能切换"
	if not _note.text.ends_with(BUSY):
		_note.text += "\n" + BUSY
