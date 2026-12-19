extends TestCase
## 采集去向（T08）：黄金用例、预设数据合法、预览守恒且不改真身。

const GOLDEN := "res://tests/core/golden/gather.json"
const SAND := "item.weathered_sand"
const STONE := "item.lingshi.low"


func _golden() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))


func test_rule_version_matches_golden() -> void:
	assert_eq(_golden().get("rule_version"), GatherRule.RULE_VERSION)


func test_all_golden_cases() -> void:
	var cases: Array = _golden().get("cases", [])
	assert_true(cases.size() >= 8, "黄金用例太少")
	for c: Dictionary in cases:
		var got := GatherRule.resolve_dict(c["input"])
		var expect: Dictionary = c["expect"]
		for key: String in expect:
			assert_eq(got.get(key), expect[key], "%s %s — %s" % [c["id"], key, c["desc"]])


func test_data_presets_valid_and_cover_both_tiers() -> void:
	var tiers := {}
	for p: Dictionary in SimFixture.data().table("gather_presets"):
		assert_eq(GatherRule.preset_error(p), "", str(p.get("id")))
		tiers[str(p.get("tier", ""))] = str(p.get("mode", ""))
	assert_eq(tiers.get("restrained"), "gather", "收敛档是主动采集")
	assert_eq(tiers.get("full"), "destroy", "全力档是破坏动作")


func _cat(id: String) -> String:
	return SimFixture.cultivation().inventory.catalog.category(id)


func test_preview_conserves_every_product_and_does_not_touch_bag() -> void:
	var c := SimFixture.cultivation()
	var carry := c.inventory.carry
	# 只剩 1 格空位：砂岩放下 99 个后其余保留原块
	for i in carry.size() - 1:
		assert_eq(carry.add("item.rock_brick", 99), 0)
	var before := carry.to_dict()
	var preset := {"mode": "gather", "refine": [], "discard": []}
	var products := {SAND: 120, STONE: 3}
	var p := GatherRule.preview(preset, products, 7, 2, carry.clone(), 100.0, func(_id: String) -> float: return 0.0, _cat)
	assert_eq(carry.to_dict(), before, "预览不改真身")
	for id: String in products:
		var total := 0
		for key: String in ["keep", "refine", "discard", "world_drop", "keep_block"]:
			total += int(p[key].get(id, 0))
		assert_eq(total, int(products[id]), "%s 每一个都有去向" % id)
	assert_eq(int(p["keep"].get(STONE, 0)), 3, "按 id 排序处理：灵石先占最后一格")
	assert_eq(int(p["keep"].get(SAND, 0)), 0, "砂岩不能与灵石同格")
	assert_eq(int(p["keep_block"].get(SAND, 0)), 120, "放不下的全部保留原块")
	assert_eq(int(p["keep_block"].get(STONE, 0)), 0)
	assert_eq(int(p["dissipate"]), 7)
	assert_eq(int(p["blocked"]), 2)
	assert_eq(int(p["bag_free"]), 0)


func test_preview_refine_limited_by_room() -> void:
	var preset := {"mode": "gather", "refine": ["item.lingshi.low"], "discard": []}
	var p := GatherRule.preview(preset, {STONE: 5}, 0, 0, SimFixture.cultivation().inventory.carry.clone(), 25.0,
		func(_id: String) -> float: return 10.0, _cat)
	assert_eq(int(p["refine"].get(STONE, 0)), 2, "接得住两块的所得")
	assert_eq(int(p["keep_block"].get(STONE, 0)), 3, "接不住的保留原块")
	assert_eq(float(p["refine_gain"]), 20.0)


func test_preview_routes_match_counts() -> void:
	# 第三批 C 组逐格标记：routes 按处理顺序列出每件产物的去向，总数与分类计数一致
	var preset := {"mode": "gather", "refine": ["item.lingshi.low"], "discard": []}
	var p := GatherRule.preview(preset, {STONE: 5, SAND: 2}, 0, 0, SimFixture.cultivation().inventory.carry.clone(), 25.0,
		func(_id: String) -> float: return 10.0, _cat)
	for id: String in [STONE, SAND]:
		var routes: Array = p["routes"][id]
		var counts := {}
		for k: String in routes:
			counts[k] = int(counts.get(k, 0)) + 1
		for k: String in counts:
			assert_eq(int((p[k] as Dictionary).get(id, 0)), int(counts[k]), "%s 的 %s 去向数一致" % [id, k])
	assert_eq(p["routes"][STONE], ["refine", "refine", "keep_block", "keep_block", "keep_block"], "按处理顺序")
