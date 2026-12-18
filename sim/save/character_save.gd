class_name CharacterSave
extends RefCounted
## 角色档：与世界档分开存放。主角的位置、运动状态与修行状态。
##
## 文档结构（version 2）：
## {"kind": "character", "version": 2, "position": [x, y], "velocity": [x, y], "flying": bool,
##  "cultivation": {"conversion": float, "lingji": float, "vitality": float, "items": {物品 id: 数量}}}
## version 1（阶段 1–2）没有 cultivation，迁移时补空字典：读出来是开局的修行状态。

const KIND := "character"
const FORMAT_VERSION := 2


static func migrator() -> SaveMigrator:
	var m := SaveMigrator.new(KIND, FORMAT_VERSION)
	m.register(1, _v1_to_v2)
	return m


static func _v1_to_v2(doc: Dictionary) -> Dictionary:
	doc["version"] = 2
	doc["cultivation"] = {}
	return doc


static func serialize(body: Body, cultivation: Cultivation = null) -> Dictionary:
	return {
		"kind": KIND,
		"version": FORMAT_VERSION,
		"position": [body.position.x, body.position.y],
		"velocity": [body.velocity.x, body.velocity.y],
		"flying": body.flying,
		"cultivation": cultivation.to_dict() if cultivation != null else {},
	}


## 把文档写入 body（与 cultivation，若给出）。返回错误信息，空字符串表示成功。
## 出错时 body 可能已被部分写入、cultivation 不变；调用方应先写进临时对象（main 用 probe）。
static func apply(doc: Variant, body: Body, shape: WorldShape, cultivation: Cultivation = null) -> String:
	var mig := migrator().migrate(doc)
	if not mig.ok:
		return mig.error
	var d := mig.doc
	var p: Variant = d.get("position")
	var v: Variant = d.get("velocity", [0, 0])
	if typeof(p) != TYPE_ARRAY or p.size() != 2 or typeof(v) != TYPE_ARRAY or v.size() != 2:
		return "角色档的位置或速度格式错误"
	var pos := Vector2(float(p[0]), float(p[1]))
	if not (is_finite(pos.x) and is_finite(pos.y)):
		return "角色档的位置不是有限数"
	body.position = Vector2(shape.wrap_xf(pos.x), clampf(pos.y, -64.0, float(shape.height_cells)))
	body.velocity = Vector2(float(v[0]), float(v[1]))
	body.flying = bool(d.get("flying", false))
	if cultivation != null:
		var cd: Variant = d.get("cultivation", {})
		if typeof(cd) == TYPE_DICTIONARY and (cd as Dictionary).is_empty():
			cultivation.reset()
			return ""
		return cultivation.apply_dict(cd)
	return ""
