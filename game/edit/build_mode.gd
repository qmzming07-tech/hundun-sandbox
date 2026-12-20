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
## 待确认计划实际依据的点（拖动起点与终点、移动的选区两端与目标、蓝图原点）。松开与确认时都按角色
## 当时的位置重新检查这些点是否都在建造距离内（审查 0018 F4）。
var _pend_points: Array[Vector2i] = []
## 整体移动选区的两端（第二步定目标时一起检查）
var _move_points: Array[Vector2i] = []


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
	said.emit("建造模式：%s（T 换工具 · Q 换材料 · 左键拖动预览、再点确认 · 右键取消 · 逐格工具右键点设施拆除 · G 退出）" % _status() if visible else "退出建造模式")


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
	end_far = false
	_move_cells.clear()
	_move_points.clear()
	_pend_points.clear()
	queue_redraw()


## 换世界或读入角色成功后调用：取消所有交互状态（拖动、移动第二步、待确认计划），保护区归属换成当前角色，
## 蓝图序号回到第一张（旧序号可能指向上一个角色的蓝图表）。只在成功后调用，读档失败保持原状（审查 0018 F5）。
func rebind(p_owner: String) -> void:
	cancel()
	owner_id = p_owner
	bp_index = 0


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


## 计划依据的点是否都还在建造距离内（按环形最短距离，接缝两侧都算）。
func _points_in_reach(points: Array[Vector2i]) -> bool:
	for c in points:
		if not _in_reach(c):
			return false
	return true


## 左键按下。有待确认的计划时，这一下就是确认：点在哪里都只执行那份计划，按计划自己的点检查距离。
func press(cell: Vector2i) -> void:
	if pending != null:
		_confirm()
		return
	if not _in_reach(cell):
		said.emit("太远了（建造距离 %d 格）" % int(REACH))
		return
	if tool == T.SINGLE:
		var why := session.place_item(actor, cell, item(), owner_id)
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
	if not _in_reach(_anchor) or not _in_reach(cell):
		# 起点或松开处超出建造距离：整次拖动作废，不生成选区、不写入（审查 0018 F4、0019 F2）
		cancel()
		said.emit("太远了：拖动的%s超出建造距离 %d 格（什么都没做）" % ["起点" if not _in_reach(_anchor) else "终点", int(REACH)])
		return
	var end := cell
	end_far = false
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
			_move_points = [_anchor, end]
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
		return
	# 逐格工具右键点设施或岩匣：拆除，物品收回随身包（B2c1；岩匣只拆空的）
	if tool == T.SINGLE and session.occupied(cell):
		if not _in_reach(cell):
			said.emit("太远了（建造距离 %d 格）" % int(REACH))
			return
		var why := session.placer.dismantle(actor, cell)
		said.emit("已拆除，收回随身包" if why == "" else "拆不了：%s" % reason_text(why))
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
			_pend_points = _move_points.duplicate()
			_pend_points.append(hover)
		elif tool == T.PASTE:
			_plan_paste(hover)
	queue_redraw()


func _update_drag(cell: Vector2i) -> void:
	# 拖到建造距离外时预览停在起点并标出“终点太远”，松开会作废（审查 0019 F2）
	end_far = not _in_reach(cell)
	var end := _anchor if end_far else cell
	var cells := BuildShape.cells(_shape_tool(), _anchor, end)
	_pend_points = [_anchor, end]
	match tool:
		T.CAPTURE, T.ZONE, T.MOVE:
			pending = null
			_drag_cells = cells
		T.REPLACE:
			pending = session.builder.plan_place(actor, cells, item(), true)
		_:
			pending = session.builder.plan_place(actor, cells, item(), false)


var _drag_cells: Array[Vector2i] = []
## 拖动中光标超出建造距离（预览显示，松开即作废）
var end_far := false


func _plan_paste(origin: Vector2i) -> void:
	var bp := blueprint()
	pending = session.builder.plan_paste(actor, bp, origin, mirror) if bp != null else null
	_pend_points = [origin]


## 换材料、换蓝图、切镜像后按**当前**选择重算待确认计划，保留选区或原点（审查 0018 F3：不能沿用旧意图）。
func _refresh_pending() -> void:
	if pending == null:
		return
	match pending.kind:
		"place", "replace":
			pending = session.builder.plan_place(actor, pending.cells_in, item(), pending.kind == "replace")
		"paste":
			_plan_paste(pending.origin)
		_:
			pending = session.builder._compute(actor, pending.intent())
	queue_redraw()


func _confirm() -> void:
	var p := pending
	if not _points_in_reach(_pend_points):
		said.emit("太远了：这次建造的范围已超出建造距离 %d 格，走近再确认（什么都没扣）" % int(REACH))
		queue_redraw()
		return
	var err := session.builder.commit(actor, p)
	if err == "":
		said.emit("已建造 %d 格，消耗 %s%s%s" % [p.writes.size(), cost_text(p.cost, data),
			("，收回 " + cost_text(p.refund, data)) if not p.refund.is_empty() else "",
			("，跳过 %d 格%s" % [_skipped_total(p), skipped_text(p)]) if not p.skipped.is_empty() else ""])
		pending = null
		_move_cells.clear()
		_move_points.clear()
		_pend_points.clear()
	else:
		said.emit("没有建成：%s%s%s（什么都没扣）" % [reason_text(err), ("，缺 " + cost_text(p.short, data)) if not p.short.is_empty() else "",
			("，跳过 %d 格%s" % [_skipped_total(p), skipped_text(p)]) if not p.skipped.is_empty() else ""])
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
	"space": "随身包放不下", "facility": "有设施", "no_floor": "下面要有实心方块承托",
	"not_world": "不能放进世界", "nothing_here": "这里没有设施", "not_empty": "岩匣里还有东西，先取出来",
	"register_failed": "登记失败", "ids_exhausted": "这个世界的设施编号已用尽", "gather": "有产物的方块要先化尘采集", "write_failed": "写入失败", "too_big": "范围太大",
}


static func reason_text(why: String) -> String:
	return str(REASONS.get(why, why))


## 预览面板的一行文字（主场景调试面板显示）。
func summary() -> String:
	if not visible:
		return ""
	var s := "建造：" + _status()
	if _dragging and end_far:
		s += "   ✗ 终点超出建造距离 %d 格，松开会作废" % int(REACH)
	if pending != null:
		s += "   落块 %d、跳过 %d%s   消耗 %s" % [pending.writes.size(), _skipped_total(pending), skipped_text(pending),
			cost_text(pending.cost, data)]
		if not pending.refund.is_empty():
			s += "   收回 %s" % cost_text(pending.refund, data)
		if pending.error != "":
			s += "   ✗ %s%s" % [reason_text(pending.error), ("，缺 " + cost_text(pending.short, data)) if not pending.short.is_empty() else ""]
		else:
			s += "   左键确认 / 右键取消"
	return s


## 按原因列出跳过的格数，如“（有产物的方块要先化尘采集 3、已是同种方块 2）”；没有跳过时为空（审查 0019 F3）。
static func skipped_text(p: BuildPlan) -> String:
	if p.skipped.is_empty():
		return ""
	var keys := p.skipped.keys()
	keys.sort()
	# 需要玩家另做一步的原因排在前面
	if keys.has(Builder.GATHER):
		keys.erase(Builder.GATHER)
		keys.push_front(Builder.GATHER)
	var parts: PackedStringArray = []
	for k: String in keys:
		parts.append("%s %d" % [reason_text(k), int(p.skipped[k])])
	return "（%s）" % "、".join(parts)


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
