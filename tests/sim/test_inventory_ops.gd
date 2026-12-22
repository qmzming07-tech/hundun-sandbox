extends TestCase
## 背包界面的库存操作（第三批 F 组）：都走 core 的规则与 InventoryTx，失败不留半步；岩匣要在距离内。

const GROUND := 64
var s: WorldSession
var a: Actor


func before_each() -> void:
	s = WorldSession.new(SimFixture.data(), SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)


func _inv() -> Inventory:
	return a.cultivation.inventory


func test_move_swap_and_merge() -> void:
	var carry := _inv().carry
	carry.add("item.rock_brick", 5)
	carry.add("item.weathered_sand", 3)
	assert_eq(InventoryOps.move(s, a, "carry", 0, "carry", 7), "")
	assert_eq(carry.at(7).id, "item.rock_brick")
	assert_true(carry.at(0) == null)
	assert_eq(InventoryOps.move(s, a, "carry", 1, "carry", 7), "", "不同物品互换")
	assert_eq(carry.at(7).id, "item.weathered_sand")
	assert_eq(carry.at(1).id, "item.rock_brick")
	assert_eq(_inv().tally(), {"item.rock_brick": 5, "item.weathered_sand": 3}, "守恒")


func test_equip_unequip_and_bag_tab() -> void:
	var carry := _inv().carry
	carry.add("item.storage_bag", 1)
	var i := 0
	assert_true(InventoryOps.resolve(s, a, "bag") == null, "没装储物袋时没有袋子页")
	assert_eq(InventoryOps.equip(s, a, "carry", i), "")
	var bag := InventoryOps.resolve(s, a, "bag")
	assert_true(bag != null, "装上储物袋后可打开袋子页")
	carry.add("item.rock_brick", 4)
	assert_eq(InventoryOps.move(s, a, "carry", carry.size() - carry.free_slots() - 1, "bag", 0), "")
	assert_eq(bag.count("item.rock_brick"), 4)
	assert_eq(InventoryOps.unequip(s, a, "storage", 0), "", "装着东西的袋子整体卸下")
	assert_eq(_inv().tally().get("item.rock_brick", 0), 4)


func test_no_recursive_storage() -> void:
	var carry := _inv().carry
	carry.add("item.storage_bag", 2)
	InventoryOps.equip(s, a, "carry", 0)
	var j := -1
	for k in carry.size():
		if carry.at(k) != null and carry.at(k).id == "item.storage_bag":
			j = k
	var before := _inv().to_dict()
	assert_ne(InventoryOps.move(s, a, "carry", j, "bag", 0), "", "储物袋不能放进储物袋")
	assert_eq(_inv().to_dict(), before, "失败不改任何东西")


func test_world_container_reach_and_take_all() -> void:
	var cell := Vector2i(int(a.body.center().x) + 2, GROUND - 1)
	var e := s.containers.create(cell, "item.rock_chest")
	assert_true(e != null)
	e.container.add("item.rock_brick", 7)
	e.container.add("item.weathered_sand", 2)
	var r := InventoryOps.take_all(s, a, InventoryOps.world_ref(cell))
	assert_eq(r, [2, ""])
	assert_true(e.container.is_empty())
	assert_eq(_inv().carry.count("item.rock_brick"), 7)
	var far := Vector2i(cell.x + 30, cell.y)
	s.containers.create(far, "item.rock_chest")
	assert_true(InventoryOps.resolve(s, a, InventoryOps.world_ref(far)) == null, "太远不能存取")
	assert_eq(InventoryOps.move(s, a, "carry", 0, InventoryOps.world_ref(far), -1), InventoryOps.ERR_TOO_FAR)


## 审查 0039 F2：距离按占地内最近的一格量，左右两侧一样远。宽度取自物品表，岩匣改 2×1（PR #43）后自动覆盖双格。
func test_chest_reach_uses_nearest_cell_from_both_sides() -> void:
	var w := s.catalog.world_footprint("item.rock_chest").x
	var y := GROUND - 1
	a.body.position = Vector2(100.5, y + 0.5) - a.body.size * 0.5
	for near: int in [105, 95]:
		# 离玩家最近的一格恰好 5 格远；另一侧再远一格就够不着
		var anchor := near if near > 100 else near - (w - 1)
		var e := s.containers.create(Vector2i(anchor, y), "item.rock_chest")
		var ref := InventoryOps.world_ref(e.cell)
		assert_true(InventoryOps.resolve(s, a, ref) != null, "最近格在 5 格内：%d" % near)
		var step := 1.0 if near < 100 else -1.0
		a.body.position.x += step
		assert_true(InventoryOps.resolve(s, a, ref) == null, "再远一格够不着：%d" % near)
		a.body.position.x -= step
