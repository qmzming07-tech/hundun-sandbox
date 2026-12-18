class_name BurstQuota
extends RefCounted
## 瞬时额度（B1，规格书 v0.9 第 3 章“采集、炼化与防复制”）：决定采集能立刻处理多少格。
##
## - 额度上限 max 格；每处理一格立刻处理就用掉 1。用尽后不拒绝，而是按每秒 sustain_per_s 格的正常持续速度处理。
## - 只随世界时间（模拟步）按 regen_per_s 恢复：开关面板、切换存档、重放时间片都不会刷新——
##   当前值随角色档保存（cultivation.gather_quota），读档原样恢复。
## - 只用整数格计费，恢复量内部保留小数，存档存当前值（有限、截到 [0, max]）。
## 参数来自 cultivation.json 当前境界条目的 gather_quota 块。

var max_value := 0.0
var regen_per_s := 0.0
var sustain_per_s := 1.0
var value := 0.0


static func from_params(p: Dictionary) -> BurstQuota:
	var q := BurstQuota.new()
	q.max_value = maxf(0.0, float(p.get("max", 0)))
	q.regen_per_s = maxf(0.0, float(p.get("regen_per_s", 0.0)))
	q.sustain_per_s = maxf(0.001, float(p.get("sustain_per_s", 1.0)))
	q.value = q.max_value
	return q


func reset() -> void:
	value = max_value


## 推进 dt 秒的世界时间。
func advance(dt: float) -> void:
	if dt > 0.0:
		value = minf(max_value, value + regen_per_s * dt)


## 尝试用掉一格额度：够就扣 1 并返回 true（立刻处理），不够返回 false（按持续速度排队）。
func take() -> bool:
	if value + 1e-9 >= 1.0:
		value = maxf(0.0, value - 1.0)
		return true
	return false


## 持续处理时两格之间的间隔（秒）。
func sustain_interval() -> float:
	return 1.0 / sustain_per_s


## 存档值合法性：有限的数。返回原因，"" 表示可以。
static func value_error(v: Variant) -> String:
	if not (typeof(v) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(v)):
		return "瞬时额度不是有限数"
	return ""
