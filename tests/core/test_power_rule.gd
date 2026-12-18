extends TestCase
## 出力档位与力量作用结算（化尘、托举）：草案黄金用例 + 关键性质。

const GOLDEN := "res://tests/core/golden/power_action.json"


func _golden() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))


func test_rule_version_matches_golden() -> void:
	assert_eq(_golden().get("rule_version"), PowerRule.RULE_VERSION)


func test_all_golden_cases() -> void:
	var cases: Array = _golden().get("cases", [])
	assert_true(cases.size() >= 10, "黄金用例太少")
	for c: Dictionary in cases:
		var got := PowerRule.resolve_dict(c["input"])
		var expect: Dictionary = c["expect"]
		for key: String in expect:
			assert_eq(got.get(key), expect[key], "%s %s — %s" % [c["id"], key, c["desc"]])


func test_mundane_target_never_costs_anything() -> void:
	# 凡俗零消耗：不论出手者位格、档位、动作
	for r in range(0, 10):
		var actor := RankValue.new(r, 0 if r == 0 or r == 9 else 2)
		for t: PowerTier.Tier in [PowerTier.Tier.RESTRAINED, PowerTier.Tier.FULL]:
			for action: String in PowerRule.ACTIONS:
				var res := PowerRule.resolve(actor, RankValue.new(), PowerTier.of(t), action)
				assert_true(res.takes_effect(), "阶 %d 对凡俗应生效" % r)
				assert_eq(res.cost, 0, "阶 %d %s %s 对凡俗应零消耗" % [r, PowerTier.IDS[t], action])


func test_tier_never_changes_rank_outcome() -> void:
	# 档位只改范围，不改位格判定：全力也不能越阶
	var actor := RankValue.new(1, 3)
	for target: RankValue in [RankValue.new(), RankValue.new(1, 1), RankValue.new(1, 3), RankValue.new(2, 1), RankValue.new(9, 0)]:
		var a := PowerRule.resolve(actor, target, PowerTier.of(PowerTier.Tier.RESTRAINED))
		var b := PowerRule.resolve(actor, target, PowerTier.of(PowerTier.Tier.FULL))
		assert_eq(a.rank.outcome, b.rank.outcome, str(target))
		assert_eq(a.takes_effect(), b.takes_effect(), str(target))


func test_nullified_costs_per_action_not_per_cell() -> void:
	# 被挡下：不按格消耗（cost 为 0），但这一次出手按该动作一次最低出手成本扣 blocked_cost（规格书 v0.9 第 2 章）
	var full := PowerTier.of(PowerTier.Tier.FULL)
	var r := PowerRule.resolve(RankValue.new(1, 1), RankValue.new(2, 1), full)
	assert_false(r.takes_effect())
	assert_eq(r.cost, 0)
	assert_eq(r.blocked_cost, full.blocked_cost)
	assert_true(full.blocked_cost > PowerTier.of(PowerTier.Tier.RESTRAINED).blocked_cost)
	assert_eq(full.blocked_cost, full.supra_cost, "阻挡费 = 打中一个超凡目标的最低出手成本")
	var ok := PowerRule.resolve(RankValue.new(1, 1), RankValue.new(1, 1), full)
	assert_eq(ok.blocked_cost, 0, "生效时没有被挡下的消耗")


func test_bad_action_is_invalid() -> void:
	var r := PowerRule.resolve(RankValue.new(1, 1), RankValue.new(), PowerTier.of(PowerTier.Tier.FULL), "smash")
	assert_false(r.takes_effect())
	assert_eq(r.to_dict(), {"outcome": "invalid", "reason": "bad_action"})


func test_tier_params() -> void:
	var low := PowerTier.of(PowerTier.Tier.RESTRAINED)
	var full := PowerTier.of(PowerTier.Tier.FULL)
	assert_false(low.is_area(), "收敛只作用于一格")
	assert_true(full.is_area())
	assert_true(full.dissolve_radius >= 8.0, "全力一击要有大范围演出")
	assert_true(full.lift_radius > low.lift_radius)
	assert_true(full.supra_cost > low.supra_cost)
	assert_true(full.windup > 0.0 and full.cooldown > 0.0)
	assert_eq(PowerTier.next(PowerTier.Tier.RESTRAINED), PowerTier.Tier.FULL)
	assert_eq(PowerTier.next(PowerTier.Tier.FULL), PowerTier.Tier.RESTRAINED)
	assert_eq(PowerTier.from_id("full").tier, PowerTier.Tier.FULL)
	assert_true(PowerTier.from_id("nope") == null)
