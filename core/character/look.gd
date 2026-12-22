class_name Look
extends RefCounted
## 角色外观（ADR 0023）：衣装与发、肤、衣三种颜色，只存 id。只影响画面，不进入任何规则结算。
##
## 不认识的 id 不算坏档：原样保留、随档写回，画面按默认显示。这样以后删改选项或换旧程序读档都不丢选择。
## 缺项、多项、类型错或空串才算坏档。

const KEYS: Array[String] = ["outfit", "hair", "skin", "cloth"]
const DEFAULT := {"outfit": "hongling", "hair": "ink", "skin": "warm_jade", "cloth": "moon_white"}
const MAX_ID_LENGTH := 64

## 创角页的选项，顺序即界面顺序：[id, 名称]
const OUTFITS := [["hongling", "红绫"], ["yuebai", "月白"]]
const HAIRS := [["ink", "墨黑"], ["dark_blue", "乌青"], ["frost_white", "霜白"], ["auburn", "赤褐"],
	["chestnut", "栗棕"], ["bamboo", "竹青"], ["violet", "黛紫"], ["dusk_gold", "暮金"]]
const SKINS := [["warm_jade", "暖玉"], ["almond", "杏仁"], ["peach", "桃白"], ["honey", "蜜糖"],
	["wheat", "棕麦"], ["terracotta", "赤陶"], ["tea", "茶褐"], ["umber", "深褐"]]
const CLOTHS := [["moon_white", "素白"], ["frost_blue", "霜蓝"], ["celadon", "青瓷"], ["turquoise", "松石"],
	["bamboo", "竹青"], ["amber", "琥珀"], ["cinnabar", "朱砂"], ["lotus", "藕紫"]]


## 合法返回空串，否则返回原因。
static func error_of(v: Variant) -> String:
	if typeof(v) != TYPE_DICTIONARY:
		return "外观缺失或格式错误"
	var d: Dictionary = v
	if d.size() != KEYS.size():
		return "外观字段应为 %d 项" % KEYS.size()
	for k in KEYS:
		var id: Variant = d.get(k)
		if typeof(id) != TYPE_STRING or (id as String).is_empty() or (id as String).length() > MAX_ID_LENGTH:
			return "外观缺少 %s（或格式错误）" % k
	return ""


static func outfit_name(id: String) -> String:
	for o: Array in OUTFITS:
		if o[0] == id:
			return o[1]
	return OUTFITS[0][1]
