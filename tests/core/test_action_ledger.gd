extends TestCase
## 出手汇总账：完全挡下才扣一次，部分成功、空挥、取消都不扣，结果顺序不影响结论。

const K := ActionLedger.Kind


func test_fully_blocked_charges_once_on_seal() -> void:
	var l := ActionLedger.new()
	assert_eq(l.report(1, K.BLOCKED, 6.0), 0.0, "没 seal 之前不结算")
	assert_eq(l.report(1, K.BLOCKED, 6.0), 0.0)
	assert_eq(l.seal(1), 6.0)
	assert_eq(l.open_count(), 0)


func test_partial_success_never_charges_in_any_order() -> void:
	var orders: Array = [[K.BLOCKED, K.EFFECTIVE, K.BLOCKED], [K.EFFECTIVE, K.BLOCKED], [K.BLOCKED, K.BLOCKED, K.EFFECTIVE]]
	for order: Array in orders:
		var l := ActionLedger.new()
		l.expect(7, order.size())
		var due := l.seal(7)
		for k: ActionLedger.Kind in order:
			due += l.report(7, k, 6.0, true)
		assert_eq(due, 0.0, "顺序 %s" % [order])
		assert_eq(l.open_count(), 0)


func test_pending_targets_delay_settlement() -> void:
	var l := ActionLedger.new()
	l.expect(3, 2)
	assert_eq(l.seal(3), 0.0)
	assert_eq(l.report(3, K.BLOCKED, 1.0, true), 0.0, "还有一个目标没结果")
	assert_true(l.is_open(3))
	assert_eq(l.report(3, K.BLOCKED, 1.0, true), 1.0)


func test_starved_target_cancels_blocked_charge() -> void:
	var l := ActionLedger.new()
	l.report(4, K.BLOCKED, 6.0)
	l.report(4, K.STARVED)
	assert_eq(l.seal(4), 0.0, "灵机不足另判，不算完全挡下")


func test_empty_swing_and_cancel() -> void:
	var l := ActionLedger.new()
	assert_eq(l.seal(5), 0.0, "空挥不扣")
	l.expect(6, 3)
	l.report(6, K.BLOCKED, 6.0, true)
	l.seal(6)
	assert_eq(l.cancel(6, 2), 0.0, "取消的出手不扣")
	assert_eq(l.open_count(), 0)


func test_void_targets_do_not_count() -> void:
	var l := ActionLedger.new()
	l.report(8, K.VOID)
	l.report(8, K.BLOCKED, 6.0)
	assert_eq(l.seal(8), 6.0, "已不存在的目标不影响“完全挡下”")


func test_many_open_actions_are_not_evicted() -> void:
	# 原实现在 256 条后丢弃一半，长队列里的出手可能被重复扣费；现在只在结算后移除
	var l := ActionLedger.new()
	for a in range(1, 1001):
		l.expect(a, 1)
		l.seal(a)
	assert_eq(l.open_count(), 1000)
	var total := 0.0
	for a in range(1, 1001):
		total += l.report(a, K.BLOCKED, 1.0, true)
	assert_eq(total, 1000.0)
	assert_eq(l.open_count(), 0)


func test_blocked_fee_does_not_grow_with_hit_count() -> void:
	# T03：同一出手扫过 1 个与 100 个完全阻挡物（方块与生物混合），阻挡费相同
	for n: int in [1, 100]:
		var l := ActionLedger.new()
		l.expect(5, (n + 1) / 2)   # 方块经化尘队列登记，生物直接报告
		var due := 0.0
		for i in n:
			if i % 2 == 0:
				due += l.report(5, K.BLOCKED, 3.0, true)   # 化尘队列里的方块
			else:
				due += l.report(5, K.BLOCKED, 3.0)         # 直接命中的生物
		due += l.seal(5)
		assert_eq(due, 3.0, "%d 个阻挡物" % n)


func test_blocked_fee_takes_max_with_base_paid() -> void:
	var l := ActionLedger.new()
	l.paid_base(1, 1.0)
	l.report(1, K.BLOCKED, 3.0)
	assert_eq(l.seal(1), 2.0, "已付基础费 1，阻挡费 3：只补差额 2")
	l.paid_base(2, 5.0)
	l.report(2, K.BLOCKED, 3.0)
	assert_eq(l.seal(2), 0.0, "已付基础费高于阻挡费：不再收")
