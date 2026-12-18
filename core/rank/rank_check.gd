class_name RankCheck
extends RefCounted
## 位格判定：游戏中任何作用的第一道判定，先比位格，再算数值。
##
## 严格按 world-data/rules/rank_check.md 实现；改动前先改规则说明与黄金用例。
## 大位格（阶）低于目标时结果是 NULLIFIED（无效），绝不是伤害打折。
## 同阶时给出 CONTEST 与小境界差，由 RankCoefficient 映射成 100/90/50% 系数（game_only，设计总纲第 2 节）。

const RULE_VERSION := 1

enum Outcome {
	INVALID,    ## 位格值不合法
	MUNDANE,    ## 目标为凡俗：一触即散，近零消耗
	OVERWHELM,  ## 来源阶高于目标：完全生效
	CONTEST,    ## 同阶：交给数值层按小境界差结算
	NULLIFIED,  ## 来源阶低于目标：无效
}

const OUTCOME_NAMES := {
	Outcome.INVALID: "invalid",
	Outcome.MUNDANE: "mundane",
	Outcome.OVERWHELM: "overwhelm",
	Outcome.CONTEST: "contest",
	Outcome.NULLIFIED: "nullified",
}

const REASON_BAD_COUNT := "bad_count"


## 判定结果。
class Result extends RefCounted:
	var outcome: Outcome
	## 仅 CONTEST 有意义：source.sub_rank - target.sub_rank
	var sub_rank_delta: int = 0
	## 仅 INVALID 有意义：原因码
	var reason: String = ""

	func _init(p_outcome: Outcome, p_delta: int = 0, p_reason: String = "") -> void:
		outcome = p_outcome
		sub_rank_delta = p_delta
		reason = p_reason

	func takes_effect() -> bool:
		return outcome == Outcome.MUNDANE or outcome == Outcome.OVERWHELM or outcome == Outcome.CONTEST

	## 与黄金用例相同的输出格式。
	func to_dict() -> Dictionary:
		var d := {"outcome": OUTCOME_NAMES[outcome]}
		if outcome == Outcome.CONTEST:
			d["sub_rank_delta"] = sub_rank_delta
		elif outcome == Outcome.INVALID:
			d["reason"] = reason
		return d


## 判定 source 的力量作用于 target 的结果。
## source 为法器、符箓中储存的力量时，传入的是储存力量本身的位格（不算越阶）。
## count 是同时出手的同位格来源数量：只做合法性检查，不影响结果（数量相加不等于更高位格）。
static func resolve(source: RankValue, target: RankValue, count: int = 1) -> Result:
	var err := source.validate()
	if err == "":
		err = target.validate()
	if err != "":
		return Result.new(Outcome.INVALID, 0, err)
	if count < 1:
		return Result.new(Outcome.INVALID, 0, REASON_BAD_COUNT)

	if source.is_mundane():
		if target.is_mundane():
			return Result.new(Outcome.CONTEST, 0)
		return Result.new(Outcome.NULLIFIED)
	if target.is_mundane():
		return Result.new(Outcome.MUNDANE)
	if source.rank < target.rank:
		return Result.new(Outcome.NULLIFIED)
	if source.rank > target.rank:
		return Result.new(Outcome.OVERWHELM)
	return Result.new(Outcome.CONTEST, source.sub_rank - target.sub_rank)


## 以黄金用例的输入格式调用，返回黄金用例的输出格式。
## 输入：{"source": {...}, "target": {...}, "source_kind"?: "self"|"stored", "count"?: int}
static func resolve_dict(input: Dictionary) -> Dictionary:
	var count := 1
	if input.has("count"):
		var c: Variant = input["count"]
		var is_int: bool = typeof(c) == TYPE_INT or (typeof(c) == TYPE_FLOAT and c == floorf(c))
		count = int(c) if is_int else 0
	var source := RankValue.from_dict(input.get("source"))
	var target := RankValue.from_dict(input.get("target"))
	return resolve(source, target, count).to_dict()
