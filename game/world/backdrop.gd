class_name Backdrop
extends Node2D
## 视差背景：天空、星海、天体、远峰、台地、近山脊，以及地下的地壳与深层远景。画在屏幕空间（放进底层 CanvasLayer）。
##
## 环形世界：水平相位用连续累计的镜头位移（cam_x 不取模，由 main 按最短路累加），再按各层贴图宽度取模，
## 所以主角穿过接缝、镜头瞬移一整圈时背景不会跳。
##
## 缩放（2026-12-22 试玩反馈第 4 条）：天空、星海、日月、山影只认玩家用滚轮选的 base_zoom，出手与高速飞行的
## 临时拉远完全不影响它们。各层先在素材像素里定位（镜头累计位移 × 视差，不乘缩放），再以屏幕中心为基准整体放大
## art_scale() 倍，所以换滚轮档位时屏幕中心对着的那一点不动。cam.x 是很大的累计值，任何相位都不能再乘缩放。
## 只有两层地下远景的顶边跟真实缩放走，因为它们要与地形的深度对齐。
##竖直方向以“平均地平线”为基准，每层有自己的竖直视差。
## 素材缺失时整层跳过；全都没有时只剩清屏色，与灰盒期一样。

## 参考画面高 360 像素（见 docs/art/batch-01）：各层顶边与地平线在参考画面中的 y
const REF_HORIZON := 264.0
## id、水平视差、竖直视差、参考顶边 y
const SKY_LAYERS := [
	["bg.far_peaks", 0.10, 0.25, 64.0],
	["bg.mid_mesa", 0.25, 0.40, 96.0],
	["bg.near_ridge", 0.45, 0.60, 155.0],
]
const SKY_FY := 0.15
const STARS_FX := 0.02
const BODY_FX := 0.04
## 天体在参考画面中的位置（相对屏幕宽度的比例，参考 y）
## 日月走完一轮（从屏幕一侧到另一侧再绕回）对应的位移，与缩放、放大倍数无关
const BODY_PERIOD := 2112.0
const SUN_AT := Vector2(0.70, 36.0)
const MOON_AT := Vector2(0.22, 72.0)
const CAVE_FX := 0.2
## 星云（第三批 I 组）：四幅 128×128 独立星云，按天空格子稳定散放（不平铺）。每 NEB_CELL 素材像素一格、上下两层，
## 每格按“世界种子 + 格号”哈希决定有没有、哪一幅（与左邻不同）、是否翻转、格内偏移；视差略大于星点，分层不糊在一起。
const NEB_ID := "bg.nebula"
const NEB_FX := 0.03
const NEB_CELL := 352.0
const NEB_ROWS := 2
const NEB_CHANCE := 55

var art: ArtManifest
## 世界种子：星云散放用（main 每帧写入，换世界即换布局）
var sky_seed := 0
## 镜头中心（世界像素，x 为连续累计值）、实际缩放（含出手与飞行的临时拉远）、滚轮选定的缩放、视口大小
var cam := Vector2.ZERO
var zoom := 1.0
var base_zoom := 1.0
var view_size := Vector2(1280, 720)
## 世界像素：平均地平线、地壳远景起点、深层远景起点
var horizon_y := 0.0
var crust_y := 0.0
var deep_y := 0.0

var _edge_colors: Dictionary = {}


func _ready() -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED


## p_base_zoom 为滚轮选定的缩放。
func set_view(p_cam: Vector2, p_zoom: float, p_view_size: Vector2, p_base_zoom: float) -> void:
	cam = p_cam
	zoom = p_zoom
	base_zoom = p_base_zoom
	view_size = p_view_size
	queue_redraw()


## 背景像素放大倍数：拉远镜头时背景不缩小（远景本来就几乎不随镜头缩放），拉近时与方块同步放大。
func art_scale() -> float:
	return maxf(1.0, roundf(base_zoom))


## 天空各层：世界 y 在屏幕上的位置，按竖直视差 fy 衰减。
func screen_y(world_y: float, fy: float) -> float:
	return view_size.y * 0.5 + (world_y - cam.y) * fy * art_scale()


## 地下远景：世界 y 在屏幕上的真实位置（与地形对齐，随实际缩放）。
func world_screen_y(world_y: float) -> float:
	return view_size.y * 0.5 + (world_y - cam.y) * zoom


## 屏幕左边缘在某层素材里的 x（素材像素，未取模）：屏幕中心固定对着 cam.x × fx。
func left_u(fx: float) -> float:
	return cam.x * fx - view_size.x * 0.5 / art_scale()


## 地下远景：屏幕 y 处对应的素材 y（素材像素，未取模），同样以屏幕中心为基准。
func cave_v(y: float) -> float:
	return cam.y * CAVE_FX + (y - view_size.y * 0.5) / art_scale()


func _draw() -> void:
	if art == null:
		return
	var s := art_scale()
	var w := view_size.x
	# 天空：竖直色阶，上下用两端颜色补满
	var sky_line := screen_y(horizon_y, SKY_FY)
	var sky_top := sky_line - REF_HORIZON * s
	var sky := art.texture("bg.sky")
	if sky != null:
		var h := sky.get_height() * s
		draw_rect(Rect2(0, 0, w, maxf(0.0, sky_top)), _edge_color("bg.sky", true))
		# 按像素放大横向平铺（第二批天空带抖动像素，整张拉伸会变成竖条纹）
		_draw_tiled(sky, Rect2(0, sky_top, w, h), 0.0, Vector2.ZERO, s)
		draw_rect(Rect2(0, sky_top + h, w, maxf(0.0, view_size.y - sky_top - h)), _edge_color("bg.sky", false))
	# 星云在星点之下；都只铺在天际线以上
	_draw_nebulae(sky_top + (REF_HORIZON - 80.0) * s, s)
	# 星海：512×512 双向平铺（第三批 I 组）
	var stars := art.texture("bg.stars")
	if stars != null:
		var bottom := sky_top + (REF_HORIZON - 80.0) * s
		if bottom > 0.0:
			_draw_tiled(stars, Rect2(0, 0, w, bottom), STARS_FX, Vector2(0, -sky_top / s), s)
	_draw_bodies(sky_top, s)
	var last_bottom := -1.0
	var last_id := ""
	for l: Array in SKY_LAYERS:
		var tex := art.texture(l[0])
		if tex == null:
			continue
		var top := screen_y(horizon_y, l[2]) - (REF_HORIZON - float(l[3])) * s
		var h := tex.get_height() * s
		_draw_tiled(tex, Rect2(0, top, w, h), l[1], Vector2.ZERO, s)
		last_bottom = top + h
		last_id = l[0]
	if last_id != "" and last_bottom < view_size.y:
		draw_rect(Rect2(0, last_bottom, w, view_size.y - last_bottom), _edge_color(last_id, false))
	# 地下远景：与世界竖直对齐，盖住天空各层（地表方块与背景墙再盖在它上面）
	for pair: Array in [["bg.cave_crust", crust_y], ["bg.cave_deep", deep_y]]:
		var tex := art.texture(pair[0])
		var top := world_screen_y(pair[1])
		if tex == null or top >= view_size.y:
			continue
		top = maxf(top, 0.0)
		_draw_tiled(tex, Rect2(0, top, w, view_size.y - top), CAVE_FX, Vector2(0, cave_v(top)), s)


## 第 k 格第 row 层星云：[幅号, 翻转位, 格内 x 偏移, y 位置比例]；没有返回空数组（静态，可单测）。
static func nebula_slot(seed: int, k: int, row: int) -> Array:
	var h := ChunkGenerator.mix32(ChunkGenerator.mix32(k, row * 7919 + 17), seed)
	if h % 100 >= NEB_CHANCE:
		return []
	var v := (h >> 7) % 4
	# 与左邻同层不用同一幅，避免紧挨着重复
	var left := ChunkGenerator.mix32(ChunkGenerator.mix32(k - 1, row * 7919 + 17), seed)
	if left % 100 < NEB_CHANCE and (left >> 7) % 4 == v:
		v = (v + 1 + (h >> 13) % 3) % 4
	return [v, (h >> 16) & 3, float((h >> 18) % 160), float((h >> 26) % 64) / 63.0]


func _draw_nebulae(bottom: float, s: float) -> void:
	var tex := art.texture(NEB_ID) if art.has(NEB_ID) else null
	if tex == null or bottom <= 0.0:
		return
	var fw := 128.0
	var band := bottom / s - fw   # 素材像素：星云整幅都在天际线以上，不切出硬边
	if band < 0.0:
		return
	var u := left_u(NEB_FX)  # 屏幕左边在天空中的位置（素材像素）
	var k0 := floori(u / NEB_CELL) - 1
	var k1 := floori((u + view_size.x / s) / NEB_CELL) + 1
	for k in range(k0, k1 + 1):
		for row in NEB_ROWS:
			var slot := nebula_slot(sky_seed, k, row)
			if slot.is_empty():
				continue
			var x := (k * NEB_CELL + float(slot[2]) - u) * s
			var y := (band * (float(row) + float(slot[3])) / float(NEB_ROWS)) * s
			var src := art.frame_rect(NEB_ID, int(slot[0]))
			var flip := Vector2(-1 if int(slot[1]) & 1 else 1, -1 if int(slot[1]) & 2 else 1)
			var at := Vector2(x, y).round()
			draw_set_transform(at + Vector2(fw * s * 0.5, fw * s * 0.5), 0.0, flip)
			draw_texture_rect_region(tex, Rect2(-Vector2(fw, fw) * s * 0.5, Vector2(fw, fw) * s), src)
			draw_set_transform(Vector2.ZERO)


## 日月贴图左边缘的屏幕 x。at_x 为起始位置（0–1，屏外两侧各留 48 素材像素）；先算出走到一轮的几分之几再换成屏幕位置，
## 换滚轮档位时不会跳到别处，也不受临时拉远影响。
func body_x(at_x: float, s: float) -> float:
	return fposmod(at_x - cam.x * BODY_FX / BODY_PERIOD, 1.0) * (view_size.x + 96.0 * s) - 48.0 * s


func _draw_bodies(sky_top: float, s: float) -> void:
	var tex := art.texture("bg.sky_body")
	if tex == null:
		return
	for item: Array in [[SUN_AT, Rect2(0, 0, 48, 48)], [MOON_AT, Rect2(48, 16, 32, 32)]]:
		var at: Vector2 = item[0]
		var src: Rect2 = item[1]
		var x := body_x(at.x, s)
		draw_texture_rect_region(tex, Rect2(x, sky_top + at.y * s, src.size.x * s, src.size.y * s), src)


## 平铺绘制：dest 为屏幕矩形；水平相位见 left_u，按贴图宽取模（依赖 texture_repeat）。
func _draw_tiled(tex: Texture2D, dest: Rect2, fx: float, phase: Vector2, s: float) -> void:
	var tw := float(tex.get_width())
	var th := float(tex.get_height())
	var px := fposmod(left_u(fx), tw)
	var py := fposmod(phase.y, th) if phase.y != 0.0 else 0.0
	draw_texture_rect_region(tex, dest, Rect2(px, py, dest.size.x / s, dest.size.y / s))


## 贴图顶行或底行中间的颜色，用来补满贴图上下的空白。
func _edge_color(id: String, top: bool) -> Color:
	var key := "%s:%s" % [id, top]
	if not _edge_colors.has(key):
		var img := art.texture(id).get_image()
		var y := 0 if top else img.get_height() - 1
		_edge_colors[key] = img.get_pixel(img.get_width() / 2, y)
	return _edge_colors[key]
