extends TestCase
## 位格有效系数：黄金用例 + 取整与“不叠加”的性质。

const GOLDEN := "res://tests/core/golden/rank_coefficient.json"


func _golden() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))


func test_rule_version_matches_golden() -> void:
	assert_eq(_golden().get("rule_version"), RankCoefficient.RULE_VERSION)


func test_all_golden_cases() -> void:
	var cases: Array = _golden().get("cases", [])
	assert_true(cases.size() >= 10, "黄金用例太少")
	for c: Dictionary in cases:
		var got := RankCoefficient.resolve_dict(c["input"])
		var expect: Dictionary = c["expect"]
		for key: String in expect:
			assert_eq(got.get(key), expect[key], "%s %s — %s" % [c["id"], key, c["desc"]])
		if expect.get("outcome") == "invalid":
			assert_false(got.has("coefficient"), "%s 不合法时不给系数" % c["id"])


func test_never_above_one() -> void:
	# 高位格没有额外倍率：任意合法组合的系数都不超过 1
	for sr in range(0, 10):
		for ss in range(0, 4):
			for tr in range(0, 10):
				for ts in range(0, 4):
					var s := RankValue.new(sr, ss)
					var t := RankValue.new(tr, ts)
					if not s.is_valid() or not t.is_valid():
						continue
					var k := RankCoefficient.resolve(s, t)
					assert_true(k >= 0.0 and k <= 1.0, "%s → %s 系数 %s" % [s, t, k])
					if sr < tr and tr > 0:
						assert_eq(k, 0.0, "大位格低于目标必须为 0")


func test_scale_rounds_once_and_floors_only_positive() -> void:
	assert_eq(RankCoefficient.scale(100, 0.9), 90)
	assert_eq(RankCoefficient.scale(1, 0.5), 1, "正伤害保底 1")
	assert_eq(RankCoefficient.scale(0, 1.0), 0, "零伤害不保底")
	assert_eq(RankCoefficient.scale(100, 0.0), 0, "被挡下不保底")
	assert_eq(RankCoefficient.scale(-5, 1.0), 0)
