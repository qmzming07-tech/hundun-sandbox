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
	# 阶段 1–2 的角色档没有修行状态：读出来是开局状态；位置移到 legacy_motion，由旧档导入转成关联档
	var v1 := {"kind": "character", "version": 1, "position": [12.5, 30.0], "velocity": [0, 0], "flying": true}
	var cult := SimFixture.cultivation()
	cult.set_conversion(0.8)
	var r := CharacterSave.apply(v1, cult, BehaviorLog.new())
	assert_eq(r.error, "")
	assert_eq(cult.conversion, 0.5, "旧档回到开局转化率")
	var b := Body.new()
	assert_eq(LinkSave.apply_motion(r.legacy_motion, b, SimFixture.small_shape()), "")
	assert_eq(b.position, Vector2(12.5, 30.0))
	var doc := CharacterSave.serialize("c_1", r.name, cult, BehaviorLog.new())
	assert_eq(doc["version"], CharacterSave.FORMAT_VERSION)
	assert_false(doc.has("position"), "位置不再存在角色档里")


func test_character_v2_keeps_cultivation_and_marks_history_migrated() -> void:
	var v2 := {"kind": "character", "version": 2, "position": [1, 2], "velocity": [0, 0], "flying": false,
		"cultivation": {"conversion": 0.7, "lingji": 50, "vitality": 80, "items": {"item.lingshi.low": 3}}}
	var cult := SimFixture.cultivation()
	var log := BehaviorLog.new()
	var r := CharacterSave.apply(v2, cult, log)
	assert_eq(r.error, "")
	assert_true(absf(cult.conversion - 0.7) < 1e-6)
	assert_eq(cult.item_count("item.lingshi.low"), 3)
	assert_eq(log.since, "migrated", "迁移来的角色从迁移那天起记行为历史")


func test_unknown_realm_is_refused_not_truncated() -> void:
	var cult := SimFixture.cultivation()
	var d := cult.to_dict()
	d["realm"] = "realm.ningzhen"
	assert_ne(cult.apply_dict(d), "", "凝真存档在只支持蜕凡的版本里读档：拒绝，而不是截回蜕凡")


func test_world_v1_gets_id_fields() -> void:
	var g := SimFixture.terrain_grid(5)
	var doc := WorldSave.serialize(g)
	doc["version"] = 1
	for k: String in ["id", "name", "spawn_x", "world_time"]:
		doc.erase(k)
	var r := WorldSave.deserialize(JSON.parse_string(JSON.stringify(doc)), SimFixture.registry(), SimFixture.make_terrain)
	assert_true(r.ok, r.error)
	assert_eq(r.spawn_x, null)
	assert_eq(r.world_time, 0.0)


## 审查 0008 F3：A1 的 v3 角色档（有 guard、没有计时）迁移到 v4 能读出；没有 guard 的按满护体。
func test_character_v3_with_guard_migrates_to_v4() -> void:
	var v3 := {"kind": "character", "version": 3, "id": "c_1", "name": "甲", "difficulty": "default",
		"start_rewards_granted": true,
		"cultivation": {"realm": "realm.tuifan", "conversion": 0.6, "lingji": 10, "vitality": 70, "guard": 0, "items": {}},
		"behavior": {}}
	var cult := SimFixture.cultivation()
	var r := CharacterSave.apply(v3, cult, BehaviorLog.new())
	assert_eq(r.error, "")
	assert_eq(cult.vitality, 70.0)
	assert_true(cult.vitals.rebuilding(), "v3 存档护体为 0：读档重新开始重构")
	(v3["cultivation"] as Dictionary).erase("guard")
	var cult2 := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(v3, cult2, BehaviorLog.new()).error, "")
	assert_eq(cult2.guard, cult2.max_guard(), "v3 存档没有护体：按满护体")
	var doc := CharacterSave.serialize("c_1", "甲", cult, BehaviorLog.new())
	assert_eq(doc["version"], CharacterSave.FORMAT_VERSION)
	assert_true((doc["cultivation"] as Dictionary).has("rebuild_left"))
