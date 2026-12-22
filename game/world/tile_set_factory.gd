class_name TileSetFactory
extends RefCounted
## 由方块登记表构建前景与背景墙两套 TileSet，结果装在 TileArt 里。每种方块一个图集源，源 id = 运行期序号。
##
## 贴图优先级：验收通过的正式图集 assets/game/<id>.png（64×96，见 art/STYLE.md v1）→ 灰盒占位图
## assets/placeholder/<id>.png（16×16 单格）→ 品红方块。
## 背景墙优先用正式墙图集 <id>@wall.png（已预先压暗，按原色显示）；没有时借用 WALL_FALLBACK 指定的墙，
## 再没有就用前景贴图并按 WALL_TINT 压暗（灰盒期的做法）。

const TILE_PX := 16
const GAME_DIR := "res://assets/game"
const PLACEHOLDER_DIR := "res://assets/placeholder"
const WALL_SUFFIX := "@wall"
## 灰盒墙的压暗色。正式墙图集已压暗，不再叠加。
const WALL_TINT := Color(0.42, 0.40, 0.44)
## 大图案图集源 id 的起点（普通方块的源 id 就是方块序号，远小于它；TileMapLayer 的源 id 只有 16 位，必须小于 32768）
const MACRO_SOURCE_BASE := 20000
## 没有专门墙图的方块借用哪种墙（第一批素材只画了四种墙）
const WALL_FALLBACK := {
	"tile.lingshi_vein.low": "tile.dense_basalt",
	"tile.dimai_seal_rock": "tile.dense_basalt",
}
## 互相视为相连的方块（同组之间不画边缘）。不在任何组里的方块只与同种方块相连。
const CONNECT_GROUPS: Array = [
	["tile.weathered_sand", "tile.red_shale", "tile.dense_basalt", "tile.lingshi_vein.low",
		"tile.red_iron_ore", "tile.xuan_sand", "tile.amethyst"],
]


static func build(registry: TileRegistry) -> TileArt:
	var art := TileArt.new(registry.size())
	art.fg_set = _new_set()
	art.wall_set = _new_set()
	for i in range(1, registry.size()):
		var id := registry.id_of(i)
		var tex := _texture_for(id)
		art.fg_cells[i] = _add_source(art.fg_set, i, tex, Color.WHITE)
		var wall_tex := _texture_or_null("%s/%s%s.png" % [GAME_DIR, id, WALL_SUFFIX])
		if wall_tex == null and WALL_FALLBACK.has(id):
			wall_tex = _texture_or_null("%s/%s%s.png" % [GAME_DIR, WALL_FALLBACK[id], WALL_SUFFIX])
		if wall_tex != null:
			art.wall_cells[i] = _add_source(art.wall_set, i, wall_tex, Color.WHITE)
		else:
			art.wall_cells[i] = _add_source(art.wall_set, i, tex, WALL_TINT)
	# 大图案（第三批 H 组）：<id>@macro3 / @macro2，按 16×16 切格，每幅 n×n 格横排；源 id 另起编号段
	for i in range(1, registry.size()):
		var id := registry.id_of(i)
		for n: int in TileArt.MACRO_LEVELS:
			var mtex := _texture_or_null("%s/%s@macro%d.png" % [GAME_DIR, id, n])
			if mtex == null or mtex.get_height() != n * TILE_PX or mtex.get_width() % (n * TILE_PX) != 0:
				continue
			var sid := MACRO_SOURCE_BASE + i * 4 + n
			var src := TileSetAtlasSource.new()
			src.texture = mtex
			src.texture_region_size = Vector2i(TILE_PX, TILE_PX)
			for yy in n:
				for xx in mtex.get_width() / TILE_PX:
					src.create_tile(Vector2i(xx, yy))
			art.fg_set.add_source(src, sid)
			if not art.macro_src.has(i):
				art.macro_src[i] = {}
			art.macro_src[i][n] = [sid, mtex.get_width() / (n * TILE_PX)]
	for g: Array in CONNECT_GROUPS:
		var group_id := CONNECT_GROUPS.find(g) + 1
		for id: String in g:
			var idx := registry.index_of(id)
			if idx > 0:
				art.connect_group[idx] = group_id
	art.blend = TileBlend.new(registry, art.connect_group, func(asset_id: String) -> Texture2D:
		return _texture_or_null("%s/%s.png" % [GAME_DIR, asset_id]))
	return art


static func _new_set() -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE_PX, TILE_PX)
	return ts


## 加一个图集源，按贴图尺寸切成 16×16 的格子；返回可用的格数（1、16 或 24）。
static func _add_source(ts: TileSet, source_id: int, tex: Texture2D, tint: Color) -> int:
	var src := TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(TILE_PX, TILE_PX)
	var cols := maxi(1, tex.get_width() / TILE_PX)
	var rows := maxi(1, tex.get_height() / TILE_PX)
	var n := cols * rows
	if cols != TileArt.ATLAS_COLS or n < TileArt.MASK_CELLS:
		cols = 1
		rows = 1
		n = 1
	for k in n:
		var at := Vector2i(k % cols, k / cols)
		src.create_tile(at)
		if tint != Color.WHITE:
			src.get_tile_data(at, 0).modulate = tint
	ts.add_source(src, source_id)
	return n


static func _texture_for(id: String) -> Texture2D:
	for dir: String in [GAME_DIR, PLACEHOLDER_DIR]:
		var tex := _texture_or_null("%s/%s.png" % [dir, id])
		if tex != null:
			return tex
	# 连占位图也没有：生成一张品红方块，一眼能看出缺图
	var img := Image.create(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 0, 1))
	return ImageTexture.create_from_image(img)


static func _texture_or_null(path: String) -> Texture2D:
	return load(path) if ResourceLoader.exists(path) else null
