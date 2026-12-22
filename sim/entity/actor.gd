class_name Actor
extends RefCounted
## 一位可操控的修士：身体、运动、位格、修行状态与正在进行的修行动作（纳灵、炼化、凝聚、修炼）。
## 飞行收支（B1）：每个运动步按 FlightRule 结算，高速付不起就降回常速；当地浓度（基准 × aura_scale + 附近灵石脉）
## 每 VEIN_SCAN_INTERVAL 秒扫描一次，主动纳灵与飞行抵扣共用。灵机自行恢复见 can_recover（ADR 0022）。
##
## 不读输入设备、不显示文字：表现层把按键整理成 Intent 交进来，Actor 返回事件码（见 update_activity），
## 由表现层决定怎么提示。为以后的多人合作做准备，世界里可以有多个 Actor，各自以 id 区分（审查 0004 F7）。
## 现在只有本地主角一个；1c 起 id 与角色档的稳定 ID 一致。

## 站定或悬停的速度门槛（格/秒）：纳灵、炼化、修炼都要静下来
const STILL_SPEED := 2.0
## 扫描附近灵石脉（局部浓度来源）的间隔（秒）
const VEIN_SCAN_INTERVAL := 0.5
## 修行动作（与 activity 取值一致），按优先顺序：同时按下时取前面的
const ACTIVITIES: Array[String] = ["convert", "refine", "condense", "absorb"]


## 一帧的操作意图：运动部分沿用 PlayerMotor.Intent，另加修行动作。
class Intent extends PlayerMotor.Intent:
	## 按住的修行动作（"absorb" / "refine" / "condense" / "convert"）
	var held: PackedStringArray = []
	## 本帧刚按下的修行动作
	var pressed: PackedStringArray = []


var id: String
## 持久角色 ID，不能用运行时的 player 代替。
var character_id := ""
var body := Body.new()
var motor := PlayerMotor.new()
## 位格只有一份：cultivation 推进小境界时就地修改，所有判定立即按新位格算
var rank: RankValue
var cultivation: Cultivation
## 行为历史（一点真的原料），跟着角色走
var behavior := BehaviorLog.new()
## 当前修行动作："" / "absorb" / "refine" / "condense" / "convert"
var activity := ""
## 炼化时消耗的物品条目（WorldData 里的 items 表条目）
var refine_item: Dictionary = {}
## 凝聚的物品条目（items 表条目，带 condense）
var condense_item: Dictionary = {}
## 最近一次扫描到的附近灵石脉格数
var veins_near := 0
## 所在星球的基准浓度倍数（draft-data/aura.json 的 base_scale；由 WorldSession 设置）
var aura_scale := 1.0
## 上一个运动步的飞行模式、扣掉的飞行灵机，以及是否因灵机不足没能高速（界面提示用）
var flight_mode := FlightRule.Mode.GROUND
var flight_cost_last := 0.0
var boost_denied := false
## 正在进行的制作（B2）；null 表示没有。不进存档，见 CraftJob。
var craft: CraftJob = null
## 自己的蓝图（B2b，随角色档）
var blueprints := BlueprintBook.new()

## 从飞行中关掉飞行后还没落地站稳：惯性滑行也算空中移动，不自行恢复（审查 0048 F3）
var gliding := false
## 正在飞行且按着高速（包括灵机不足、实际被降为常速的时候）：不能主动纳灵，也不自行恢复
var boosting := false

## 当前动作用的物品 id（炼化、凝聚），换了品级就取消进度重来（审查 0048 F1）
var _activity_item := ""
## 自动停下的动作：要等松开那个键才会重新开始（避免立刻提示“已到上限”盖掉突破提示）
var _auto_stopped := ""
var _vein_scan_left := 0.0


func _init(p_id: String, p_rank: RankValue, p_cultivation: Cultivation) -> void:
	id = p_id
	rank = p_rank
	cultivation = p_cultivation
	apply_flight_params()


## 把当前境界的飞行参数（速度、加速度）交给运动器。境界变化或禀赋（敏行）改参数后再调用一次。
func apply_flight_params() -> void:
	if cultivation == null:
		return
	var f := cultivation.flight_params()
	motor.fly_speed = float(f.get("cruise_speed", motor.fly_speed))
	motor.fly_boost_speed = float(f.get("boost_speed", motor.fly_boost_speed))
	motor.fly_accel = float(f.get("accel", motor.fly_accel))
	motor.boost_accel_mult = float(f.get("boost_accel_mult", motor.boost_accel_mult))


## 当地浓度抵扣飞行消耗的速度（只抵不入账）。
func passive_rate() -> float:
	return cultivation.ambient_rate(veins_near, aura_scale) if cultivation != null else 0.0


## 隔一段时间扫描一次附近灵石脉。count_veins(center: Vector2i, radius: int, limit: int) -> int。
func scan_aura(dt: float, count_veins: Callable) -> void:
	if cultivation == null or not count_veins.is_valid():
		return
	_vein_scan_left -= dt
	if _vein_scan_left > 0.0:
		return
	_vein_scan_left = VEIN_SCAN_INTERVAL * (cultivation.scan_scale() if activity == "absorb" else 1.0)
	var limit := int(cultivation.params.get("absorb", {}).get("max_veins", 40))
	veins_near = int(count_veins.call(Vector2i(body.center().floor()), cultivation.absorb_radius(), limit))


## 此刻灵机能否自行恢复（ADR 0022）：着地、行走、跳落、战斗中都可以，悬停不动也可以；
## 在空中移动或高速飞行时不行——常速飞行只保证收支平衡，不靠飞行刷灵机与修为（规格书第 1 章）。
## 关掉飞行后靠惯性滑行同样不行，要落地且慢到步行速度才恢复；普通起跳、跌落不受影响（审查 0048 F3）。
func can_recover() -> bool:
	if body.flying:
		return not boosting and body.velocity.length() < STILL_SPEED
	return not gliding and _at_walking_pace()


## 横向速度不超过步行速度（空中更快只可能来自飞行或击退的惯性）
func _at_walking_pace() -> bool:
	return absf(body.velocity.x) <= motor.walk_speed + 0.01


func is_still() -> bool:
	return body.velocity.length() < STILL_SPEED and (body.on_floor or body.flying)


## 运动一步（顿帧时由调用方跳过）。
## 飞行收支（T06）：先按灵机决定这一步能不能高速（付不起降回常速），运动后按实际模式扣费；施法另扣，互不替代。
## 默认不撞穿地形：运动只走 BodyPhysics 的碰撞，不破坏任何方块（破障另开开关，不在 B1）。
func step_motion(intent: Intent, grid: WorldGrid, dt: float, count_veins: Callable = Callable()) -> void:
	scan_aura(dt, count_veins)
	if cultivation == null:
		motor.step(body, intent, grid, dt)
		return
	var f := cultivation.flight_params(intent.boost and body.velocity.length() < motor.fly_speed)
	var passive := passive_rate()
	var will_fly := body.flying != intent.toggle_fly
	var want := FlightRule.mode_of(will_fly, intent.boost)
	var mode := FlightRule.allowed_mode(f, want, cultivation.lingji, passive, dt)
	boost_denied = want == FlightRule.Mode.BOOST and mode != FlightRule.Mode.BOOST
	var boost_was := intent.boost
	intent.boost = mode == FlightRule.Mode.BOOST
	motor.step(body, intent, grid, dt)
	intent.boost = boost_was
	flight_mode = FlightRule.mode_of(body.flying, mode == FlightRule.Mode.BOOST)
	boosting = body.flying and intent.boost
	if body.flying:
		gliding = true
	elif body.on_floor and _at_walking_pace():
		gliding = false
	flight_cost_last = cultivation.pay_flight(FlightRule.step_cost(f, flight_mode, passive, dt))


## 每帧推进修行动作与体魄恢复。allowed 为 false 时（自动绕星、正在托举）不开始任何动作。
## count_veins(center: Vector2i, radius: int, limit: int) -> int 用来数附近的灵石脉（纳灵时扫描）。
## 返回事件数组，每项 {"code": 事件码, ...}：
## - "need_still"：想修行但没静下来
## - "absorb_boosting"：按着高速飞行时想纳灵
## - "no_item"、"lingji_full"、"rank"：刚开始炼化时做不了的原因（lingji_full = 接不住整块所得）
## - "condense_rank"、"condense_no_lingji"、"condense_bag_full"、"not_condensable"：刚开始凝聚时做不了的原因
## - "condensed"（"item"）：凝出一枚
## - "at_cap"、"no_lingji"：刚开始修炼时做不了的原因
## - "refined"（"amount"）：炼完一块
func update_activity(dt: float, intent: Intent, allowed: bool, count_veins: Callable) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	cultivation.regen(dt)
	var want := ""
	# 换了品级等于重新决定：自动停下的也可以接着试
	if _auto_stopped != "" and (not intent.held.has(_auto_stopped) or _item_id(_auto_stopped) != _activity_item):
		_auto_stopped = ""
	if allowed:
		for a in ACTIVITIES:
			if intent.held.has(a):
				want = a
				break
	if want != "" and want == _auto_stopped:
		want = ""
	if want != "" and not is_still():
		if activity == "" or intent.pressed.has(want):
			ev.append({"code": "need_still"})
		want = ""
	if want == "absorb" and boosting:
		if activity == "" or intent.pressed.has(want):
			ev.append({"code": "absorb_boosting"})
		want = ""
	# 同一动作换了品级也算重新开始：旧进度作废，做不了时说明原因
	var restart := want != activity or (want != "" and _item_id(want) != _activity_item)
	if restart and activity == "refine":
		cultivation.cancel_refine()
	if restart and activity == "convert":
		cultivation.cancel_convert()
	if restart and activity == "condense":
		cultivation.cancel_condense()
	if restart and want != "":
		ev.append_array(_explain_start(want))
		_activity_item = _item_id(want)
	activity = want
	var doing := activity
	match activity:
		"absorb":
			var before := _vein_scan_left
			scan_aura(dt, count_veins)
			if _vein_scan_left > before:
				behavior.record("absorb.%s" % ("vein" if veins_near > 0 else "barren"))
			cultivation.absorb(dt, veins_near, aura_scale)
		"refine":
			var got := cultivation.refine_step(dt, refine_item)
			if got > 0.0:
				behavior.record("refine.%s" % str(refine_item.get("id", "")))
				ev.append({"code": "refined", "amount": got})
			elif cultivation.refine_left < 0.0:
				_auto_stopped = activity
				activity = ""
		"condense":
			if cultivation.condense_step(dt, condense_item) > 0:
				behavior.record("condense.%s" % str(condense_item.get("id", "")))
				ev.append({"code": "condensed", "item": str(condense_item.get("id", ""))})
			elif cultivation.condense_left < 0.0:
				_auto_stopped = activity
				activity = ""
		"convert":
			var before := floori(cultivation.conversion_bp / 100.0)
			var sub := cultivation.rank.sub_rank
			cultivation.convert_step(dt)
			var gained := floori(cultivation.conversion_bp / 100.0) - before
			if gained > 0:
				behavior.record("convert.percent", gained)
			# 突破后停下，松开再按才继续：否则刚回满的灵机当场又被投进去
			if cultivation.rank.sub_rank != sub or not cultivation.can_convert():
				_auto_stopped = activity
				activity = ""
	# 主动纳灵的速度已经包含自行恢复，不重复加。放在动作之后：炼化先占好整块所得的位置，恢复只填剩下的（审查 0048 F2）
	if doing != "absorb" and can_recover():
		cultivation.recover(dt, aura_scale)
	return ev


## 某个动作当前用的物品 id；不用物品的动作为空。
func _item_id(what: String) -> String:
	match what:
		"refine":
			return str(refine_item.get("id", ""))
		"condense":
			return str(condense_item.get("id", ""))
	return ""


## 停下一切修行动作（重伤、传送、读档时）。
func stop_activity() -> void:
	if activity == "refine":
		cultivation.cancel_refine()
	cultivation.cancel_condense()
	cultivation.cancel_convert()
	activity = ""


func _explain_start(want: String) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	match want:
		"refine":
			var why := cultivation.refine_block_reason(refine_item)
			if why != "":
				ev.append({"code": why})
		"condense":
			var why := cultivation.condense_block_reason(condense_item)
			if why == "not_condensable":
				ev.append({"code": why})
			elif why != "":
				ev.append({"code": "condense_" + why})
		"convert":
			if cultivation.at_cap():
				ev.append({"code": "at_cap"})
			elif not cultivation.can_convert():
				ev.append({"code": "no_lingji"})
	return ev
