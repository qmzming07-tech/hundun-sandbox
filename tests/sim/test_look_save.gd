extends TestCase
## 外观进角色档（v10，ADR 0023）：往返、旧档迁移、坏档拒绝且不改目标、不认识的 id 原样保留。

const PICK := {"outfit": "yuebai", "hair": "violet", "skin": "umber", "cloth": "cinnabar"}


func _doc(look: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(CharacterSave.serialize("c_1", "甲", SimFixture.cultivation(), BehaviorLog.new(),
		CharacterSave.DEFAULT_DIFFICULTY, 0.0, null, look)))


func test_round_trip_and_unknown_ids_kept() -> void:
	var r := CharacterSave.apply(_doc(PICK), SimFixture.cultivation(), BehaviorLog.new())
	assert_eq(r.error, "")
	assert_eq(r.look, PICK)
	var odd := {"outfit": "以后的衣装", "hair": "x", "skin": "y", "cloth": "z"}
	r = CharacterSave.apply(_doc(odd), SimFixture.cultivation(), BehaviorLog.new())
	assert_eq(r.error, "", "不认识的 id 不拒绝读档")
	assert_eq(r.look, odd, "原样保留，再存档不丢")


func test_bad_look_rejected_without_touching_target() -> void:
	var good := _doc(PICK)
	var bads: Array = [null, [], "yuebai", {}, {"outfit": "yuebai"}]
	for k in Look.KEYS:
		for v: Variant in [1, "", null, "长".repeat(Look.MAX_ID_LENGTH + 1)]:
			var one := PICK.duplicate()
			one[k] = v
			bads.append(one)
	bads.append(PICK.merged({"extra": "x"}))
	for bad: Variant in bads:
		var d := good.duplicate(true)
		d["look"] = bad
		var c := SimFixture.cultivation()
		c.lingji = 3.0
		var before := c.to_dict()
		assert_ne(CharacterSave.apply(d, c, BehaviorLog.new()).error, "", str(bad))
		assert_eq(c.to_dict(), before)
	var missing := good.duplicate(true)
	missing.erase("look")
	assert_ne(CharacterSave.apply(missing).error, "", "v10 缺 look 拒绝")


func test_v9_gets_default_look() -> void:
	var d := _doc(PICK)
	d["version"] = 9
	d.erase("look")
	var r := CharacterSave.apply(d, SimFixture.cultivation(), BehaviorLog.new())
	assert_eq(r.error, "")
	assert_eq(r.look, Look.DEFAULT)
