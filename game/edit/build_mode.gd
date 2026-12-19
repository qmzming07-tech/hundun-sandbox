class_name BuildMode
extends Node2D
## 建造模式（B2b，规格书第 2 章 G 建造）：先选工具与材料，再拖动预览，确认消耗，右键取消。
##
## G 开关；T 换工具；Q 换材料（放蓝图时换蓝图）；Y 镜像蓝图。规则全部在模拟层（Builder、ProtectZones），
## 这里只把鼠标整理成计划、画预览、在确认时提交。预览按当前世界算，提交时 Builder 会按同一意图重算一遍。
## 工具：逐格（按下即放）、线、矩形、矩形框、圆、替换（矩形）、整体移动、采集蓝图、放置蓝图、保护区。

signal said(text: String)

enum T { SINGLE, LINE, RECT, RECT_OUTLINE, CIRCLE, REPLACE, MOVE, CAPTURE, PASTE, ZONE }
const TOOL_NAMES := ["逐格", "线", "矩形", "矩形框", "圆", "替换", "整体移动", "采集蓝图", "放置蓝图", "保护区"]
## 建造的作用距离（格）：拖动起点与终点都要在这个距离内
const REACH := 24.0

const OK_COLOR := Color("#8ce0c8", 0.55)
const SKIP_COLOR := Color("#7a6a60", 0.35)
const BAD_COLOR := Color("#b83a1e", 0.6)
const ZONE_COLOR := Color("#c9a24a", 0.8)

var session: WorldSession
var actor: Actor
var data: WorldData
## 可放置物品 id（与主场景的 Q 列表同一份）
var items: Array[String] = []
var item_index := 0
var tool := T.SINGLE
var bp_index := 0
var mirror := false

var _anchor := Vector2i.ZERO
var _dragging := false
## 拖完等确认的计划（null：没有）
var pending: BuildPlan = null
## 整体移动：已选好的范围（第二步跟随光标定偏移）
var _move_cells: Array[Vector2i] = []
var _move_from := Vector2i.ZERO
var _hover := Vector2i.ZERO
var _px := 16.0


func setup(p_session: WorldSession, p_actor: Actor, p_data: WorldData, p_items: Array[String], tile_px: float) -> void:
	session = p_session
	actor = p_actor
	data = p_data
	items = p_items
	_px = tile_px
	visible = false
	z_index = 50


func active() -> bool:
	return visible


func toggle() -> void:
	visible = not visible
	cancel()
	said.emit("建造模式：%s（T 换工具 · Q 换材料 · 左键拖动预览、再点确认 · 右键取消 · G 退出）" % _status() if visible else "退出建造模式")


func item() -> String:
	return items[item_index] if not items.is_empty() else ""


func blueprint() -> Blueprint:
	var book := actor.blueprints
	return book.items[bp_index % book.size()] if book.size() > 0 else null


func _status() -> String:
	match tool:
		T.PASTE:
			var bp := blueprint()
			return "放置蓝图 · %s%s" % [bp.name if bp != null else "（还没有蓝图，先用采集蓝图）", " · 镜像" if mirror else ""]
		T.CAPTURE, T.ZONE, T.MOVE:
			return TOOL_NAMES[tool]
	return "%s · %s ×%d" % [TOOL_NAMES[tool], data.text(item()) if item() != "" else "-", actor.cultivation.inventory.consumable_count(item()) if item() != "" else 0]


func cycle_tool() -> void:
	tool = ((tool + 1) % TOOL_NAMES.size()) as T
	cancel()
	said.emit("建造工具：" + _status())


func cycle_item() -> void:
	if tool == T.PASTE:
		bp_index = (bp_index + 1) % maxi(1, actor.blueprints.size())
	elif not items.is_empty():
		item_index = (item_index + 1) % items.size()
	_refresh_pending()
	said.emit("建造：" + _status())


func toggle_mirror() -> void:
	mirror = not mirror
	_refresh_pending()
	said.emit("建造：" + _status())


func cancel() -> void:
	pending = null
	_dragging = false
	_move_cells.clear()
	queue_redraw()


func _in_reach(c: Vector2i) -> bool:
	return session.in_reach(actor, c, REACH)


func _shape_tool() -> BuildShape.Tool:
	match tool:
		T.LINE:
			return BuildShape.Tool.LINE
		T.RECT, T.REPLACE, T.MOVE, T.CAPTURE, T.ZONE:
			return BuildShape.Tool.RECT
		T.RECT_OUTLINE:
			return BuildShape.Tool.RECT_OUTLINE
		T.CIRCLE:
			return BuildShape.Tool.CIRCLE
	return BuildShape.Tool.SINGLE


## 左键按下。
func press(cell: Vector2i) -> void:
	if not _in_reach(cell):
		said.emit("太远了（建造距离 %d 格）" % int(REACH))
		return
	if pending != null:
		_confirm()
		return
	if tool == T.SINGLE:
		var why := session.place_item(actor, cell, item())
		if why != "":
			said.emit("放不了：%s" % reason_text(why))
		return
	if tool == T.PASTE:
		_plan_paste(cell)
		return
	_anchor = cell
	_dragging = true
	_update_drag(cell)


## 左键松开。
func release(cell: Vector2i) -> void:
	if not _dragging:
		return
	_dragging = false
	var end := cell if _in_reach(cell) else _anchor
	var cells := BuildShape.cells(_shape_tool(), _anchor, end)
	match tool:
		T.SINGLE, T.LINE, T.RECT, T.RECT_OUTLINE, T.CIRCLE, T.REPLACE:
			# 以松开处为终点重算（光标没动过时 update 不会重算）
			_update_drag(cell)
		T.CAPTURE:
			var bp := session.builder.capture(cells, "蓝图%d" % (actor.blueprints.size() + 1))
			pending = null
			if bp == null:
				said.emit("这片范围里没有可放置的方块，或范围太大")
			elif actor.blueprints.put(bp):
				bp_index = actor.blueprints.size() - 1
				said.emit("已存为%s（%d 格，T 切到“放置蓝图”复用）" % [bp.name, bp.cells.size()])
			else:
				said.emit("蓝图已满 %d 张" % BlueprintBook.MAX)
		T.ZONE:
			pending = null
			var err := session.zones.add(_anchor, end, session_owner())
			said.emit("已划定自伤保护区：全力化尘不会作用于其中（右键点保护区内删除）" if err == "" else "划定失败：" + err)
		T.MOVE:
			pending = null
			_move_cells = cells
			_move_from = end
			said.emit("已选 %d 格：移动光标定位置，左键确认，右键取消" % cells.size())
	queue_redraw()


## 右键：取消拖动或待确认的计划；保护区工具下删掉光标所在的保护区。
func cancel_or_remove(cell: Vector2i) -> void:
	if pending != null or _dragging or not _move_cells.is_empty():
		cancel()
		said.emit("已取消")
		return
	if tool == T.ZONE and session.zones.remove_at(cell, session_owner()):
		said.emit("已删除保护区")
		queue_redraw()


## 保护区的归属：当前角色（主场景设置）
var owner_id := ""


func session_owner() -> String:
	return owner_id


func update(hover: Vector2i) -> void:
	if not visible:
		return
	if hover != _hover:
		_hover = hover
		if _dragging:
			_update_drag(hover)
		elif not _move_cells.is_empty():
			pending = session.builder.plan_move(actor, _move_cells, hover - _move_from)
		elif tool == T.PASTE:
			_plan_paste(hover)
	queue_redraw()


func _update_drag(cell: Vector2i) -> void:
	var end := cell if _in_reach(cell) else _anchor
	var cells := BuildShape.cells(_shape_tool(), _anchor, end)
	match tool:
		T.CAPTURE, T.ZONE, T.MOVE:
			pending = null
			_drag_cells = cells
		T.REPLACE:
			pending = session.builder.plan_place(actor, cells, item(), true)
		_:
			pending = session.builder.plan_place(actor, cells, item(), false)


var _drag_cells: Array[Vector2i] = []


func _plan_paste(origin: Vector2i) -> void:
	var bp := blueprint()
	pending = session.builder.plan_paste(actor, bp, origin, mirror) if bp != null else null


func _refresh_pending() -> void:
	if pending != null:
		pending = session.builder._compute(actor, pending.intent())


func _confirm() -> void:
	var p := pending
	var err := session.builder.commit(actor, p)
	if err == "":
		said.emit("已建造 %d 格，消耗 %s%s" % [p.writes.size(), cost_text(p.cost, data), ("，收回 " + cost_text(p.refund, data)) if not p.refund.is_empty() else ""])
		pending = null
		_move_cells.clear()
	else:
		said.emit("没有建成：%s%s（什么都没扣）" % [reason_text(err), ("，缺 " + cost_text(p.short, data)) if not p.short.is_empty() else ""])
	queue_redraw()


static func cost_text(d: Dictionary, p_data: WorldData) -> String:
	if d.is_empty():
		return "无"
	var parts: PackedStringArray = []
	for id: String in d:
		parts.append("%s×%d" % [p_data.text(id), int(d[id])])
	return "、".join(parts)


const REASONS := {
	"no_item": "材料不够", "not_placeable": "这种物品不能放置", "out_of_world": "越出世界上下边界",
	"occupied": "那里已有方块", "body": "会压到人", "rank": "位格不足", "in_transaction": "正在进行别的库存操作",
	"nothing": "没有要改的格子", "same": "已是同种方块", "container": "有容器", "unbuildable": "蓝图里有不能放置的方块",
	"space": "随身包放不下换下来的东西", "write_failed": "写入失败", "too_big": "范围太大",
}


static func reason_text(why: String) -> String:
	return str(REASONS.get(why, why))


## 预览面板的一行文字（主场景调试面板显示）。
func summary() -> String:
	if not visible:
		return ""
	var s := "建造：" + _status()
	if pending != null:
		s += "   落块 %d、跳过 %d   消耗 %s" % [pending.writes.size(), _skipped_total(pending), cost_text(pending.cost, data)]
		if not pending.refund.is_empty():
			s += "   收回 %s" % cost_text(pending.refund, data)
		if pending.error != "":
			s += "   ✗ %s%s" % [reason_text(pending.error), ("，缺 " + cost_text(pending.short, data)) if not pending.short.is_empty() else ""]
		else:
			s += "   左键确认 / 右键取消"
	return s


static func _skipped_total(p: BuildPlan) -> int:
	var n := 0
	for k: String in p.skipped:
		n += int(p.skipped[k])
	return n


func _vis(k: Vector2i) -> Vector2:
	# 规整坐标换回光标附近的可视坐标
	var x := float(_hover.x) + session.grid.shape.delta_x(float(_hover.x), float(k.x))
	return Vector2(roundf(x), k.y) * _px


func _draw() -> void:
	if session == null or session.zones == null:
		return
	for z in session.zones.zones():
		var tl := _vis(Vector2i(z.x, z.y))
		draw_rect(Rect2(tl, Vector2(z.w, z.h) * _px), ZONE_COLOR, false, 2.0)
	if _dragging and tool in [T.CAPTURE, T.ZONE, T.MOVE]:
		for c in _drag_cells:
			draw_rect(Rect2(Vector2(c) * _px, Vector2.ONE * _px), OK_COLOR, false, 1.0)
	elif not _move_cells.is_empty() and pending == null:
		for c in _move_cells:
			draw_rect(Rect2(Vector2(c) * _px, Vector2.ONE * _px), OK_COLOR, false, 1.0)
	if pending == null:
		return
	var bad := pending.error != ""
	for k: Vector2i in pending.cell_reasons:
		var why := str(pending.cell_reasons[k])
		var col := OK_COLOR if why == "" else (SKIP_COLOR if why == Builder.SAME else BAD_COLOR)
		if why == "" and bad:
			col = BAD_COLOR
		var filled := why != ""
		draw_rect(Rect2(_vis(k), Vector2.ONE * _px), col, filled, -1.0 if filled else 1.0)
