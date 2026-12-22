class_name JourneyPanel
extends CanvasLayer
## 死亡重生与采集预设的模态页，操作仅发请求。列表可滚动，不随世界镜头缩放。
## 背包、装备与岩匣用正式界面 InventoryPanel。

var retrying_save := false
var _revive_button: Button

signal revive(id: String)
signal closed

var _list := ItemList.new()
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
	# 先设右、下：左锚点不能超过当时的右锚点，反过来设左边会被压回 0
	_box.set_anchor_and_offset(SIDE_RIGHT, 0.86, 0)
	_box.set_anchor_and_offset(SIDE_LEFT, 0.14, 0)
	_box.set_anchor_and_offset(SIDE_BOTTOM, 0.88, 0)
	_box.set_anchor_and_offset(SIDE_TOP, 0.12, 0)
	_box.add_theme_constant_override("separation", 12)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_color_override("font_color", Color("#ffe3a8"))
	_box.add_child(_note)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _button(label: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size.y = 38
	b.pressed.connect(action)
	_box.add_child(b)
	return b


func death(s: WorldSession, a: Actor, data: WorldData, world: String, loss: float) -> void:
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


signal route_changed(refine: bool)


func gather(preview: String, refine: bool, busy: bool) -> void:
	_list.free()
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
