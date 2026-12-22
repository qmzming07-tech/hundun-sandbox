class_name TileBlend
extends RefCounted
## 岩层之间的过渡贴片与内角（STYLE v1.3，ADR 0021）。只影响画面，不改方块、碰撞与存档。
##
## 过渡：上层岩土（donor）的贴片 <id>@blend 叠画在相邻的下层岩层（host）格子上，见 RULES。
## 内角：两个正交邻格都相连、对应斜角却是空的时候，叠画 <id>@corner 补上转角的风化边。
## 每个 chunk 各用一个叠加图层（ChunkView），每格最多一张过渡、一张内角，所以把一格四边 / 四角的
## 全部组合在载入时拼成图集，绘制时只算一个格序号。
##
## 结果取决于自身与周围八格：一格变化要重画周围八格（ChunkRenderer）。

const TILE_PX := 16
const BLEND_SUFFIX := "@blend"
const CORNER_SUFFIX := "@corner"
## host -> 可以伸进它的 donor，靠前的优先（一格只画一种 donor）。加一种过渡：交一张 <donor>@blend.png，在这里加一项。
## 矿物与灵石脉不在表里：贴片深达 6–12 像素，盖上去会认不出矿。
const RULES := {
	"tile.red_shale": ["tile.weathered_sand"],
	"tile.dense_basalt": ["tile.red_shale", "tile.weathered_sand"],
}
const VARIANTS := 8
const BLEND_COLS := 32
const CORNER_COLS := 16
## 临空一侧留给方块自身风化边的宽度（像素），过渡贴片不盖住它
const OPEN_EDGE_PX := 2
## 过渡贴片下缘暗边的厚度（像素）
const RIM_PX := 3

## 四边状态（顺序上、右、下、左，三进制）
const SIDE_NONE := 0
const SIDE_OPEN := 1
const SIDE_BLEND := 2
## 四角状态（顺序左上、右上、右下、左下，四进制）
const CORNER_NONE := 0
const CORNER_OPEN := 1        # 内角，画自身的边
const CORNER_OPEN_DONOR := 2  # 内角，但这个角已被过渡贴片盖住，画 donor 的边
const CORNER_FILL := 3        # 斜角是 donor、两边不是：补上两段过渡之间的转角

var blend_set := TileSet.new()
var corner_set := TileSet.new()
## 该方块是否可能有叠加贴片（热路径先查这个）
var active := PackedByteArray()

## select() 的结果；源 id 为 -1 表示不画
var blend_src := -1
var blend_at := Vector2i.ZERO
var corner_src := -1
var corner_at := Vector2i.ZERO

var _connect_group: PackedInt32Array
var _donors: Dictionary = {}       # host 序号 -> PackedInt32Array
var _has_corner := PackedByteArray()
## [本格序号 × 方块数 + 邻格序号] = 1：这种邻格会引出过渡或内角。八格都是 0 时 select() 直接返回
var _matters := PackedByteArray()
var _side := PackedInt32Array([0, 0, 0, 0])
var _near := PackedInt32Array([0, 0, 0, 0])
var _size := 0


## texture_of(素材 id) -> Texture2D 或 null。缺图的规则直接跳过，画面退回直边。
func _init(registry: TileRegistry, connect_group: PackedInt32Array, texture_of: Callable) -> void:
	_size = registry.size()
	_connect_group = connect_group
	active.resize(_size)
	_has_corner.resize(_size)
	for ts: TileSet in [blend_set, corner_set]:
		ts.tile_size = Vector2i(TILE_PX, TILE_PX)
	var strips := {}    # donor 序号 -> 64×32 贴片图
	var corners := {}   # 序号 -> 64×16 内角图
	for i in range(1, _size):
		var c := _image(texture_of.call(registry.id_of(i) + CORNER_SUFFIX), Vector2i(4, 1))
		if c != null:
			corners[i] = c
			_has_corner[i] = 1
			active[i] = 1
	for host_id: String in RULES:
		var host := registry.index_of(host_id)
		if host <= 0:
			continue
		var list := PackedInt32Array()
		for donor_id: String in RULES[host_id]:
			var donor := registry.index_of(donor_id)
			if donor <= 0:
				continue
			if not strips.has(donor):
				strips[donor] = _image(texture_of.call(donor_id + BLEND_SUFFIX), Vector2i(4, 2))
				if strips[donor] != null:
					blend_set.add_source(_bake_blend(strips[donor]), donor)
			if strips[donor] != null:
				list.append(donor)
				corner_set.add_source(_bake_corner(corners.get(host), corners.get(donor), strips[donor]), _corner_source(host, donor))
		if not list.is_empty():
			_donors[host] = list
			active[host] = 1
	_matters.resize(_size * _size)
	for a in range(1, _size):
		for n in _size:
			if active[a] == 1 and (not _connects(a, n) or _hosts(a, n)):
				_matters[a * _size + n] = 1
	for i: int in corners:
		corner_set.add_source(_bake_corner(corners[i], null, null), _corner_source(i, 0))


## 算出一格要叠什么，写进 blend_* 与 corner_*。邻格为完整格值或 TileArt.UNKNOWN（未加载，当作相连且同种）。
## x、y 为逻辑坐标，用来稳定选变体。
func select(tile: int, up: int, right: int, down: int, left: int,
		up_left: int, up_right: int, down_right: int, down_left: int, x: int, y: int) -> void:
	blend_src = -1
	corner_src = -1
	var u := _index(up, tile)
	var r := _index(right, tile)
	var d := _index(down, tile)
	var l := _index(left, tile)
	var ul := _index(up_left, tile)
	var ur := _index(up_right, tile)
	var dr := _index(down_right, tile)
	var dl := _index(down_left, tile)
	var row := tile * _size
	if _matters[row + u] + _matters[row + r] + _matters[row + d] + _matters[row + l] \
			+ _matters[row + ul] + _matters[row + ur] + _matters[row + dr] + _matters[row + dl] == 0:
		return
	_near[0] = u
	_near[1] = r
	_near[2] = d
	_near[3] = l
	var diag := [ul, ur, dr, dl]
	var donor := _pick_donor(tile, diag)
	var key := 0
	var any := false
	var unit := 1
	for s in 4:
		var st := SIDE_NONE
		if donor != 0 and _near[s] == donor:
			st = SIDE_BLEND
			any = true
		elif not _connects(tile, _near[s]):
			st = SIDE_OPEN
		_side[s] = st
		key += st * unit
		unit *= 3
	if any:
		var v := ChunkGenerator.mix32(ChunkGenerator.mix32(x, y), tile) % VARIANTS
		var idx := key * VARIANTS + v
		blend_src = donor
		blend_at = Vector2i(idx % BLEND_COLS, idx / BLEND_COLS)
	key = 0
	unit = 1
	for k in 4:
		var a := (k + 3) % 4   # 左上角夹在左、上之间；右上夹在上、右之间，依此类推
		var st := CORNER_NONE
		if _side[a] != SIDE_OPEN and _side[k] != SIDE_OPEN:
			if not _connects(tile, diag[k]):
				if _side[a] == SIDE_BLEND or _side[k] == SIDE_BLEND:
					st = CORNER_OPEN_DONOR if _has_corner[donor] else CORNER_NONE
				elif _has_corner[tile]:
					st = CORNER_OPEN
			elif donor != 0 and diag[k] == donor and _side[a] == SIDE_NONE and _side[k] == SIDE_NONE \
					and _hosts(_near[a], donor) and _hosts(_near[k], donor):
				st = CORNER_FILL
		key += st * unit
		unit *= 4
	if key != 0:
		corner_src = _corner_source(tile, donor)
		corner_at = Vector2i(key % CORNER_COLS, key / CORNER_COLS)


static func _index(cell: int, tile: int) -> int:
	return tile if cell == TileArt.UNKNOWN else cell & Cell.INDEX_MASK


func _connects(a: int, b: int) -> bool:
	return b != 0 and (a == b or (_connect_group[a] != 0 and _connect_group[a] == _connect_group[b]))


func _hosts(host: int, donor: int) -> bool:
	return _donors.has(host) and (_donors[host] as PackedInt32Array).has(donor)


## 这一格画哪种 donor：先看四边，四边都没有再看斜角；没有返回 0。
func _pick_donor(tile: int, diag: Array) -> int:
	if not _donors.has(tile):
		return 0
	for d: int in _donors[tile]:
		if _near.has(d):
			return d
	for d: int in _donors[tile]:
		if diag.has(d):
			return d
	return 0


func _corner_source(host: int, donor: int) -> int:
	return host * _size + donor


# ---- 载入时拼图集 ----

static func _image(tex: Texture2D, cells: Vector2i) -> Image:
	if tex == null or Vector2i(tex.get_size()) != cells * TILE_PX:
		return null
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	return img


static func _cell_rect(idx: int, cols: int) -> Rect2i:
	return Rect2i(idx % cols * TILE_PX, idx / cols * TILE_PX, TILE_PX, TILE_PX)


## 一格某一侧、宽 w 像素的条带（侧序：上右下左）
static func _side_band(origin: Vector2i, side: int, w: int) -> Rect2i:
	var far := TILE_PX - w
	match side:
		0: return Rect2i(origin, Vector2i(TILE_PX, w))
		1: return Rect2i(origin + Vector2i(far, 0), Vector2i(w, TILE_PX))
		2: return Rect2i(origin + Vector2i(0, far), Vector2i(TILE_PX, w))
	return Rect2i(origin, Vector2i(w, TILE_PX))


## 四边 3^4 种状态 × 8 种变体。原图从上沿进入，右、下、左分别顺时针转 90、180、270 度。
static func _bake_blend(strip: Image) -> TileSetAtlasSource:
	var turned := _turn_all(strip)
	var cores := _turn_all(_strip_cores(strip))
	var n := 81 * VARIANTS
	var atlas := Image.create(BLEND_COLS * TILE_PX, ceili(float(n) / BLEND_COLS) * TILE_PX, false, Image.FORMAT_RGBA8)
	var used: Array[Vector2i] = []
	var whole := Rect2i(0, 0, TILE_PX, TILE_PX)
	for key in 81:
		var st := [key % 3, key / 3 % 3, key / 9 % 3, key / 27]
		if not st.has(SIDE_BLEND):
			continue
		for v in VARIANTS:
			var r := _cell_rect(key * VARIANTS + v, BLEND_COLS)
			# 先画各边整条，再画各边去掉暗边的部分：两条相交处不会把一条的暗边留在另一条里面
			for layer: Array in [turned, cores]:
				for s in 4:
					if st[s] == SIDE_BLEND:
						# 各边错开变体，同一格两边不会是同一形状
						atlas.blend_rect(layer[s][(v + s * 3) % VARIANTS], whole, r.position)
			for s in 4:
				if st[s] == SIDE_OPEN:
					atlas.fill_rect(_side_band(r.position, s, OPEN_EDGE_PX), Color(0, 0, 0, 0))
			used.append(r.position / TILE_PX)
	return _source(atlas, used)


## 8 种变体各转四个方向：[侧][变体]
static func _turn_all(strip: Image) -> Array:
	var turned: Array = []
	for s in 4:
		var row: Array[Image] = []
		for v in VARIANTS:
			var im: Image = strip.get_region(_cell_rect(v, 4)) if s == 0 else (turned[s - 1][v] as Image).duplicate()
			if s > 0:
				im.rotate_90(CLOCKWISE)
			row.append(im)
		turned.append(row)
	return turned


## 去掉下缘暗边（每列最深的 RIM_PX 像素）后的贴片。
static func _strip_cores(strip: Image) -> Image:
	var out := Image.create(strip.get_width(), strip.get_height(), false, Image.FORMAT_RGBA8)
	for y in strip.get_height():
		for x in strip.get_width():
			if y % TILE_PX + RIM_PX < TILE_PX and strip.get_pixel(x, y + RIM_PX).a > 0.0:
				out.set_pixel(x, y, strip.get_pixel(x, y))
	return out


## 四角 4^4 种状态。donor 为空时只有“自身内角”一种。
static func _bake_corner(own: Image, donor: Image, strip: Image) -> TileSetAtlasSource:
	var pieces: Array = [null, own, donor, _fill_corners(strip) if strip != null else null]
	var atlas := Image.create(CORNER_COLS * TILE_PX, 256 / CORNER_COLS * TILE_PX, false, Image.FORMAT_RGBA8)
	var used: Array[Vector2i] = []
	for key in range(1, 256):
		var st := [key & 3, key >> 2 & 3, key >> 4 & 3, key >> 6]
		var ok := true
		for k in 4:
			ok = ok and (st[k] == CORNER_NONE or pieces[st[k]] != null)
		if not ok:
			continue
		var r := _cell_rect(key, CORNER_COLS)
		for k in 4:
			if st[k] != CORNER_NONE:
				atlas.blend_rect(pieces[st[k]], _cell_rect(k, 4), r.position)
		used.append(r.position / TILE_PX)
	return _source(atlas, used)


## 两段过渡在转角处相遇时缺的一小块：用贴片端头那一列的颜色按到角的距离画成四分之一圆，
## 与两侧贴片的端头同深、同色，不引入新颜色。返回 64×16，顺序同内角图。
static func _fill_corners(strip: Image) -> Image:
	var piece := Image.create(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	for y in TILE_PX:
		for x in TILE_PX:
			var d := roundi(sqrt(float(x * x + y * y)))
			if d < TILE_PX:
				piece.set_pixel(x, y, strip.get_pixel(0, d))
	var out := Image.create(4 * TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	for k in 4:
		out.blit_rect(piece, Rect2i(0, 0, TILE_PX, TILE_PX), Vector2i(k * TILE_PX, 0))
		piece.rotate_90(CLOCKWISE)
	return out


static func _source(atlas: Image, used: Array[Vector2i]) -> TileSetAtlasSource:
	var src := TileSetAtlasSource.new()
	src.texture = ImageTexture.create_from_image(atlas)
	src.texture_region_size = Vector2i(TILE_PX, TILE_PX)
	src.use_texture_padding = false
	for at in used:
		src.create_tile(at)
	return src
