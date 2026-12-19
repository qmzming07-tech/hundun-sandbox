class_name BuildShape
extends RefCounted
## 建造工具的形状（B2b，规格书第 2 章“建造支持逐格、线、矩形、圆、替换、整体移动、蓝图复用”）。纯几何，不碰世界。
##
## 输出可视坐标（未按世界环绕取模），可能含重复格；去重、按环绕规整与计费由模拟层的建造计划负责
## （跨接缝的同一格只算一次）。任何形状最多 MAX_CELLS 格，超出返回空数组（界面提示“范围太大”）。

const MAX_CELLS := 4096

enum Tool { SINGLE, LINE, RECT, RECT_OUTLINE, CIRCLE }


## a 到 b 的直线（含两端，8 连通 Bresenham）。
static func line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var dx := absi(b.x - a.x)
	var dy := -absi(b.y - a.y)
	if dx - dy + 1 > MAX_CELLS:
		return out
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


## a、b 为对角的矩形；filled 为 false 时只要边框。
static func rect(a: Vector2i, b: Vector2i, filled: bool = true) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var x0 := mini(a.x, b.x)
	var x1 := maxi(a.x, b.x)
	var y0 := mini(a.y, b.y)
	var y1 := maxi(a.y, b.y)
	if (x1 - x0 + 1) * (y1 - y0 + 1) > MAX_CELLS:
		return out
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if filled or x == x0 or x == x1 or y == y0 or y == y1:
				out.append(Vector2i(x, y))
	return out


## 以 center 为圆心、经过 edge 的实心圆（格心距离 <= 半径 + 0.5）。
static func circle(center: Vector2i, edge: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r := Vector2(edge - center).length()
	var ri := ceili(r)
	if (2 * ri + 1) * (2 * ri + 1) > MAX_CELLS:
		return out
	for y in range(-ri, ri + 1):
		for x in range(-ri, ri + 1):
			if Vector2(x, y).length() <= r + 0.5:
				out.append(center + Vector2i(x, y))
	return out


## 按工具从拖动起点 a、终点 b 取格子。
static func cells(tool: Tool, a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	match tool:
		Tool.SINGLE:
			return [b] as Array[Vector2i]
		Tool.LINE:
			return line(a, b)
		Tool.RECT:
			return rect(a, b, true)
		Tool.RECT_OUTLINE:
			return rect(a, b, false)
		Tool.CIRCLE:
			return circle(a, b)
	return [] as Array[Vector2i]
