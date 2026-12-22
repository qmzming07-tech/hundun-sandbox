class_name InventoryPanel
extends CanvasLayer
## 背包、装备、储物袋与岩匣界面（第三批 F 组定稿，交互按已认可的紧凑版 V2 原型）。
## 布局按 960×540 逻辑像素、每个逻辑像素画成 SCALE 个屏幕像素（T26 面板缩放即改 SCALE）；文字原生分辨率。
##
## 交互：悬停看详情、点一下固定详情（再点或 Esc 取消）；按住拖动到别的格子 = 移动 / 合并 / 互换；
## 拖到“随身背包 / 储物袋”页签上 = 存进那一页（装备、丹药也能这样收进储物袋）；
## 右键 = 快捷操作（随身包 ↔ 打开的岩匣或储物袋页之间移动；装备类物品穿上；丹药服用；装备位卸下）；
## 一键整理、全部取回。所有操作只发请求（InventoryOps 在模拟层执行并包进 InventoryTx），界面不直接改库存。
## Esc 逐层返回：固定的详情 → 岩匣 → 整个界面。

signal closed
## 背包上的“制作”按钮：关背包、打开左下的制作面板（背包开着时世界暂停，制作不推进）
signal craft_toggled

const SCALE := 2.0
const SLOT := 28.0
const GAP := 2.0
const COLS := 10
## 背包面板（原型宽 500 → 逻辑 313）、装备面板（272 → 170）、岩匣面板，逻辑坐标
const BAG_RECT := Rect2(14, 67, 313, 153)
const CHEST_RECT := Rect2(334, 67, 310, 95)
const EQUIP_RECT := Rect2(777, 111, 170, 210)
const GRID_ORIGIN := Vector2(22, 96)
const CHEST_ORIGIN := Vector2(341, 96)
## 装备位：衣装 4 格在左列，法器 3 格与储物 1 格在右列
const EQUIP_LEFT_X := 784.0
const EQUIP_RIGHT_X := 909.0
const EQUIP_TOP := 151.0
const EQUIP_STEP := 32.0
const PORTRAIT_TL := Vector2(830, 180)
## 面板底色透明度（作者定：界面半透明，具体数值待看样张；只作用于面板与详情框的底，不降低文字、图标、格子）
const PANEL_ALPHA := 0.82
const DRAG_THRESHOLD := 6.0
const TEXT := Color("#e8ddcc")
const TEXT_DIM := Color("#a8978a")
const SHADOW := Color("#1f1a18")
const WARN := Color("#d9a441")

## 由 main 设置
var art: ArtManifest
## 主角外观（与 PlayerView 共用一份），立像用
var skin: PlayerSkin
var session: WorldSession
var actor: Actor
var data: WorldData
## 正在查看的岩匣（InventoryOps.world_ref）；"" 为没打开
var chest_ref := ""
## 当前页签："carry" 或 "bag"
var tab := "carry"
## 境界文字（立像下方），由 main 写入
var rank_text := ""
## 最近一次操作的提示（失败原因）
var status_text := ""

var _root: Control
var _hover := {}          # {"ref":, "i":} 或 {"button": 名字}
var _pinned := {}
var _press := {}          # 按下时的格子与位置
var _dragging := false
var _mouse := Vector2.ZERO
var _status_left := 0.0


class Root extends Control:
	var panel: InventoryPanel

	func _has_point(p: Vector2) -> bool:
		return panel != null and panel.hit_test(p)

	func _draw() -> void:
		if panel != null:
			panel._draw_all()

	func _gui_input(e: InputEvent) -> void:
		if panel != null:
			panel._on_gui_input(e)


func _ready() -> void:
	layer = 10
	visible = false
	_root = Root.new()
	_root.panel = self
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.focus_mode = Control.FOCUS_NONE
	add_child(_root)


func setup(p_session: WorldSession, p_actor: Actor, p_data: WorldData) -> void:
	session = p_session
	actor = p_actor
	data = p_data
	_pinned = {}


func has_art() -> bool:
	return art != null and art.has("ui.panel") and art.has("ui.slot")


func toggle() -> void:
	visible = not visible
	if not visible:
		_close()


## 打开（或切到）某个岩匣，同时打开背包。
func open_chest(ref: String) -> void:
	chest_ref = ref
	visible = true


func is_open() -> bool:
	return visible


## Esc：逐层返回。返回 true 表示处理了。
func back() -> bool:
	if not visible:
		return false
	if not _pinned.is_empty():
		_pinned = {}
	elif chest_ref != "":
		chest_ref = ""
	else:
		visible = false
		_close()
	return true


func _close() -> void:
	chest_ref = ""
	_pinned = {}
	_dragging = false
	_press = {}
	closed.emit()


func has_mouse() -> bool:
	return visible and hit_test(_root.get_viewport().get_mouse_position())


func _process(delta: float) -> void:
	if not visible:
		return
	_status_left = maxf(0.0, _status_left - delta)
	# 岩匣被拆掉或走远时自动关上
	if chest_ref != "" and _container(chest_ref) == null:
		chest_ref = ""
	if tab == "bag" and _container("bag") == null:
		tab = "carry"
	_root.queue_redraw()


# ---- 坐标 ----

func S(p: Vector2) -> Vector2:
	return (p * SCALE).round()


func SR(r: Rect2) -> Rect2:
	return Rect2(S(r.position), (r.size * SCALE).round())


func _panels() -> Array[Rect2]:
	var out: Array[Rect2] = [SR(BAG_RECT), SR(EQUIP_RECT)]
	if chest_ref != "":
		out.append(SR(CHEST_RECT))
	return out


func hit_test(p: Vector2) -> bool:
	if not visible:
		return false
	for r in _panels():
		if r.has_point(p):
			return true
	return false


## 页签与按钮（逻辑坐标）
func _buttons() -> Dictionary:
	var b := {
		"tab_carry": Rect2(BAG_RECT.position + Vector2(7, 6), Vector2(54, 16)),
		"tab_bag": Rect2(BAG_RECT.position + Vector2(65, 6), Vector2(48, 16)),
		"sort": Rect2(BAG_RECT.position + Vector2(BAG_RECT.size.x - 63, 6), Vector2(56, 16)),
		"craft": Rect2(BAG_RECT.position + Vector2(BAG_RECT.size.x - 107, 6), Vector2(40, 16)),
		"equip_close": Rect2(EQUIP_RECT.position + Vector2(EQUIP_RECT.size.x - 19, 7), Vector2(12, 12)),
	}
	if chest_ref != "":
		b["take_all"] = Rect2(CHEST_RECT.position + Vector2(CHEST_RECT.size.x - 85, 6), Vector2(58, 16))
		b["chest_close"] = Rect2(CHEST_RECT.position + Vector2(CHEST_RECT.size.x - 19, 8), Vector2(12, 12))
	return b


## 所有格子：[ref, 下标, 逻辑矩形]
func _slots() -> Array:
	var out: Array = []
	var c := _container(tab)
	if c != null:
		for i in c.size():
			out.append([tab, i, Rect2(GRID_ORIGIN + Vector2(i % COLS, i / COLS) * (SLOT + GAP), Vector2.ONE * SLOT)])
	if chest_ref != "":
		var ch := _container(chest_ref)
		if ch != null:
			for i in ch.size():
				out.append([chest_ref, i, Rect2(CHEST_ORIGIN + Vector2(i % COLS, i / COLS) * (SLOT + GAP), Vector2.ONE * SLOT)])
	for kind: String in ["apparel", "artifact", "storage"]:
		var e := _container("equip:" + kind)
		if e == null:
			continue
		for i in e.size():
			out.append(["equip:" + kind, i, Rect2(_equip_pos(kind, i), Vector2.ONE * SLOT)])
	return out


func _equip_pos(kind: String, i: int) -> Vector2:
	match kind:
		"apparel":
			return Vector2(EQUIP_LEFT_X, EQUIP_TOP + EQUIP_STEP * i)
		"artifact":
			return Vector2(EQUIP_RIGHT_X, EQUIP_TOP + EQUIP_STEP * i)
	return Vector2(EQUIP_RIGHT_X, EQUIP_TOP + EQUIP_STEP * 3)


func _container(ref: String) -> ItemContainer:
	if session == null or actor == null:
		return null
	return InventoryOps.resolve(session, actor, ref)


func _slot_at(p: Vector2) -> Dictionary:
	for s: Array in _slots():
		if SR(s[2]).has_point(p):
			return {"ref": s[0], "i": s[1]}
	return {}


func _button_at(p: Vector2) -> String:
	var b := _buttons()
	for k: String in b:
		if SR(b[k]).has_point(p):
			return k
	return ""


# ---- 输入 ----

func _on_gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_mouse = e.position
		var s := _slot_at(_mouse)
		_hover = s if not s.is_empty() else ({"button": _button_at(_mouse)} if _button_at(_mouse) != "" else {})
		if not _press.is_empty() and not _dragging and _mouse.distance_to(_press["at"]) > DRAG_THRESHOLD:
			_dragging = true
		_root.accept_event()
	elif e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		_mouse = mb.position
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var s := _slot_at(_mouse)
				if not s.is_empty():
					_press = {"ref": s["ref"], "i": s["i"], "at": _mouse}
				else:
					_click_button(_button_at(_mouse))
			else:
				_release_left()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var s := _slot_at(_mouse)
			if not s.is_empty():
				quick_action(str(s["ref"]), int(s["i"]))
		_root.accept_event()


func _release_left() -> void:
	if _press.is_empty():
		return
	var from := _press
	_press = {}
	if _dragging:
		_dragging = false
		var to := _slot_at(_mouse)
		if not to.is_empty():
			request_move(str(from["ref"]), int(from["i"]), str(to["ref"]), int(to["i"]))
			return
		var page: String = {"tab_carry": "carry", "tab_bag": "bag"}.get(_button_at(_mouse), "")
		if page != "" and page != str(from["ref"]):
			request_move(str(from["ref"]), int(from["i"]), page, -1)
		return
	# 单击：固定 / 取消固定详情
	if _pinned.get("ref") == from["ref"] and _pinned.get("i") == from["i"]:
		_pinned = {}
	else:
		_pinned = {"ref": from["ref"], "i": from["i"]}


func _click_button(key: String) -> void:
	match key:
		"tab_carry":
			tab = "carry"
		"tab_bag":
			if _container("bag") != null:
				tab = "bag"
			else:
				_say("没有装备储物袋")
		"sort":
			_result(InventoryOps.sort(session, actor, tab))
		"craft":
			craft_toggled.emit()
		"take_all":
			var r := InventoryOps.take_all(session, actor, chest_ref)
			_result(str(r[1]))
			if str(r[1]) == "" and _container(chest_ref) != null and not _container(chest_ref).is_empty():
				_say("随身包放不下其余物品")
		"equip_close", "chest_close":
			if key == "chest_close":
				chest_ref = ""
			else:
				toggle()


## 拖放：移动 / 合并 / 互换；拖到装备位等同装备（由装备位的 accept_slot 规则把关）。
func request_move(src: String, i: int, dst: String, j: int) -> void:
	if src == dst and i == j:
		return
	_result(InventoryOps.move(session, actor, src, i, dst, j))


## 右键：装备位 → 卸下；岩匣 → 取到随身包；当前页 → 有岩匣时放进岩匣，装备类物品穿上，丹药服用，否则在随身包与储物袋间移动。
func quick_action(ref: String, i: int) -> void:
	var c := _container(ref)
	if c == null or c.at(i) == null:
		return
	if ref.begins_with("equip:"):
		_result(InventoryOps.unequip(session, actor, ref.trim_prefix("equip:"), i, "carry"))
	elif ref == chest_ref:
		_result(InventoryOps.move(session, actor, ref, i, "carry", -1))
	elif chest_ref != "":
		_result(InventoryOps.move(session, actor, ref, i, chest_ref, -1))
	elif data != null and actor.cultivation.inventory.catalog.equip_slot(c.at(i).id) != "":
		_result(InventoryOps.equip(session, actor, ref, i))
	elif actor.cultivation.is_pill(c.at(i).id):
		_result(InventoryOps.use(session, actor, ref, i))
	elif ref == "carry" and _container("bag") != null:
		_result(InventoryOps.move(session, actor, ref, i, "bag", -1))
	elif ref == "bag":
		_result(InventoryOps.move(session, actor, ref, i, "carry", -1))


func _result(err: String) -> void:
	if err != "":
		_say(err)


func _say(t: String) -> void:
	status_text = t
	_status_left = 2.5


# ---- 绘制 ----

func _draw_all() -> void:
	if not has_art() or actor == null:
		return
	_draw_bag()
	if chest_ref != "":
		_draw_chest()
	_draw_equip()
	if _dragging and not _press.is_empty():
		_draw_drag()
	else:
		var info := _pinned if not _pinned.is_empty() else (_hover if _hover.has("ref") else {})
		if not info.is_empty():
			_draw_tooltip(str(info["ref"]), int(info["i"]))


func _panel(r: Rect2) -> void:
	UiDraw.nine(_root, art.texture("ui.panel"), art.frame_rect("ui.panel", 0), art.slice_ltrb("ui.panel"), SR(r), SCALE,
		Color.WHITE, PANEL_ALPHA)


func _button(key: String, label: String, enabled := true) -> void:
	var r: Rect2 = _buttons()[key]
	var st := 3 if not enabled else (2 if (_hover.get("button") == key and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)) else (1 if _hover.get("button") == key else 0))
	UiDraw.nine(_root, art.texture("ui.button"), art.frame_rect("ui.button", st), art.slice_ltrb("ui.button"), SR(r), SCALE)
	_text(S(r.position) + Vector2(0, r.size.y * SCALE - 7), label, GameFont.BODY_PX, TEXT if enabled else TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x * SCALE)


func _tab(key: String, label: String, on: bool) -> void:
	var r: Rect2 = _buttons()[key]
	UiDraw.nine(_root, art.texture("ui.tab"), art.frame_rect("ui.tab", 1 if on else 0), art.slice_ltrb("ui.tab"), SR(r), SCALE)
	_text(S(r.position) + Vector2(0, r.size.y * SCALE - 7), label, GameFont.BODY_PX, TEXT if on else TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x * SCALE)


func _draw_bag() -> void:
	_panel(BAG_RECT)
	_tab("tab_carry", "随身背包", tab == "carry")
	_tab("tab_bag", "储物袋", tab == "bag")
	var c := _container(tab)
	if c != null:
		_text(S(BAG_RECT.position + Vector2(122, 19)), "%d / %d" % [c.size() - c.free_slots(), c.size()], GameFont.BODY_PX, TEXT)
	var waiting := actor.cultivation.inventory.pending.size()
	if waiting > 0:
		_text(S(BAG_RECT.position + Vector2(158, 19)), "待领 %d 类" % waiting, GameFont.BODY_PX, WARN)
	_button("sort", "一键整理")
	_button("craft", "制作")
	for s: Array in _slots():
		if s[0] == tab:
			_draw_slot(str(s[0]), int(s[1]), s[2])
	if _status_left > 0.0:
		_text(S(BAG_RECT.position + Vector2(8, BAG_RECT.size.y + 14)), status_text, GameFont.BODY_PX, WARN)


func _draw_chest() -> void:
	_panel(CHEST_RECT)
	var c := _container(chest_ref)
	if c == null:
		return
	_text(S(CHEST_RECT.position + Vector2(10, 19)), "岩匣   %d / %d" % [c.size() - c.free_slots(), c.size()], GameFont.BODY_PX, TEXT)
	_button("take_all", "全部取回", not c.is_empty())
	_close_button("chest_close")
	for s: Array in _slots():
		if s[0] == chest_ref:
			_draw_slot(str(s[0]), int(s[1]), s[2])


func _close_button(key: String) -> void:
	var r: Rect2 = _buttons()[key]
	UiDraw.blit(_root, art.texture("ui.close"), art.frame_rect("ui.close", 1 if _hover.get("button") == key else 0), S(r.position), SCALE)


func _draw_equip() -> void:
	_panel(EQUIP_RECT)
	var head := Rect2(EQUIP_RECT.position + Vector2(5, 5), Vector2(EQUIP_RECT.size.x - 10, 16))
	UiDraw.nine(_root, art.texture("ui.panel_header"), art.frame_rect("ui.panel_header", 0), art.slice_ltrb("ui.panel_header"), SR(head), SCALE)
	_text(S(head.position + Vector2(10, 13)), "装备", GameFont.BODY_PX, TEXT)
	_close_button("equip_close")
	_text(S(Vector2(EQUIP_LEFT_X, EQUIP_TOP - 6)), "衣装", GameFont.BODY_PX, TEXT_DIM)
	_text(S(Vector2(EQUIP_RIGHT_X, EQUIP_TOP - 6)), "法器", GameFont.BODY_PX, TEXT_DIM)
	# 立像框原寸 64×80，里面画主角当前外观的待机第一帧
	UiDraw.blit(_root, art.texture("ui.portrait_frame"), art.frame_rect("ui.portrait_frame", 0), S(PORTRAIT_TL), SCALE)
	var idle := (skin.prefix() if skin != null else "char.player.") + "idle"
	if art.has(idle):
		var src := art.frame_rect(idle, 0)
		UiDraw.blit(_root, skin.texture(idle) if skin != null else art.texture(idle), src, S(PORTRAIT_TL + Vector2(4, 10)), SCALE)
	_text(S(PORTRAIT_TL + Vector2(0, 74)), Look.outfit_name(skin.look["outfit"]) if skin != null else "红绫", GameFont.BODY_PX, TEXT, HORIZONTAL_ALIGNMENT_CENTER, 64 * SCALE)
	_text(S(PORTRAIT_TL + Vector2(-8, 98)), rank_text, GameFont.BODY_PX, TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER, 80 * SCALE)
	var worn := 0
	var total := 0
	for s: Array in _slots():
		if str(s[0]).begins_with("equip:"):
			_draw_slot(str(s[0]), int(s[1]), s[2])
			total += 1
			var c := _container(str(s[0]))
			if c != null and c.at(int(s[1])) != null:
				worn += 1
	_text(S(EQUIP_RECT.position + Vector2(8, EQUIP_RECT.size.y - 8)), "已穿戴 %d / %d" % [worn, total], GameFont.BODY_PX, TEXT_DIM)


## 格子状态：0 普通、1 悬停、2 选中（固定详情）、3 禁用、4 待领取（ui.slot 帧序）
func slot_state(ref: String, i: int) -> int:
	if _pinned.get("ref") == ref and _pinned.get("i") == i:
		return 2
	if _hover.get("ref") == ref and _hover.get("i") == i:
		return 1
	return 0


func _draw_slot(ref: String, i: int, r: Rect2) -> void:
	var at := S(r.position)
	UiDraw.blit(_root, art.texture("ui.slot"), art.frame_rect("ui.slot", slot_state(ref, i)), at, SCALE)
	var c := _container(ref)
	var stack := c.at(i) if c != null and i < c.size() else null
	if stack == null:
		if ref.begins_with("equip:") and art.has("ui.equip_empty"):
			var k := ["apparel", "artifact", "storage"].find(ref.trim_prefix("equip:"))
			if k >= 0:
				UiDraw.blit(_root, art.texture("ui.equip_empty"), art.frame_rect("ui.equip_empty", k), at + Vector2.ONE * 2 * SCALE, SCALE)
		return
	if _dragging and _press.get("ref") == ref and _press.get("i") == i:
		return
	_draw_icon(stack.id, at)
	if stack.count > 1:
		_text(at + Vector2(SLOT * SCALE - 44, SLOT * SCALE - 4), str(stack.count), GameFont.DIGIT_PX, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 40)


## 24×24 图标放进 28×28 格内四周各留 2；物品还没有正式图标时写名字的第一个字（文字由游戏绘制）。
func _draw_icon(id: String, slot_tl: Vector2) -> void:
	if art.has(id):
		UiDraw.blit(_root, art.texture(id), art.frame_rect(id, 0), slot_tl + Vector2.ONE * 2 * SCALE, SCALE)
	else:
		var n := data.text(id) if data != null else id
		_text(slot_tl + Vector2(0, SLOT * SCALE * 0.5 + 9), n.left(1), GameFont.BODY_PX, TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER, SLOT * SCALE)


func _draw_drag() -> void:
	var c := _container(str(_press["ref"]))
	var stack := c.at(int(_press["i"])) if c != null else null
	if stack == null:
		return
	var tl := (_mouse - Vector2.ONE * SLOT * SCALE * 0.5).round()
	UiDraw.blit(_root, art.texture("ui.drag_ghost"), art.frame_rect("ui.drag_ghost", 0), tl, SCALE)
	_draw_icon(stack.id, tl)


func _draw_tooltip(ref: String, i: int) -> void:
	var c := _container(ref)
	if c == null or i >= c.size() or c.at(i) == null:
		return
	var st := c.at(i)
	var cat := actor.cultivation.inventory.catalog
	var lines: PackedStringArray = [data.text(st.id) if data != null else st.id]
	var kind := cat.category(st.id)
	var kind_text: String = {"lingshi": "灵石", "material": "材料", "equipment": "装备", "container": "储物", "placeable": "可放置",
		"consumable": "消耗品", "block": "方块"}.get(kind, kind)
	lines.append("%s   数量 %d / %d" % [kind_text, st.count, cat.stack_max(st.id)])
	var eq := cat.equip_slot(st.id)
	if eq != "":
		lines.append("可装备：%s" % (data.text("equip." + eq) if data != null else eq))
	if st.contents != null:
		lines.append("内有 %d / %d 格" % [st.contents.size() - st.contents.free_slots(), st.contents.size()])
	lines.append("右键：" + _quick_hint(ref, st.id))
	var w := 230.0
	var h := 10.0 + lines.size() * 14.0
	var anchor := _mouse / SCALE + Vector2(12, 12)
	var vp := _root.get_viewport_rect().size / SCALE
	anchor.x = minf(anchor.x, vp.x - w - 4)
	anchor.y = minf(anchor.y, vp.y - h - 4)
	var r := Rect2(anchor, Vector2(w, h))
	UiDraw.nine(_root, art.texture("ui.tooltip"), art.frame_rect("ui.tooltip", 0), art.slice_ltrb("ui.tooltip"), SR(r), SCALE,
		Color.WHITE, minf(1.0, PANEL_ALPHA + 0.1))
	for k in lines.size():
		_text(S(r.position + Vector2(7, 15 + 14 * k)), lines[k], GameFont.BODY_PX, TEXT if k == 0 else TEXT_DIM)


func _quick_hint(ref: String, id: String) -> String:
	if ref.begins_with("equip:"):
		return "卸下"
	if ref == chest_ref:
		return "取到随身包"
	if chest_ref != "":
		return "放进岩匣"
	if actor.cultivation.inventory.catalog.equip_slot(id) != "":
		return "装备"
	if actor.cultivation.is_pill(id):
		return "服用"
	if ref == "carry" and _container("bag") != null:
		return "放进储物袋"
	if ref == "bag":
		return "取到随身包"
	return "—"


func _text(pos: Vector2, s: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var font := GameFont.DIGIT if size == GameFont.DIGIT_PX else (GameFont.TITLE if size == GameFont.TITLE_PX else GameFont.BODY)
	_root.draw_string_outline(font, pos, s, align, width, size, 4, SHADOW)
	_root.draw_string(font, pos, s, align, width, size, col)
