extends TestCase
## 位格判定的单元测试：覆盖黄金用例之外、只属于 Godot 实现的 API 行为。


func test_lower_rank_is_nullified_not_reduced() -> void:
	var r := RankCheck.resolve(RankValue.new(1, 3), RankValue.new(2, 1))
	assert_eq(r.outcome, RankCheck.Outcome.NULLIFIED)
	assert_false(r.takes_effect(), "低阶对高阶必须完全无效")


func test_mundane_target_takes_effect() -> void:
	var r := RankCheck.resolve(RankValue.new(1, 1), RankValue.new())
	assert_eq(r.outcome, RankCheck.Outcome.MUNDANE)
	assert_true(r.takes_effect())


func test_contest_delta_sign() -> void:
	assert_eq(RankCheck.resolve(RankValue.new(1, 3), RankValue.new(1, 1)).sub_rank_delta, 2)
	assert_eq(RankCheck.resolve(RankValue.new(1, 1), RankValue.new(1, 3)).sub_rank_delta, -2)


func test_count_never_changes_outcome() -> void:
	for n in [1, 2, 10, 100000]:
		var r := RankCheck.resolve(RankValue.new(1, 3), RankValue.new(2, 1), n)
		assert_eq(r.outcome, RankCheck.Outcome.NULLIFIED, "count=%d" % n)


func test_every_lower_rank_pair_is_nullified() -> void:
	# 穷举：任意合法的低阶来源对任意高阶目标都无效。
	for s in range(0, 10):
		for t in range(s + 1, 10):
			var src := RankValue.new(s, _default_sub(s))
			var tgt := RankValue.new(t, _default_sub(t))
			for ss in _subs(s):
				src.sub_rank = ss
				var r := RankCheck.resolve(src, tgt)
				assert_eq(r.outcome, RankCheck.Outcome.NULLIFIED, "%s -> %s" % [src, tgt])


func test_from_dict_rejects_fractional_rank() -> void:
	var v := RankValue.from_dict({"rank": 1.5, "sub_rank": 1})
	assert_eq(v.validate(), RankValue.REASON_RANK_OUT_OF_RANGE)


func test_from_dict_accepts_json_floats() -> void:
	var v := RankValue.from_dict(JSON.parse_string('{"rank": 2, "sub_rank": 3}'))
	assert_true(v.is_valid())
	assert_eq(v.rank, 2)
	assert_eq(v.sub_rank, 3)


func test_from_dict_non_dictionary() -> void:
	assert_false(RankValue.from_dict(null).is_valid())


static func _default_sub(rank: int) -> int:
	return 0 if rank == 0 or rank == 9 else 1


static func _subs(rank: int) -> Array:
	return [0] if rank == 0 or rank == 9 else [1, 2, 3]
