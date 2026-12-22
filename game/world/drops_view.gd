class_name DropsView
extends Node2D
## 世界掉落的显示（第三批 C 组定稿）：按类别画堆——灵石晶簇、材料砂岩、其余成品包裹；灵石与材料 10 件起换大堆。
## 主角站在拾取范围内而这一堆仍收不进包（包满）时，堆顶显示空心包。拾取时从堆飞出光迹到胸口，再在胸口闪一下。
## 全部只读 WorldDrops 与主角位置：拾取是否成功由 WorldDrops.pickup 决定，这里只比较前后两帧的堆来出表现。
## 坐标为像素（可视坐标），x 按最短路搬到镜头这一侧，接缝两侧都看得到。缺素材时退回灰盒菱形。

const TILE := 16.0
const COLORS := {
	"lingshi": Color("#3fa596"),
	"material": Color("#a8978a"),
}
const DEFAULT_COLOR := Color("#c9bba9")
const OUTLINE := Color("#1f1a18")
## 灵石、材料从多少件起用大堆
const BIG_PILE := 10
## 光迹飞行速度（像素/秒）与最短、最长用时
const STREAK_SPEED := 160.0
const STREAK_MIN := 0.2
const STREAK_MAX := 0.5
const STREAK_ID := "fx.pickup_streak"
const FLASH_ID := "fx.pickup_flash"
const FULL_ID := "fx.drop.full"

var character_id := ""
var world := ""
var drops: WorldDrops
var shape: WorldShape
var art: ArtManifest
## 镜头中心 x（像素，可视坐标）
var camera_x := 0.0
## 主角身体中心（格，可视坐标）与胸口（像素），由 main 每帧写入
var player_center := Vector2.ZERO
var chest_px := Vector2.ZERO

var _prev: Dictionary = {}       # 堆 id -> [位置像素, 总数, 类别]
var _streaks: Array = []         # [起点像素, 已飞时间, 总时间, 行名]
var _flashes: Array = []         # [ArtClip, 行名]
var _time := 0.0


func _process(delta: float) -> void:
	advance(delta)
	queue_redraw()


## 推进并比较前后两帧的堆（可单测）。
func advance(delta: float) -> void:
	_time += delta
	var now := {}
	if drops != null and shape != null:
		for e in drops.entries():
			if visible_to_me(e):
				now[e.id] = [_pile_px(e.cell), e.total(), e.category]
	for id: String in _prev:
		var before: Array = _prev[id]
		var after_total := int((now[id] as Array)[1]) if now.has(id) else 0
		if after_total < int(before[1]) and _near(before[0]):
			_start_streak(before[0], _row_of(str(before[2])))
	_prev = now
	var fl: Array = []
	for f: Array in _flashes:
		var c: ArtClip = f[0]
		c.advance(delta)
		if not c.finished():
			fl.append(f)
	_flashes = fl
	var keep: Array = []
	for s: Array in _streaks:
		s[1] += delta
		if s[1] < s[2]:
			keep.append(s)
		else:
			_start_flash(str(s[3]))
	_streaks = keep


func streak_count() -> int:
	return _streaks.size()


func flash_count() -> int:
	return _flashes.size()


## 堆底点 px 离主角身体中心是否在 radius 格以内（堆中心在堆底上方半格）。
func _near(px: Vector2, radius: float = WorldDrops.PICKUP_RADIUS + 0.75) -> bool:
	var me := player_center * TILE
	return Vector2(px.x - me.x, px.y - TILE * 0.5 - me.y).length() <= radius * TILE


static func _row_of(category: String) -> String:
	return "lingshi" if category == "lingshi" else "other"


func _start_streak(from: Vector2, row: String) -> void:
	if art == null or not art.has(STREAK_ID):
		return
	var t := clampf(from.distance_to(chest_px) / STREAK_SPEED, STREAK_MIN, STREAK_MAX)
	_streaks.append([from, 0.0, t, row])


func _start_flash(row: String) -> void:
	if art == null or not art.has(FLASH_ID):
		return
	_flashes.append([ArtClip.new(art, FLASH_ID), row])


## 死亡掉落（B3）只给它的主人在原世界看见；其余掉落人人可见。
func visible_to_me(e: WorldDrops.Entry) -> bool:
	return e.category != WorldDrops.DEATH or (character_id == e.owner and world == e.world)


## 一堆用哪张图：灵石、材料 10 件起用大堆，其余类别都是包裹。
static func pile_id(category: String, total: int) -> String:
	match category:
		"lingshi":
			return "fx.drop.lingshi_big" if total >= BIG_PILE else "fx.drop.lingshi"
		"material":
			return "fx.drop.material_big" if total >= BIG_PILE else "fx.drop.material"
	return "fx.drop.item"


## 堆底中心（像素，可视坐标）：格底边中点。
func _pile_px(cell: Vector2i) -> Vector2:
	var w_px := float(shape.width_cells) * TILE
	var p := Vector2(cell.x + 0.5, cell.y + 1.0) * TILE
	p.x = camera_x + wrapf(p.x - camera_x, -w_px * 0.5, w_px * 0.5)
	return p


func _draw() -> void:
	if drops == null or shape == null:
		return
	if art == null or not art.has("fx.drop.item"):
		_draw_box_piles()
		return
	for e in drops.entries():
		if not visible_to_me(e):
			continue
		var p := _pile_px(e.cell)
		var id := pile_id(e.category, e.total())
		var tex := art.texture(id)
		# 全局时间取帧：大小堆互换时保持循环相位
		var n := maxi(1, art.frame_count(id))
		var src := art.frame_rect(id, int(_time * art.fps(id)) % n)
		var a := art.vec2(id, "anchor_px", Vector2(src.size.x * 0.5, src.size.y))
		draw_texture_rect_region(tex, Rect2((p - a).round(), src.size), src)
		# 包满：主角在拾取范围内而这一堆还在，堆顶显示空心包（底边距堆框 2 像素）
		if art.has(FULL_ID) and _near(p, WorldDrops.PICKUP_RADIUS):
			var fsrc := art.frame_rect(FULL_ID, int(_time * art.fps(FULL_ID)) % maxi(1, art.frame_count(FULL_ID)))
			var fa := art.vec2(FULL_ID, "anchor_px", Vector2(fsrc.size.x * 0.5, fsrc.size.y))
			var top := p - Vector2(0, src.size.y + 2)
			draw_texture_rect_region(art.texture(FULL_ID), Rect2((top - fa).round(), fsrc.size), fsrc)
	_draw_pickups()


func _draw_pickups() -> void:
	for s: Array in _streaks:
		var k: float = s[1] / s[2]
		var p: Vector2 = (s[0] as Vector2).lerp(chest_px, k * k)
		var row := art.name_index(STREAK_ID, "row_order", str(s[3]))
		var i := art.row_frame(STREAK_ID, row, int(s[1] * art.fps(STREAK_ID)))
		var src := art.frame_rect(STREAK_ID, i)
		var a := art.vec2(STREAK_ID, "anchor_px", src.size * 0.5)
		# 右端为前端：绕锚点旋向目标
		var ang := (chest_px - p).angle()
		draw_set_transform(p.round(), ang)
		draw_texture_rect_region(art.texture(STREAK_ID), Rect2(-a, src.size), src)
		draw_set_transform(Vector2.ZERO)
	for f: Array in _flashes:
		var c: ArtClip = f[0]
		var row := art.name_index(FLASH_ID, "row_order", str(f[1]))
		var src := art.frame_rect(FLASH_ID, art.row_frame(FLASH_ID, row, c.frame))
		var a := art.vec2(FLASH_ID, "anchor_px", src.size * 0.5)
		draw_texture_rect_region(art.texture(FLASH_ID), Rect2((chest_px - a).round(), src.size), src)


func _draw_box_piles() -> void:
	var w_px := float(shape.width_cells) * TILE
	var bob := sin(Time.get_ticks_msec() / 300.0) * 1.5
	var font := ThemeDB.fallback_font
	for e in drops.entries():
		if not visible_to_me(e):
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
