extends TestCase
## 背包界面（第三批 F 组）：拖放、右键快捷操作、Esc 逐层返回、点击固定详情，全部走 InventoryOps。

const GROUND := 64
var s: WorldSession
var a: Actor
var panel: InventoryPanel


func before_each() -> void:
	s = WorldSession.new(SimFixture.data(), SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)
	panel = InventoryPanel.new()
	panel.art = ArtManifest.load_default()
	panel._ready()
	panel.setup(s, a, SimFixture.data())


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(panel):
		panel.free()


func test_has_art_and_hit_test_only_inside_panels() -> void:
	assert_true(panel.has_art())
	panel.visible = true
	assert_true(panel.hit_test(panel.S(InventoryPanel.BAG_RECT.get_center())))
	assert_false(panel.hit_test(Vector2(960, 900)), "面板外的点击交给世界")
	panel.visible = false
	assert_false(panel.hit_test(panel.S(InventoryPanel.BAG_RECT.get_center())))


func test_drag_move_and_quick_equip() -> void:
	var carry := a.cultivation.inventory.carry
	carry.add("item.rock_brick", 3)
	carry.add("item.xingyun_robe", 1)
	panel.request_move("carry", 0, "carry", 9)
	assert_eq(carry.at(9).id, "item.rock_brick")
	var robe := 1
	panel.quick_action("carry", robe)
	assert_eq(a.cultivation.inventory.equip["apparel"].count("item.xingyun_robe"), 1, "右键装备")
	panel.quick_action("equip:apparel", 0)
	assert_eq(carry.count("item.xingyun_robe"), 1, "装备位右键卸下")


func test_chest_quick_move_and_back_layers() -> void:
	var cell := Vector2i(int(a.body.center().x) + 2, GROUND - 1)
	var e := s.containers.create(cell, "item.rock_chest")
	a.cultivation.inventory.carry.add("item.rock_brick", 5)
	panel.open_chest(InventoryOps.world_ref(cell))
	assert_true(panel.visible)
	panel.quick_action("carry", 0)
	assert_eq(e.container.count("item.rock_brick"), 5, "岩匣打开时右键放进岩匣")
	panel._pinned = {"ref": "carry", "i": 0}
	assert_true(panel.back())
	assert_true(panel._pinned.is_empty(), "第一层：取消固定详情")
	assert_true(panel.back())
	assert_eq(panel.chest_ref, "", "第二层：关岩匣")
	assert_true(panel.back())
	assert_false(panel.visible, "第三层：关背包")
	assert_false(panel.back())


func test_failed_move_reports_and_keeps_inventory() -> void:
	var inv := a.cultivation.inventory
	inv.carry.add("item.storage_bag", 2)
	InventoryOps.equip(s, a, "carry", 0)
	var before := inv.to_dict()
	var j := -1
	for k in inv.carry.size():
		if inv.carry.at(k) != null and inv.carry.at(k).id == "item.storage_bag":
			j = k
	panel.request_move("carry", j, "bag", 0)
	assert_eq(inv.to_dict(), before, "储物袋放不进储物袋，库存不变")
	assert_ne(panel.status_text, "", "失败原因显示在面板上")


func test_gear_bonus_follows_every_way_of_wearing() -> void:
	var c := a.cultivation
	var carry := c.inventory.carry
	var base := c.max_guard()
	carry.add("item.xingyun_robe", 1)
	panel.quick_action("carry", 0)
	assert_eq(c.max_guard(), base + 16.0, "右键穿上：护体上限立刻加")
	c.vitals.reset()
	panel.quick_action("equip:apparel", 0)
	assert_eq(c.max_guard(), base, "右键卸下：上限恢复")
	assert_eq(c.guard, base, "当前护体截到新上限")
	panel.request_move("carry", 0, "equip:apparel", 2)
	assert_eq(c.max_guard(), base + 16.0, "拖到装备位同样生效")
	panel.request_move("equip:apparel", 2, "carry", 5)
	assert_eq(c.max_guard(), base, "拖回随身包同样生效")


func test_right_click_takes_pill() -> void:
	var c := a.cultivation
	c.inventory.carry.add("item.guiyuan_pill", 2)
	assert_eq(panel._quick_hint("carry", "item.guiyuan_pill"), "服用")
	c.lingji = c.capacity()
	panel.quick_action("carry", 0)
	assert_eq(c.inventory.count("item.guiyuan_pill"), 2, "满池不耗")
	assert_ne(panel.status_text, "")
	c.lingji -= 50.0
	panel.quick_action("carry", 0)
	assert_eq(c.lingji, c.capacity() - 10.0)
	assert_eq(c.inventory.count("item.guiyuan_pill"), 1)


## 右键对装备和丹药是穿戴、服用，要收进储物袋就拖到页签上。
func test_drop_on_tab_stores_into_that_page() -> void:
	var inv := a.cultivation.inventory
	inv.carry.add("item.storage_bag", 1)
	panel.quick_action("carry", 0)
	inv.carry.add("item.xingyun_robe", 1)
	_drag("carry", 0, "tab_bag")
	assert_eq(inv.bags()[0].count("item.xingyun_robe"), 1)
	assert_true(inv.carry.is_empty())
	_drag("bag", 0, "tab_carry")
	assert_eq(inv.carry.count("item.xingyun_robe"), 1)
	assert_true(inv.bags()[0].is_empty())


func _drag(ref: String, i: int, button: String) -> void:
	panel._press = {"ref": ref, "i": i, "at": Vector2.ZERO}
	panel._dragging = true
	panel._mouse = panel.SR(panel._buttons()[button]).get_center()
	panel._release_left()


func test_no_inventory_change_while_fallen() -> void:
	a.cultivation.inventory.carry.add("item.xingyun_robe", 1)
	s.fallen = a
	assert_eq(InventoryOps.equip(s, a, "carry", 0), InventoryOps.ERR_FALLEN)
	assert_eq(a.cultivation.inventory.carry.count("item.xingyun_robe"), 1)
