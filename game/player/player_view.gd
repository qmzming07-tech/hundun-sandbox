class_name PlayerView
extends Node2D
## 色块主角。position 由 main 设为插值后的可视位置（像素，左上角）。
## 接缝附近镜头能同时看到接缝两侧时，按 WorldShape.aliases_in_range 在另一侧画幽灵副本。

# 只用调色板颜色：超凡金光 / 灵光 / 焦炭
const BODY_COLOR := Color("#ffe6a0")
const FLY_COLOR := Color("#8ce0c8")
const OUTLINE := Color("#1f1a18")

var size_px := Vector2(20, 44)
var flying := false
var shape: WorldShape
## 镜头可见范围（像素），用于决定要不要画幽灵副本
var view_rect := Rect2()


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if shape == null:
		return
	var w_px := float(shape.width_cells * TileSetFactory.TILE_PX)
	var x := position.x
	var offsets: Array[float] = [0.0]
	for alias in shape.aliases_in_range(x / TileSetFactory.TILE_PX,
			(view_rect.position.x - size_px.x) / TileSetFactory.TILE_PX, view_rect.end.x / TileSetFactory.TILE_PX):
		var off := alias * TileSetFactory.TILE_PX - x
		if absf(off) > 0.5 and absf(absf(off) - w_px) < 1.0:
			offsets.append(off)
	for off in offsets:
		var r := Rect2(Vector2(off, 0), size_px)
		draw_rect(r, FLY_COLOR if flying else BODY_COLOR)
		draw_rect(r, OUTLINE, false, 2.0)
		# 朝向无关的“眼睛”，方便看出色块在动
		draw_rect(Rect2(Vector2(off + size_px.x * 0.55, 8), Vector2(5, 5)), OUTLINE)
