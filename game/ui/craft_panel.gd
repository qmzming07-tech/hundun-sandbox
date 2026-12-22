class_name CraftPanel
extends CanvasLayer
## 制作面板（B2 原型，屏幕左下，从背包的“制作”按钮打开，Esc 收起；开着时世界照常运行，与背包不同时出现）：列出全部配方、材料与当前能否制作，点击开始制作，可取消、可一键从袋中取料。
## 勾选“连续制作”后，做完一件接着做同一配方，直到材料用完、包满、取消或取消勾选（收起面板不影响）。
##
## 规格书第 2 章：背包“左下快速制作”；制作 → 用途“普通配方自动可查”；失败按原因分开显示。
## 输入归属：面板开着时仍可移动、跳跃，所以按钮只接受鼠标，不取键盘焦点（FOCUS_NONE）；
## 否则点过的按钮留着焦点，空格（跳跃，也是 ui_accept）会再按一次，误耗材料（审查 0016 F1）。
## 灰盒画法：正式布局等 B3 背包 V2 一起做。面板只读模拟层结果、发出请求信号，不自己改库存（规则在 CraftRule）。
## 文字每 REFRESH 秒按库存重算一次（Label 改字要重新排版，不每帧改）。

signal craft_requested(recipe_id: String)
signal fetch_requested(recipe_id: String)
signal cancel_requested

const REFRESH := 0.25
const WIDTH := 460.0
const MARGIN := 16.0
const ROW_H := 22.0
const BG := Color("#1f1a18e6")
const TEXT := Color("#c9bba9")
const DIM := Color("#7a6a60")
const OK_COLOR := Color("#8ce0c8")
const WARN := Color("#d9a441")
const BAD := Color("#b8603e")

var session: WorldSession
var actor: Actor
var data: WorldData

var _root: PanelContainer
var _list: VBoxContainer
var _status: Label
var _progress: ProgressBar
var _cancel: Button
var _repeat: CheckBox
var _rows: Dictionary = {}   # recipe_id -> {"craft": Button, "fetch": Button}
var _refresh_left := 0.0


func _ready() -> void:
	layer = 11
	visible = false
	_root = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.set_content_margin_all(10)
	_root.add_theme_stylebox_override("panel", sb)
	_root.custom_minimum_size = Vector2(WIDTH, 0)
	add_child(_root)
	var v := VBoxContainer.new()
	_root.add_child(v)
	var title := Label.new()
	title.text = "制作（Esc 收起 · 点击配方开始 · 材料只查随身包）"
	title.add_theme_color_override("font_color", TEXT)
	v.add_child(title)
	_list = VBoxContainer.new()
	v.add_child(_list)
	var h := HBoxContainer.new()
	v.add_child(h)
	_status = Label.new()
	_status.add_theme_color_override("font_color", TEXT)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_status)
	_repeat = CheckBox.new()
	_repeat.focus_mode = Control.FOCUS_NONE
	_repeat.text = "连续制作"
	_repeat.tooltip_text = "做完一件接着做同一配方，直到材料用完"
	h.add_child(_repeat)
	_cancel = Button.new()
	_cancel.focus_mode = Control.FOCUS_NONE
	_cancel.text = "取消制作"
	_cancel.pressed.connect(func() -> void: cancel_requested.emit())
	h.add_child(_cancel)
	_progress = ProgressBar.new()
	_progress.max_value = 1.0
	_progress.show_percentage = false
	_progress.custom_minimum_size = Vector2(0, 6)
	v.add_child(_progress)


func setup(p_session: WorldSession, p_actor: Actor, p_data: WorldData) -> void:
	session = p_session
	actor = p_actor
	data = p_data
	for c in _list.get_children():
		c.queue_free()
	_rows.clear()
	for rid in session.recipes.ids():
		var row := HBoxContainer.new()
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, ROW_H)
		b.pressed.connect(func() -> void: craft_requested.emit(rid))
		row.add_child(b)
		var f := Button.new()
		f.focus_mode = Control.FOCUS_NONE
		f.text = "取料"
		f.tooltip_text = "从已装备的储物袋取回缺的材料"
		f.pressed.connect(func() -> void: fetch_requested.emit(rid))
		row.add_child(f)
		_list.add_child(row)
		_rows[rid] = {"craft": b, "fetch": f}
	refresh()


func repeating() -> bool:
	return _repeat != null and _repeat.button_pressed


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


func _process(delta: float) -> void:
	if not visible or session == null:
		return
	_place()
	var job := actor.craft
	_progress.value = job.progress() if job != null else 0.0
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		refresh()


func _place() -> void:
	var vp := get_viewport().get_visible_rect().size
	_root.position = Vector2(MARGIN, vp.y - _root.size.y - MARGIN)


## 一行配方的显示文本与状态色（静态，便于测试）。
static func row_text(r: RecipeBook.Recipe, check: Dictionary, p_data: WorldData) -> String:
	var parts: PackedStringArray = []
	var missing: Dictionary = check.get("missing", {})
	for id in r.input_order:
		var s := "%s×%d" % [p_data.text(id), int(r.inputs[id])]
		if missing.has(id):
			s += "（缺 %d）" % int(missing[id])
		parts.append(s)
	var tail := ""
	match str(check.get("reason", "")):
		CraftRule.OK:
			tail = "可制作"
		CraftRule.MISSING:
			tail = "缺料" + ("，袋中有" if not (check.get("in_bags", {}) as Dictionary).is_empty() else "")
		CraftRule.RANK:
			tail = "位格不足（需%s）" % ("初期" if r.requires_rank.sub_rank <= 1 else ("中期" if r.requires_rank.sub_rank == 2 else "后期"))
		CraftRule.SPACE:
			tail = "成品放不下"
		_:
			tail = str(check.get("reason", ""))
	return "%s ← %s   [%s]" % [p_data.text(r.name_key), "、".join(parts), tail]


func refresh() -> void:
	_refresh_left = REFRESH
	if session == null:
		return
	var inv := actor.cultivation.inventory
	for rid: String in _rows:
		var r := session.recipes.get_recipe(rid)
		var c := CraftRule.check(r, inv, actor.rank)
		var b: Button = _rows[rid]["craft"]
		b.text = row_text(r, c, data)
		var reason := str(c["reason"])
		b.add_theme_color_override("font_color", OK_COLOR if reason == CraftRule.OK else (WARN if reason == CraftRule.MISSING else BAD))
		b.disabled = actor.craft != null
		(_rows[rid]["fetch"] as Button).visible = reason == CraftRule.MISSING and not (c["in_bags"] as Dictionary).is_empty()
	var job := actor.craft
	_cancel.visible = job != null
	_status.text = "正在制作：%s %d%%" % [data.text(session.recipes.get_recipe(job.recipe_id).name_key), roundi(job.progress() * 100.0)] \
		if job != null else "空闲"


## 光标是否在面板上（在面板上点击不算挖掘 / 放置）。
func has_mouse() -> bool:
	return visible and _root != null and _root.get_global_rect().has_point(_root.get_viewport().get_mouse_position())
