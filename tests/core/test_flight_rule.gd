extends TestCase
## 飞行收支（T06）：黄金用例，以及数据里“最低浓度下常速净零”的约束。

const GOLDEN := "res://tests/core/golden/flight.json"


func _golden() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))


func test_rule_version_matches_golden() -> void:
	assert_eq(_golden().get("rule_version"), FlightRule.RULE_VERSION)


func test_all_golden_cases() -> void:
	var cases: Array = _golden().get("cases", [])
	assert_true(cases.size() >= 8, "黄金用例太少")
	for c: Dictionary in cases:
		var got := FlightRule.resolve_dict(c["input"])
		var expect: Dictionary = c["expect"]
		for key: String in expect:
			assert_eq(got.get(key), expect[key], "%s %s — %s" % [c["id"], key, c["desc"]])


func test_golden_params_match_data() -> void:
	var f: Dictionary = SimFixture.cultivation().flight_params()
	for c: Dictionary in _golden().get("cases", []):
		var p: Dictionary = c["input"]["params"]
		for k: String in p:
			assert_eq(float(p[k]), float(f[k]), "%s 的 %s 与 cultivation.tuifan.flight 一致" % [c["id"], k])


func test_cruise_is_net_zero_at_lowest_concentration() -> void:
	# 规格书：最低浓度纳灵正好付蜕凡初期常速。最低浓度 = 所有星球里最小的 base_scale，且不得低于 1
	var data := SimFixture.data()
	var c := SimFixture.cultivation()
	var lowest := INF
	for a: Dictionary in data.table("aura"):
		lowest = minf(lowest, float(a.get("base_scale", 0.0)))
		assert_true(float(a.get("base_scale", 0.0)) >= 1.0, "%s 的基准浓度不得低于最低浓度 1" % a["id"])
	assert_true(lowest < INF, "至少有一条灵气浓度")
	var f := c.flight_params()
	assert_eq(float(f["cruise_cost_per_s"]), c.ambient_rate(0, 1.0), "常速消耗 = 最低浓度抵扣速度")
	assert_eq(FlightRule.net_per_s(f, FlightRule.Mode.CRUISE, c.ambient_rate(0, lowest)), 0.0)


func test_boost_never_cheaper_than_cruise_and_ground_free() -> void:
	var f := SimFixture.cultivation().flight_params()
	for passive: float in [0.0, 0.5, 1.0, 3.0, 10.0]:
		var g := FlightRule.net_per_s(f, FlightRule.Mode.GROUND, passive)
		var cr := FlightRule.net_per_s(f, FlightRule.Mode.CRUISE, passive)
		var b := FlightRule.net_per_s(f, FlightRule.Mode.BOOST, passive)
		assert_eq(g, 0.0)
		assert_true(cr >= 0.0 and b >= cr, "被动纳灵 %s：0 <= 常速 <= 高速" % passive)
