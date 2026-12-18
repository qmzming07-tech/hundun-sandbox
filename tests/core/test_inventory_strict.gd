extends TestCase
## 审查 0010 F4–F6 的回归：缩容时先校验原始格位（F4）；交换的输入先整体校验（F5）；
## 整批改动失败时实例数据与物品引用一起退回（F6）。

const STONE := "item.lingshi.low"
## 当前布局的全部装备位都写成明确的空表（审查 0011 F1：缺装备位拒绝）
const EMPTY_EQUIP := {"apparel": {"slots": 4, "stacks": []}, "artifact": {"slots": 3, "stacks": []}, "storage": {"slots": 1, "stacks": []}}
const SAND := "item.weathered_sand"
const BRICK := "item.rock_brick"
const CHEST := "item.rock_chest"

var cat: ItemCatalog
var inv: Inventory


static func _eq(extra: Dictionary) -> Dictionary:
	var d: Dictionary = EMPTY_EQUIP.duplicate(true)
	d.merge(extra)
	return d


func before_each() -> void:
	cat = ItemCatalog.from_data(SimFixture.data())
	inv = Inventory.from_layout(cat)


func _carry_doc(slots: int, stacks: Array) -> Dictionary:
	return {"version": 1, "carry": {"slots": slots, "stacks": stacks}, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}}


# ---- F4 ----

func test_shrunk_layout_rejects_duplicate_out_of_range_slot() -> void:
	inv.add(SAND, 3)
	var keep := inv.to_dict()
	var d := _carry_doc(50, [{"slot": 45, "id": STONE, "count": 20}, {"slot": 45, "id": STONE, "count": 30}])
	assert_ne(inv.apply_dict(d), "", "同一越界格位出现两次")
	assert_eq(inv.to_dict(), keep, "失败时保持原库存")


func test_slot_beyond_saved_capacity_is_rejected() -> void:
	var keep := inv.to_dict()
	assert_ne(inv.apply_dict(_carry_doc(50, [{"slot": 50, "id": STONE, "count": 1}])), "", "格位超出存档时的格数")
	assert_ne(inv.apply_dict(_carry_doc(5000, [])), "", "存档格数超出上限")
	assert_ne(inv.apply_dict(_carry_doc(-1, [])), "")
	assert_ne(inv.apply_dict(_carry_doc(40, [{"slot": 1.5, "id": STONE, "count": 1}])), "")
	assert_ne(inv.apply_dict({"version": 1, "carry": {"stacks": []}, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}}), "", "缺 slots")
	assert_eq(inv.to_dict(), keep)


func test_legal_shrink_moves_overflow_into_free_slots_in_order() -> void:
	var d := _carry_doc(50, [
		{"slot": 0, "id": SAND, "count": 2},
		{"slot": 47, "id": STONE, "count": 7},
		{"slot": 41, "id": BRICK, "count": 3},
	])
	assert_eq(inv.apply_dict(d), "")
	assert_eq(inv.carry.at(0).id, SAND)
	assert_eq(inv.carry.at(1).id, BRICK, "按原格位顺序挪进空格")
	assert_eq(inv.carry.at(2).id, STONE)
	assert_eq(inv.tally(), {SAND: 2, STONE: 7, BRICK: 3})


func test_shrink_without_enough_room_is_rejected() -> void:
	var stacks: Array = []
	for i in 41:
		stacks.append({"slot": i, "id": STONE, "count": 1})
	var keep := inv.to_dict()
	assert_ne(inv.apply_dict(_carry_doc(50, stacks)), "", "41 叠放不进 40 格")
	assert_eq(inv.to_dict(), keep)


# ---- F5 ----

func test_exchange_rejects_invalid_counts_without_changes() -> void:
	inv.add(STONE, 5)
	var keep := inv.to_dict()
	for pair: Array in [
		[{STONE: 0.5}, {CHEST: 1}],
		[{STONE: 1}, {CHEST: 0.5}],
		[{STONE: -1}, {CHEST: 1}],
		[{STONE: 1}, {SAND: -3}],
		[{STONE: 0}, {CHEST: 1}],
		[{STONE: 1}, {SAND: 0}],
		[{STONE: "1"}, {SAND: 1}],
		[{STONE: INF}, {SAND: 1}],
		[{STONE: NAN}, {SAND: 1}],
		[{STONE: 1}, {"item.gone": 1}],
		[{"item.gone": 1}, {SAND: 1}],
		[{7: 1}, {SAND: 1}],
		[{STONE: 1}, {SAND: float(1 << 40)}],
	]:
		var err := inv.exchange(pair[0], pair[1])
		assert_ne(err, "", "应拒绝：%s → %s" % [str(pair[0]), str(pair[1])])
		assert_eq(inv.to_dict(), keep, "无效输入不改库存")
	assert_eq(inv.exchange({STONE: 1.0}, {SAND: 2.0}), "", "JSON 的 1.0 可以")
	assert_eq(inv.count(STONE), 4)
	assert_eq(inv.count(SAND), 2)


func test_exchange_with_full_bag_still_works() -> void:
	for k in 40:
		inv.carry.slots[k] = ItemStack.new(STONE, 99)
	assert_eq(inv.exchange({STONE: 99}, {SAND: 99}), "", "满包用掉一整叠换另一种")
	assert_eq(inv.count(SAND), 99)
	assert_eq(inv.carry.free_slots(), 0)


# ---- F6 ----

func test_transaction_restores_instance_data_and_references() -> void:
	inv.add(SAND, 1)
	inv.add(CHEST, 1)
	var sand: ItemStack = inv.carry.at(0)
	var chest: ItemStack = inv.carry.at(1)
	sand.extra = {"quality": {"tier": 1}}
	var extra_ref := sand.extra
	var contents_ref := chest.contents
	var before := inv.to_dict()
	var err := InventoryTx.run(inv.roots(), func() -> String:
		sand.extra["x"] = true
		(sand.extra["quality"] as Dictionary)["tier"] = 9
		sand.id = BRICK
		sand.count = 5
		chest.contents = ItemContainer.new(cat, 3)
		inv.carry.slots[0] = ItemStack.new(STONE, 2)
		return "模拟失败")
	assert_eq(err, "模拟失败")
	assert_eq(inv.to_dict(), before, "嵌套实例数据也退回")
	assert_true(inv.carry.at(0) == sand, "物品引用不变")
	assert_true(is_same(sand.extra, extra_ref), "extra 原位恢复：还是同一个字典")
	assert_false(sand.extra.has("x"))
	assert_true(chest.contents == contents_ref, "自带空间引用退回")
