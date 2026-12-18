extends TestCase
## 审查 0012 F1 的回归：v2–v4 旧角色档的 cultivation 为空字典或缺失时拒绝读档，原修为、储物、瞬态不变，
## 不发信号；v1 开局与合法非空旧档迁移照常。

const STONE := "item.lingshi.low"


func _live() -> Cultivation:
	var c := SimFixture.cultivation()
	c.set_conversion_bp(8200)
	assert_eq(c.inventory.add(STONE, 19), 0)
	c.refine_left = 0.75
	return c


## 各旧版本的最小文档骨架（不含 cultivation 与新版 inventory）
func _old_doc(version: int) -> Dictionary:
	var d := {"kind": "character", "version": version}
	if version == 2:
		d["position"] = [1, 2]
	else:
		d["id"] = "c_old"
		d["name"] = "甲"
		d["start_rewards_granted"] = true
		d["behavior"] = {"version": BehaviorLog.VERSION, "since": "migrated"}
		d["legacy_motion"] = {}
	return d


func _assert_rejected_untouched(doc: Dictionary, why: String) -> void:
	var live := _live()
	var fired: Array[int] = [0]
	live.sub_rank_changed.connect(func(_a: int, _b: int) -> void: fired[0] += 1)
	var keep_cult := live.to_dict()
	var keep_inv := live.inventory.to_dict()
	var r := CharacterSave.apply(doc, live, BehaviorLog.new())
	assert_ne(r.error, "", why)
	assert_eq(live.conversion_bp, 8200, why + "：修为不变")
	assert_eq(live.inventory.count(STONE), 19, why + "：灵石不变")
	assert_eq(live.to_dict(), keep_cult, why + "：修行不变")
	assert_eq(live.inventory.to_dict(), keep_inv, why + "：储物不变")
	assert_eq(live.refine_left, 0.75, why + "：炼化计时不变")
	assert_eq(fired[0], 0, why + "：不发信号")


func test_v2_to_v4_empty_cultivation_is_rejected() -> void:
	for v: int in [2, 3, 4]:
		var d := _old_doc(v)
		d["cultivation"] = {}
		_assert_rejected_untouched(d, "v%d 空修行字典" % v)


func test_v2_to_v4_missing_cultivation_is_rejected() -> void:
	for v: int in [2, 3, 4]:
		_assert_rejected_untouched(_old_doc(v), "v%d 缺 cultivation" % v)


func test_v2_to_v4_null_cultivation_is_rejected() -> void:
	for v: int in [2, 3, 4]:
		var d := _old_doc(v)
		d["cultivation"] = null
		_assert_rejected_untouched(d, "v%d cultivation 为 null" % v)


func test_v5_missing_cultivation_is_rejected() -> void:
	var src := SimFixture.cultivation()
	var d: Dictionary = JSON.parse_string(JSON.stringify(
			CharacterSave.serialize("c_1", "甲", src, BehaviorLog.new())))
	d.erase("cultivation")
	_assert_rejected_untouched(d, "v5 缺 cultivation")


func test_v1_still_starts_fresh() -> void:
	var live := _live()
	var r := CharacterSave.apply({"kind": "character", "version": 1, "position": [1, 2]}, live, BehaviorLog.new())
	assert_eq(r.error, "")
	assert_eq(live.conversion_bp, live.start_bp(), "v1 迁移按开局修行状态")
	assert_eq(live.inventory.count(STONE), 0, "v1 没有物品")


func test_valid_old_docs_still_migrate() -> void:
	# v2–v4 合法非空修行数据仍按旧格式补字段读入
	for v: int in [2, 3, 4]:
		var d := _old_doc(v)
		d["cultivation"] = {"conversion": 0.82, "lingji": 3.0, "items": {STONE: 7}}
		var live := SimFixture.cultivation()
		var r := CharacterSave.apply(d, live, BehaviorLog.new())
		assert_eq(r.error, "", "v%d 合法旧档" % v)
		assert_eq(live.conversion_bp, 8200, "v%d 修为换算成基点" % v)
		assert_eq(live.inventory.count(STONE), 7, "v%d 旧物品计数入包" % v)
