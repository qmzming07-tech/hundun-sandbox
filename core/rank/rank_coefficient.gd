class_name RankCoefficient
extends RefCounted
## 位格有效系数：位格判定之后、任何数值之前的第二步。斗法、控制、操纵、破坏、炼化共用，再各自映射。
##
## 规则（游戏侧草案，见 docs/rules-draft/rank_coefficient.md，黄金用例 tests/core/golden/rank_coefficient.json）：
## 依据设计总纲第 2 节；百分比为 game_only，原著只支持“跨大阶有壁垒、同阶有抗衡空间”（Codex 审查 0004 F2）。
##
## | 判定结果 | 系数 |
## |---|---|
## | invalid、nullified（大位格低于目标） | 0 |
## | mundane（超凡对凡俗）、overwhelm（高至少一个大境界） | 1 |
## | contest，小境界差 ≥ 0 | 1（高位格没有额外倍率） |
## | contest，低一个小境界 | 0.9 |
## | contest，低两个小境界 | 0.5 |
##
## 圆满与后期同一小位格（sub_rank 3），不需要单独处理。多层防御（含异位格）按规格书 v0.9 方案 A
## 沿路径逐层修正，见 DefensePath：同位格只作用一次，遇更低系数按新旧比修正，系数不回升。

const RULE_VERSION := 1

## 小境界差（来源减目标，≤ 0 部分）→ 系数
const BY_DELTA := {0: 1.0, -1: 0.9, -2: 0.5}
## 合法位格下小境界差最小为 -2（1 对 3）；更低的值只在数据出错时出现，按最低档处理
const FLOOR := 0.5


static func of(r: RankCheck.Result) -> float:
	match r.outcome:
		RankCheck.Outcome.INVALID, RankCheck.Outcome.NULLIFIED:
			return 0.0
		RankCheck.Outcome.MUNDANE, RankCheck.Outcome.OVERWHELM:
			return 1.0
	if r.sub_rank_delta >= 0:
		return 1.0
	return float(BY_DELTA.get(r.sub_rank_delta, FLOOR))


## 先判定再取系数。
static func resolve(source: RankValue, target: RankValue) -> float:
	return of(RankCheck.resolve(source, target))


## 按系数缩放一个基础量，只在这里取整（全链只在末端取整，审查 0004 F1）。
## 结果为正时至少 1；基础量为 0、系数为 0 时得 0，不保底。
static func scale(amount: float, coefficient: float) -> int:
	var v := amount * coefficient
	if v <= 0.0:
		return 0
	return maxi(1, roundi(v))


## 黄金用例格式：输入同 rank_check；输出 rank_check 的输出加上 coefficient。
static func resolve_dict(input: Dictionary) -> Dictionary:
	var source := RankValue.from_dict(input.get("source"))
	var target := RankValue.from_dict(input.get("target"))
	var r := RankCheck.resolve(source, target)
	var d := r.to_dict()
	if r.outcome != RankCheck.Outcome.INVALID:
		d["coefficient"] = of(r)
	return d
