class_name RankValue
extends RefCounted
## 位格值。规则层的基础类型，不依赖任何节点。
##
## rank：阶，0 为凡俗，1–9 为一至九阶。
## sub_rank：小境界，0 为无（凡俗与九阶），1 初期，2 中期，3 后期。
## 规则说明见 world-data/rules/rank_check.md。

const MUNDANE := 0
const MAX_RANK := 9
const MAX_SUB_RANK := 3

## 合法性检查的原因码，与 rank_check.md 中的原因码一一对应。
const REASON_RANK_OUT_OF_RANGE := "rank_out_of_range"
const REASON_SUB_RANK_OUT_OF_RANGE := "sub_rank_out_of_range"
const REASON_MUNDANE_HAS_SUB_RANK := "mundane_has_sub_rank"
const REASON_RANK9_HAS_SUB_RANK := "rank9_has_sub_rank"
const REASON_MISSING_SUB_RANK := "missing_sub_rank"

var rank: int
var sub_rank: int
## 从字典构造时，若原值不是整数，记下原因；validate() 会优先返回它。
var _parse_error: String = ""


func _init(p_rank: int = MUNDANE, p_sub_rank: int = 0) -> void:
	rank = p_rank
	sub_rank = p_sub_rank


## 从 JSON 字典构造，如 {"rank": 1, "sub_rank": 2}。
## Godot 的 JSON 解析把所有数字读成 float，这里只接受整数值。
static func from_dict(d: Variant) -> RankValue:
	var v := RankValue.new()
	if typeof(d) != TYPE_DICTIONARY:
		v._parse_error = REASON_RANK_OUT_OF_RANGE
		return v
	var r: Variant = _as_int(d.get("rank"))
	var s: Variant = _as_int(d.get("sub_rank"))
	if r == null:
		v._parse_error = REASON_RANK_OUT_OF_RANGE
	elif s == null:
		v.rank = r
		v._parse_error = REASON_SUB_RANK_OUT_OF_RANGE
	else:
		v.rank = r
		v.sub_rank = s
	return v


## 返回空字符串表示合法，否则返回原因码。
func validate() -> String:
	if _parse_error != "":
		return _parse_error
	if rank < MUNDANE or rank > MAX_RANK:
		return REASON_RANK_OUT_OF_RANGE
	if sub_rank < 0 or sub_rank > MAX_SUB_RANK:
		return REASON_SUB_RANK_OUT_OF_RANGE
	if rank == MUNDANE and sub_rank != 0:
		return REASON_MUNDANE_HAS_SUB_RANK
	if rank == MAX_RANK and sub_rank != 0:
		return REASON_RANK9_HAS_SUB_RANK
	if rank > MUNDANE and rank < MAX_RANK and sub_rank == 0:
		return REASON_MISSING_SUB_RANK
	return ""


func is_valid() -> bool:
	return validate() == ""


func is_mundane() -> bool:
	return rank == MUNDANE


func to_dict() -> Dictionary:
	return {"rank": rank, "sub_rank": sub_rank}


func _to_string() -> String:
	return "RankValue(%d, %d)" % [rank, sub_rank]


static func _as_int(x: Variant) -> Variant:
	match typeof(x):
		TYPE_INT:
			return x
		TYPE_FLOAT:
			if is_finite(x) and x == floorf(x):
				return int(x)
	return null
