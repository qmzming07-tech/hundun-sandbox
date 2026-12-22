extends TestCase

const LOW := "item.lingshi.low"
const MID := "item.lingshi.mid"
const BAG := "item.storage_bag"
const LAMP := "item.spirit_lamp"

var s: WorldSession
var a: Actor
var inv: Inventory


func before_each() -> void:
	s = WorldSession.new(SimFixture.data(), SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.install_grid(SimFixture.flat_grid(64))
	s.world_id = "w_1"
	s.spawn_x = 80
	var rank := RankValue.new(1, 1)
	a = Actor.new("player", rank, SimFixture.cultivation(rank))
	a.character_id = "c_1"
	s.add_actor(a)
	s.put_at_spawn(a)
	inv = a.cultivation.inventory
	inv.reset()


func test_death_once_per_grade_bag_safe_and_recovery() -> void:
	a.cultivation.lingji = 31
	inv.add(BAG, 1)
	assert_eq(inv.equip_from(inv.carry, 0), "")
	inv.bags()[0].add(LOW, 9)
	inv.add(LOW, 7)
	inv.add(MID, 5)
	inv.add(LAMP, 2)
	var pos := a.body.center()
	assert_eq(s.knockout(a, "test"), 15.0)
	assert_eq(s.knockout(a, "test"), 0.0)
	assert_eq(a.cultivation.lingji, 16.0)
	assert_eq(inv.count(LOW), 4)
	assert_eq(inv.bags()[0].count(LOW), 9)
	assert_eq(inv.count(MID), 3)
	assert_eq(inv.count(LAMP), 2)
	assert_eq(s.world_drops.size(), 1)
	assert_true(s.respawn(a, ""))
	assert_false(s.respawn(a, ""))
	var drops := WorldDrops.new(s.catalog, s.grid.shape)
	assert_eq(drops.apply_array(JSON.parse_string(JSON.stringify(s.world_drops.to_array())), "w_1"), "")
	assert_eq(drops.pickup(pos, inv, "c_2", "w_1"), {})
	assert_eq(drops.pickup(pos, inv, "c_1", "w_2"), {})
	InventoryTx.run([inv], func() -> String:
		assert_eq(drops.pickup(pos, inv, "c_1", "w_1"), {})
		return "abort")
	assert_eq(drops.pickup(pos, inv, "c_1", "w_1"), {LOW: 3, MID: 2})
	assert_eq(drops.pickup(pos, inv, "c_1", "w_1"), {})
	assert_eq(inv.count(LOW), 7)
	assert_eq(drops.size(), 0)


func test_death_drop_does_not_merge_and_full_bag_keeps_claim() -> void:
	inv.add(LOW, 2)
	s.knockout(a, "test")
	s.respawn(a, "")
	var pos := a.body.center()
	s.world_drops.add(Vector2i(pos.floor()), LOW, 1)
	assert_eq(s.world_drops.size(), 2)
	inv.reset()
	inv.add(LAMP, inv.carry.space_for(LAMP))
	assert_eq(s.world_drops.pickup(pos, inv, "c_1", "w_1"), {})
	assert_eq(s.world_drops.size(), 2)
	inv.reset()
	assert_eq(s.world_drops.pickup(pos, inv), {LOW: 1})
	assert_eq(s.world_drops.size(), 1)
	var rows := s.world_drops.to_array()
	assert_ne(s.world_drops.apply_array(rows, "w_2"), "")
	rows[0].erase("owner")
	assert_ne(s.world_drops.apply_array(rows), "")
	assert_eq(s.world_drops.size(), 1)


func test_seam_altar_only_on_death_and_removed_fallback() -> void:
	var altar := s.facilities.add(Vector2i(-1, 63), "item.rest_altar", "c_2")
	assert_false(s.respawn(a, altar.id))
	s.knockout(a, "test")
	assert_true(s.respawn(a, altar.id))
	assert_true(absf(s.grid.shape.delta_x(a.body.center().x, 0)) < 0.01)
	assert_false(BodyPhysics.overlaps(s.grid, a.body.position, a.body.size))
	s.knockout(a, "test")
	s.facilities.remove(altar)
	assert_false(s.respawn(a, altar.id))
	assert_eq(a.body.position.x, s.spawn_x)


func test_chest_transfers_revalidate_and_reject_stale_box() -> void:
	var box := s.containers.create(Vector2i(81, 63), "item.rock_chest")
	inv.add(LOW, 7)
	var ref := InventoryOps.world_ref(box.cell)
	InventoryTx.run([box.container], func() -> String:
		assert_eq(InventoryOps.move(s, a, "carry", 0, ref), InventoryOps.ERR_IN_TX, "岩匣在外层事务里时拒绝")
		return "abort")
	assert_eq(InventoryOps.move(s, a, "carry", 0, ref), "")
	assert_eq(box.container.count(LOW), 7)
	assert_eq(s.placer.dismantle(a, box.cell), FacilityPlacer.NOT_EMPTY)
	assert_eq(InventoryOps.move(s, a, ref, 0, "carry"), "")
	assert_eq(inv.count(LOW), 7)
	assert_eq(s.placer.dismantle(a, box.cell), "")
	assert_eq(InventoryOps.move(s, a, "carry", 0, ref), InventoryOps.ERR_NO_CONTAINER)
	assert_eq(inv.count(LOW), 7)


func test_origin_limits_and_restore() -> void:
	var c := a.cultivation
	assert_ne(c.start_as(["plain", "walker", "walker"]), "")
	assert_ne(c.start_as(["late", "strong", "frail", "unknown"]), "")
	assert_ne(c.start_as(["clear", "strong", "swift", "walker"]), "")
	assert_eq(c.start_as(["late", "strong", "swift", "builder"]), "")
	assert_eq(c.max_vitality(), 120.0)
	var book := BlueprintBook.new()
	OriginPlan.grant(c, book)
	assert_eq(book.size(), 1)
	var doc := c.to_dict()
	c.reset()
	assert_eq(c.max_vitality(), 100.0)
	assert_eq(c.apply_dict(doc), "")
	assert_eq(c.vitality, 120.0)
	assert_eq(c.max_vitality(), 120.0)
	doc.origin_v1 = ["clear", "swift", "slow", "walker"]
	assert_ne(c.apply_dict(doc), "")
	assert_eq(c.max_vitality(), 120.0)


func test_equipment_pill_and_nonempty_bag_save() -> void:
	var c := a.cultivation
	for item: String in ["item.xingyun_robe", "item.xuansha_belt", BAG]:
		inv.add(item, 1)
		assert_eq(InventoryOps.equip(s, a, "carry", 0), "")
	assert_eq(c.max_vitality(), 120.0)
	assert_eq(c.max_guard(), 96.0)
	c.vitals.reset()
	inv.add(LOW, 9)
	assert_eq(InventoryOps.move(s, a, "carry", 0, "bag"), "")
	assert_eq(inv.bags()[0].count(LOW), 9)
	inv.add("item.guiyuan_pill", 2)
	c.lingji = c.capacity()
	assert_eq(InventoryOps.use(s, a, "carry", 0), "灵机已满")
	assert_eq(inv.count("item.guiyuan_pill"), 2)
	c.lingji -= 50.0
	assert_eq(InventoryOps.use(s, a, "carry", 0), "")
	assert_eq(c.lingji, c.capacity() - 10.0)
	assert_eq(inv.count("item.guiyuan_pill"), 1)
	c.refine_stones = true
	var doc := CharacterSave.serialize("c_1", "散修", c, a.behavior)
	c.reset()
	assert_eq(CharacterSave.apply(doc, c).error, "")
	assert_true(c.refine_stones)
	assert_eq(c.guard, 96.0)
	assert_eq(c.vitality, 120.0)
	assert_eq(inv.bags()[0].count(LOW), 9)
	assert_eq(InventoryOps.unequip(s, a, "apparel", 0), "")
	assert_eq(c.guard, 80.0)
	assert_eq(InventoryOps.unequip(s, a, "apparel", 1), "")
	assert_eq(c.vitality, 100.0)


func test_other_character_altar_is_selectable_and_usable() -> void:
	var altar := s.facilities.add(Vector2i(40, 63), "item.rest_altar", "c_2")
	assert_ne(a.character_id, altar.owner)
	s.knockout(a, "test")
	assert_true(s.facilities.respawn_points().has(altar))
	var pos: Variant = s.altar_position(a, altar)
	assert_ne(pos, null)
	assert_true(s.respawn(a, altar.id))
	assert_eq(a.body.position, pos)


func test_bad_origin_without_origin_rules_is_rejected() -> void:
	var c := a.cultivation
	c.params = c.params.duplicate(true)
	c.params.erase("origin")
	var before := c.to_dict()
	for invalid: Variant in ["plain", ["plain", 3], null]:
		var bad := before.duplicate(true)
		bad.origin_v1 = invalid
		assert_ne(c.apply_dict(bad), "")
		assert_eq(c.to_dict(), before)
