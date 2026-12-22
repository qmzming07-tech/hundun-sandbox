extends TestCase
## 审查 0041 F1：外层事务只记下角色库存的一部分（某个装备位、随身包或储物袋内）时，
## 会动到其余部分或库存以外状态的入口都要拒绝或避开，回滚后物品不多不少。

const GROUND := 64
const BELT := "item.xuansha_belt"
const ROBE := "item.xingyun_robe"
const BAG := "item.storage_bag"
const BRICK := "item.rock_brick"
const LOW := "item.lingshi.low"

var s: WorldSession
var a: Actor
var inv: Inventory


func before_each() -> void:
	s = WorldSession.new(SimFixture.data(), SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)
	inv = a.cultivation.inventory
	inv.reset()


## 在只覆盖 roots 的外层事务里执行 fn 再强制回滚，返回 fn 的结果。
func _abort(roots: Array, fn: Callable) -> Variant:
	var out := [null]
	InventoryTx.run(roots, func() -> String:
		out[0] = fn.call()
		return "abort")
	return out[0]


func _state() -> Array:
	return [inv.to_dict(), a.cultivation.max_guard(), a.cultivation.max_vitality(), a.cultivation.lingji]


## 每个装备位各试一次；gear 为该位的物品。
func _each_gear(fn: Callable) -> void:
	for id: String in [BELT, ROBE, BAG]:
		inv.reset()
		inv.add(id, 1)
		fn.call(id, inv.catalog.equip_slot(id))


func test_equip_refused_when_only_equip_slot_covered() -> void:
	_each_gear(func(id: String, kind: String) -> void:
		var before := _state()
		assert_eq(_abort([inv.equip[kind]], func() -> String: return InventoryOps.equip(s, a, "carry", 0)), InventoryOps.ERR_IN_TX, id)
		assert_eq(_state(), before, "%s 不丢，位置与上限不变" % id)
		assert_eq(InventoryOps.equip(s, a, "carry", 0), "", "事务结束后照常穿"))


func test_unequip_refused_when_only_equip_slot_covered() -> void:
	_each_gear(func(id: String, kind: String) -> void:
		assert_eq(InventoryOps.equip(s, a, "carry", 0), "")
		var before := _state()
		assert_eq(_abort([inv.equip[kind]], func() -> String: return InventoryOps.unequip(s, a, kind, 0)), InventoryOps.ERR_IN_TX, id)
		assert_eq(_state(), before, "%s 不复制，位置与上限不变" % id)
		assert_eq(InventoryOps.unequip(s, a, kind, 0), "", "事务结束后照常卸"))


## 岩匣与装备位之间直接穿脱，外层只记下装备位或只记下岩匣。
func test_chest_equip_refused_for_either_side() -> void:
	var box := s.containers.create(Vector2i(int(a.body.center().x) + 2, GROUND - 1), "item.rock_chest")
	var ref := InventoryOps.world_ref(box.cell)
	box.container.add(BELT, 1)
	var slot: ItemContainer = inv.equip[inv.catalog.equip_slot(BELT)]
	for root: ItemContainer in [slot, box.container]:
		assert_eq(_abort([root], func() -> String: return InventoryOps.equip(s, a, ref, 0)), InventoryOps.ERR_IN_TX)
		assert_eq(box.container.count(BELT) + slot.count(BELT), 1)


## 从储物袋取料：外层只记下袋内或只记下随身包。
func test_fetch_from_bags_refused_when_partly_covered() -> void:
	var r: RecipeBook.Recipe = null
	for id: String in s.recipes.ids():
		var x: RecipeBook.Recipe = s.recipes.get_recipe(id)
		if not x.retired and not x.input_order.is_empty():
			r = x
			break
	var mat: String = r.input_order[0]
	inv.add(BAG, 1)
	assert_eq(InventoryOps.equip(s, a, "carry", 0), "")
	var bag: ItemContainer = inv.bags()[0]
	bag.add(mat, int(r.inputs[mat]))
	var before := inv.to_dict()
	for root: ItemContainer in [bag, inv.carry]:
		var res: Dictionary = _abort([root], func() -> Dictionary: return CraftRule.fetch_from_bags(r, inv))
		assert_eq(res, {"reason": CraftRule.IN_TX, "moved": {}})
		assert_eq(inv.to_dict(), before, "取料不复制也不丢")
	assert_eq(CraftRule.fetch_from_bags(r, inv)["reason"], CraftRule.OK)


## 炼化与凝聚：灵机不在事务里，被覆盖时原地等待，不推进也不改库存。
func test_refine_and_condense_wait_for_outer_tx() -> void:
	var c := a.cultivation
	var stone := SimFixture.data().entry(LOW)
	inv.add(LOW, 2)
	c.lingji = 0.0
	var before := _state()
	assert_eq(_abort([inv], func() -> float: return c.refine_step(1000.0, stone)), 0.0)
	assert_eq(_state(), before, "灵石退回时灵机没有多出来")
	assert_true(c.refine_step(1000.0, stone) > 0.0)
	c.lingji = c.capacity()
	before = _state()
	assert_eq(_abort([inv], func() -> int: return c.condense_step(1000.0, stone)), 0)
	assert_eq(_state(), before, "灵石没凝成时灵机不扣")
	assert_eq(c.condense_step(1000.0, stone), 1)


## 化尘与击杀的产物：方块、敌人已经没了，入包会被退回，所以改落到世界里。
func test_receive_item_spills_to_world_under_outer_tx() -> void:
	var cell := Vector2i(50, GROUND - 1)
	var spill := func(id: String, n: int) -> bool: return s.world_drops.add(cell, id, n) != null
	assert_eq(_abort([inv], func() -> int: return a.cultivation.receive_item(BRICK, 3, spill)), 0)
	assert_eq(inv.count(BRICK), 0)
	assert_eq(s.world_drops.pickup(Vector2(cell) + Vector2(0.5, 0.5), inv), {BRICK: 3}, "回滚后产物仍在地上，且只有一份")


## 制作到点时被覆盖：作业留着，事务结束后再完成。
func test_craft_job_survives_outer_tx() -> void:
	var id: String = s.recipes.ids()[0]
	var r: RecipeBook.Recipe = s.recipes.get_recipe(id)
	a.rank.sub_rank = 3
	for m: String in r.inputs:
		inv.add(m, int(r.inputs[m]))
	assert_eq(s.start_craft(a, id), "")
	var before := inv.to_dict()
	_abort([inv], func() -> void: s.step(r.seconds + 1.0, {}))
	assert_eq(inv.to_dict(), before)
	assert_true(a.craft != null, "作业没有随回滚丢掉")
	s.step(r.seconds + 1.0, {})
	assert_true(a.craft == null)
	assert_eq(inv.count(r.output_item), r.output_count)


## 只记下装备位或袋内也算覆盖了这名角色；别的角色不受影响。
func test_covering_sees_every_part_of_inventory() -> void:
	inv.add(BAG, 1)
	assert_eq(InventoryOps.equip(s, a, "carry", 0), "")
	var parts: Array = inv.roots()
	parts.append(inv.bags()[0])
	var other := SimFixture.cultivation().inventory
	for c: ItemContainer in parts:
		assert_true(_abort([c], func() -> bool: return InventoryTx.covering(inv)))
		assert_false(_abort([c], func() -> bool: return InventoryTx.covering(other)))
	assert_false(InventoryTx.covering(inv))
