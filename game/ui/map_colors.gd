class_name MapColors
extends RefCounted
## 小地图与大地图共用的取色：前景按方块主色，只有背景墙的格子压暗，空格为夜空色。

const SKY := Color("#24303f")
const SHADOW := Color("#1f1a18")
## 没有实况的区域
const UNKNOWN := Color("#192230")
## 缺图的方块
const FALLBACK := Color("#a8978a")
const WALL_DARKEN := 0.55

var art: ArtManifest
var registry: TileRegistry

var _tiles: Dictionary = {}   # 方块序号 -> Color


func _init(p_art: ArtManifest, p_registry: TileRegistry) -> void:
	art = p_art
	registry = p_registry


## 一格（Cell 编码）的颜色。
func cell_color(v: int) -> Color:
	var fg := Cell.fg(v)
	if fg != 0:
		return tile_color(fg)
	var wall := Cell.wall(v)
	if wall != 0:
		return tile_color(wall).darkened(WALL_DARKEN)
	return SKY


## 方块的颜色：图集第 15 格（内部块）的平均色；缺图时用灰褐。
func tile_color(tile: int) -> Color:
	if _tiles.has(tile):
		return _tiles[tile]
	var col := FALLBACK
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
	_tiles[tile] = col
	return col
