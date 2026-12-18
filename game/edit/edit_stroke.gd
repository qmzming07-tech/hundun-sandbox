class_name EditStroke
extends RefCounted
## 鼠标挖掘 / 放置的“笔画”：记录按下时的点击和按住拖动经过的格子，保证不漏格。
##
## - 点击在输入事件里登记（press_at），即使按下与松开落在同一帧也不会丢。
## - 按住拖动时，每帧把上一帧光标所在格到本帧所在格之间经过的格子全部补上（cells_between）。
## - 同一笔画里同一格只交出一次（阶段 3 试玩反馈 bug 1）：按住不动、或拖动时上一帧的终点，
##   都不会再交出，否则打不动的封岩、敌人会每帧算一次新的出手、每帧扣灵机。松开或重新按下开始新的笔画。
## 格坐标都是可视坐标（未取模），交给 WorldGrid 时由它取模。

var _clicks: Array[Vector2i] = []
## 本笔画已经交出过的格子
var _done: Dictionary = {}
var _last := Vector2i.ZERO
var _dragging := false


func press_at(cell: Vector2i) -> void:
	if _clicks.is_empty():
		_done.clear()  # 新的一次按下：新的笔画
	_clicks.append(cell)


## 每帧调用一次：held 为该按键当前是否按住，cursor 为当前光标格。返回本帧要处理的格子（按经过顺序）。
func collect(held: bool, cursor: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in _clicks:
		_take(c, out)
		_last = c
		_dragging = true
	_clicks.clear()
	if held and _dragging:
		for c in cells_between(_last, cursor):
			_take(c, out)
		_last = cursor
	elif held:
		_done.clear()
		_take(cursor, out)
		_last = cursor
		_dragging = true
	else:
		_dragging = false
		_done.clear()
	return out


func _take(c: Vector2i, out: Array[Vector2i]) -> void:
	if not _done.has(c):
		_done[c] = true
		out.append(c)


## 从 a 到 b（含两端）经过的格子，8 连通的 Bresenham 直线。
static func cells_between(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var dx := absi(b.x - a.x)
	var dy := -absi(b.y - a.y)
	var sx := 1 if a.x < b.x else -1
	var sy := 1 if a.y < b.y else -1
	var err := dx + dy
	var p := a
	while true:
		out.append(p)
		if p == b:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			p.x += sx
		if e2 <= dx:
			err += dx
			p.y += sy
	return out
