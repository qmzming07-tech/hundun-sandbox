extends TestCase
## 物品、容器与修为基点进存档（A2，ADR 0012）：人随角色、箱留世界（T05），提交中断前后物品账（T12），
## 旧档迁移与迁移失败（T13），世界容器的登记与校验。

const ROOT := "user://test_item_saves"
const STONE := "item.lingshi.low"
const SAND := "item.weathered_sand"
const CHEST := "item.rock_chest"
const BAG := "item.storage_bag"

var store: SaveStore
var cat: ItemCatalog


func before_each() -> void:
	store = SaveStore.new(ROOT)
	store.remove_all()
	store = SaveStore.new(ROOT)
	cat = ItemCatalog.from_data(SimFixture.data())


func after_each() -> void:
	store.remove_all()


func _cult(stones: int, bag_sand: int = 0) -> Cultivation:
	var c := SimFixture.cultivation()
	c.add_item(STONE, stones)
	if bag_sand > 0:
		c.inventory.add(BAG, 1)
		var i := c.inventory.carry.slots.find_custom(func(s: Variant) -> bool: return s != null and s.id == BAG)
		assert_eq(c.inventory.equip_from(c.inventory.carry, i), "")
		c.inventory.bags()[0].add(SAND, bag_sand)
	return c


func _char_entry(id: String, name: String, c: Cultivation) -> Dictionary:
	return {"doc": CharacterSave.serialize(id, name, c, BehaviorLog.new()), "name": name}


func _world_entry(id: String, seed: int, chest_stones: int = -1) -> Dictionary:
	var g := SimFixture.terrain_grid(seed)
	var wc := WorldContainers.new(cat, g.shape)
	if chest_stones >= 0:
		var e := wc.create(Vector2i(10, 80), CHEST)
		e.container.add(STONE, chest_stones)
	return {"doc": WorldSave.serialize(g, "", {"id": id, "name": id}, wc), "name": id}


func _load_char(id: String) -> Cultivation:
	var c := SimFixture.cultivation()
	var r := CharacterSave.apply(store.read("characters", id), c, BehaviorLog.new())
	assert_eq(r.error, "")
	return c


func _load_world(id: String) -> WorldSave.LoadResult:
	var r := WorldSave.deserialize(store.read("worlds", id), SimFixture.registry(), SimFixture.make_terrain, cat)
	assert_eq(r.error, "")
	return r


## T05：两角色（同名）两世界交叉切换，含非空储物：人随角色，箱留世界。
func test_items_follow_character_chests_stay_in_world() -> void:
	assert_eq(store.commit({"characters": {"c_a": _char_entry("c_a", "甲", _cult(7, 12)), "c_b": _char_entry("c_b", "甲", _cult(3))},
		"worlds": {"w_1": _world_entry("w_1", 1, 30), "w_2": _world_entry("w_2", 2)}}), "")
	# 甲（c_a）从世界一取 5 块灵石后去世界二；同名的另一位甲（c_b）留在世界一
	var w1 := _load_world("w_1")
	var a := _load_char("c_a")
	var box := w1.containers.at(Vector2i(10, 80))
	assert_true(box.container.remove(STONE, 5))
	assert_eq(a.inventory.add(STONE, 5), 0)
	assert_eq(store.commit({"characters": {"c_a": _char_entry("c_a", "甲", a)},
		"worlds": {"w_1": {"doc": WorldSave.serialize(w1.grid, "", {"id": "w_1", "name": "w_1"}, w1.containers), "name": "w_1"}}}), "")
	store = SaveStore.new(ROOT)
	a = _load_char("c_a")
	var b := _load_char("c_b")
	assert_eq(a.item_count(STONE), 12, "随身灵石跟着角色")
	assert_eq(a.inventory.count(SAND, true), 12, "储物袋及其内容跟着角色")
	assert_eq(b.item_count(STONE), 3, "同名角色各存各的，互不覆盖")
	assert_eq(_load_world("w_1").containers.at(Vector2i(10, 80)).container.count(STONE), 25, "箱子留在世界一")
	assert_eq(_load_world("w_2").containers.size(), 0, "世界二没有箱子")


func test_world_containers_register_wrap_and_validate() -> void:
	var shape := SimFixture.small_shape()
	var wc := WorldContainers.new(cat, shape)
	var e := wc.create(Vector2i(-1, 50), CHEST)
	assert_true(e != null)
	assert_eq(e.cell, Vector2i(shape.width_cells - 1, 50), "横向按环绕规整")
	assert_true(wc.at(Vector2i(shape.width_cells - 1, 50)) == e, "接缝两侧是同一个")
	assert_true(wc.create(Vector2i(shape.width_cells - 1, 50), CHEST) == null, "同格不能放两个")
	assert_true(wc.create(Vector2i(3, 50), STONE) == null, "不是容器的物品不能成为世界容器")
	assert_eq(e.container.size(), 20)
	assert_true(e.container.holds_containers)
	e.container.add(STONE, 4)
	assert_false(wc.remove(Vector2i(-1, 50)), "有东西的箱子不能直接拆（去向在 B2 定）")
	var arr: Variant = JSON.parse_string(JSON.stringify(wc.to_array()))
	var wc2 := WorldContainers.new(cat, shape)
	assert_eq(wc2.apply_array(arr), "")
	assert_eq(wc2.to_array(), wc.to_array())
	assert_eq(wc2.create(Vector2i(4, 50), CHEST).id, "wc_2", "读档后新 ID 不与旧的重复")
	for bad: Variant in [
		[{"id": "wc_1", "cell": [1, 1], "kind": STONE, "items": {}}],
		[{"id": "wc_1", "cell": [1, 1], "kind": CHEST, "size": [1, 1], "items": {}}, {"id": "wc_1", "cell": [2, 1], "kind": CHEST, "size": [1, 1], "items": {}}],
		[{"id": "wc_1", "cell": [1, 99999], "kind": CHEST, "size": [1, 1], "items": {}}],
		[{"id": "wc_1", "cell": [1, 1], "kind": CHEST, "size": [1, 1], "items": {"stacks": [{"slot": 0, "id": "item.gone", "count": 1}]}}],
		"坏数据",
	]:
		assert_ne(wc2.apply_array(bad), "", "应拒绝：%s" % JSON.stringify(bad))
	assert_eq(wc2.size(), 2, "拒绝时不改")


## 旧角色档 v4：小数转化率截断成基点，物品移进随身包。
func test_character_v4_migrates_to_v5() -> void:
	var v4 := {"kind": "character", "version": 4, "id": "c_1", "name": "甲", "difficulty": "default",
		"start_rewards_granted": true,
		"cultivation": {"realm": "realm.tuifan", "conversion": 0.89995, "lingji": 10, "vitality": 70, "guard": 80,
			"guard_slow_left": 0, "body_slow_left": 0, "rebuild_left": -1, "items": {STONE: 150}},
		"behavior": {}}
	var keep: Dictionary = v4.duplicate(true)
	var c := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(v4, c, BehaviorLog.new()).error, "")
	assert_eq(v4, keep, "迁移不改原文档")
	assert_eq(c.conversion_bp, 8999, "截断，不进位")
	assert_eq(c.rank.sub_rank, 1, "89.99% 仍是初期，不会四舍五入成突破")
	assert_eq(c.item_count(STONE), 150)
	assert_eq(c.inventory.carry.at(0).count, 99)
	var doc := CharacterSave.serialize("c_1", "甲", c, BehaviorLog.new())
	assert_eq(doc["version"], CharacterSave.FORMAT_VERSION, "重存为当前版本")
	assert_false((doc["cultivation"] as Dictionary).has("conversion"))
	assert_false((doc["cultivation"] as Dictionary).has("items"))
	assert_true((doc["inventory"] as Dictionary).has("carry"))
	# v1 档（没有修行）迁到 v5：开局状态、空包
	var c1 := _cult(3)
	assert_eq(CharacterSave.apply({"kind": "character", "version": 1, "position": [1, 2]}, c1, BehaviorLog.new()).error, "")
	assert_eq(c1.item_count(STONE), 0)
	assert_eq(c1.conversion_bp, 5000)


func test_world_v2_migrates_to_v3_with_no_containers() -> void:
	var g := SimFixture.terrain_grid(3)
	var doc := WorldSave.serialize(g, "", {"id": "w_1"})
	doc["version"] = 2
	doc.erase("containers")
	var r := WorldSave.deserialize(doc, SimFixture.registry(), SimFixture.make_terrain, cat)
	assert_eq(r.error, "")
	assert_eq(r.containers.size(), 0)


## T13：旧档迁移失败（物品放不下、物品不存在、修为格式坏）：报告具体原因，原档仍可读，不生成空白成功档。
func test_failed_migration_reports_and_keeps_original() -> void:
	var cases := [
		[{STONE: 99 * 41}, 0.6, "放不下"],
		[{"item.gone": 1}, 0.6, "item.gone"],
		[{}, null, "旧格式"],
	]
	for k in cases.size():
		var cs: Array = cases[k]
		var id := "c_%d" % k
		var v4 := {"kind": "character", "version": 4, "id": id, "name": "甲", "difficulty": "default",
			"start_rewards_granted": true,
			"cultivation": {"realm": "realm.tuifan", "conversion": cs[1], "lingji": 10, "vitality": 70, "items": cs[0]},
			"behavior": {}}
		assert_eq(store.commit({"characters": {id: {"doc": v4, "name": "甲"}}}), "")
		var raw: Variant = store.read("characters", id)
		var c := _cult(2)
		var r := CharacterSave.apply(raw, c, BehaviorLog.new())
		assert_true(r.error.contains(str(cs[2])), "第 %d 例报告具体失败：%s" % [k, r.error])
		store = SaveStore.new(ROOT)
		assert_eq(JSON.stringify(store.read("characters", id)), JSON.stringify(raw), "原件仍可读、未被改写")
		assert_eq(store.list("characters").size(), k + 1, "没有生成别的档")


## T12：逐个写盘点注入中断：角色随身物品与世界箱内物品要么全是旧的，要么全是新的。
func test_interrupted_commit_keeps_item_ledger_consistent() -> void:
	assert_eq(store.commit({"characters": {"c_a": _char_entry("c_a", "甲", _cult(10))}, "worlds": {"w_1": _world_entry("w_1", 1, 30)}}), "")
	var points := 0
	for k in range(1, 40):
		var s := SaveStore.new(ROOT)
		var before := s.generation()
		s.fail_at = k
		# 新的一代：从箱里取 20 块到身上（总数守恒 40）
		var err := s.commit({"characters": {"c_a": _char_entry("c_a", "甲", _cult(30))}, "worlds": {"w_1": _world_entry("w_1", 1, 10)}})
		store = SaveStore.new(ROOT)
		var carried := _load_char("c_a").item_count(STONE)
		var boxed := _load_world("w_1").containers.at(Vector2i(10, 80)).container.count(STONE)
		assert_eq(carried + boxed, 40, "第 %d 点：物品总数守恒" % k)
		if err == "":
			assert_eq(carried, 30)
			break
		points += 1
		assert_eq(carried, 10 if store.generation() == before else 30, "第 %d 点：不混合新旧" % k)
		if store.generation() != before:
			break
	assert_true(points >= 4, "至少模拟了 %d 个中断点" % points)
