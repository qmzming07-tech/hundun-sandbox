class_name CharacterSave
extends RefCounted
## 角色档：与世界档分开存放。阶段 1 只有色块主角的位置与运动状态。
##
## 文档结构（version 1）：
## {"kind": "character", "version": 1, "position": [x, y], "velocity": [x, y], "flying": bool}

const KIND := "character"
const FORMAT_VERSION := 1


static func migrator() -> SaveMigrator:
	return SaveMigrator.new(KIND, FORMAT_VERSION)


static func serialize(body: Body) -> Dictionary:
	return {
		"kind": KIND,
		"version": FORMAT_VERSION,
		"position": [body.position.x, body.position.y],
		"velocity": [body.velocity.x, body.velocity.y],
		"flying": body.flying,
	}


## 把文档写入 body。返回错误信息，空字符串表示成功。
static func apply(doc: Variant, body: Body, shape: WorldShape) -> String:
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
	return ""
