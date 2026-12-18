class_name CombatRule
extends RefCounted
## 一次攻击打在一个角色（主角或敌人）身上的结算：先过位格判定，再算伤害与灵机消耗。
##
## 规则（草案，见 docs/rules-draft/combat.md，黄金用例 tests/core/golden/combat.json）：
## 1. 位格判定（RankCheck）在任何数值之前。
## 2. 攻击被防守方的位格挡下（NULLIFIED）：没有伤害；防守方不消耗灵机。
##    攻击方是主角出手（传入档位）时，这一次出手照样消耗该档位的 blocked_cost（用户 2026-12-18 决定）。
## 3. 防守方是凡俗（MUNDANE）或攻击方高一阶以上（OVERWHELM）：一触即散，直接击杀。
## 4. 同阶（CONTEST）：基础伤害按小境界差修正，倍率 1 + 0.5 × 差，限制在 0.25–2.5 之间。
## 5. 主角出手生效时按目标计消耗：凡俗目标 0，超凡目标为档位的 supra_cost（与化尘超凡方块一致）。
##    敌人的攻击（不传档位）不涉及灵机。

const RULE_VERSION := 1
const CONTEST_STEP := 0.5
const CONTEST_MIN := 0.25
const CONTEST_MAX := 2.5


class Result extends RefCounted:
	var rank: RankCheck.Result
	var kill := false
	var damage := 0
	var cost := 0
	var blocked_cost := 0

	func takes_effect() -> bool:
		return rank.takes_effect()

	## 被位格挡下（防守方以位格抵挡）。
	func guarded() -> bool:
		return rank.outcome == RankCheck.Outcome.NULLIFIED

	func to_dict() -> Dictionary:
		var d := rank.to_dict()
		if rank.outcome == RankCheck.Outcome.INVALID:
			return d
		d["effective"] = takes_effect()
		d["kill"] = kill
		d["damage"] = damage
		d["cost"] = cost
		d["blocked_cost"] = blocked_cost
		return d


## 同阶相争的伤害倍率。
static func contest_multiplier(sub_rank_delta: int) -> float:
	return clampf(1.0 + CONTEST_STEP * sub_rank_delta, CONTEST_MIN, CONTEST_MAX)


## attacker 攻击 defender，基础伤害 damage。tier 不为 null 表示这是主角的出手（会涉及灵机消耗）。
static func resolve(attacker: RankValue, defender: RankValue, damage: int, tier: PowerTier = null) -> Result:
	var r := Result.new()
	r.rank = RankCheck.resolve(attacker, defender)
	match r.rank.outcome:
		RankCheck.Outcome.INVALID:
			return r
		RankCheck.Outcome.NULLIFIED:
			if tier != null and not attacker.is_mundane():
				r.blocked_cost = tier.blocked_cost
			return r
		RankCheck.Outcome.MUNDANE, RankCheck.Outcome.OVERWHELM:
			r.kill = true
		RankCheck.Outcome.CONTEST:
			r.damage = maxi(1, roundi(damage * contest_multiplier(r.rank.sub_rank_delta)))
	if tier != null and not defender.is_mundane():
		r.cost = tier.supra_cost
	return r


## 黄金用例格式：{"attacker": {...}, "defender": {...}, "damage"?: int, "tier"?: "restrained"|"full"}
## 给了 tier 而没给 damage 时，基础伤害取该档位的 hit_damage。
static func resolve_dict(input: Dictionary) -> Dictionary:
	var tier: PowerTier = null
	if input.has("tier"):
		tier = PowerTier.from_id(str(input["tier"]))
		if tier == null:
			return {"outcome": "invalid", "reason": "bad_tier"}
	var dmg := int(input.get("damage", tier.hit_damage if tier != null else 0))
	return resolve(RankValue.from_dict(input.get("attacker")), RankValue.from_dict(input.get("defender")), dmg, tier).to_dict()
