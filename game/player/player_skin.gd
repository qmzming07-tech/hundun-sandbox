class_name PlayerSkin
extends RefCounted
## 主角外观 → 贴图。衣装决定用哪套动作图；发、肤、衣的颜色按动作图旁边的分层图（<id>@parts.png）换。
##
## 颜色是默认，或这套衣装还没有分层图时，直接用原图。换色按原像素的明暗缩放代表色，保留画好的明暗关系；
## 同一外观的贴图只算一次。以后有手调色阶（art/player_ramps.json）时改 _shade 即可。

const OUTFIT_PREFIX := {"hongling": "char.player.", "yuebai": "char.player_yuebai."}
const PARTS := "@parts"
const ANIMS: Array[String] = ["idle", "walk", "run", "turn", "jump", "fall", "land", "fly", "fly_fast", "cast", "lift",
	"absorb", "condense", "meditate_in", "meditate", "guard", "hurt", "hurt_heavy"]

## 各颜色 id 的代表色，创角页色块也用它
const TONES := {
	"hair": {"ink": "242333", "dark_blue": "293956", "frost_white": "d2d4df", "auburn": "803e37",
		"chestnut": "744e42", "bamboo": "306061", "violet": "5f466e", "dusk_gold": "b28254"},
	"skin": {"warm_jade": "ffba81", "almond": "f8cfad", "peach": "f5b6a1", "honey": "e59e6b",
		"wheat": "c38256", "terracotta": "ad6552", "tea": "885142", "umber": "663f39"},
	"cloth": {"moon_white": "ffe4bd", "frost_blue": "badbfd", "celadon": "86ccb5", "turquoise": "4b93a0",
		"bamboo": "788c57", "amber": "e4a759", "cinnabar": "cb6155", "lotus": "a78ac1"},
}
## 每套衣装画好时的颜色：选它就是原图
const BASE_CLOTH := {"hongling": "moon_white", "yuebai": "frost_blue"}
## 分层图颜色 → 部位；代表色对应的原像素亮度（比它亮的往白里提，比它暗的压暗）
const PART_KEY := {0xff0000ff: "hair", 0x00ff00ff: "skin", 0x0000ffff: "cloth"}
const REFERENCE := {"hair": 0.243, "skin": 0.70, "cloth": 0.79}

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


## 需要换的部位 → 代表色。默认色与不认识的 id 不换。
func _swaps() -> Dictionary:
	var out := {}
	var outfit: String = look["outfit"] if OUTFIT_PREFIX.has(look["outfit"]) else "hongling"
	var base := {"hair": "ink", "skin": "warm_jade", "cloth": BASE_CLOTH[outfit]}
	for k: String in base:
		if look[k] != base[k] and (TONES[k] as Dictionary).has(look[k]):
			out[k] = Color(TONES[k][look[k]])
	return out


static func _recolor(source: Texture2D, parts: Texture2D, swap: Dictionary) -> Texture2D:
	var img := source.get_image()
	var mask := parts.get_image()
	img.convert(Image.FORMAT_RGBA8)
	mask.convert(Image.FORMAT_RGBA8)
	var px := img.get_data()
	var mk := mask.get_data()
	var seen := {}
	for i in range(0, px.size(), 4):
		if mk[i + 3] == 0:
			continue
		var part: String = PART_KEY.get(mk[i] << 24 | mk[i + 1] << 16 | mk[i + 2] << 8 | 0xff, "")
		if not swap.has(part):
			continue
		var key := [part, px[i], px[i + 1], px[i + 2]]
		if not seen.has(key):
			seen[key] = _shade(part, Color8(px[i], px[i + 1], px[i + 2]), swap[part])
		var c: Color = seen[key]
		px[i] = c.r8
		px[i + 1] = c.g8
		px[i + 2] = c.b8
	return ImageTexture.create_from_image(Image.create_from_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, px))


static func _shade(part: String, from: Color, tone: Color) -> Color:
	var level := from.get_luminance() / float(REFERENCE[part])
	if level >= 1.0:
		return tone.lerp(Color.WHITE, clampf((level - 1.0) * 1.6, 0.0, 0.45))
	# 暗部略偏冷，和画好的阴影一致
	var k := lerpf(1.0, level, 0.6 if part == "skin" else 0.85)      # 脸小，明暗压平些，深肤色才看得清
	return Color(tone.r * k * lerpf(0.92, 1.0, k), tone.g * k * lerpf(0.95, 1.0, k), tone.b * k)
