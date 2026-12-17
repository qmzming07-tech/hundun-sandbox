extends TestCase
## 用设定仓库中的黄金用例检验位格判定。用例来源：world-data/rules/golden/rank_check.json

var data: WorldData


func before_each() -> void:
	data = WorldData.new()
	data.load_from()


func test_world_data_loads() -> void:
	assert_true(data.errors.is_empty(), "加载错误：%s" % ", ".join(data.errors))


func test_rule_version_matches_golden() -> void:
	var g := data.golden("rank_check")
	assert_eq(g.get("rule_version"), RankCheck.RULE_VERSION, "规则版本与黄金用例不一致，先同步实现")


func test_all_golden_cases() -> void:
	var g := data.golden("rank_check")
	var cases: Array = g.get("cases", [])
	assert_true(cases.size() > 0, "黄金用例为空")
	for c: Dictionary in cases:
		var got := RankCheck.resolve_dict(c["input"])
		var expect: Dictionary = c["expect"]
		for key: String in expect:
			assert_eq(got.get(key), expect[key], "%s %s — %s" % [c["id"], key, c["desc"]])
