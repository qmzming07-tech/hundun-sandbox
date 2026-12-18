class_name FlightRule
extends RefCounted
## 飞行收支（B1，规格书 v0.9 第 2 章“飞行、建造与地图”，验收 T06）。纯规则，不碰场景与灵机池。
##
## - 常速飞行每秒耗 cruise_cost_per_s。飞行中的被动纳灵（当地浓度下的纳灵速度）只用来抵飞行消耗，
##   抵完多出的部分不入账：常规飞行不靠飞行刷灵机，也就不靠飞行刷修为（规格书第 1 章）。
## - 最低浓度（aura.base_scale = 1，无局部来源）下被动纳灵正好等于蜕凡初期常速消耗，所以常速净零；
##   数据检查保证 cruise_cost_per_s 不超过最低浓度纳灵速度（tools/check_draft_data.py）。
## - 高速另耗 boost_cost_per_s，与施法互不替代：施法照常另扣（“飞行和施法并行扣费”）。
## - 灵机付不起这一步的高速净消耗时降回常速（“低灵机先降到可持续速度”），不悄悄透支。
## - 走路、站立不耗飞行费。
## 参数来自 cultivation.json 当前境界条目的 flight 块；以后的境界、禀赋（敏行）只改数据或在
## Actor 里改写参数字典，不改本规则。

const RULE_VERSION := 1

enum Mode { GROUND, CRUISE, BOOST }

const MODE_IDS := {Mode.GROUND: "ground", Mode.CRUISE: "cruise", Mode.BOOST: "boost"}


## 该模式每秒的总消耗（未抵扣）。
static func gross_per_s(params: Dictionary, mode: Mode) -> float:
	match mode:
		Mode.CRUISE:
			return maxf(0.0, float(params.get("cruise_cost_per_s", 0.0)))
		Mode.BOOST:
			return maxf(0.0, float(params.get("cruise_cost_per_s", 0.0))) + maxf(0.0, float(params.get("boost_cost_per_s", 0.0)))
	return 0.0


## 该模式在被动纳灵速度 passive_per_s 下每秒的净消耗（被动纳灵只抵消耗，不倒贴）。
static func net_per_s(params: Dictionary, mode: Mode, passive_per_s: float) -> float:
	return maxf(0.0, gross_per_s(params, mode) - maxf(0.0, passive_per_s))


## 想飞的模式在灵机 lingji 下这一步实际能用的模式：高速付不起就降回常速。
## 常速是可持续的底线，灵机不足时也不强制落地（最低浓度下常速净零）。
static func allowed_mode(params: Dictionary, want: Mode, lingji: float, passive_per_s: float, dt: float) -> Mode:
	if want != Mode.BOOST:
		return want
	var need := net_per_s(params, Mode.BOOST, passive_per_s) * maxf(0.0, dt)
	return Mode.BOOST if lingji + 1e-9 >= need else Mode.CRUISE


## 这一步应扣的灵机。
static func step_cost(params: Dictionary, mode: Mode, passive_per_s: float, dt: float) -> float:
	return net_per_s(params, mode, passive_per_s) * maxf(0.0, dt)


static func mode_of(flying: bool, boost: bool) -> Mode:
	if not flying:
		return Mode.GROUND
	return Mode.BOOST if boost else Mode.CRUISE


## 黄金用例入口：{"op": "net_per_s" | "allowed_mode" | "step_cost", "params": {...}, "mode": "cruise", ...}
static func resolve_dict(input: Dictionary) -> Dictionary:
	var params: Dictionary = input.get("params", {})
	var mode := _parse_mode(str(input.get("mode", "")))
	if mode < 0:
		return {"error": "bad_mode"}
	var passive := float(input.get("passive_per_s", 0.0))
	match str(input.get("op", "")):
		"net_per_s":
			return {"value": snappedf(net_per_s(params, mode, passive), 0.0001)}
		"step_cost":
			return {"value": snappedf(step_cost(params, mode, passive, float(input.get("dt", 0.0))), 0.0001)}
		"allowed_mode":
			var m := allowed_mode(params, mode, float(input.get("lingji", 0.0)), passive, float(input.get("dt", 0.0)))
			return {"value": MODE_IDS[m]}
	return {"error": "bad_op"}


static func _parse_mode(s: String) -> int:
	for m: int in MODE_IDS:
		if MODE_IDS[m] == s:
			return m
	return -1
