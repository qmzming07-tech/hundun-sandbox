class_name DefensePath
extends RefCounted
## 一条作用路径穿过多层防御的结算（规格书 v0.9 第 2 章、第 7 章定案 3：多层防御方案 A）。
##
## 规则（黄金用例 tests/core/golden/defense_path.json，说明 docs/rules-draft/combat.md）：
## 1. 路径记录已遇到的最低位格有效系数，起点为 1（力量来源自身）。
## 2. 进入一层（护盾、护体，最后是目标本体）时取来源对该层的系数 k：
##    - k 为 0（大位格低于该层）：路径终止，余量归零，后面的层都不受影响；
##    - k 低于已记最低系数 m：余量 × k / m，m 改为 k；
##    - k 不低于 m：余量不变（系数不回升，同位格不重复削弱）。
## 3. 防线层再扣本层实际抵消量 min(余量, 本层可抵消量)；后层位格不改变前层已经结算的消耗。
## 4. 余量到达目标本体（同样先按第 2 条修正）即为对本体的伤害。
## 5. 全程保留精度，只在末端取整（结果为正时至少 1）。不同目标各走各的路径，不共享已扣减的防御值。
## 6. 余量与本层可抵消量相差不超过 EPSILON（相对）时按相等处理：本层打空、余量归零。
## 7. 余量在某层被吸尽即结束：后面的层抵消量为 0，stopped_at 不变（不是位格阻断）。
##    被零系数层或零系数本体终止时 coefficient 记为 0。

const RULE_VERSION := 2
## 浮点容差：余量与本层可抵消量理论相等时双方都归零（审查 0008 F2）。只吸收累加残差，真实小额穿透不受影响。
const EPSILON := 1.0e-6


class Layer extends RefCounted:
	var rank: RankValue
	## 本层最多能抵消多少余量（护盾、护体当前值）
	var absorb: float

	func _init(p_rank: RankValue = null, p_absorb: float = 0.0) -> void:
		rank = p_rank
		absorb = p_absorb


class Result extends RefCounted:
	## 每层实际抵消量（精度保留）；路径在某层终止时，该层及之后为 0
	var absorbed: Array[float] = []
	## 到达目标本体的余量（精度保留）
	var remaining := 0.0
	## 路径终止于第几层（-1 未终止；layers.size() 表示终止于目标本体）
	var stopped_at := -1
	## 路径上最终的最低系数
	var coefficient := 1.0

	## 对目标本体的伤害（末端取整）。
	func damage() -> int:
		return RankCoefficient.scale(remaining, 1.0)

	## 本路径是否对任何一层或本体产生了作用。零效路径不触发受伤、不改计时。
	func any_effect() -> bool:
		if remaining > 0.0:
			return true
		for a: float in absorbed:
			if a > 0.0:
				return true
		return false

	func to_dict() -> Dictionary:
		var abs_out: Array = []
		for a: float in absorbed:
			abs_out.append(snappedf(a, 0.01))
		return {"absorbed": abs_out, "remaining": snappedf(remaining, 0.01), "damage": damage(),
			"stopped_at": stopped_at, "coefficient": snappedf(coefficient, 0.0001)}


## source 的力量 power 依次穿过 layers，最后到达位格为 target 的本体。
static func resolve(source: RankValue, power: float, layers: Array[Layer], target: RankValue) -> Result:
	var r := Result.new()
	var left := maxf(0.0, power)
	var m := 1.0
	for i in layers.size():
		if left <= 0.0:
			break  # 余量已被前层吸尽：后面的层没被到达，不记位格阻断（审查 0008 F6）
		var layer := layers[i]
		var k := RankCoefficient.resolve(source, layer.rank)
		if k <= 0.0:
			r.stopped_at = i
			m = 0.0
			left = 0.0
			break
		if k < m:
			left *= k / m
			m = k
		var cap := maxf(0.0, layer.absorb)
		var a := minf(cap, left)
		if absf(left - cap) <= EPSILON * maxf(1.0, cap):
			a = cap  # 理论相等：本层恰好被打空，余量归零
			left = 0.0
		else:
			left -= a
		r.absorbed.append(a)
	while r.absorbed.size() < layers.size():
		r.absorbed.append(0.0)
	if r.stopped_at < 0 and left > 0.0:
		var kt := RankCoefficient.resolve(source, target)
		if kt <= 0.0:
			r.stopped_at = layers.size()
			m = 0.0
			left = 0.0
		elif kt < m:
			left *= kt / m
			m = kt
	r.remaining = left
	r.coefficient = m
	return r


## 黄金用例格式：{"source": rank, "power": n, "layers": [{"rank": ..., "absorb": n}], "target": rank}
static func resolve_dict(input: Dictionary) -> Dictionary:
	var layers: Array[Layer] = []
	for l: Variant in input.get("layers", []):
		var ld: Dictionary = l
		layers.append(Layer.new(RankValue.from_dict(ld.get("rank")), float(ld.get("absorb", 0.0))))
	return resolve(RankValue.from_dict(input.get("source")), float(input.get("power", 0.0)), layers,
		RankValue.from_dict(input.get("target"))).to_dict()
