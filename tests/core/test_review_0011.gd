extends TestCase
## 审查 0011 F1–F5 的回归：缺 contents / 缺装备位的坏档拒绝（F1）；当前版本空修行字典拒绝（F2）；
## 修行读档失败不发信号、不改瞬态（F3）；只覆盖容器的事务也会退回 pending（F4）；
## 事务回滚恢复 extra 的原引用（F5）。

const STONE := "item.lingshi.low"
const SAND := "item.weathered_sand"
const BAG := "item.storage_bag"


func _bag_cult(stones: int) -> Cultivation:
	var c := SimFixture.cultivation()
	var inv := c.inventory
	assert_eq(inv.add(BAG, 1), 0)
	var i := inv.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and (s as ItemStack).id == BAG)
	assert_eq(inv.equip_from(inv.carry, i), "")
	assert_eq(inv.bags()[0].add(STONE, stones), 0)
	return c


func _doc(c: Cultivation) -> Dictionary:
	return JSON.parse_string(JSON.stringify(CharacterSave.serialize("c_1", "甲", c, BehaviorLog.new())))


func _assert_rejected_untouched(doc: Dictionary, why: String) -> void:
	var live := _bag_cult(5)
	live.inventory.add(SAND, 3)
	var keep_inv := live.inventory.to_dict()
	var keep_cult := live.to_dict()
	var r := CharacterSave.apply(doc, live, BehaviorLog.new())
	assert_ne(r.error, "", why)
	assert_eq(live.inventory.to_dict(), keep_inv, why + "：现用储物不变")
	assert_eq(live.to_dict(), keep_cult, why + "：现用修行不变")


# ---- F1 ----

func test_bag_without_contents_is_rejected() -> void:
	var d := _doc(_bag_cult(17))
	var stacks: Array = d["inventory"]["equip"]["storage"]["stacks"]
	assert_eq(stacks.size(), 1)
	(stacks[0] as Dictionary).erase("contents")
	_assert_rejected_untouched(d, "袋子缺 contents")


func test_missing_equip_slot_is_rejected() -> void:
	var d := _doc(_bag_cult(17))
	(d["inventory"]["equip"] as Dictionary).erase("storage")
	_assert_rejected_untouched(d, "缺储物位")
	d = _doc(_bag_cult(17))
	(d["inventory"]["equip"] as Dictionary).erase("apparel")
	_assert_rejected_untouched(d, "缺空的衣装位")


func test_bag_in_carry_without_contents_is_rejected() -> void:
	var c := SimFixture.cultivation()
	assert_eq(c.inventory.add(BAG, 1), 0)
	var d := _doc(c)
	for s: Variant in d["inventory"]["carry"]["stacks"]:
		if str((s as Dictionary)["id"]) == BAG:
			(s as Dictionary).erase("contents")
	_assert_rejected_untouched(d, "随身包里的袋子缺 contents")


func test_legal_bag_and_empty_bag_round_trip() -> void:
	var src := _bag_cult(17)
	var live := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(_doc(src), live, BehaviorLog.new()).error, "")
	assert_eq(live.inventory.count(STONE, true), 17, "袋内灵石读回")
	var empty := SimFixture.cultivation()
	assert_eq(empty.inventory.add(BAG, 1), 0)
	assert_eq(CharacterSave.apply(_doc(empty), live, BehaviorLog.new()).error, "", "合法空袋")
	assert_eq(live.inventory.count(BAG), 1)
	assert_eq(live.inventory.count(STONE, true), 0)


# ---- F2 ----

func test_v5_empty_or_partial_cultivation_is_rejected() -> void:
	var src := SimFixture.cultivation()
	src.set_conversion_bp(8200)
	var d := _doc(src)
	d["cultivation"] = {}
	var live := SimFixture.cultivation()
	live.set_conversion_bp(8200)
	var r := CharacterSave.apply(d, live, BehaviorLog.new())
	assert_ne(r.error, "", "v5 空修行字典不是开局状态")
	assert_eq(live.conversion_bp, 8200, "原状态保留")
	for k: String in Cultivation.SAVE_KEYS:
		d = _doc(src)
		(d["cultivation"] as Dictionary).erase(k)
		assert_ne(CharacterSave.apply(d, live, BehaviorLog.new()).error, "", "v5 缺 %s" % k)
		assert_eq(live.conversion_bp, 8200)


func test_v1_empty_cultivation_still_starts_fresh() -> void:
	var live := SimFixture.cultivation()
	live.set_conversion_bp(8200)
	var r := CharacterSave.apply({"kind": "character", "version": 1, "position": [1, 2]}, live, BehaviorLog.new())
	assert_eq(r.error, "")
	assert_eq(live.conversion_bp, live.start_bp(), "v1 迁移按开局修行状态")


# ---- F3 ----

func test_failed_apply_emits_nothing_and_keeps_transients() -> void:
	var c := SimFixture.cultivation()
	var fired: Array[int] = [0]
	c.sub_rank_changed.connect(func(_a: int, _b: int) -> void: fired[0] += 1)
	c.refine_left = 0.75
	var keep := c.to_dict()
	var d := c.to_dict()
	d["conversion_bp"] = 9000
	d["rebuild_left"] = "bad"
	assert_ne(c.apply_dict(d), "")
	assert_eq(fired[0], 0, "失败不发 sub_rank_changed")
	assert_eq(c.refine_left, 0.75, "炼化计时不变")
	assert_eq(c.to_dict(), keep)
	# 经角色档走一遍同样不发信号
	var doc := _doc(c)
	doc["cultivation"]["conversion_bp"] = 9000
	doc["cultivation"]["rebuild_left"] = "bad"
	assert_ne(CharacterSave.apply(doc, c, BehaviorLog.new()).error, "")
	assert_eq(fired[0], 0)
	assert_eq(c.refine_left, 0.75)
	# 成功时只发一次
	d["rebuild_left"] = -1.0
	assert_eq(c.apply_dict(d), "")
	assert_eq(c.conversion_bp, 9000)
	assert_true(fired[0] >= 1, "成功才发信号")


# ---- F4 ----

func _pending_inv() -> Inventory:
	var inv := SimFixture.cultivation().inventory
	inv.stash(STONE, 7)
	return inv


func test_cancelled_claim_restores_pending_with_container_roots() -> void:
	for use_inventory_root: bool in [false, true]:
		var inv := _pending_inv()
		var roots: Array = [inv] if use_inventory_root else inv.roots()
		var err := InventoryTx.run(roots, func() -> String:
			assert_eq(inv.claim_pending(), {STONE: 7})
			return "cancel")
		assert_eq(err, "cancel")
		assert_eq(inv.tally().get(STONE, 0), 7, "总量不变（roots=%s）" % ("inv" if use_inventory_root else "容器"))
		assert_eq(inv.pending, {STONE: 7}, "待领分布不变")
		assert_eq(inv.count(STONE), 0)


func test_cancelled_stash_is_undone() -> void:
	var inv := _pending_inv()
	var err := InventoryTx.run(inv.roots(), func() -> String:
		inv.stash(STONE, 5)
		inv.stash(SAND, 2)
		return "cancel")
	assert_eq(err, "cancel")
	assert_eq(inv.pending, {STONE: 7})


func test_committed_claim_settles_once() -> void:
	var inv := _pending_inv()
	var err := InventoryTx.run([inv], func() -> String:
		inv.claim_pending()
		assert_eq(inv.claim_pending(), {}, "同一事务里也只领一次")
		return "")
	assert_eq(err, "")
	assert_eq(inv.count(STONE), 7)
	assert_true(inv.pending.is_empty())
	assert_eq(inv.tally().get(STONE, 0), 7)


# ---- F5 ----

func test_rollback_restores_replaced_and_shared_extra_refs() -> void:
	var inv := SimFixture.cultivation().inventory
	inv.add(SAND, 1)
	inv.add(STONE, 1)
	var a: ItemStack = inv.carry.at(0)
	var b: ItemStack = inv.carry.at(1)
	a.extra = {"x": 1}
	b.extra = {"y": 2}
	var ra := a.extra
	var rb := b.extra
	var err := InventoryTx.run([inv], func() -> String:
		a.extra = b.extra
		a.extra["y"] = 9
		a.extra["z"] = 3
		return "cancel")
	assert_eq(err, "cancel")
	assert_eq(a.extra, {"x": 1})
	assert_eq(b.extra, {"y": 2})
	assert_true(is_same(a.extra, ra), "a 换回原字典")
	assert_true(is_same(b.extra, rb), "b 仍是原字典")
	# 替换成全新字典后取消
	err = InventoryTx.run(inv.roots(), func() -> String:
		a.extra = {"new": true}
		b.extra.clear()
		return "cancel")
	assert_eq(a.extra, {"x": 1})
	assert_eq(b.extra, {"y": 2})
	assert_true(is_same(a.extra, ra) and is_same(b.extra, rb))
