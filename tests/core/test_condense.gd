extends TestCase
## 凝聚与炼化守恒（T08）、炼化上限与位格限制、灵机先补自身再补容器。

const STONE := "item.lingshi.low"
const MID := "item.lingshi.mid"
const HIGH := "item.lingshi.high"

var data: WorldData
var c: Cultivation


func before_each() -> void:
	data = SimFixture.data()
	c = SimFixture.cultivation(RankValue.new(1, 1))


class Pool extends LingjiSink:
	var cap := 0.0
	var value := 0.0

	func room() -> float:
		return cap - value

	func put(amount: float) -> float:
		var a := clampf(amount, 0.0, room())
		value += a
		return a


func _run_condense(item: Dictionary) -> int:
	var n := 0
	for i in 2000:
		var got := c.condense_step(0.05, item)
		n += got
		if got > 0 or c.condense_left < 0.0:
			break
	return n


func _run_refine(item: Dictionary) -> float:
	var g := 0.0
	for i in 2000:
		g = c.refine_step(0.05, item)
		if g > 0.0 or c.refine_left < 0.0:
			break
	return g


func test_data_condense_never_below_refine_cap() -> void:
	for item: Dictionary in data.table("items"):
		if item.has("condense"):
			assert_true(item.has("refine_cap"), "%s 可凝聚就必须写炼回上限" % item["id"])
			assert_true(float(item["refine_cap"]) <= float(item["condense"]["cost"]), "%s 炼回上限不超过凝聚花费" % item["id"])
		if item.has("refine_cap"):
			assert_true(c.refine_gain(item) <= float(item["refine_cap"]) + 1e-9, "%s 炼化所得不超过上限" % item["id"])


func test_condense_then_refine_loop_never_gains() -> void:
	var item := data.entry(STONE)
	var start_stones := c.item_count(STONE)
	var paid := 0.0
	var back := 0.0
	for k in 10:
		c.lingji = c.capacity()
		var before := c.lingji
		assert_eq(_run_condense(item), 1, "第 %d 次凝聚成功" % k)
		paid += before - c.lingji
		var gain := _run_refine(item)
		assert_true(gain > 0.0, "第 %d 次炼化成功" % k)
		back += gain
	assert_eq(c.item_count(STONE), start_stones, "灵石数不变")
	assert_eq(paid, 1000.0, "每次凝聚花 100")
	assert_true(back < paid, "反复凝聚再炼化只会净亏：花 %s 回 %s" % [paid, back])
	assert_true(back <= 80.0 * 10, "回收不超过炼回上限")
	assert_eq(c.condensed_count, 10)


func test_condense_only_current_or_lower_rank() -> void:
	assert_eq(c.condense_block_reason(data.entry(STONE)), "no_lingji" if c.lingji < 100.0 else "")
	c.lingji = c.capacity()
	assert_eq(c.condense_block_reason(data.entry(MID)), "rank", "初期不能凝聚中品")
	assert_eq(c.condense_block_reason(data.entry(HIGH)), "rank")
	c.rank.sub_rank = 2
	assert_true(c.can_condense_rank(data.entry(MID)), "中期可以凝聚中品")
	assert_true(c.can_condense_rank(data.entry(STONE)), "也可以凝聚更低的下品")


func test_refine_allows_cross_sub_rank_but_not_major() -> void:
	assert_true(c.can_refine_rank(data.entry(HIGH)), "初期可以炼化上品（跨小阶）")
	assert_true(c.can_refine_rank({"rank": {"rank": 0, "sub_rank": 0}}), "凡俗物可以炼化")
	assert_false(c.can_refine_rank({"rank": {"rank": 2, "sub_rank": 1}}), "禁止向上跨大阶")


func test_condense_needs_bag_space_and_cancel_costs_nothing() -> void:
	var item := data.entry(STONE)
	c.lingji = c.capacity()
	for i in c.inventory.carry.size():
		c.inventory.carry.add("item.rock_brick", 99)
	assert_eq(c.condense_block_reason(item), "bag_full")
	assert_eq(_run_condense(item), 0)
	assert_eq(c.lingji, c.capacity(), "放不下就不开始，不扣灵机")
	c.inventory.carry.remove("item.rock_brick", 99)
	c.condense_step(0.5, item)
	c.cancel_condense()
	assert_eq(c.lingji, c.capacity(), "中途停下不扣")
	assert_eq(c.item_count(STONE), 0)


func test_refine_does_not_start_when_gain_does_not_fit() -> void:
	var item := data.entry(STONE)
	c.inventory.add(STONE, 1)
	c.lingji = c.capacity() - c.refine_gain(item) + 5.0
	assert_eq(c.refine_block_reason(item), "lingji_full", "整块所得接不住时不炼，不能炼掉一块只收一部分")
	assert_eq(_run_refine(item), 0.0)
	assert_eq(c.item_count(STONE), 1)


func test_refined_lingji_fills_self_then_sinks() -> void:
	var item := data.entry(STONE)
	var pool := Pool.new()
	pool.cap = 50.0
	c.lingji_sinks.append(pool)
	c.inventory.add(STONE, 1)
	var g := c.refine_gain(item)
	pool.cap = g
	c.lingji = c.capacity() - 4.0
	assert_eq(c.refine_block_reason(item), "", "自身 4 + 容器接得住")
	assert_eq(_run_refine(item), g)
	assert_eq(c.lingji, c.capacity(), "先补满自身")
	assert_eq(pool.value, g - 4.0, "余下进容器")
	pool.value = pool.cap
	c.inventory.add(STONE, 1)
	assert_eq(c.refine_block_reason(item), "lingji_full", "全满暂停")
