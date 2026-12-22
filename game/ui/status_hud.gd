class_name StatusHud
extends CanvasLayer
## 探索状态区（第三批 E、G 组定稿，HUD V2 布局，旧铜暗岩）：左上十格快捷栏与采集额度，右上境界环、
## 护体 / 体魄 / 灵机三条状态栏、小地图。数据全部由 main 每帧从模拟层写入（只读），本类不算任何规则。
##
## 布局按 960×540 逻辑像素（第三批 E 组 README 的坐标），每个逻辑像素画成 SCALE 个屏幕像素，整数对齐；
## 文字与数字用字体在原生分辨率绘制，不进素材。素材缺失时本层不显示，由旧的灰盒 HUD 兜底。

const SCALE := 2.0
const LOGICAL := Vector2(960, 540)
## 快捷栏：首格中心 (36,35)，间距 40，格 28×28；选框偏移 (-2,-2)
const HOTBAR_FIRST := Vector2(36, 35)
const HOTBAR_STEP := 40.0
const SLOT_PX := 28.0
## 默认快捷栏（规格书 v0.9 第 2 章“十格混合快捷栏”；玩家自定义与预设留到 B3）：
## 前六格是能力（ui.ability 的 order），按键为当前实际绑定；后四格显示随身包前四格的物品与数量。
const HOTBAR := [
	{"ability": "converge", "key": "1"}, {"ability": "full_power", "key": "2"}, {"ability": "lift", "key": "E"},
	{"ability": "absorb", "key": "C"}, {"ability": "refine", "key": "V"}, {"ability": "condense", "key": "Z"},
	{"carry": 0}, {"carry": 1}, {"carry": 2}, {"carry": 3},
]
const ABILITY_TEXT := {"converge": "化尘 · 收敛", "full_power": "化尘 · 全力", "lift": "托举",
	"absorb": "纳灵", "refine": "炼化", "condense": "凝聚"}
## 境界环中心、状态条（左端 802，三条中心 y 24/44/64，宽 139）、小地图（左上 800,83，141×84）
const RING_CENTER := Vector2(714, 44)
const BAR_X := 802.0
const BAR_W := 139.0
## 状态条随境界变长（ADR 0022）：第一个小境界 BAR_W_MIN，stages 最后一条 BAR_W；突破时用 BAR_GROW_S 秒伸到新长度
const BAR_W_MIN := 88.0
const BAR_GROW_S := 0.8
const BAR_Y := [24.0, 44.0, 64.0]
const MINIMAP_RECT := Rect2(800, 83, 141, 84)
## 小地图：每个逻辑像素代表几格；每帧只采样几行（分摊开销，整张约 0.6 秒刷新一遍，不造成掉帧）
const MINIMAP_CELLS_PER_PX := 2
const MINIMAP_ROWS_PER_FRAME := 2
## 刚损失的长度（ui.bar_lost）多快追上当前值（每秒占满条的比例）
const LOST_DECAY := 0.6
## 调色板：骨白 / 灰褐 / 焦炭 / 夜空蓝
const TEXT := Color("#e8ddcc")
const TEXT_DIM := Color("#a8978a")
const GOLD := Color("#ffe6a0")
const CAP_TEXT := "外物已极 · 需一点真"
const SHADOW := Color("#1f1a18")
const SKY := Color("#24303f")

var art: ArtManifest

## ---- 由 main 每帧写入（单位同模拟层） ----
var guard := 0.0
var max_guard := 1.0
var guard_rebuilding := false
var vitality := 0.0
var max_vitality := 1.0
var lingji := 0.0
var capacity := 1.0
## 修为（转化率）0–1
var conversion := 0.0
var rank_text := ""
var conversion_text := ""
## 转化率已到本阶段上限（Cultivation.at_cap）：在转化率下常驻标出
var at_cap := false
var realm_glyph := "蜕"
## PowerTier.Tier
var tier := 0
var holding := false
var full_ready := true
## "absorb" / "refine" / "convert" / "condense" / ""
var activity := ""
var stones := 0
## 当前选中的灵石品级（“下”“中”“上”），标在炼化、凝聚两格上
var stone_grade := ""
## 境界成长 0–1（Cultivation.growth_ratio），决定三条状态条的长度
var growth := 0.0
var quota := 0.0
var quota_max := 0.0
var carry: ItemContainer
var item_name := func(id: String) -> String: return id
## 小地图：世界网格与主角所在格
var grid: WorldGrid
var registry: TileRegistry
var player_cell := Vector2i.ZERO
## 背包打开时隐藏快捷栏下的预设名称与额度（F 组说明：避免与背包标题重叠）
var panel_open := false

var _canvas: Control
var _lost := [0.0, 0.0, 0.0]   # 三条“刚损失”的比例（≥ 当前值）
var _last := [-1.0, -1.0, -1.0]
var _bar_w := -1.0
var _minimap: ImageTexture
var _minimap_img: Image
var _minimap_row := 0
var _minimap_origin := Vector2i.ZERO
var _minimap_bytes := PackedByteArray()
var _tile_colors: Dictionary = {}
var _font: Font


func _ready() -> void:
	layer = 9
	_canvas = Control.new()
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.draw.connect(_draw_hud)
	add_child(_canvas)
	_font = ThemeDB.fallback_font


func has_art() -> bool:
	return art != null and art.has("ui.bar_frame") and art.has("ui.hotbar_slot") and art.has("ui.realm_ring")


## 逻辑坐标 → 屏幕坐标：左侧元素贴左，右侧元素（x > 480）贴右，保持 HUD V2 的边距。
func to_screen(p: Vector2) -> Vector2:
	var vp := _canvas.get_viewport_rect().size if _canvas != null else LOGICAL * SCALE
	var x := p.x * SCALE if p.x < LOGICAL.x * 0.5 else vp.x - (LOGICAL.x - p.x) * SCALE
	return Vector2(x, p.y * SCALE).round()


func bar_target() -> float:
	return roundf(lerpf(BAR_W_MIN, BAR_W, clampf(growth, 0.0, 1.0)))


func bar_width() -> float:
	return roundf(_bar_w if _bar_w >= 0.0 else bar_target())


func refresh(delta: float) -> void:
	# 第一次显示直接到位；之后变长要看得见，变短（读另一个角色）立即到位
	if _bar_w < 0.0 or _bar_w > bar_target():
		_bar_w = bar_target()
	else:
		_bar_w = minf(bar_target(), _bar_w + (BAR_W - BAR_W_MIN) / BAR_GROW_S * delta)
	var ratios := [_ratio(guard, max_guard), _ratio(vitality, max_vitality), _ratio(lingji, capacity)]
	for i in 3:
		# 损失段：值下降时停在旧值，再按 LOST_DECAY 追上；值回升时直接跟上
		if _last[i] < 0.0 or ratios[i] >= _lost[i]:
			_lost[i] = ratios[i]
		else:
			_lost[i] = maxf(ratios[i], _lost[i] - LOST_DECAY * delta)
		_last[i] = ratios[i]
	_step_minimap()
	_canvas.queue_redraw()


func lost_ratio(i: int) -> float:
	return _lost[i]


static func _ratio(v: float, m: float) -> float:
	return clampf(v / maxf(0.001, m), 0.0, 1.0)


## 境界环第几档（0–16）：按修为（转化率）顺时针从顶部点亮，第 0 档为空环。
static func ring_step(p_conversion: float, steps: int = 16) -> int:
	return clampi(floori(clampf(p_conversion, 0.0, 1.0) * steps + 1e-6), 0, steps)


## 快捷格状态：0 普通、1 选中、2 不可用（ui.hotbar_slot 的帧序）。
func slot_state(i: int) -> int:
	var s: Dictionary = HOTBAR[i]
	if s.has("carry"):
		return 0
	match str(s["ability"]):
		"converge":
			return 1 if tier == PowerTier.Tier.RESTRAINED else 0
		"full_power":
			if tier == PowerTier.Tier.FULL:
				return 1
			return 0 if full_ready else 2
		"lift":
			return 1 if holding else 0
		"absorb":
			return 1 if activity == "absorb" else 0
		"refine":
			if activity == "refine":
				return 1
			return 0 if stones > 0 else 2
		"condense":
			return 1 if activity == "condense" else 0
	return 0


func selected_ability_text() -> String:
	return ABILITY_TEXT["full_power" if tier == PowerTier.Tier.FULL else "converge"]


# ---- 绘制 ----

func _draw_hud() -> void:
	if not has_art():
		return
	_draw_hotbar()
	if not panel_open:
		_draw_quota()
	_draw_ring()
	for i in 3:
		_draw_bar(i)
	# 规格书第 2 章：装备与角色预览打开时小地图让位
	if not panel_open:
		_draw_minimap()


func _draw_hotbar() -> void:
	var slot_tex := art.texture("ui.hotbar_slot")
	var sel_tex := art.texture("ui.hotbar_select")
	var ab_tex := art.texture("ui.ability")
	var t := Time.get_ticks_msec() / 1000.0
	for i in HOTBAR.size():
		var c := HOTBAR_FIRST + Vector2(HOTBAR_STEP * i, 0)
		var tl := c - Vector2.ONE * SLOT_PX * 0.5
		var at := to_screen(tl)
		var st := slot_state(i)
		UiDraw.blit(_canvas, slot_tex, art.frame_rect("ui.hotbar_slot", st), at, SCALE)
		var s: Dictionary = HOTBAR[i]
		var dim := Color(1, 1, 1, 0.5) if st == 2 else Color.WHITE
		if s.has("ability"):
			var k := art.name_index("ui.ability", "order", str(s["ability"]))
			if k >= 0:
				UiDraw.blit(_canvas, ab_tex, art.frame_rect("ui.ability", k), at + Vector2.ONE * 2.0 * SCALE, SCALE, dim)
			_text(at + Vector2(3, 13), str(s["key"]), 12, TEXT_DIM)
			if str(s["ability"]) in ["refine", "condense"]:
				_text(at + Vector2(SLOT_PX * SCALE - 44, SLOT_PX * SCALE - 4), stone_grade, 13, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 40)
		elif carry != null and int(s["carry"]) < carry.size():
			var stack := carry.at(int(s["carry"]))
			if stack != null:
				var icon_id := stack.id
				if art.has(icon_id):
					UiDraw.blit(_canvas, art.texture(icon_id), art.frame_rect(icon_id, 0), at + Vector2.ONE * 2.0 * SCALE, SCALE)
				if stack.count > 1:
					_text(at + Vector2(SLOT_PX * SCALE - 44, SLOT_PX * SCALE - 4), str(stack.count), 13, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 40)
		if st == 1 and sel_tex != null:
			var n := maxi(1, art.frame_count("ui.hotbar_select"))
			var fr := int(t * art.fps("ui.hotbar_select")) % n
			UiDraw.blit(_canvas, sel_tex, art.frame_rect("ui.hotbar_select", fr), at - Vector2.ONE * 2.0 * SCALE, SCALE)
	if not panel_open:
		_text(to_screen(Vector2(22, 66)), selected_ability_text(), 20, TEXT)


func _draw_quota() -> void:
	if quota_max <= 0.0 or not art.has("ui.quota_pips"):
		return
	var tex := art.texture("ui.quota_pips")
	var full := art.frame_rect("ui.quota_pips", 0)
	var empty := art.frame_rect("ui.quota_pips", 1)
	# 素材每帧 24 像素含 4 粒，每粒 6 像素宽
	var pip := Rect2(0, 0, 6, full.size.y)
	var n := roundi(quota_max)
	var have := floori(quota + 1e-6)
	var base := to_screen(Vector2(22, 74))
	for k in n:
		var src := Rect2((full if k < have else empty).position + Vector2(6 * (k % 4), 0), pip.size)
		UiDraw.blit(_canvas, tex, src, base + Vector2(6 * k * SCALE, 0), SCALE)


func _draw_ring() -> void:
	var tl := to_screen(RING_CENTER - Vector2(24, 24))
	UiDraw.blit(_canvas, art.texture("ui.realm_ring"), art.frame_rect("ui.realm_ring", 0), tl, SCALE)
	if art.has("ui.realm_ring_fill"):
		var step := ring_step(conversion, art.frame_count("ui.realm_ring_fill") - 1)
		UiDraw.blit(_canvas, art.texture("ui.realm_ring_fill"), art.frame_rect("ui.realm_ring_fill", step), tl, SCALE)
	var c := to_screen(RING_CENTER)
	_text(c + Vector2(-60, 15), realm_glyph, 40, TEXT, HORIZONTAL_ALIGNMENT_CENTER, 120)
	var label := "%s · %s" % [rank_text, conversion_text]
	_text(to_screen(Vector2(RING_CENTER.x - 60, 94)), label, 18, TEXT, HORIZONTAL_ALIGNMENT_CENTER, 120 * SCALE)
	if at_cap:
		_text(to_screen(Vector2(RING_CENTER.x - 60, 105)), CAP_TEXT, 16, GOLD, HORIZONTAL_ALIGNMENT_CENTER, 120 * SCALE)


const BAR_LABEL := ["护体", "体魄", "灵机"]


func _draw_bar(i: int) -> void:
	var y: float = BAR_Y[i]
	var frame_rect := Rect2(to_screen(Vector2(BAR_X, y - 5)), Vector2(bar_width(), 10) * SCALE)
	# 图标与名称在条左侧
	UiDraw.blit(_canvas, art.texture("ui.bar_icon"), art.frame_rect("ui.bar_icon", i), to_screen(Vector2(BAR_X - 50, y - 5)), SCALE)
	_text(to_screen(Vector2(BAR_X - 36, y + 6)), BAR_LABEL[i], 18, TEXT)
	# 透明槽：外框内缩左右 4、上下 3
	var slot := Rect2(frame_rect.position + Vector2(4, 3) * SCALE, Vector2(bar_width() - 8, 4) * SCALE)
	var ratios := [_ratio(guard, max_guard), _ratio(vitality, max_vitality), _ratio(lingji, capacity)]
	var r: float = ratios[i]
	var w := roundf(slot.size.x * r / SCALE) * SCALE
	var lw := roundf(slot.size.x * float(_lost[i]) / SCALE) * SCALE
	if lw > w and art.has("ui.bar_lost"):
		_canvas.draw_texture_rect_region(art.texture("ui.bar_lost"), Rect2(slot.position + Vector2(w, 0), Vector2(lw - w, slot.size.y)),
			art.frame_rect("ui.bar_lost", 0))
	if w > 0.0:
		var phase := Time.get_ticks_msec() / 1000.0 * 6.0 if i == 2 else 0.0   # 灵机可滚动
		UiDraw.tile_h(_canvas, art.texture("ui.bar_fill"), art.frame_rect("ui.bar_fill", art.row_frame("ui.bar_fill", i, 0)),
			Rect2(slot.position, Vector2(w, slot.size.y)), SCALE, phase)
		if art.has("ui.bar_cap"):
			UiDraw.blit(_canvas, art.texture("ui.bar_cap"), art.frame_rect("ui.bar_cap", i),
				slot.position + Vector2(maxf(0.0, w - 4 * SCALE), 0), SCALE)
	UiDraw.nine(_canvas, art.texture("ui.bar_frame"), art.frame_rect("ui.bar_frame", 0), art.slice_ltrb("ui.bar_frame"), frame_rect, SCALE)
	if i == 0 and guard_rebuilding and art.has("ui.bar_guard_broken"):
		var n := maxi(1, art.frame_count("ui.bar_guard_broken"))
		var fr := int(Time.get_ticks_msec() / 1000.0 * art.fps("ui.bar_guard_broken")) % n
		UiDraw.nine(_canvas, art.texture("ui.bar_guard_broken"), art.frame_rect("ui.bar_guard_broken", fr),
			art.slice_ltrb("ui.bar_frame"), frame_rect, SCALE)
	var vals := [[guard, max_guard], [vitality, max_vitality], [lingji, capacity]]
	var v: Array = vals[i]
	var num := "重构中" if i == 0 and guard_rebuilding else "%d / %d" % [ceili(v[0]) if i < 2 else floori(v[0]), roundi(v[1])]
	_text(frame_rect.position + Vector2(0, 17), num, 15, TEXT, HORIZONTAL_ALIGNMENT_CENTER, frame_rect.size.x)


func _draw_minimap() -> void:
	if not art.has("ui.minimap_frame"):
		return
	var r := Rect2(to_screen(MINIMAP_RECT.position), MINIMAP_RECT.size * SCALE)
	if _minimap != null:
		var inner := r.grow(-4 * SCALE)
		_canvas.draw_texture_rect(_minimap, inner, false)
		_canvas.draw_rect(Rect2((inner.get_center() - Vector2.ONE * SCALE).round(), Vector2.ONE * 2 * SCALE), TEXT)
	UiDraw.nine(_canvas, art.texture("ui.minimap_frame"), art.frame_rect("ui.minimap_frame", 0),
		art.slice_ltrb("ui.minimap_frame"), r, SCALE)
	_text(Vector2(r.position.x + 6, r.end.y + 26), "荒星", 18, TEXT)


## 小地图只读已加载的 chunk，不触发生成；未加载处画成底色。前景按方块主色，只有背景墙的格子压暗。
## 每帧采样 MINIMAP_ROWS_PER_FRAME 行写进字节缓冲，扫完一遍再整体上传贴图并以主角当时位置开始下一遍。
func _step_minimap() -> void:
	if grid == null or registry == null:
		return
	var w := int(MINIMAP_RECT.size.x) - 8
	var h := int(MINIMAP_RECT.size.y) - 8
	if _minimap_bytes.size() != w * h * 4:
		_minimap_bytes.resize(w * h * 4)
		_minimap_row = 0
	var k := MINIMAP_CELLS_PER_PX
	if _minimap_row == 0:
		_minimap_origin = Vector2i(player_cell.x - w * k / 2, player_cell.y - h * k / 2)
	var end_row := mini(h, _minimap_row + MINIMAP_ROWS_PER_FRAME)
	for py in range(_minimap_row, end_row):
		var y := _minimap_origin.y + py * k
		for px in w:
			var c := _cell_color(_minimap_origin.x + px * k, y)
			var o := (py * w + px) * 4
			_minimap_bytes[o] = c.r8
			_minimap_bytes[o + 1] = c.g8
			_minimap_bytes[o + 2] = c.b8
			_minimap_bytes[o + 3] = 255
	_minimap_row = end_row
	if _minimap_row >= h:
		_minimap_row = 0
		_minimap_img = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, _minimap_bytes)
		if _minimap == null:
			_minimap = ImageTexture.create_from_image(_minimap_img)
		else:
			_minimap.update(_minimap_img)


func _cell_color(x: int, y: int) -> Color:
	var shape := grid.shape
	if not shape.in_bounds_y(y):
		return SKY if y < 0 else SHADOW
	var wx := shape.wrap_x(x)
	var cx := floori(float(wx) / WorldShape.CHUNK_SIZE)
	var cy := floori(float(y) / WorldShape.CHUNK_SIZE)
	var ch := grid.get_chunk(cx, cy)
	if ch == null:
		return SKY.darkened(0.3)
	var v: int = ch.cells[shape.local_index(wx, y)]
	var fg := Cell.fg(v)
	if fg != 0:
		return tile_color(fg)
	var wall := Cell.wall(v)
	if wall != 0:
		return tile_color(wall).darkened(0.55)
	return SKY


## 方块的小地图颜色：图集第 15 格（内部块）的平均色；缺图时用灰褐。
func tile_color(tile: int) -> Color:
	if _tile_colors.has(tile):
		return _tile_colors[tile]
	var col := TEXT_DIM
	var id := registry.id_of(tile)
	if art != null and art.has(id):
		var img := art.texture(id).get_image()
		if img.is_compressed():
			img.decompress()
		var sx := 3 * 16 if img.get_width() >= 64 else 0
		var sy := 3 * 16 if img.get_height() >= 64 else 0
		var acc := Vector3.ZERO
		var n := 0
		for yy in 16:
			for xx in 16:
				var c := img.get_pixel(mini(sx + xx, img.get_width() - 1), mini(sy + yy, img.get_height() - 1))
				if c.a > 0.5:
					acc += Vector3(c.r, c.g, c.b)
					n += 1
		if n > 0:
			acc /= n
			col = Color(acc.x, acc.y, acc.z)
	_tile_colors[tile] = col
	return col


func _text(pos: Vector2, s: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	_canvas.draw_string_outline(_font, pos, s, align, width, size, 4, SHADOW)
	_canvas.draw_string(_font, pos, s, align, width, size, col)
