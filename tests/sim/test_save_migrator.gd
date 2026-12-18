extends TestCase
## 存档版本号与迁移链。


func _doc(v: Variant) -> Dictionary:
	return {"kind": "world", "version": v, "payload": 1}


func test_current_version_passes_through() -> void:
	var m := SaveMigrator.new("world", 1)
	var r := m.migrate(_doc(1))
	assert_true(r.ok, r.error)
	assert_eq(r.doc["payload"], 1)
	assert_eq(r.applied.size(), 0)


func test_json_float_version_accepted() -> void:
	var r := SaveMigrator.new("world", 1).migrate(_doc(1.0))
	assert_true(r.ok, r.error)


func test_chain_applies_in_order() -> void:
	var m := SaveMigrator.new("world", 3)
	m.register(1, func(d: Dictionary) -> Dictionary:
		d["payload"] = int(d["payload"]) * 10
		d["version"] = 2
		return d)
	m.register(2, func(d: Dictionary) -> Dictionary:
		d["renamed"] = d["payload"]
		d.erase("payload")
		d["version"] = 3
		return d)
	var src := _doc(1)
	var r := m.migrate(src)
	assert_true(r.ok, r.error)
	assert_eq(r.doc, {"kind": "world", "version": 3, "renamed": 10})
	assert_eq(Array(r.applied), [1, 2])
	assert_eq(src["payload"], 1, "迁移不得修改传入的原文档")
	var r2 := m.migrate(_doc(2))
	assert_eq(r2.doc["renamed"], 1)


func test_missing_step_fails() -> void:
	var m := SaveMigrator.new("world", 3)
	m.register(2, func(d: Dictionary) -> Dictionary:
		d["version"] = 3
		return d)
	var r := m.migrate(_doc(1))
	assert_false(r.ok)
	assert_true("1" in r.error)


func test_step_must_bump_version() -> void:
	var m := SaveMigrator.new("world", 2)
	m.register(1, func(d: Dictionary) -> Dictionary: return d)
	assert_false(m.migrate(_doc(1)).ok)


func test_rejects_newer_wrong_kind_and_garbage() -> void:
	var m := SaveMigrator.new("world", 1)
	assert_false(m.migrate(_doc(2)).ok, "比游戏新的存档要拒绝")
	assert_false(m.migrate(_doc(0)).ok)
	assert_false(m.migrate(_doc(1.5)).ok)
	assert_false(m.migrate(_doc("1")).ok)
	assert_false(m.migrate({"kind": "character", "version": 1}).ok)
	assert_false(m.migrate([1, 2]).ok)
	assert_false(m.migrate(null).ok)


func test_real_migrators_are_at_current_version() -> void:
	assert_eq(WorldSave.migrator().current_version, WorldSave.FORMAT_VERSION)
	assert_eq(CharacterSave.migrator().current_version, CharacterSave.FORMAT_VERSION)


func test_character_v1_migrates_to_starting_cultivation() -> void:
	# 阶段 1–2 的角色档没有修行状态：读出来是开局状态，位置照旧
	var v1 := {"kind": "character", "version": 1, "position": [12.5, 30.0], "velocity": [0, 0], "flying": true}
	var b := Body.new()
	var cult := SimFixture.cultivation()
	cult.set_conversion(0.8)
	assert_eq(CharacterSave.apply(v1, b, SimFixture.small_shape(), cult), "")
	assert_eq(b.position, Vector2(12.5, 30.0))
	assert_eq(cult.conversion, 0.5, "旧档回到开局转化率")
	var doc := CharacterSave.serialize(b, cult)
	assert_eq(doc["version"], 2)
	assert_true(doc.has("cultivation"))
