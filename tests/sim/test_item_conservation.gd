extends TestCase
## 审查 0010 F1–F3 的回归：世界容器的创建/读档/提交用同一套坐标规则（F1）；满包时化尘与击杀不吞物品，
## 放不下的进待领取、重载后只能领一次（F2）；当前版本档缺必需结构时拒绝，不当成空包（F3）。

const ROOT := "user://test_item_conservation"
const STONE := "item.lingshi.low"
const SAND := "item.weathered_sand"
const CHEST := "item.rock_chest"
const GROUND := 64

var cat: ItemCatalog
var store: SaveStore


func before_each() -> void:
	cat = ItemCatalog.from_data(SimFixture.data())
	store = SaveStore.new(ROOT)
	store.remove_all()
	store = SaveStore.new(ROOT)


func after_each() -> void:
	store.remove_all()


## 随身包装满下品灵石（40 × 99 = 3960），room 为留下的空间。
func _full_cult(room: int = 0) -> Cultivation:
	var c := SimFixture.cultivation()
	assert_eq(c.add_item(STONE, 3960 - room), 0)
	return c


func _world_doc(g: WorldGrid, wc: WorldContainers) -> Dictionary:
	return WorldSave.serialize(g, "", {"id": "w_1", "name": "w_1"}, wc)


# ---- F1 世界容器坐标 ----

func test_create_uses_same_cell_rule_as_load() -> void:
	var shape := SimFixture.small_shape()
	var wc := WorldContainers.new(cat, shape)
	assert_true(wc.create(Vector2i(5, -1), CHEST) == null, "y = -1 越界")
	assert_true(wc.create(Vector2i(5, shape.height_cells), CHEST) == null, "y = height 越界")
	assert_eq(wc.size(), 0)
	var top := wc.create(Vector2i(5, 0), CHEST)
	assert_true(top != null, "y = 0 合法")
	assert_eq(top.id, "wc_1", "非法创建不消耗 ID")
	assert_true(wc.create(Vector2i(6, shape.height_cells - 1), CHEST) != null, "y = height-1 合法")
	assert_true(wc.create(Vector2i(5 + shape.width_cells, 0), CHEST) == null, "接缝另一侧是同一格，不能重复")
	assert_eq(wc.validate(), "")
	var wc2 := WorldContainers.new(cat, shape)
	assert_eq(wc2.apply_array(JSON.parse_string(JSON.stringify(wc.to_array()))), "", "合法创建的都能读回")
	assert_eq(wc2.to_array(), wc.to_array())


func test_load_rejects_fractional_and_out_of_range_cells() -> void:
	var shape := SimFixture.small_shape()
	var wc := WorldContainers.new(cat, shape)
	var ok := [{"id": "wc_1", "cell": [1.0, 2.0], "kind": CHEST, "size": [1, 1], "items": {"slots": 20, "stacks": []}}]
	assert_eq(wc.apply_array(ok), "", "JSON 的整数值浮点（1.0）可以")
	for cell: Variant in [[1.9, 2.8], [1, -1], [1, shape.height_cells], [INF, 2], [1, NAN], ["1", 2], [1e12, 2], [1]]:
		var bad := [{"id": "wc_1", "cell": cell, "kind": CHEST, "size": [1, 1], "items": {"slots": 20, "stacks": []}}]
		assert_ne(wc.apply_array(bad), "", "应拒绝位置 %s" % str(cell))
	var seam := [
		{"id": "wc_1", "cell": [3, 2], "kind": CHEST, "size": [1, 1], "items": {"slots": 20, "stacks": []}},
		{"id": "wc_2", "cell": [3 + shape.width_cells, 2], "kind": CHEST, "size": [1, 1], "items": {"slots": 20, "stacks": []}},
	]
	assert_ne(wc.apply_array(seam), "", "横向规整后重叠")
	assert_eq(wc.size(), 1, "拒绝时不改")


func test_invalid_state_cannot_become_latest_commit() -> void:
	var g := SimFixture.terrain_grid(3)
	var wc := WorldContainers.new(cat, g.shape)
	var e := wc.create(Vector2i(10, 10), CHEST)
	e.container.add(STONE, 7)
	assert_eq(store.commit({"worlds": {"w_1": {"doc": _world_doc(g, wc), "name": "w_1"}}}), "")
	# 有人绕过 create 把位置改坏：存档前的校验拦下，最新有效提交仍是上一次
	e.cell = Vector2i(10, -1)
	assert_ne(wc.validate(), "", "与读档同一套检查")
	e.cell = Vector2i(10, 10)
	# 真实存档库提交后重开：能读回，物品还在
	store = SaveStore.new(ROOT)
	var r := WorldSave.deserialize(store.read("worlds", "w_1"), SimFixture.registry(), SimFixture.make_terrain, cat)
	assert_eq(r.error, "")
	assert_eq(r.containers.at(Vector2i(10, 10)).container.count(STONE), 7)


# ---- F2 物品守恒 ----

func _vein_queue(c: Cultivation) -> DissolveQueue:
	var grid := SimFixture.flat_grid(GROUND)
	var q := DissolveQueue.new(grid, FrameBudgetScheduler.new(100000), c.rank)
	q.cultivation = c
	var vein := grid.registry.index_of("tile.lingshi_vein.low")
	q.drops = {vein: STONE}
	return q


func test_full_bag_keeps_vein_and_does_not_charge() -> void:
	var c := _full_cult()
	c.lingji = 100.0
	var q := _vein_queue(c)
	var vein := q.grid.registry.index_of("tile.lingshi_vein.low")
	var cell := Vector2i(40, GROUND + 3)
	q.grid.set_cell(cell.x, cell.y, Cell.pack(vein, 0))
	var collected := [0]
	q.item_collected.connect(func(_x: int, _y: int, _id: String) -> void: collected[0] += 1)
	q.strike(cell, PowerTier.of(PowerTier.Tier.RESTRAINED))
	q.flush()
	assert_eq(q.grid.get_fg(cell.x, cell.y), vein, "放不下产物：原块保留")
	assert_eq(c.lingji, 100.0, "不扣这一格的费用")
	assert_eq(collected[0], 0, "没有入包就不报告收取")
	assert_eq(q.bag_full, 1)
	assert_eq(c.inventory.tally().get(STONE, 0), 3960)
	assert_eq(c.actions.open_count(), 0, "这次出手的账已结清")


func test_one_slot_of_room_with_many_veins_same_frame() -> void:
	var c := _full_cult(1)
	c.lingji = 100.0
	var q := _vein_queue(c)
	var vein := q.grid.registry.index_of("tile.lingshi_vein.low")
	for x in range(38, 43):
		q.grid.set_cell(x, GROUND + 3, Cell.pack(vein, 0))
	var full := PowerTier.of(PowerTier.Tier.FULL)
	q.strike(Vector2i(40, GROUND + 3), full)
	q.flush()
	var left := 0
	for x in range(38, 43):
		if q.grid.get_fg(x, GROUND + 3) == vein:
			left += 1
	assert_eq(left, 4, "五格灵石脉争一格空间：只化掉一格")
	assert_eq(c.inventory.tally().get(STONE, 0), 3960, "灵石总数 = 原有 + 实际入包")
	assert_eq(q.bag_full, 4)


func test_kill_drops_overflow_go_to_pending_and_claim_once() -> void:
	var grid := SimFixture.flat_grid(GROUND)
	for cy in grid.shape.height_chunks:
		for cx in grid.shape.width_chunks:
			grid.ensure_chunk(cx, cy)
	var c := _full_cult(1)
	c.lingji = 100.0
	var field := CreatureField.new(grid, SimFixture.data().table("creatures"), 99)
	var b := field.spawn_at("creature.spirit_beast", Vector2(120, GROUND))
	b.hp = 1
	var full := PowerTier.of(PowerTier.Tier.FULL)
	var hits := field.strike(Vector2(120, GROUND - 1), full.dissolve_radius, full, c.rank, c)
	var h: CreatureField.Hit = hits[0]
	assert_true(h.killed)
	assert_eq(int(h.drops.get(STONE, 0)), 1, "提示只报实际入包的 1 枚")
	var extra := int(h.stashed.get(STONE, 0))
	assert_true(extra >= 1 and extra <= 2, "其余进待领取")
	assert_eq(c.inventory.pending.get(STONE, 0), extra)
	assert_eq(c.inventory.tally().get(STONE, 0), 3960 + extra, "守恒：掉落全部有去处")
	# 存档重载：待领取还在；腾出空位后只能领一次
	var doc: Variant = JSON.parse_string(JSON.stringify(CharacterSave.serialize("c_1", "甲", c, BehaviorLog.new())))
	var c2 := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(doc, c2, BehaviorLog.new()).error, "")
	assert_eq(c2.inventory.pending.get(STONE, 0), extra)
	assert_true(c2.inventory.remove(STONE, 99))
	assert_eq(c2.inventory.claim_pending(), {STONE: extra})
	assert_eq(c2.inventory.claim_pending(), {}, "只能领一次")
	assert_true(c2.inventory.pending.is_empty())
	assert_eq(c2.inventory.tally().get(STONE, 0), 3960 + extra - 99)


func test_session_claims_pending_when_room_frees() -> void:
	var inv := Inventory.from_layout(cat)
	assert_eq(inv.add(STONE, 3960), 0)
	inv.stash(STONE, 150)
	assert_eq(inv.claim_pending(), {}, "满包领不到")
	assert_true(inv.remove(STONE, 100))
	assert_eq(inv.claim_pending(), {STONE: 100}, "按空位领一部分")
	assert_eq(inv.pending, {STONE: 50})
	assert_eq(inv.tally().get(STONE, 0), 3960 + 50)


# ---- F3 当前版本档的必需结构 ----

func _good_char_doc() -> Dictionary:
	var c := SimFixture.cultivation()
	c.add_item(STONE, 3960)
	return JSON.parse_string(JSON.stringify(CharacterSave.serialize("c_1", "甲", c, BehaviorLog.new())))


func test_v5_missing_inventory_is_rejected_and_target_untouched() -> void:
	var live := SimFixture.cultivation()
	live.add_item(SAND, 9)
	live.lingji = 3.0
	var keep_inv := live.inventory.to_dict()
	var keep_cult := live.to_dict()
	var bads: Array = []
	var d := _good_char_doc()
	d.erase("inventory")
	bads.append(d)
	d = _good_char_doc()
	(d["inventory"] as Dictionary).erase("carry")
	bads.append(d)
	d = _good_char_doc()
	(d["inventory"]["carry"] as Dictionary).erase("stacks")
	bads.append(d)
	d = _good_char_doc()
	d["inventory"]["legacy_counts"] = {STONE: 1}
	bads.append(d)   # 新旧混用
	d = _good_char_doc()
	d["inventory"] = {"legacy_counts": {STONE: 5}}
	bads.append(d)   # 当前版本不接受旧格式
	d = _good_char_doc()
	d.erase("cultivation")
	bads.append(d)
	d = _good_char_doc()
	d["version"] = 5.5
	bads.append(d)
	d = _good_char_doc()
	d["cultivation"]["guard_slow_left"] = "坏"
	bads.append(d)   # 修行状态读到一半失败：已写的部分要还原
	for b: Variant in bads:
		var r := CharacterSave.apply(b, live, BehaviorLog.new())
		assert_ne(r.error, "", "应拒绝：%s" % JSON.stringify(b).left(160))
		assert_eq(live.inventory.to_dict(), keep_inv, "失败不覆盖现用储物")
		assert_eq(live.to_dict(), keep_cult, "失败不覆盖现用修行状态")
	# 合法的空包：明确的空表可以
	var empty: Variant = JSON.parse_string(JSON.stringify(CharacterSave.serialize("c_2", "乙", SimFixture.cultivation(), BehaviorLog.new())))
	assert_eq(CharacterSave.apply(empty, live, BehaviorLog.new()).error, "")
	assert_true(live.inventory.carry.is_empty())


func test_older_versions_still_migrate() -> void:
	for v in [1, 2, 3, 4]:
		var doc := {"kind": "character", "version": v, "position": [1, 2]}
		if v >= 2:
			doc["cultivation"] = {"conversion": 0.6, "lingji": 1.0, "items": {STONE: 12}} if v >= 2 else {}
		if v >= 3:
			doc["id"] = "c_1"
		var c := SimFixture.cultivation()
		var r := CharacterSave.apply(doc, c, BehaviorLog.new())
		assert_eq(r.error, "", "v%d 迁移" % v)
		if v >= 2:
			assert_eq(c.item_count(STONE), 12, "v%d 的旧物品计数进随身包" % v)


func test_world_v3_missing_containers_is_rejected() -> void:
	var g := SimFixture.terrain_grid(4)
	var doc: Dictionary = JSON.parse_string(JSON.stringify(_world_doc(g, WorldContainers.new(cat, g.shape))))
	assert_eq(WorldSave.deserialize(doc, SimFixture.registry(), SimFixture.make_terrain, cat).error, "", "明确的空表可以")
	doc.erase("containers")
	assert_ne(WorldSave.deserialize(doc, SimFixture.registry(), SimFixture.make_terrain, cat).error, "")
	doc["containers"] = {}
	assert_ne(WorldSave.deserialize(doc, SimFixture.registry(), SimFixture.make_terrain, cat).error, "")
	doc["version"] = 2
	doc.erase("containers")
	var r := WorldSave.deserialize(doc, SimFixture.registry(), SimFixture.make_terrain, cat)
	assert_eq(r.error, "", "v2 迁移补空表")
	assert_eq(r.containers.size(), 0)
