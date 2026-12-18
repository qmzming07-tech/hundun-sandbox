extends TestCase
## 斗法结算：草案黄金用例 + 关键性质（位格先于数值、防守方以位格挡下不耗灵机）。

const GOLDEN := "res://tests/core/golden/combat.json"


func _golden() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))


func test_rule_version_matches_golden() -> void:
	assert_eq(_golden().get("rule_version"), CombatRule.RULE_VERSION)


func test_all_golden_cases() -> void:
	var cases: Array = _golden().get("cases", [])
	assert_true(cases.size() >= 10, "黄金用例太少")
	for c: Dictionary in cases:
		var got := CombatRule.resolve_dict(c["input"])
		var expect: Dictionary = c["expect"]
		for key: String in expect:
			assert_eq(got.get(key), expect[key], "%s %s — %s" % [c["id"], key, c["desc"]])


func test_lower_rank_never_damages_higher() -> void:
	# 禁止常规越阶：伤害再高、档位再重，低阶打高阶都是零伤害
	for dmg: int in [1, 100, 100000]:
		for tier: PowerTier in [null, PowerTier.of(PowerTier.Tier.RESTRAINED), PowerTier.of(PowerTier.Tier.FULL)]:
			var r := CombatRule.resolve(RankValue.new(1, 3), RankValue.new(2, 1), dmg, tier)
			assert_eq(r.damage, 0)
			assert_false(r.kill)
			assert_true(r.guarded())


func test_defender_guard_costs_attacker_only() -> void:
	# 敌人的攻击（无档位）被挡下：任何一方都不计消耗
	var r := CombatRule.resolve(RankValue.new(), RankValue.new(1, 1), 50)
	assert_true(r.guarded())
	assert_eq(r.cost, 0)
	assert_eq(r.blocked_cost, 0)


func test_higher_rank_gets_no_bonus() -> void:
	# 高位格没有额外倍率：任何组合的伤害都不超过基础伤害（v2，设计总纲第 2 节）
	for a: Array in [[1, 1], [1, 2], [1, 3], [2, 1], [3, 2]]:
		for d: Array in [[1, 1], [1, 2], [1, 3]]:
			var r := CombatRule.resolve(RankValue.new(a[0], a[1]), RankValue.new(d[0], d[1]), 40)
			assert_true(r.damage <= 40, "%s 打 %s 得 %d" % [a, d, r.damage])
			assert_false(r.kill, "超凡对超凡不直接击杀")
