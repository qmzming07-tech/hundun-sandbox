class_name CharacterSave
extends RefCounted
## 角色档：跟着角色走、与世界无关的一切（设计总纲第 9 节）。
##
## 文档结构（version 4）：
## {"kind": "character", "version": 4, "id": "c_…", "name": str, "difficulty": "default",
##  "start_rewards_granted": bool,                 # 开局奖励只在创建角色时发一次，换世界不重发
##  "cultivation": {"realm", "conversion", "lingji", "items",
##                  "guard", "vitality",                          # 护体、体魄当前值
##                  "guard_slow_left", "body_slow_left",          # 受损降速还剩几秒，0 = 常态
##                  "rebuild_left"},                              # 护体重构剩余秒数，-1 = 不在重构
##  (计时都是有界的有限数；类型错或非有限数拒绝读档，越界截到合法范围。缺 guard 按满护体。)
##  "behavior": {...}}                             # BehaviorLog，一点真的原料
## 位置、速度、重生点属于“角色 × 世界”，在关联档（LinkSave）里。
##
## 旧版本：v1（阶段 1–2）只有位置与运动；v2（阶段 3a）加了 cultivation。二者都把位置存在角色档里，
## 迁移到 v3 时位置移到 legacy_motion 字段，由旧档导入（LegacyImport）转成关联档。
## v3（A1 前后）的 cultivation 可能带 guard、不带计时；迁移到 v4 时补两项降速计时为 0（常态），
## 不补 rebuild_left：读档时护体为 0 就重新开始重构（Cultivation.apply_dict）。缺 guard 读档时按满护体。

const KIND := "character"
const FORMAT_VERSION := 4
const DEFAULT_NAME := "无名散修"
const DEFAULT_DIFFICULTY := "default"


## apply() 的结果。
class Result extends RefCounted:
	var error := ""
	var id := ""
	var name := ""
	var difficulty := DEFAULT_DIFFICULTY
	var start_rewards_granted := true
	## 只有从 v1/v2 迁移来的文档才有：{"position": [x, y], "velocity": [x, y], "flying": bool}
	var legacy_motion: Dictionary = {}


static func migrator() -> SaveMigrator:
	var m := SaveMigrator.new(KIND, FORMAT_VERSION)
	m.register(1, _v1_to_v2)
	m.register(2, _v2_to_v3)
	m.register(3, _v3_to_v4)
	return m


static func _v1_to_v2(doc: Dictionary) -> Dictionary:
	doc["version"] = 2
	doc["cultivation"] = {}
	return doc


static func _v2_to_v3(doc: Dictionary) -> Dictionary:
	var out := {
		"kind": KIND, "version": 3, "id": "", "name": DEFAULT_NAME, "difficulty": DEFAULT_DIFFICULTY,
		# 旧角色当初已经领过开局状态
		"start_rewards_granted": true,
		"cultivation": doc.get("cultivation", {}),
		"behavior": {"version": BehaviorLog.VERSION, "since": "migrated"},
		"legacy_motion": {
			"position": doc.get("position"), "velocity": doc.get("velocity", [0, 0]), "flying": doc.get("flying", false)},
	}
	return out


static func _v3_to_v4(doc: Dictionary) -> Dictionary:
	doc["version"] = 4
	var cd: Variant = doc.get("cultivation", {})
	if typeof(cd) == TYPE_DICTIONARY and not (cd as Dictionary).is_empty():
		var c: Dictionary = cd
		if not c.has("guard_slow_left"):
			c["guard_slow_left"] = 0.0
		if not c.has("body_slow_left"):
			c["body_slow_left"] = 0.0
		doc["cultivation"] = c
	return doc


static func serialize(id: String, name: String, cultivation: Cultivation, behavior: BehaviorLog,
		difficulty: String = DEFAULT_DIFFICULTY) -> Dictionary:
	return {
		"kind": KIND,
		"version": FORMAT_VERSION,
		"id": id,
		"name": name,
		"difficulty": difficulty,
		"start_rewards_granted": true,
		"cultivation": cultivation.to_dict(),
		"behavior": behavior.to_dict() if behavior != null else {},
	}


## 把文档写进 cultivation 与 behavior（都可为 null）。出错时二者可能已被部分写入：调用方应先写进临时对象。
## 空的 cultivation 字典（v1 迁移来的）表示开局修行状态。
static func apply(doc: Variant, cultivation: Cultivation = null, behavior: BehaviorLog = null) -> Result:
	var r := Result.new()
	var mig := migrator().migrate(doc)
	if not mig.ok:
		r.error = mig.error
		return r
	var d := mig.doc
	r.id = str(d.get("id", ""))
	r.name = str(d.get("name", DEFAULT_NAME))
	r.difficulty = str(d.get("difficulty", DEFAULT_DIFFICULTY))
	r.start_rewards_granted = bool(d.get("start_rewards_granted", true))
	var lm: Variant = d.get("legacy_motion", {})
	if typeof(lm) == TYPE_DICTIONARY:
		r.legacy_motion = lm
	if cultivation != null:
		var cd: Variant = d.get("cultivation", {})
		if typeof(cd) == TYPE_DICTIONARY and (cd as Dictionary).is_empty():
			cultivation.reset()
		else:
			r.error = cultivation.apply_dict(cd)
			if r.error != "":
				return r
	if behavior != null:
		r.error = behavior.apply_dict(d.get("behavior", {}))
	return r
