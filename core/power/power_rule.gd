class_name PowerRule
extends RefCounted
## 力量作用于一格方块（化尘、力场托举）的结算：先过位格判定，再定消耗。
##
## 规则（草案，见 docs/rules-draft/power_action.md，黄金用例 tests/core/golden/power_action.json）：
## 1. 位格判定（RankCheck）不通过就无效，档位不改变这一结果，不按格消耗。
##    但被更高位格挡下（NULLIFIED）的这一次出手照样消耗灵机：blocked_cost 为该档位的固定值，
##    由调用方每次出手只扣一次（不按格扣）；出手者是凡俗时为 0。用户 2026-12-18 决定，见 ADR 0008。
## 2. 目标是凡俗材质：一触即散，零消耗（蜕凡挖凡俗零消耗，用户 2026-12-17 已确认）。
## 3. 目标是超凡材质且判定生效（高阶压制或同阶）：每格消耗该档位的 supra_cost。
##    同阶（CONTEST）阶段 2 仍按生效处理，数值层在阶段 3 接入（与 ADR 0005 一致）。

const RULE_VERSION := 2
const ACTIONS := ["dissolve", "lift"]


class Result extends RefCounted:
	var rank: RankCheck.Result
	var cost: int = 0
	## 被更高位格挡下时，这一次出手的固定消耗（每次出手扣一次，不按格）
	var blocked_cost: int = 0
	var reason: String = ""

	func takes_effect() -> bool:
		return reason == "" and rank.takes_effect()

	func to_dict() -> Dictionary:
		var d := rank.to_dict()
		if reason != "":
			return {"outcome": "invalid", "reason": reason}
		d["effective"] = takes_effect()
		d["cost"] = cost
		d["blocked_cost"] = blocked_cost
		return d


static func resolve(actor: RankValue, target: RankValue, tier: PowerTier, action: String = "dissolve") -> Result:
	var r := Result.new()
	r.rank = RankCheck.resolve(actor, target)
	if not ACTIONS.has(action):
		r.reason = "bad_action"
		return r
	if tier == null:
		r.reason = "bad_tier"
		return r
	if not r.rank.takes_effect():
		if r.rank.outcome == RankCheck.Outcome.NULLIFIED and not actor.is_mundane():
			r.blocked_cost = tier.blocked_cost
		return r
	r.cost = 0 if target.is_mundane() else tier.supra_cost
	return r


## 黄金用例格式：{"actor": {...}, "target": {...}, "tier": "restrained"|"full", "action"?: "dissolve"|"lift"}
static func resolve_dict(input: Dictionary) -> Dictionary:
	var tier := PowerTier.from_id(str(input.get("tier", "")))
	return resolve(RankValue.from_dict(input.get("actor")), RankValue.from_dict(input.get("target")), tier,
		str(input.get("action", "dissolve"))).to_dict()
