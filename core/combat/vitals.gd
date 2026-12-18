class_name Vitals
extends RefCounted
## 护体与体魄：主角的两层生存资源（规格书 v0.9 第 2 章“生存资源、死亡与恢复”，验收 T04）。
##
## 规则（参数为规格书试用值，见 draft-data/cultivation.json 的 guard / vitality，game_only）：
## - 护体常驻，不耗灵机。实际受损后每秒恢复量降低一个固定值（不叠加），距最后一次受损 hurt_delay 秒（2）恢复常态。
## - 伤害先由护体抵消，余伤穿到体魄。体魄受伤仍恢复，单独计时（regen_delay，4 秒），降幅更大。
## - 护体被打到 0 即破碎，进入独立重构（rebuild_s，5 秒）。重构期间护体为 0、不恢复，伤害全部落到体魄；
##   继续受击不刷新重构。重构完成的瞬间回到上限的 rebuild_ratio（30%）。
## - 全免命中（伤害为 0）不改任何计时。
## 本类只管数值与计时，不做位格判定：调用方先用 DefensePath 算出各层实际抵消量。

const RULE_VERSION := 1

var guard_params: Dictionary = {}
var body_params: Dictionary = {}

var guard := 0.0
var vitality := 0.0
## 距护体最后一次受损的秒数
var guard_since_hurt := 1.0e9
## 距体魄最后一次受损的秒数
var body_since_hurt := 1.0e9
## 护体重构剩余秒数；< 0 表示没有在重构
var rebuild_left := -1.0


static func from_params(p_guard: Dictionary, p_body: Dictionary) -> Vitals:
	var v := Vitals.new()
	v.guard_params = p_guard
	v.body_params = p_body
	v.reset()
	return v


func reset() -> void:
	guard = max_guard()
	vitality = max_vitality()
	guard_since_hurt = 1.0e9
	body_since_hurt = 1.0e9
	rebuild_left = -1.0


func max_guard() -> float:
	return float(guard_params.get("max", 0.0))


func max_vitality() -> float:
	return float(body_params.get("max", 100.0))


func rebuilding() -> bool:
	return rebuild_left >= 0.0


## 护体此刻能抵消的量（重构中为 0）。
func guard_absorb() -> float:
	return 0.0 if rebuilding() else guard


## 落实一次命中：护体扣 guard_loss、体魄扣 body_loss（均为 DefensePath 算出的实际量）。
## 两者都为 0 时是全免命中，不改计时。返回体魄是否归零（重伤）。
func apply(guard_loss: float, body_loss: float) -> bool:
	if guard_loss > 0.0 and not rebuilding():
		guard = maxf(0.0, guard - guard_loss)
		guard_since_hurt = 0.0
		if guard <= 0.0:
			guard = 0.0
			rebuild_left = float(guard_params.get("rebuild_s", 5.0))
	if body_loss > 0.0:
		vitality = maxf(0.0, vitality - body_loss)
		body_since_hurt = 0.0
	return vitality <= 0.0


## 同位格的一次伤害：先扣护体，余伤穿到体魄（护体与体魄同属主角，系数已在调用方算过一次）。
func take(damage: float) -> bool:
	var g := minf(maxf(0.0, damage), guard_absorb())
	return apply(g, maxf(0.0, damage - g))


## 推进 dt 秒：重构、恢复与两个独立计时。
func step(dt: float) -> void:
	if dt <= 0.0:
		return
	if rebuilding():
		rebuild_left -= dt
		if rebuild_left <= 0.0:
			rebuild_left = -1.0
			guard = max_guard() * float(guard_params.get("rebuild_ratio", 0.3))
			guard_since_hurt = 1.0e9
	else:
		guard = minf(max_guard(), guard + _regen(guard_params, guard_since_hurt, float(guard_params.get("hurt_delay", 2.0)), dt))
		guard_since_hurt += dt
	vitality = minf(max_vitality(), vitality + _regen(body_params, body_since_hurt, float(body_params.get("regen_delay", 4.0)), dt))
	body_since_hurt += dt


## dt 秒内的恢复量：受损后 delay 秒内每秒少 hurt_drop，之后回到 regen_per_s。跨越分界时分段计算。
static func _regen(p: Dictionary, since: float, delay: float, dt: float) -> float:
	var rate := float(p.get("regen_per_s", 0.0))
	var hurt_rate := maxf(0.0, rate - float(p.get("hurt_drop", 0.0)))
	var slow := clampf(delay - since, 0.0, dt)
	return hurt_rate * slow + rate * (dt - slow)


func to_dict() -> Dictionary:
	return {"guard": guard, "vitality": vitality}
