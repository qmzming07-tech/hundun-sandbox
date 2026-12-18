class_name CombatRule
extends RefCounted
## 一次攻击打在一个角色（主角或敌人）身上的结算：先过位格判定，再算伤害与灵机消耗。
##
## 规则（草案，见 docs/rules-draft/combat.md，黄金用例 tests/core/golden/combat.json）：
## 1. 位格判定（RankCheck）在任何数值之前。
## 2. 攻击被防守方的位格挡下（NULLIFIED）：没有伤害；防守方不消耗灵机。
##    攻击方是主角出手（传入档位）时，这一次出手照样消耗该档位的 blocked_cost：该动作一次最低出手成本
##    （规格书 v0.9 第 2 章，即 supra_cost），同一次出手至多一次、与已付基础费取高（ActionLedger）。
##    本类只算单层；穿过护盾、护体等多层时用 DefensePath（方案 A），主角受击见 Cultivation.take_attack。
## 3. 防守方是凡俗、攻击方超凡（MUNDANE）：一触即散，直接击杀（作者 2026-12-18 确认“超凡打凡俗秒杀”）。
## 4. 其余生效情况（OVERWHELM、CONTEST）：伤害 = 基础伤害 × 位格有效系数（RankCoefficient，100/90/50%），
##    高位格没有额外倍率；跨大阶压制也只是 100%，不再直接击杀（设计总纲第 2 节，审查 0004 F1、F3、F22）。
##    只在末端取整：结果为正时至少 1，基础伤害为 0 时为 0。
## 5. 主角出手生效时按目标计消耗：凡俗目标 0，超凡目标为档位的 supra_cost（与化尘超凡方块一致）。
##    敌人的攻击（不传档位）不涉及灵机。

const RULE_VERSION := 3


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
		RankCheck.Outcome.MUNDANE:
			r.kill = true
		_:
			r.damage = RankCoefficient.scale(damage, RankCoefficient.of(r.rank))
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
