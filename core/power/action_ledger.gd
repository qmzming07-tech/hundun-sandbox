class_name ActionLedger
extends RefCounted
## 一次出手的汇总账：决定“被更高位格挡下”的固定消耗什么时候扣、扣不扣。
##
## 规则（设计总纲第 2 节，审查 0004 F4）：主动出手被更高位格**完全**挡下时，按一次出手扣一次 blocked_cost。
## 一次出手可能同时打到方块（经化尘队列分帧处理）、敌人与托举范围，所以按出手序号汇总，
## 等这次出手登记完（seal）且所有待处理目标都有了结果（pending 归零）才结算：
## - 至少一个目标被位格挡下，且没有目标生效、没有目标因灵机不足落空 → 扣一次阻挡费；
##   阻挡费 = 该动作一次最低出手成本（各目标报来的 blocked_cost 取最大，不随命中数增长），
##   与这次出手已付的基础费取高：只补差额 max(0, 阻挡费 − 已付基础费)，避免重复收费（规格书 v0.9 第 2 章）；
## - 只要有一个目标生效（部分成功）→ 只结算实际生效的成本，不扣 blocked_cost；
## - 空挥（没有目标）、取消（换世界、清空队列）→ 不扣。
## 结算完的出手从账上移除，不按固定历史长度淘汰（原 Cultivation 在 256 条后丢弃一半）。
## 持续动作（收敛档拖动连续开采）每一格是一个脉冲、一次出手，各自一个序号，不按渲染帧扣费。
## 本类只记账、返回应扣的量，不碰灵机池；由持有者（Cultivation）付款。

enum Kind {
	EFFECTIVE,  ## 生效（化尘、命中、托起）
	BLOCKED,    ## 被更高位格挡下
	STARVED,    ## 灵机不足，这一个目标落空
	VOID,       ## 目标已不存在（例如被别的出手先化掉）：不计入任何一类
}


class Entry extends RefCounted:
	var pending := 0
	var effective := 0
	var blocked := 0
	var starved := 0
	var blocked_cost := 0.0
	## 这次出手已付的基础费（起手费等，与阻挡费取高）
	var base_paid := 0.0
	var sealed := false
	var cancelled := false

	func due() -> float:
		if cancelled or effective > 0 or starved > 0 or blocked == 0:
			return 0.0
		return maxf(0.0, blocked_cost - base_paid)


var _open: Dictionary = {}   # 出手序号 -> Entry


func _entry(action: int) -> Entry:
	var e: Entry = _open.get(action)
	if e == null:
		e = Entry.new()
		_open[action] = e
	return e


## 登记 n 个稍后才有结果的目标（化尘队列里的格子）。
func expect(action: int, n: int) -> void:
	if n > 0:
		_entry(action).pending += n


## 报告一个目标的结果。from_pending 为 true 表示它是 expect() 登记过的目标。返回此刻结算出的应扣量。
func report(action: int, kind: Kind, blocked_cost: float = 0.0, from_pending: bool = false) -> float:
	var e := _entry(action)
	if from_pending:
		e.pending = maxi(0, e.pending - 1)
	match kind:
		Kind.EFFECTIVE:
			e.effective += 1
		Kind.BLOCKED:
			e.blocked += 1
			e.blocked_cost = maxf(e.blocked_cost, blocked_cost)
		Kind.STARVED:
			e.starved += 1
	return _try_settle(action)


## 登记这次出手已付的基础费（与阻挡费取高）。当前出手没有单独的起手费，B1 的飞行/施法并扣会用到。
func paid_base(action: int, amount: float) -> void:
	if amount > 0.0:
		_entry(action).base_paid += amount


## 这次出手的目标都登记完了。返回此刻结算出的应扣量。
func seal(action: int) -> float:
	_entry(action).sealed = true
	return _try_settle(action)


## 取消 n 个待处理目标（清空队列）。整次出手作废，不再扣 blocked_cost。返回应扣量（总是 0）。
func cancel(action: int, n: int = 0) -> float:
	var e := _entry(action)
	e.cancelled = true
	e.pending = maxi(0, e.pending - n)
	return _try_settle(action)


func is_open(action: int) -> bool:
	return _open.has(action)


func open_count() -> int:
	return _open.size()


func _try_settle(action: int) -> float:
	var e: Entry = _open.get(action)
	if e == null or not e.sealed or e.pending > 0:
		return 0.0
	_open.erase(action)
	return e.due()
