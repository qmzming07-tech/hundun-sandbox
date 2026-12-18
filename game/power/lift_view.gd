class_name LiftView
extends Node2D
## 力场托举中的那片地形：用与世界相同的方块图集画出来，外面套一圈力场（fx.force_field 九宫格），
## 并标出放下时会被碾碎的格子。position 由 PowerController 每帧设定（像素，可视坐标）。

const TILE := 16
const FIELD_ID := "fx.force_field"
const FIELD_PAD := 6.0
## 程序画法用的调色板颜色：灵光；会被碾碎的格子用地火红（画在方块上面，一眼能看见）
const FIELD_COLOR := Color("#8ce0c8")
const CRUSH_COLOR := Color("#b83a1e")

## 预计被碾碎的格子上叠的标记（ui.crush_mark，两帧闪烁）
const CRUSH_ID := "ui.crush_mark"
const CRUSH_EDGE := Color("#ffe6a0")
var art: ArtManifest
## 会被碾碎的格（相对左上角）
var blocked: Array[Vector2i] = []

var _tiles: TileMapLayer
## 画在方块上面的一层：会被碾碎的格子
var _overlay: Node2D
var _field: NinePatchRect
var _bounds := Rect2()
var _time := 0.0


func setup(tile_art: TileArt, p_art: ArtManifest) -> void:
	art = p_art
	_tiles = TileMapLayer.new()
	_tiles.tile_set = tile_art.fg_set
	_tiles.collision_enabled = false
	_tiles.navigation_enabled = false
	_tiles.occlusion_enabled = false
	add_child(_tiles)
	_overlay = Node2D.new()
	_overlay.draw.connect(_draw_blocked)
	add_child(_overlay)
	if art != null and art.has(FIELD_ID):
		_field = NinePatchRect.new()
		_field.texture = art.texture(FIELD_ID)
		var s: Array = art.spec(FIELD_ID).get("slice_px", [16, 16, 16, 16])
		_field.patch_margin_left = int(s[0])
		_field.patch_margin_top = int(s[1])
		_field.patch_margin_right = int(s[2])
		_field.patch_margin_bottom = int(s[3])
		_field.draw_center = false
		_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_field)
	visible = false


## 显示一片托举中的地形；piece 为 null 时隐藏。
func show_piece(piece: TerrainLift.Piece, tile_art: TileArt) -> void:
	_tiles.clear()
	blocked.clear()
	if piece == null:
		visible = false
		return
	var lo := Vector2i(piece.size)
	var hi := Vector2i(-1, -1)
	for l: Vector2i in piece.filled():
		var t := piece.tile_at(l.x, l.y)
		lo = Vector2i(mini(lo.x, l.x), mini(lo.y, l.y))
		hi = Vector2i(maxi(hi.x, l.x), maxi(hi.y, l.y))
		if tile_art.fg_cells[t] > 1:
			var m := tile_art.fg_mask(t, piece.tile_at(l.x, l.y - 1), piece.tile_at(l.x + 1, l.y),
				piece.tile_at(l.x, l.y + 1), piece.tile_at(l.x - 1, l.y))
			_tiles.set_cell(l, t, tile_art.fg_atlas(t, m, l.x, l.y))
		else:
			_tiles.set_cell(l, t, Vector2i.ZERO)
	_bounds = Rect2(Vector2(lo * TILE) - Vector2.ONE * FIELD_PAD, Vector2((hi - lo + Vector2i.ONE) * TILE) + Vector2.ONE * FIELD_PAD * 2.0)
	if _field != null:
		_field.position = _bounds.position
		_field.size = _bounds.size
	visible = true


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	if _field != null:
		var i := int(_time * art.fps(FIELD_ID)) % art.frame_count(FIELD_ID)
		_field.region_rect = art.frame_rect(FIELD_ID, i)
	queue_redraw()
	_overlay.queue_redraw()


func _draw() -> void:
	if _field == null:
		var a := 0.55 + 0.25 * sin(_time * 8.0)
		draw_rect(_bounds, Color(FIELD_COLOR, a), false, 2.0)
		draw_rect(_bounds.grow(-3), Color(FIELD_COLOR, a * 0.4), false, 1.0)


func _draw_blocked() -> void:
	var tex := art.texture(CRUSH_ID) if art != null else null
	if tex != null:
		var n := art.frame_count(CRUSH_ID)
		var src := art.frame_rect(CRUSH_ID, int(_time * art.fps(CRUSH_ID)) % maxi(1, n))
		for l in blocked:
			var r := Rect2(Vector2(l * TILE), src.size)
			_overlay.draw_texture_rect_region(tex, r, src)
			# 红标记叠在赤褐页岩上对比低，外加一圈亮边
			_overlay.draw_rect(r.grow(-0.5), CRUSH_EDGE, false, 1.0)
		return
	var a := 0.45 + 0.2 * sin(_time * 10.0)
	for l in blocked:
		var r := Rect2(Vector2(l * TILE), Vector2.ONE * TILE)
		_overlay.draw_rect(r, Color(CRUSH_COLOR, a))
		_overlay.draw_rect(r.grow(-0.5), CRUSH_COLOR, false, 1.0)
