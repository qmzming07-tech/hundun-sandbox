class_name FacilityView
extends Node2D
## 设施与世界容器的灰盒画法（B2c1）：岩匣画成带盖的石箱，引灵灯画成灯座加柔光（照亮半径按物品表 places.light），
## 归息台画成石台。正式素材以后按 art/manifest.json 登记接入（类别 fac.）。照明只是表现层的光晕，规则层不读它。
## 坐标为像素（可视坐标），x 按最短路搬到镜头这一侧，接缝两侧都看得到。

const TILE := 16.0
const OUTLINE := Color("#1f1a18")
const STONE := Color("#8a7d72")
const STONE_DARK := Color("#5e544d")
const LAMP := Color("#f2d27a")
const ALTAR := Color("#9fb5ad")

var facilities: WorldFacilities
var containers: WorldContainers
## 材料产地（B2c2）：按种类画草丛、露滴、羽毛，存量越多画得越满，采空只剩根
var sources: WorldSources
const SOURCE_COLORS := {
	"source.tough_grass": Color("#7fa65a"),
	"source.condensed_dew": Color("#8cc6e0"),
	"source.wind_plume": Color("#e8e2d0"),
	"source.hard_thorn": Color("#c8a26b"),
}
const ROOT := Color("#6b5640")
var shape: WorldShape
## 镜头中心 x（像素，可视坐标）
var camera_x := 0.0


func _process(_delta: float) -> void:
	queue_redraw()


func _px(cell: Vector2i) -> Vector2:
	var p := Vector2(cell) * TILE
	var w_px := float(shape.width_cells) * TILE
	p.x = camera_x + wrapf(p.x - camera_x, -w_px * 0.5, w_px * 0.5)
	return p


func _draw() -> void:
	if shape == null:
		return
	if sources != null:
		_draw_sources()
	if containers != null:
		for e in containers.entries():
			# 占地按登记（岩匣 2×1；2×1 之前放下的旧岩匣 1×1）
			var p := _px(e.cell)
			var w := float(e.size.x) * TILE
			draw_rect(Rect2(p + Vector2(1, 5), Vector2(w - 2, 11)), STONE)
			draw_rect(Rect2(p + Vector2(0, 3), Vector2(w, 4)), STONE_DARK)
			draw_rect(Rect2(p + Vector2(1, 3), Vector2(w - 2, 13)), OUTLINE, false, 1.0)
	if facilities == null:
		return
	var flicker := 0.9 + 0.1 * sin(Time.get_ticks_msec() / 180.0)
	for e in facilities.entries():
		var p := _px(e.cell)
		var r := e.light_radius(facilities.catalog)
		if r > 0.0:
			var c := p + Vector2(8, 6)
			for i in 4:
				var k := 1.0 - float(i) / 4.0
				draw_circle(c, r * TILE * k * flicker, Color(LAMP, 0.05 + 0.03 * i))
			draw_rect(Rect2(p + Vector2(5, 9), Vector2(6, 7)), STONE_DARK)
			draw_circle(c, 3.5, LAMP)
			draw_arc(c, 3.5, 0.0, TAU, 12, OUTLINE, 1.0)
		elif e.is_respawn(facilities.catalog):
			var size := Vector2(e.size) * TILE
			draw_rect(Rect2(p + Vector2(0, size.y - 6), Vector2(size.x, 6)), STONE)
			draw_rect(Rect2(p + Vector2(3, size.y - 11), Vector2(size.x - 6, 5)), ALTAR)
			draw_rect(Rect2(p + Vector2(0, size.y - 11), Vector2(size.x, 11)), OUTLINE, false, 1.0)
		else:
			draw_rect(Rect2(p, Vector2(e.size) * TILE), STONE, false, 1.0)


func _draw_sources() -> void:
	var view_half := 1200.0
	for e in sources.entries():
		var p := _px(e.cell)
		if absf(p.x - camera_x) > view_half:
			continue
		var k := sources.kind_of(e)
		if k == null:
			continue
		var col: Color = SOURCE_COLORS.get(e.kind, Color.WHITE)
		var base := p + Vector2(8, 16)
		if e.stock <= 0:
			draw_rect(Rect2(base + Vector2(-2, -2), Vector2(4, 2)), ROOT)
			continue
		var fill := float(e.stock) / float(k.stock_max)
		match k.placement:
			"surface":
				for i in 2 + e.stock:
					var x := -5.0 + 10.0 * float(i) / float(1 + e.stock)
					draw_line(base + Vector2(x, 0), base + Vector2(x * 1.3, -5.0 - 6.0 * fill), col, 1.5)
			"ceiling":
				var top := p + Vector2(8, 1)
				draw_circle(top + Vector2(0, 3.0 + 3.0 * fill), 2.0 + 1.5 * fill, Color(col, 0.9))
				draw_line(top, top + Vector2(0, 3), Color(col, 0.6), 1.0)
			_:
				draw_line(base + Vector2(-4, -2), base + Vector2(4, -12), col, 2.0)
				draw_line(base + Vector2(-2, -5), base + Vector2(2, -9), OUTLINE, 1.0)
