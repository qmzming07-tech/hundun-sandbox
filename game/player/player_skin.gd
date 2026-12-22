class_name PlayerSkin
extends RefCounted
## 主角外观 → 贴图。衣装决定用哪套动作图；发、肤、衣的颜色按动作图旁边的分层图（<id>@parts.png）换。
##
## 颜色是默认，或这套衣装还没有分层图时，直接用原图。换色是查表：原像素在基准色里是第几档，就换成所选色阶的同一档。
## 同一外观的贴图只算一次。

const OUTFIT_PREFIX := {"hongling": "char.player.", "yuebai": "char.player_yuebai."}
const PARTS := "@parts"
const ANIMS: Array[String] = ["idle", "walk", "run", "turn", "jump", "fall", "land", "fly", "fly_fast", "cast", "lift",
	"absorb", "condense", "meditate_in", "meditate", "guard", "hurt", "hurt_heavy"]

## 手调色阶（art/player_ramps.json，发布到 assets/game/）
const RAMPS_PATH := "res://assets/game/player_ramps.json"
## 创角页色块取每组色阶的这一档
const SWATCH_STEP := 2
## 每套衣装画好时的颜色：选它就是原图
const BASE_CLOTH := {"hongling": "moon_white", "yuebai": "frost_blue"}
## 分层图颜色 → 部位
const PART_KEY := {0xff0000ff: "hair", 0x00ff00ff: "skin", 0x0000ffff: "cloth"}

static var _table := {}

var art: ArtManifest
var look: Dictionary = Look.DEFAULT.duplicate()
var _cache := {}      # 动作图 id → Texture2D，只留当前外观的


func _init(p_art: ArtManifest = null) -> void:
	art = p_art


func set_look(v: Dictionary) -> void:
	if v == look:
		return
	look = v.duplicate()
	_cache.clear()


static func prefix_of(outfit: String) -> String:
	return OUTFIT_PREFIX.get(outfit, OUTFIT_PREFIX["hongling"])


func prefix() -> String:
	return prefix_of(look["outfit"])


## 这套衣装能不能换色（有没有分层图）。
static func can_recolor(outfit: String) -> bool:
	return ResourceLoader.exists("%s/%sidle%s.png" % [ArtManifest.GAME_DIR, prefix_of(outfit), PARTS])


## 一次算好全部动作，免得第一次做某个动作时卡一下。读档、进游戏时调用。
func warm() -> void:
	for a in ANIMS:
		texture(prefix() + a)


func texture(id: String) -> Texture2D:
	var swap := _swaps()
	if swap.is_empty() or not id.begins_with(prefix()):
		return art.texture(id)
	if not _cache.has(id):
		var parts := art.texture(id + PARTS)
		_cache[id] = art.texture(id) if parts == null else _recolor(art.texture(id), parts, swap)
	return _cache[id]


## 某个颜色选项的色阶，由暗到亮；不认识的 id 返回空。
static func ramp(part: String, id: String) -> Array:
	return (_ramps()["ramps"][part] as Dictionary).get(id, [])


## 创角页色块的颜色。
static func swatch(part: String, id: String) -> Color:
	return Color(ramp(part, id)[SWATCH_STEP])


static func _ramps() -> Dictionary:
	if _table.is_empty():
		_table = JSON.parse_string(FileAccess.get_file_as_string(RAMPS_PATH))
	return _table


## 需要换的部位 → {原色 RGBA32: 新色}。默认色与不认识的 id 不换。
func _swaps() -> Dictionary:
	var out := {}
	var outfit: String = look["outfit"] if OUTFIT_PREFIX.has(look["outfit"]) else "hongling"
	var base := {"hair": "ink", "skin": "warm_jade", "cloth": BASE_CLOTH[outfit]}
	for k: String in base:
		var to := ramp(k, look[k])
		if look[k] == base[k] or to.is_empty():
			continue
		var steps: Array = _ramps()["base"][k][outfit] if k == "cloth" else _ramps()["base"][k]
		var map := {}
		for i in steps.size():
			for c: String in steps[i]:
				map[Color(c).to_rgba32()] = Color(to[i])
		out[k] = map
	return out


static func _recolor(source: Texture2D, parts: Texture2D, swap: Dictionary) -> Texture2D:
	var img := source.get_image()
	var mask := parts.get_image()
	img.convert(Image.FORMAT_RGBA8)
	mask.convert(Image.FORMAT_RGBA8)
	var px := img.get_data()
	var mk := mask.get_data()
	for i in range(0, px.size(), 4):
		if mk[i + 3] == 0:
			continue
		var part: String = PART_KEY.get(mk[i] << 24 | mk[i + 1] << 16 | mk[i + 2] << 8 | 0xff, "")
		if not swap.has(part):
			continue
		var c: Variant = swap[part].get(px[i] << 24 | px[i + 1] << 16 | px[i + 2] << 8 | 0xff)
		if c != null:
			px[i] = c.r8
			px[i + 1] = c.g8
			px[i + 2] = c.b8
	return ImageTexture.create_from_image(Image.create_from_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, px))
