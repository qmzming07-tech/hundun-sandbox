class_name DropsView
extends Node2D
## 世界掉落的灰盒画法（B1）：每堆一个小菱形，颜色按类别，旁边写件数。正式素材以后按 art/manifest.json 登记接入。
## 坐标为像素（可视坐标），x 按最短路搬到镜头这一侧，接缝两侧都看得到。

const TILE := 16.0
const COLORS := {
	"lingshi": Color("#3fa596"),
	"material": Color("#a8978a"),
}
const DEFAULT_COLOR := Color("#c9bba9")
const OUTLINE := Color("#1f1a18")

var character_id := ""
var world := ""
var drops: WorldDrops
var shape: WorldShape
## 镜头中心 x（像素，可视坐标）
var camera_x := 0.0


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if drops == null or shape == null:
		return
	var w_px := float(shape.width_cells) * TILE
	var bob := sin(Time.get_ticks_msec() / 300.0) * 1.5
	var font := ThemeDB.fallback_font
	for e in drops.entries():
		if e.category == WorldDrops.DEATH and (character_id != e.owner or world != e.world):
			continue
		var p := (Vector2(e.cell) + Vector2(0.5, 0.5)) * TILE
		p.x = camera_x + wrapf(p.x - camera_x, -w_px * 0.5, w_px * 0.5)
		p.y += bob
		var col: Color = COLORS.get(e.category, DEFAULT_COLOR)
		if e.category == WorldDrops.DEATH:
			col = Color("#ffd481")
			draw_arc(p, 10, 0, TAU, 24, col, 1.5)
		var pts := PackedVector2Array([p + Vector2(0, -5), p + Vector2(5, 0), p + Vector2(0, 5), p + Vector2(-5, 0)])
		draw_colored_polygon(pts, col)
		pts.append(pts[0])
		draw_polyline(pts, OUTLINE, 1.0)
		var n := e.total()
		if n > 1:
			draw_string(font, p + Vector2(6, -4), str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
