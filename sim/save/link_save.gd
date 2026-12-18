class_name LinkSave
extends RefCounted
## 关联档：某个角色在某个世界里的状态（设计总纲第 9 节“角色 × 世界”）。
##
## 文档结构（version 1）：
## {"kind": "link", "version": 1, "character": "c_…", "world": "w_…",
##  "position": [x, y], "velocity": [x, y], "flying": bool,
##  "respawn": null | [x, y],     # 该角色在该世界选定的重生点；null 用世界的出生点（第 2c 步可设多个）
##  "explored": {}, "marks": []}  # 探索地图与个人标记（第 3 步填）
## 世界的全局出生点在世界档里（审查 0004 F6）。

const KIND := "link"
const FORMAT_VERSION := 1


static func migrator() -> SaveMigrator:
	return SaveMigrator.new(KIND, FORMAT_VERSION)


static func serialize(character_id: String, world_id: String, body: Body, respawn: Variant = null) -> Dictionary:
	return {
		"kind": KIND,
		"version": FORMAT_VERSION,
		"character": character_id,
		"world": world_id,
		"position": [body.position.x, body.position.y],
		"velocity": [body.velocity.x, body.velocity.y],
		"flying": body.flying,
		"respawn": respawn,
		"explored": {},
		"marks": [],
	}


## 把位置与运动写入 body（先写临时对象，出错时 body 可能被部分写入）。返回错误信息，空字符串表示成功。
static func apply(doc: Variant, body: Body, shape: WorldShape) -> String:
	var mig := migrator().migrate(doc)
	if not mig.ok:
		return mig.error
	return apply_motion(mig.doc, body, shape)


## 位置、速度、飞行状态（关联档与旧角色档的 legacy_motion 共用）。
static func apply_motion(d: Dictionary, body: Body, shape: WorldShape) -> String:
	var p: Variant = d.get("position")
	var v: Variant = d.get("velocity", [0, 0])
	if typeof(p) != TYPE_ARRAY or p.size() != 2 or typeof(v) != TYPE_ARRAY or v.size() != 2:
		return "位置或速度格式错误"
	var pos := Vector2(float(p[0]), float(p[1]))
	if not (is_finite(pos.x) and is_finite(pos.y)):
		return "位置不是有限数"
	body.position = Vector2(shape.wrap_xf(pos.x), clampf(pos.y, -64.0, float(shape.height_cells)))
	body.velocity = Vector2(float(v[0]), float(v[1]))
	body.flying = bool(d.get("flying", false))
	return ""
