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


## ---- v1.2 扩展字段（第三批起）：帧号从 0 数，区间含首尾 ----

## 整数数组字段（frame_hold、scrape_frames 等）；没有返回空数组。
func ints(id: String, key: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	var a: Variant = spec(id).get(key)
	if typeof(a) == TYPE_ARRAY:
		for v in a:
			out.append(int(v))
	elif typeof(a) == TYPE_FLOAT or typeof(a) == TYPE_INT:
		out.append(int(a))
	return out


## 区间字段（loop_range、finish_range、release_range）；没有返回 (-1, -1)。
func range_of(id: String, key: String) -> Vector2i:
	var a := ints(id, key)
	return Vector2i(a[0], a[1]) if a.size() == 2 else Vector2i(-1, -1)


## 第 i 帧的时长倍数（frame_hold，默认 1）。
func hold(id: String, i: int) -> int:
	var a := ints(id, "frame_hold")
	return maxi(1, a[i]) if i >= 0 and i < a.size() else 1


## 事件帧（event_frame，可为单个或数组）。
func event_frames(id: String) -> PackedInt32Array:
	return ints(id, "event_frame")


func hold_last(id: String) -> bool:
	return bool(spec(id).get("hold_last", false))


## 受击盒 hurtbox_px [x, y, 宽, 高]（帧内像素）；全 0 或没有返回空 Rect2（该动作不可被击中）。
func hurtbox(id: String) -> Rect2:
	var a := ints(id, "hurtbox_px")
	if a.size() != 4 or a[2] <= 0 or a[3] <= 0:
		return Rect2()
	return Rect2(a[0], a[1], a[2], a[3])


## 九宫格边宽 slice_px，登记顺序为上右下左；返回 Vector4i(左, 上, 右, 下)，与 NinePatchRect 的 patch_margin 对应。
func slice_ltrb(id: String) -> Vector4i:
	var a := ints(id, "slice_px")
	if a.size() != 4:
		return Vector4i.ZERO
	return Vector4i(a[3], a[0], a[1], a[2])


## 名字在 row_order / variants / order 里的下标；没有返回 -1。
func name_index(id: String, key: String, name: String) -> int:
	var a: Variant = spec(id).get(key)
	return (a as Array).find(name) if typeof(a) == TYPE_ARRAY else -1


## 分行帧条（rows / frames_per_row / row_order）：第 row 行的第 i 帧的帧号。
func row_frame(id: String, row: int, i: int) -> int:
	var per := maxi(1, int(spec(id).get("frames_per_row", spec(id).get("cols", 1))))
	# 没登记 rows 时按帧数与每行帧数推算（如 fx.scorch_glow：4 列 24 帧 = 6 行）
	var rows := int(spec(id).get("rows", ceili(float(frame_count(id)) / per)))
	return clampi(row, 0, rows - 1) * per + clampi(i, 0, per - 1)


func frames_per_row(id: String) -> int:
	return int(spec(id).get("frames_per_row", spec(id).get("cols", 1)))


## 状态变体（variants / frames_per_variant）：变体 name 的第 i 帧的帧号；没有该变体返回 -1。
func variant_frame(id: String, name: String, i: int) -> int:
	var v := name_index(id, "variants", name)
	if v < 0:
		return -1
	var per := int(spec(id).get("frames_per_variant", 1))
	return v * per + posmod(i, per)


func _path(id: String) -> String:
	return "%s/%s.png" % [GAME_DIR, id]
