class_name PowerTier
extends RefCounted
## 出力档位：同一个人、同一种力量，收着用还是全力出手。只改变范围与演出，不改变位格。
##
## 位格判定永远在档位之前：全力一击打不动的方块，收敛时同样打不动（见 PowerRule）。
## 参数是阶段 2 手感验证用的暂定值，写在代码里便于调参；手感定下后（阶段 3）迁到 world-data，
## 届时本文件只保留读取逻辑。详见 docs/adr/0007-power-feel.md。

enum Tier {
	RESTRAINED,  ## 收敛：逐格化尘，可拖动连续开采
	FULL,        ## 全力：蓄力后一击，圆形范围由近及远化尘，带冲击波、顿帧、震屏、镜头拉远
}

const IDS := {Tier.RESTRAINED: "restrained", Tier.FULL: "full"}

## 暂定参数（单位：格、秒、灵机点）。
## dissolve_radius：化尘半径，0 表示只作用于一格。
## lift_radius：力场托举的半径。
## wave_speed：化尘波向外推进的速度（格/秒），0 表示同时化尘。
## edge_jitter：范围边缘的起伏比例，让削出的坑不是完美的圆。
## supra_cost：对超凡材质每格消耗的灵机；凡俗材质永远为 0。
## windup / cooldown：出手前蓄力、出手后冷却。
## reach：光标离主角多远以内可以出手（格）。全力档的范围半径大，出手距离也相应放宽。
## blocked_cost：这一次出手被更高位格完全挡下时消耗的灵机，不单独设参数：等于该动作一次最低出手成本，
##   即打一个超凡目标的 supra_cost（规格书 v0.9 第 2 章；与已付基础费取高由 ActionLedger 处理，每次出手至多一次）。
## hit_damage：同阶相争（CONTEST）时对一个敌人造成的基础伤害，按小境界差修正（见 CombatRule）。
const PARAMS := {
	"restrained": {
		"dissolve_radius": 0.0, "lift_radius": 3.6, "wave_speed": 0.0, "edge_jitter": 0.0,
		"supra_cost": 1, "windup": 0.0, "cooldown": 0.0, "reach": 14.0,
		"hit_damage": 8,
	},
	"full": {
		"dissolve_radius": 11.5, "lift_radius": 8.6, "wave_speed": 42.0, "edge_jitter": 0.14,
		"supra_cost": 3, "windup": 0.22, "cooldown": 0.65, "reach": 20.0,
		"hit_damage": 30,
	},
}

var tier: Tier
var id: String
var dissolve_radius: float
var lift_radius: float
var wave_speed: float
var edge_jitter: float
var supra_cost: int
var windup: float
var cooldown: float
var reach: float
var blocked_cost: int
var hit_damage: int


static func of(p_tier: Tier) -> PowerTier:
	var t := PowerTier.new()
	t.tier = p_tier
	t.id = IDS[p_tier]
	var p: Dictionary = PARAMS[t.id]
	t.dissolve_radius = float(p["dissolve_radius"])
	t.lift_radius = float(p["lift_radius"])
	t.wave_speed = float(p["wave_speed"])
	t.edge_jitter = float(p["edge_jitter"])
	t.supra_cost = int(p["supra_cost"])
	t.windup = float(p["windup"])
	t.cooldown = float(p["cooldown"])
	t.reach = float(p["reach"])
	t.blocked_cost = min_cast_cost(t.supra_cost)
	t.hit_damage = int(p["hit_damage"])
	return t


## 该动作一次最低出手成本：打中一个超凡目标的消耗（凡俗目标为 0，不算“出手成本”）。
static func min_cast_cost(p_supra_cost: int) -> int:
	return p_supra_cost


static func from_id(p_id: String) -> PowerTier:
	for k: Tier in IDS:
		if IDS[k] == p_id:
			return of(k)
	return null


## 下一档（两档之间来回切换）。
static func next(p_tier: Tier) -> Tier:
	return Tier.FULL if p_tier == Tier.RESTRAINED else Tier.RESTRAINED


func is_area() -> bool:
	return dissolve_radius > 0.0
