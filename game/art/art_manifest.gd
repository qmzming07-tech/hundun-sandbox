class_name ArtManifest
extends RefCounted
## 正式美术素材的登记表：读 assets/game/manifest.json（由 tools/check_assets.py --apply 生成），
## 提供每个素材的版式（整图、帧尺寸、列数、帧数）与播放参数（帧率、循环、锚点等），并加载贴图。
## 只认验收通过、已复制到 assets/game/ 的素材；没有正式素材时调用方自行退回灰盒画法。

const GAME_DIR := "res://assets/game"
const MANIFEST_PATH := "res://assets/game/manifest.json"

var _assets: Dictionary = {}
var _textures: Dictionary = {}


static func load_default() -> ArtManifest:
	var m := ArtManifest.new()
	m.load_from(MANIFEST_PATH)
	return m


func load_from(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(doc) != TYPE_DICTIONARY or typeof(doc.get("assets")) != TYPE_DICTIONARY:
		push_warning("美术登记表格式不对：%s" % path)
		return false
	_assets = doc["assets"]
	return true


func has(id: String) -> bool:
	return _assets.has(id) and ResourceLoader.exists(_path(id))


func spec(id: String) -> Dictionary:
	return _assets.get(id, {})


## 正式贴图；没有返回 null。
func texture(id: String) -> Texture2D:
	if _textures.has(id):
		return _textures[id]
	var tex: Texture2D = null
	if ResourceLoader.exists(_path(id)):
		tex = load(_path(id))
	_textures[id] = tex
	return tex


func frame_size(id: String) -> Vector2i:
	var f: Array = spec(id).get("frame", [0, 0])
	return Vector2i(int(f[0]), int(f[1]))


func frame_count(id: String) -> int:
	return int(spec(id).get("count", 1))


func fps(id: String) -> float:
	return float(spec(id).get("fps", 0))


func loops(id: String) -> bool:
	return bool(spec(id).get("loop", false))


func vec2(id: String, key: String, fallback: Vector2) -> Vector2:
	var a: Variant = spec(id).get(key)
	if typeof(a) != TYPE_ARRAY or (a as Array).size() < 2:
		return fallback
	return Vector2(float(a[0]), float(a[1]))


## 第 i 帧在整图中的区域。
func frame_rect(id: String, i: int) -> Rect2:
	var fs := frame_size(id)
	var cols := maxi(1, int(spec(id).get("cols", 1)))
	return Rect2(Vector2((i % cols) * fs.x, (i / cols) * fs.y), Vector2(fs))


func _path(id: String) -> String:
	return "%s/%s.png" % [GAME_DIR, id]
