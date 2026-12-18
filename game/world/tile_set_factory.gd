class_name TileSetFactory
extends RefCounted
## 由方块登记表构建 TileSet：每种方块一个图集源，源 id = 运行期序号。
## 优先用验收通过的正式素材 assets/game/<id>.png，没有就用灰盒占位图 assets/placeholder/<id>.png。

const TILE_PX := 16
const GAME_DIR := "res://assets/game"
const PLACEHOLDER_DIR := "res://assets/placeholder"


static func build(registry: TileRegistry) -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE_PX, TILE_PX)
	for i in range(1, registry.size()):
		var tex := _texture_for(registry.id_of(i))
		var src := TileSetAtlasSource.new()
		src.texture = tex
		src.texture_region_size = Vector2i(TILE_PX, TILE_PX)
		src.create_tile(Vector2i.ZERO)
		ts.add_source(src, i)
	return ts


static func _texture_for(id: String) -> Texture2D:
	for dir: String in [GAME_DIR, PLACEHOLDER_DIR]:
		var path := "%s/%s.png" % [dir, id]
		if ResourceLoader.exists(path):
			return load(path)
	# 连占位图也没有：生成一张品红方块，一眼能看出缺图
	var img := Image.create(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 0, 1))
	return ImageTexture.create_from_image(img)
