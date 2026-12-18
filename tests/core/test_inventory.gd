extends TestCase
## 物品与容器底座（A2，ADR 0012）：数据驱动的堆叠与布局、整理、存取、替换、卸下有内容的袋子、
## 禁止递归储物、满包用掉最后一叠制作、整批失败回退、存档往返与严格校验（规格书 T09）。

const STONE := "item.lingshi.low"
## 当前布局的全部装备位都写成明确的空表（审查 0011 F1：缺装备位拒绝）
const EMPTY_EQUIP := {"apparel": {"slots": 4, "stacks": []}, "artifact": {"slots": 3, "stacks": []}, "storage": {"slots": 1, "stacks": []}}
const SAND := "item.weathered_sand"
const BRICK := "item.rock_brick"
const ROBE := "item.xingyun_robe"
const BAG := "item.storage_bag"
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


func _bagged() -> ItemContainer:
	assert_eq(inv.add(BAG, 1), 0)
	assert_eq(inv.equip_from(inv.carry, inv.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and s.id == BAG)), "")
	return inv.bags()[0]


func test_layout_and_definitions_come_from_data() -> void:
	assert_eq(inv.problems().size(), 0, "\n".join(inv.problems()))
	assert_eq(inv.carry.size(), 40, "规格书试用 40 随身格")
	assert_eq((inv.equip["apparel"] as ItemContainer).size(), 4)
	assert_eq((inv.equip["artifact"] as ItemContainer).size(), 3)
	assert_eq((inv.equip["storage"] as ItemContainer).size(), 1)
	assert_eq(cat.stack_max(STONE), 99)
	assert_eq(cat.equip_slot(BAG), "storage")
	assert_eq(int(cat.container_spec(BAG)["slots"]), 40, "储物袋 40 格")
	assert_true(cat.is_container(BAG))
	assert_false(cat.is_container(CHEST), "岩匣带在身上时是空的普通物品")
	assert_false(cat.world_container_spec(CHEST).is_empty())


func test_add_fills_stacks_then_slots_and_reports_leftover() -> void:
	assert_eq(inv.add(STONE, 150), 0)
	assert_eq(inv.carry.at(0).count, 99)
	assert_eq(inv.carry.at(1).count, 51)
	assert_eq(inv.add(STONE, 48), 0)
	assert_eq(inv.carry.at(1).count, 99, "先补满已有的叠")
	assert_eq(inv.carry.free_slots(), 38)
	assert_eq(inv.add(SAND, 99 * 38 + 5), 5, "放不下的个数如实返回，不悄悄丢")
	assert_eq(inv.count(SAND), 99 * 38)
	assert_eq(inv.add("item.nonexistent", 3), 3)


func test_remove_is_all_or_nothing_and_takes_last_stack_first() -> void:
	inv.add(STONE, 120)
	assert_false(inv.remove(STONE, 121))
	assert_eq(inv.count(STONE), 120, "不够就一点不取")
	assert_true(inv.remove(STONE, 21))
	assert_eq(inv.carry.at(0).count, 99, "从后面的叠先取")
	assert_true(inv.carry.at(1) == null)


func test_sort_merges_and_orders_by_category() -> void:
	inv.carry.slots[5] = ItemStack.new(SAND, 10)
	inv.carry.slots[9] = ItemStack.new(STONE, 60)
	inv.carry.slots[2] = ItemStack.new(STONE, 60)
	inv.carry.slots[30] = ItemStack.make(cat, BAG)
	(inv.carry.slots[30] as ItemStack).contents.add(SAND, 3)
	var before := inv.tally()
	inv.carry.sort()
	assert_eq(inv.tally(), before, "整理不增不减")
	assert_eq(inv.carry.at(0).id, STONE)
	assert_eq(inv.carry.at(0).count, 99)
	assert_eq(inv.carry.at(1).count, 21)
	assert_eq(inv.carry.at(2).id, SAND)
	assert_eq(inv.carry.at(3).id, BAG, "装着东西的袋子整体保留")
	assert_eq(inv.carry.at(3).contents.count(SAND), 3)
	assert_true(inv.carry.at(4) == null)


func test_store_and_take_between_carry_and_bag() -> void:
	var bag := _bagged()
	inv.add(STONE, 30)
	var i := inv.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and s.id == STONE)
	assert_eq(Inventory.move(inv.carry, i, bag, -1), "")
	assert_eq(inv.count(STONE), 0)
	assert_eq(bag.count(STONE), 30)
	assert_eq(inv.count(STONE, true), 30, "连同袋内计数")
	assert_eq(Inventory.move(bag, 0, inv.carry, 7), "")
	assert_eq(inv.carry.at(7).count, 30)
	assert_true(bag.is_empty())


func test_move_merges_partially_and_swaps_otherwise() -> void:
	inv.carry.slots[0] = ItemStack.new(STONE, 90)
	inv.carry.slots[1] = ItemStack.new(STONE, 20)
	assert_eq(Inventory.move(inv.carry, 1, inv.carry, 0), "")
	assert_eq(inv.carry.at(0).count, 99)
	assert_eq(inv.carry.at(1).count, 11, "补满后余下留在原处")
	inv.carry.slots[2] = ItemStack.new(SAND, 4)
	assert_eq(Inventory.move(inv.carry, 2, inv.carry, 0), "")
	assert_eq(inv.carry.at(0).id, SAND, "不同物品互换")
	assert_eq(inv.carry.at(2).id, STONE)


func test_equip_replace_and_unequip() -> void:
	inv.add(ROBE, 5)
	for k in 4:
		var i := inv.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and s.id == ROBE)
		assert_eq(inv.equip_from(inv.carry, i), "")
	assert_eq((inv.equip["apparel"] as ItemContainer).free_slots(), 0)
	var r := inv.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and s.id == ROBE)
	inv.carry.at(r).extra = {"mark": "新"}
	assert_eq(inv.equip_from(inv.carry, r), "", "装备位满时替换第一格")
	assert_eq((inv.equip["apparel"] as ItemContainer).at(0).extra.get("mark"), "新")
	assert_true(inv.carry.at(r) != null and inv.carry.at(r).extra.is_empty(), "换下来的放回原格")
	assert_eq(inv.carry.size(), 40, "装备不占随身格、不减承载")
	assert_ne(inv.equip_from(inv.carry, 39), "", "空格不能装备")
	inv.add(STONE, 1)
	var si := inv.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and s.id == STONE)
	assert_ne(inv.equip_from(inv.carry, si), "", "灵石不能装备")
	assert_ne(Inventory.move(inv.carry, si, inv.equip["apparel"], 1), "", "装备位只收对应种类")
	assert_eq(inv.unequip("apparel", 1), "")
	assert_eq(inv.count(ROBE), 2)


func test_unequip_bag_with_contents_moves_whole() -> void:
	var bag := _bagged()
	bag.add(STONE, 50)
	var before := inv.tally()
	assert_eq(inv.unequip("storage", 0), "")
	assert_eq(inv.bags().size(), 0)
	var i := inv.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and s.id == BAG)
	assert_eq(inv.carry.at(i).contents.count(STONE), 50, "装着东西的袋子整体卸下")
	assert_eq(inv.tally(), before, "不复制不吞物")
	assert_false(inv.remove(BAG, 1), "装着东西的袋子不能当材料吃掉")


func test_no_recursive_or_self_containment() -> void:
	var bag := _bagged()
	inv.add(BAG, 1)
	var i := inv.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and s.id == BAG)
	assert_ne(Inventory.move(inv.carry, i, bag, -1), "", "袋中不能放袋")
	assert_ne(Inventory.move(inv.carry, i, bag, 0), "")
	assert_eq(bag.add(BAG, 1), 1)
	# 自包含：把已装备的袋子塞进它自己
	assert_ne(Inventory.move(inv.equip["storage"], 0, bag, 0), "", "容器不能装进自己")
	# 互换也不能把袋子换进袋里
	bag.add(STONE, 1)
	assert_ne(Inventory.move(bag, 0, inv.equip["storage"], 0), "")
	assert_eq(inv.bags().size(), 1)
	assert_eq(bag.count(STONE), 1, "失败时两边都不变")


func test_full_bag_craft_with_last_stack() -> void:
	# 满包，用掉最后一叠砂岩做砖：先扣料后放产物，成品放进腾出的格子
	for k in 39:
		inv.carry.slots[k] = ItemStack.new(STONE, 99)
	inv.carry.slots[39] = ItemStack.new(SAND, 8)
	assert_eq(inv.exchange({SAND: 8}, {BRICK: 8}), "")
	assert_eq(inv.count(SAND), 0)
	assert_eq(inv.count(BRICK), 8)
	assert_eq(inv.carry.free_slots(), 0)


func test_exchange_rolls_back_on_failure() -> void:
	for k in 40:
		inv.carry.slots[k] = ItemStack.new(STONE, 99)
	inv.carry.slots[39] = ItemStack.new(SAND, 10)
	var before := inv.to_dict()
	assert_ne(inv.exchange({SAND: 8}, {BRICK: 8}), "", "还剩 2 砂占着格子，砖放不下")
	assert_eq(inv.to_dict(), before, "整批失败：材料原样退回")
	assert_ne(inv.exchange({SAND: 11}, {}), "", "材料不足")
	assert_eq(inv.to_dict(), before)
	assert_ne(inv.exchange({}, {"item.nonexistent": 1}), "")


func test_save_round_trip_with_bag_and_equipment() -> void:
	var bag := _bagged()
	bag.add(STONE, 45)
	inv.add(SAND, 3)
	inv.add(ROBE, 1)
	inv.equip_from(inv.carry, inv.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and s.id == ROBE))
	var d: Variant = JSON.parse_string(JSON.stringify(inv.to_dict()))
	var inv2 := Inventory.from_layout(cat)
	assert_eq(inv2.apply_dict(d), "")
	assert_eq(inv2.to_dict(), inv.to_dict())
	assert_eq(inv2.bags()[0].count(STONE), 45)


func test_load_rejects_bad_documents_without_changing_state() -> void:
	inv.add(STONE, 5)
	var keep := inv.to_dict()
	var bad := [
		{"version": 1, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}, "carry": {"slots": 40, "stacks": [{"slot": 0, "id": "item.gone", "count": 1}]}},
		{"version": 1, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}, "carry": {"slots": 40, "stacks": [{"slot": 0, "id": STONE, "count": 100}]}},
		{"version": 1, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}, "carry": {"slots": 40, "stacks": [{"slot": 0, "id": STONE, "count": 1.5}]}},
		{"version": 1, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}, "carry": {"slots": 40, "stacks": [{"slot": 0, "id": STONE, "count": 1}, {"slot": 0, "id": SAND, "count": 1}]}},
		{"version": 1, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}, "carry": {"slots": 40, "stacks": [{"slot": -1, "id": STONE, "count": 1}]}},
		{"version": 1, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}, "carry": {"slots": 40, "stacks": [{"slot": 0, "id": BAG, "count": 1,
			"contents": {"slots": 40, "stacks": [{"slot": 0, "id": BAG, "count": 1}]}}]}},
		{"version": 1, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}, "carry": {"slots": 40, "stacks": [{"slot": 0, "id": SAND, "count": 1, "contents": {"slots": 40, "stacks": []}}]}},
		{"version": 1, "carry": {"slots": 40, "stacks": []}, "pending": {},
			"equip": {"apparel": {"slots": 4, "stacks": [{"slot": 0, "id": STONE, "count": 1}]}, "artifact": {"slots": 3, "stacks": []}, "storage": {"slots": 1, "stacks": []}}},
		{"version": 1, "carry": {"slots": 40, "stacks": []}, "pending": {},
			"equip": _eq({"wings": {"slots": 1, "stacks": [{"slot": 0, "id": ROBE, "count": 1}]}})},
		{"version": 9, "carry": {"slots": 40, "stacks": []}, "equip": EMPTY_EQUIP.duplicate(true), "pending": {}},
	]
	for b: Variant in bad:
		assert_ne(inv.apply_dict(b), "", "应拒绝：%s" % JSON.stringify(b))
		assert_eq(inv.to_dict(), keep, "拒绝时不改")
	assert_eq(inv.apply_dict({"version": 1, "carry": {"slots": 40, "stacks": []}, "equip": _eq({"wings": {"slots": 1, "stacks": []}}),
		"pending": {}}), "", "当前没有的空装备位忽略")


func test_legacy_counts_and_shrunk_layout_keep_items() -> void:
	assert_eq(inv.apply_dict({"legacy_counts": {STONE: 150.0}}, true), "")
	assert_eq(inv.count(STONE), 150)
	assert_eq(inv.carry.at(0).count, 99, "按堆叠拆开")
	# 布局改小：存档里第 45 格的物品挪进空格，不丢
	assert_eq(inv.apply_dict({"version": 1, "carry": {"slots": 50, "stacks": [{"slot": 45, "id": SAND, "count": 2}]},
		"equip": EMPTY_EQUIP.duplicate(true), "pending": {}}), "")
	assert_eq(inv.count(SAND), 2)


func test_transaction_restores_nested_contents() -> void:
	var bag := _bagged()
	bag.add(STONE, 10)
	var before := inv.to_dict()
	var err := InventoryTx.run(inv.roots(), func() -> String:
		bag.remove(STONE, 4)
		inv.add(SAND, 7)
		return "模拟失败")
	assert_eq(err, "模拟失败")
	assert_eq(inv.to_dict(), before, "袋内的改动也一起退回")
	assert_true(inv.bags()[0] == bag, "对象身份不变")
