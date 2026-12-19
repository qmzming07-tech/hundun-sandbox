class_name Blueprint
extends RefCounted
## 蓝图（B2b，规格书第 2 章“蓝图存结构，不复制容器内容、角色物品和首领奖励”）。
##
## 只存结构：相对左上角的格子与方块 id（字符串，跨版本稳定）。不存墙、不存世界容器、不存任何物品，
## 所以复用蓝图时每一格都要按实际落块从随身包扣材料（模拟层的建造计划负责），不可能借蓝图复制东西。
## 随角色档保存（跟着角色走，换世界也能复用自己的蓝图）。

## 一张蓝图最多多少格、多大
const MAX_CELLS := 4096
const MAX_SIZE := 256
const MAX_NAME := 32

var name := ""
## [[dx, dy, "tile.id"], ...]，dx、dy 从 0 起，按 (dy, dx) 排序、无重复
var cells: Array = []
var size := Vector2i.ZERO


## 从 (可视坐标 -> 方块 id) 建蓝图：以最小外接矩形左上角为原点。空表返回 null。
static func capture(p_name: String, tiles: Dictionary) -> Blueprint:
	if tiles.is_empty() or tiles.size() > MAX_CELLS:
		return null
	var x0 := 1 << 30
	var y0 := 1 << 30
	var x1 := -(1 << 30)
	var y1 := -(1 << 30)
	for c: Vector2i in tiles:
		x0 = mini(x0, c.x)
		y0 = mini(y0, c.y)
		x1 = maxi(x1, c.x)
		y1 = maxi(y1, c.y)
	if x1 - x0 + 1 > MAX_SIZE or y1 - y0 + 1 > MAX_SIZE:
		return null
	var bp := Blueprint.new()
	bp.name = p_name.substr(0, MAX_NAME)
	bp.size = Vector2i(x1 - x0 + 1, y1 - y0 + 1)
	for c: Vector2i in tiles:
		bp.cells.append([c.x - x0, c.y - y0, str(tiles[c])])
	bp._sort()
	return bp


func _sort() -> void:
	cells.sort_custom(func(a: Array, b: Array) -> bool:
		return a[1] < b[1] if a[1] != b[1] else a[0] < b[0])


## 放到 origin（左上角，可视坐标）时各格：可视坐标 -> 方块 id。mirror 为左右镜像。
func placed_at(origin: Vector2i, mirror: bool = false) -> Dictionary:
	var out := {}
	for e: Array in cells:
		var dx: int = e[0]
		if mirror:
			dx = size.x - 1 - dx
		out[origin + Vector2i(dx, int(e[1]))] = str(e[2])
	return out


func to_dict() -> Dictionary:
	return {"name": name, "w": size.x, "h": size.y, "cells": cells.duplicate(true)}


static func _int(v: Variant) -> Variant:
	if not (typeof(v) in [TYPE_INT, TYPE_FLOAT]):
		return null
	var f := float(v)
	if not is_finite(f) or f != floorf(f):
		return null
	return int(f)


## 严格读档：任何字段不合法都返回错误，不修补。known_tile(id) -> bool 判断方块 id 是否存在于当前数据。
static func from_dict(d: Variant, known_tile: Callable) -> Array:
	if typeof(d) != TYPE_DICTIONARY:
		return [null, "蓝图不是对象"]
	var bp := Blueprint.new()
	if typeof(d.get("name")) != TYPE_STRING:
		return [null, "蓝图缺少名称"]
	bp.name = str(d["name"]).substr(0, MAX_NAME)
	var w: Variant = _int(d.get("w"))
	var h: Variant = _int(d.get("h"))
	if w == null or h == null or int(w) < 1 or int(h) < 1 or int(w) > MAX_SIZE or int(h) > MAX_SIZE:
		return [null, "蓝图 %s 的尺寸不合法" % bp.name]
	bp.size = Vector2i(int(w), int(h))
	var list: Variant = d.get("cells")
	if typeof(list) != TYPE_ARRAY or (list as Array).is_empty() or (list as Array).size() > MAX_CELLS:
		return [null, "蓝图 %s 的格子表不合法" % bp.name]
	var seen := {}
	for e: Variant in list:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 3 or typeof(e[2]) != TYPE_STRING:
			return [null, "蓝图 %s 有格式错误的格子" % bp.name]
		var dx: Variant = _int(e[0])
		var dy: Variant = _int(e[1])
		if dx == null or dy == null or int(dx) < 0 or int(dy) < 0 or int(dx) >= bp.size.x or int(dy) >= bp.size.y:
			return [null, "蓝图 %s 的格子越出尺寸" % bp.name]
		var key := Vector2i(int(dx), int(dy))
		if seen.has(key):
			return [null, "蓝图 %s 的格子重复" % bp.name]
		seen[key] = true
		if not bool(known_tile.call(str(e[2]))):
			return [null, "蓝图 %s 用到当前数据里没有的方块 %s" % [bp.name, str(e[2])]]
		bp.cells.append([int(dx), int(dy), str(e[2])])
	bp._sort()
	return [bp, ""]
