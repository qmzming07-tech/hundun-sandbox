class_name Actor
extends RefCounted
## 一位可操控的修士：身体、运动、位格、修行状态与正在进行的修行动作（纳灵、炼化、修炼）。
##
## 不读输入设备、不显示文字：表现层把按键整理成 Intent 交进来，Actor 返回事件码（见 update_activity），
## 由表现层决定怎么提示。为以后的多人合作做准备，世界里可以有多个 Actor，各自以 id 区分（审查 0004 F7）。
## 现在只有本地主角一个；1c 起 id 与角色档的稳定 ID 一致。

## 站定或悬停的速度门槛（格/秒）：纳灵、炼化、修炼都要静下来
const STILL_SPEED := 2.0
## 纳灵时扫描附近灵石脉的间隔（秒）
const VEIN_SCAN_INTERVAL := 0.5
## 修行动作（与 activity 取值一致），按优先顺序：同时按下时取前面的
const ACTIVITIES: Array[String] = ["convert", "refine", "absorb"]


## 一帧的操作意图：运动部分沿用 PlayerMotor.Intent，另加修行动作。
class Intent extends PlayerMotor.Intent:
	## 按住的修行动作（"absorb" / "refine" / "convert"）
	var held: PackedStringArray = []
	## 本帧刚按下的修行动作
	var pressed: PackedStringArray = []


var id: String
var body := Body.new()
var motor := PlayerMotor.new()
## 位格只有一份：cultivation 推进小境界时就地修改，所有判定立即按新位格算
var rank: RankValue
var cultivation: Cultivation
## 行为历史（一点真的原料），跟着角色走
var behavior := BehaviorLog.new()
## 当前修行动作："" / "absorb" / "refine" / "convert"
var activity := ""
## 炼化时消耗的物品条目（WorldData 里的 items 表条目）
var refine_item: Dictionary = {}
## 最近一次扫描到的附近灵石脉格数
var veins_near := 0

## 自动停下的动作：要等松开那个键才会重新开始（避免立刻提示“已到上限”盖掉突破提示）
var _auto_stopped := ""
var _vein_scan_left := 0.0


func _init(p_id: String, p_rank: RankValue, p_cultivation: Cultivation) -> void:
	id = p_id
	rank = p_rank
	cultivation = p_cultivation


func is_still() -> bool:
	return body.velocity.length() < STILL_SPEED and (body.on_floor or body.flying)


## 运动一步（顿帧时由调用方跳过）。
func step_motion(intent: Intent, grid: WorldGrid, dt: float) -> void:
	motor.step(body, intent, grid, dt)


## 每帧推进修行动作与体魄恢复。allowed 为 false 时（自动绕星、正在托举）不开始任何动作。
## count_veins(center: Vector2i, radius: int, limit: int) -> int 用来数附近的灵石脉。
## 返回事件数组，每项 {"code": 事件码, ...}：
## - "need_still"：想修行但没静下来
## - "no_item"、"lingji_full"：刚开始炼化时做不了的原因
## - "at_cap"、"no_lingji"：刚开始修炼时做不了的原因
## - "refined"（"amount"）：炼完一块
func update_activity(dt: float, intent: Intent, allowed: bool, count_veins: Callable) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	cultivation.regen(dt)
	var want := ""
	if _auto_stopped != "" and not intent.held.has(_auto_stopped):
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
	if want != activity and activity == "refine":
		cultivation.cancel_refine()
	if want != activity and activity == "convert":
		cultivation.cancel_convert()
	if want != activity and want != "":
		ev.append_array(_explain_start(want))
	activity = want
	match activity:
		"absorb":
			_vein_scan_left -= dt
			if _vein_scan_left <= 0.0:
				_vein_scan_left = VEIN_SCAN_INTERVAL
				var limit := int(cultivation.params.get("absorb", {}).get("max_veins", 40))
				veins_near = int(count_veins.call(Vector2i(body.center().floor()), cultivation.absorb_radius(), limit))
				behavior.record("absorb.%s" % ("vein" if veins_near > 0 else "barren"))
			cultivation.absorb(dt, veins_near)
		"refine":
			var got := cultivation.refine_step(dt, refine_item)
			if got > 0.0:
				behavior.record("refine.%s" % str(refine_item.get("id", "")))
				ev.append({"code": "refined", "amount": got})
			elif cultivation.refine_left < 0.0:
				_auto_stopped = activity
				activity = ""
		"convert":
			var before := floori(cultivation.conversion_bp / 100.0)
			cultivation.convert_step(dt)
			var gained := floori(cultivation.conversion_bp / 100.0) - before
			if gained > 0:
				behavior.record("convert.percent", gained)
			if not cultivation.can_convert():
				_auto_stopped = activity
				activity = ""
	return ev


## 停下一切修行动作（重伤、传送、读档时）。
func stop_activity() -> void:
	if activity == "refine":
		cultivation.cancel_refine()
	cultivation.cancel_convert()
	activity = ""


func _explain_start(want: String) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	match want:
		"refine":
			if cultivation.item_count(str(refine_item.get("id", ""))) <= 0:
				ev.append({"code": "no_item"})
			elif cultivation.lingji >= cultivation.capacity() - 1e-6:
				ev.append({"code": "lingji_full"})
		"convert":
			if cultivation.at_cap():
				ev.append({"code": "at_cap"})
			elif not cultivation.can_convert():
				ev.append({"code": "no_lingji"})
	return ev
