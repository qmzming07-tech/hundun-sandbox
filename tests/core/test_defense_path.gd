extends TestCase
## 多层防御方案 A（T01、T02）：黄金用例 + 不回升、不共享、遇零止的性质。

const GOLDEN := "res://tests/core/golden/defense_path.json"


func _golden() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))


func test_rule_version_matches_golden() -> void:
	assert_eq(_golden().get("rule_version"), DefensePath.RULE_VERSION)


func test_all_golden_cases() -> void:
	var cases: Array = _golden().get("cases", [])
	assert_true(cases.size() >= 8, "黄金用例太少")
	for c: Dictionary in cases:
		var got := DefensePath.resolve_dict(c["input"])
		var expect: Dictionary = c["expect"]
		for key: String in expect:
			assert_eq(got.get(key), expect[key], "%s %s — %s" % [c["id"], key, c["desc"]])


func _layer(sub: int, absorb: float, rank: int = 1) -> DefensePath.Layer:
	return DefensePath.Layer.new(RankValue.new(rank, sub), absorb)


func test_weaker_layer_never_raises_remaining() -> void:
	# 任意层序：余量不超过“力量 × 路上最低系数”，且逐层不增
	var src := RankValue.new(1, 1)
	for order: Array in [[3, 2, 1], [2, 3, 1], [1, 3, 2], [2, 2, 2], [3, 3, 3]]:
		var layers: Array[DefensePath.Layer] = []
		for s: int in order:
			layers.append(_layer(s, 5.0))
		var r := DefensePath.resolve(src, 100.0, layers, RankValue.new(1, 1))
		assert_true(r.remaining <= 100.0 * r.coefficient + 1e-6, "层序 %s" % [order])
		var total := r.remaining
		for a: float in r.absorbed:
			total += a
		assert_true(total <= 100.0 * 1.0 + 1e-6)


func test_same_rank_layers_apply_coefficient_once() -> void:
	# 中期护盾、中期护体、中期本体：系数 0.9 只乘一次
	var layers: Array[DefensePath.Layer] = [_layer(2, 10.0), _layer(2, 20.0)]
	var r := DefensePath.resolve(RankValue.new(1, 1), 100.0, layers, RankValue.new(1, 2))
	assert_eq(r.damage(), 60)


func test_targets_do_not_share_spent_defense() -> void:
	# 同一次出手打两个目标：各自从完整力量与完整护盾算起
	var a: Array[DefensePath.Layer] = [_layer(2, 30.0)]
	var b: Array[DefensePath.Layer] = [_layer(2, 30.0)]
	var ra := DefensePath.resolve(RankValue.new(1, 1), 100.0, a, RankValue.new(1, 2))
	var rb := DefensePath.resolve(RankValue.new(1, 1), 100.0, b, RankValue.new(1, 2))
	assert_eq(ra.damage(), 60)
	assert_eq(rb.damage(), 60)
	assert_eq(a[0].absorb, 30.0, "结算不改输入层")


func test_zero_layer_is_no_effect() -> void:
	var layers: Array[DefensePath.Layer] = [_layer(1, 50.0, 2)]
	var r := DefensePath.resolve(RankValue.new(1, 3), 1000.0, layers, RankValue.new(1, 1))
	assert_false(r.any_effect(), "凝真屏障全免：零效，不触发受伤")
	assert_eq(r.damage(), 0)
