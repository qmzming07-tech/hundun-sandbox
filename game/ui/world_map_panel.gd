class_name WorldMapPanel
extends CanvasLayer
## 简版大地图（M 键，2026-12-22 试玩反馈第 5 条）：滚轮缩放、按住拖动，取色与小地图相同（MapColors）。
##
## 两层内容：已加载的 chunk 画实况（与小地图看到的一样，改动过的 chunk 常驻内存，所以自己的建筑一直在）；
## 其余地方只画压暗的岩层轮廓（ChunkGenerator.column_strata），不透露洞穴、矿脉与遗迹。
## 不记录去过哪里，也不生成 chunk。自动记录、矿脉筛选、个人标记与感知留给 C1b：届时把“实况”换成地图记录即可。
##
## 打开期间世界暂停（main._modal_open），所以内容只在打开时排一次队，按每帧预算分批画成贴图；
## 没变过的 chunk 下次打开直接沿用。左右按环形世界循环，看过接缝不断开。

signal closed

const MARGIN := 40.0
const HEADER := 44.0
const FRAME_SCALE := 2.0
## 一格画成几个屏幕像素；比它们更小的一档是“看全整颗星”，按画面大小算出
const ZOOMS: Array[float] = [1.0, 2.0, 4.0, 8.0]
const DEFAULT_ZOOM := 2.0
## 轮廓贴图每张多宽（格），避免大世界超过显卡贴图上限
const OUTLINE_SPAN := 512
const PAINT_BUDGET_USEC := 4000
## 轮廓压暗的程度
const OUTLINE_DIM := 0.5
## 作者定：界面一律半透明
const MAP_ALPHA := 0.95
const DIM := Color(0.0, 0.0, 0.0, 0.6)
const HEADER_BG := Color("#1f1a18", 0.78)
const TEXT := Color("#e8ddcc")
const TEXT_DIM := Color("#c9bba9")
const GOLD := Color("#ffe6a0")
const HINT := "亮处是附近实况，暗处只有岩层轮廓      滚轮缩放 · 按住拖动 · M / Esc 关闭"

var art: ArtManifest
var colors: MapColors

## 画面中心对着哪一格（x 不取模，拖过接缝也连续）
var center := Vector2.ZERO
var zoom := DEFAULT_ZOOM

var _grid: WorldGrid
var _player := Vector2.ZERO
var _root: Control
var _group: CanvasGroup
var _map: Node2D
var _overlay: Control
var _font: Font
var _dragging := false
var _outline: Array[Texture2D] = []
var _tiles: Dictionary = {}   # Vector2i -> {chunk, revision, tex}
var _queue: Array[Callable] = []
var _rgba: Dictionary = {}    # Cell 编码 -> 颜色（RGBA8 小端整数）


func _ready() -> void:
	layer = 12
	visible = false
	_font = ThemeDB.fallback_font
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.draw.connect(_draw_back)
	_root.gui_input.connect(_on_gui_input)
	add_child(_root)
	# 实况叠在轮廓上，要先合成一整张再统一半透明，否则叠两层的地方会更不透明
	_group = CanvasGroup.new()
	_group.self_modulate.a = MAP_ALPHA
	_root.add_child(_group)
	_map = Node2D.new()
	_map.draw.connect(_draw_map)
	_group.add_child(_map)
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	_root.add_child(_overlay)


## 以主角（格）为中心打开。
func open(grid: WorldGrid, player_center: Vector2) -> void:
	if grid != _grid:
		_grid = grid
		_outline.clear()
		_tiles.clear()
		_rgba.clear()
	_player = player_center
	_dragging = false
	visible = true
	zoom = DEFAULT_ZOOM
	center = player_center
	_clamp_center()
	_plan()
	_redraw()


func close() -> void:
	if not visible:
		return
	visible = false
	_dragging = false
	_queue.clear()
	closed.emit()


## 每帧调用（世界暂停时也要）：在预算内继续画没画完的部分。
func refresh() -> void:
	if not visible or _queue.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	while not _queue.is_empty() and Time.get_ticks_usec() - t0 < PAINT_BUDGET_USEC:
		(_queue.pop_front() as Callable).call()
	_redraw()


## 还没画完的块数。
func pending() -> int:
	return _queue.size()


# ---- 视野 ----

## 地图内容在屏幕上的位置。
func map_rect() -> Rect2:
	var vp := _root.get_viewport_rect().size
	return Rect2(MARGIN, MARGIN + HEADER, vp.x - MARGIN * 2.0, vp.y - MARGIN * 2.0 - HEADER)


## 从小到大的各档缩放：第一档刚好看全整颗星（星球比画面小时就没有这一档）。
func zoom_levels() -> Array[float]:
	var r := map_rect().size
	var fit := minf(r.x / _grid.shape.width_cells, r.y / _grid.shape.height_cells)
	var out: Array[float] = []
	if fit < ZOOMS[0]:
		out.append(fit)
	out.append_array(ZOOMS)
	return out


## 放大（dir > 0）或缩小一档；anchor 为屏幕上保持不动的点，缺省为画面中心。
func step_zoom(dir: int, anchor: Vector2 = Vector2.INF) -> void:
	var levels := zoom_levels()
	var i := 0
	while i < levels.size() - 1 and levels[i] < zoom - 1e-4:
		i += 1
	var next: float = levels[clampi(i + signi(dir), 0, levels.size() - 1)]
	var from_mid := Vector2.ZERO if anchor == Vector2.INF else anchor - map_rect().get_center()
	center += from_mid / zoom - from_mid / next
	zoom = next
	_clamp_center()
	_redraw()


## 地图跟着鼠标移动 rel 个屏幕像素。
func drag(rel: Vector2) -> void:
	center -= rel / zoom
	_clamp_center()
	_redraw()


func to_screen(cell: Vector2) -> Vector2:
	return (map_rect().get_center() + (cell - center) * zoom).round()


## 上下不拖出世界；左右循环，不限制。
func _clamp_center() -> void:
	var h := float(_grid.shape.height_cells)
	var half := map_rect().size.y * 0.5 / zoom
	center.y = h * 0.5 if half * 2.0 >= h else clampf(center.y, half, h - half)


## 画面里看得到的范围（格，x 不取模）。最宽只画一圈，同一处不出现两次。
func visible_cells() -> Rect2:
	var shape := _grid.shape
	var size := map_rect().size / zoom
	size.x = minf(size.x, shape.width_cells)
	var r := Rect2(center - size * 0.5, size)
	return r.intersection(Rect2(r.position.x, 0.0, r.size.x, shape.height_cells))


# ---- 内容 ----

func _plan() -> void:
	_queue.clear()
	var shape := _grid.shape
	for i in range(_outline.size(), ceili(float(shape.width_cells) / OUTLINE_SPAN)):
		_queue.append(_paint_outline.bind(i))
	# 已卸载的不留旧图（不做记录），没变过的沿用
	for key: Vector2i in _tiles.keys():
		if _grid.get_chunk(key.x, key.y) != _tiles[key]["chunk"]:
			_tiles.erase(key)
	var todo: Array[Vector2i] = []
	for key in _grid.loaded_coords():
		if not _tiles.has(key) or int(_tiles[key]["revision"]) != _grid.get_chunk(key.x, key.y).revision:
			todo.append(key)
	var at := shape.chunk_of(floori(_player.x), floori(_player.y))
	var dist := func(k: Vector2i) -> int: return absi(shape.delta_chunk_x(at.x, k.x)) + absi(k.y - at.y)
	todo.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return dist.call(a) < dist.call(b))
	for key in todo:
		_queue.append(_paint_chunk.bind(key))


func _paint_outline(i: int) -> void:
	var shape := _grid.shape
	var x0 := i * OUTLINE_SPAN
	var img := Image.create(mini(OUTLINE_SPAN, shape.width_cells - x0), shape.height_cells, false, Image.FORMAT_RGBA8)
	img.fill(MapColors.UNKNOWN)
	for lx in img.get_width():
		var s := _grid.generator.column_strata(x0 + lx)
		for k in range(0, s.size(), 2):
			var y1 := s[k + 2] if k + 2 < s.size() else shape.height_cells
			img.fill_rect(Rect2i(lx, s[k], 1, y1 - s[k]), colors.tile_color(s[k + 1]).lerp(MapColors.UNKNOWN, OUTLINE_DIM))
	_outline.append(_texture(img))


func _paint_chunk(key: Vector2i) -> void:
	var ch := _grid.get_chunk(key.x, key.y)
	if ch == null:
		return
	var px := PackedInt32Array()
	px.resize(WorldShape.CHUNK_CELLS)
	for i in WorldShape.CHUNK_CELLS:
		var v := ch.cells[i]
		if not _rgba.has(v):
			_rgba[v] = colors.cell_color(v).to_abgr32()
		px[i] = _rgba[v]
	var img := Image.create_from_data(WorldShape.CHUNK_SIZE, WorldShape.CHUNK_SIZE, false, Image.FORMAT_RGBA8, px.to_byte_array())
	_tiles[key] = {"chunk": ch, "revision": ch.revision, "tex": _texture(img)}


func _texture(img: Image) -> Texture2D:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ---- 输入 ----

func _on_gui_input(event: InputEvent) -> void:
	# 滚轮事件默认会继续往下传，main 又把它当缩放键处理一次，一格滚轮跳两档
	if event is InputEventMouse:
		_root.accept_event()
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		match b.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if b.pressed:
					step_zoom(1 if b.button_index == MOUSE_BUTTON_WHEEL_UP else -1, b.position)
			MOUSE_BUTTON_LEFT:
				_dragging = b.pressed and map_rect().has_point(b.position)
	elif event is InputEventMouseMotion and _dragging:
		drag((event as InputEventMouseMotion).relative)


# ---- 绘制 ----

func _redraw() -> void:
	_root.queue_redraw()
	_map.queue_redraw()
	_overlay.queue_redraw()


func _draw_back() -> void:
	_root.draw_rect(Rect2(Vector2.ZERO, _root.size), DIM)


func _draw_map() -> void:
	if _grid == null:
		return
	# 缩到一格不足一像素时用多级贴图取平均，否则保持像素边缘
	_map.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if zoom < 1.0 else CanvasItem.TEXTURE_FILTER_NEAREST
	# 世界上方是天空，下方是封死的底
	var m := map_rect()
	_map.draw_rect(m, MapColors.UNKNOWN)
	var bottom := to_screen(Vector2(0.0, _grid.shape.height_cells)).y
	if bottom < m.end.y:
		_map.draw_rect(Rect2(m.position.x, bottom, m.size.x, m.end.y - bottom), MapColors.SHADOW)
	var seen := visible_cells()
	for i in _outline.size():
		_blit(_outline[i], Vector2(i * OUTLINE_SPAN, 0.0), seen)
	for key: Vector2i in _tiles:
		_blit(_tiles[key]["tex"], Vector2(key * WorldShape.CHUNK_SIZE), seen)


## 把一张一格一像素的贴图画在 at（格）处，裁到可见范围；跨接缝时两侧各画一段。
func _blit(tex: Texture2D, at: Vector2, seen: Rect2) -> void:
	var w := float(_grid.shape.width_cells)
	var size := tex.get_size()
	var x := at.x + floorf((seen.position.x - at.x) / w) * w
	while x < seen.end.x:
		var part := Rect2(x, at.y, size.x, size.y).intersection(seen)
		if part.has_area():
			var a := to_screen(part.position)
			_map.draw_texture_rect_region(tex, Rect2(a, to_screen(part.end) - a),
				Rect2(part.position - Vector2(x, at.y), part.size))
		x += w


func _draw_overlay() -> void:
	if _grid == null:
		return
	var m := map_rect()
	_overlay.draw_rect(Rect2(m.position - Vector2(0, HEADER), Vector2(m.size.x, HEADER)), HEADER_BG)
	var base := m.position + Vector2(0, -14)
	_overlay.draw_string(_font, base + Vector2(16, 0), "荒星", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, TEXT)
	_overlay.draw_string(_font, base, HINT, HORIZONTAL_ALIGNMENT_RIGHT, m.size.x - 16, 17, TEXT_DIM)
	_draw_player(m)
	if art != null and art.has("ui.minimap_frame"):
		UiDraw.nine(_overlay, art.texture("ui.minimap_frame"), art.frame_rect("ui.minimap_frame", 0),
			art.slice_ltrb("ui.minimap_frame"), m.grow(4 * FRAME_SCALE), FRAME_SCALE)


## 主角：离画面中心最近的那一份，金色菱形带深色边。
func _draw_player(m: Rect2) -> void:
	var p := to_screen(Vector2(center.x + _grid.shape.delta_x(center.x, _player.x), _player.y))
	if not m.has_point(p):
		return
	for layer_px: Array in [[9.0, MapColors.SHADOW], [6.0, GOLD]]:
		var r: float = layer_px[0]
		_overlay.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)]), layer_px[1])
