extends TestCase
## 存档库：三类档的归属、跨世界、删除互不影响、断电模拟、旧档导入幂等（审查 0004 F6，ADR 0011）。

const ROOT := "user://test_store"

var store: SaveStore


func before_each() -> void:
	store = SaveStore.new(ROOT)
	store.remove_all()
	store = SaveStore.new(ROOT)


func after_each() -> void:
	store.remove_all()


func _char(id: String, lingji: float, items: Dictionary = {}) -> Dictionary:
	var c := SimFixture.cultivation()
	c.lingji = lingji
	for item_id: String in items:
		c.add_item(item_id, int(items[item_id]))
	return {"doc": CharacterSave.serialize(id, id, c, BehaviorLog.new()), "name": id}


func _world(id: String, seed: int, edit: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	var g := SimFixture.terrain_grid(seed)
	if edit.x >= 0:
		g.set_cell(edit.x, edit.y, Cell.pack(SimFixture.registry().index_of("tile.red_shale")))
	return {"doc": WorldSave.serialize(g, "", {"id": id, "name": id}), "name": id}


func _link(cid: String, wid: String, x: float) -> Dictionary:
	var b := Body.new()
	b.position = Vector2(x, 10)
	return LinkSave.serialize(cid, wid, b)


func _lingji(cid: String) -> float:
	var c := SimFixture.cultivation()
	CharacterSave.apply(store.read("characters", cid), c)
	return c.lingji


func test_two_characters_two_worlds() -> void:
	# 甲在世界一、乙在世界二；甲再去世界二：随身灵机跟着甲，世界二的地形改动属于世界二，两人的位置互不泄露
	assert_eq(store.commit({"characters": {"c_a": _char("c_a", 30.0)}, "worlds": {"w_1": _world("w_1", 1, Vector2i(3, 90))},
		"links": {SaveStore.link_key("c_a", "w_1"): _link("c_a", "w_1", 5.0)}}), "")
	assert_eq(store.commit({"characters": {"c_b": _char("c_b", 70.0)}, "worlds": {"w_2": _world("w_2", 2, Vector2i(4, 90))},
		"links": {SaveStore.link_key("c_b", "w_2"): _link("c_b", "w_2", 50.0)}}), "")
	assert_eq(store.commit({"characters": {"c_a": _char("c_a", 31.0)},
		"links": {SaveStore.link_key("c_a", "w_2"): _link("c_a", "w_2", 9.0)}}), "")
	var fresh := SaveStore.new(ROOT)
	assert_eq(fresh.list("characters").size(), 2)
	assert_eq(fresh.list("worlds").size(), 2)
	store = fresh
	assert_eq(_lingji("c_a"), 31.0, "角色的修为跟着角色走")
	assert_eq(_lingji("c_b"), 70.0)
	assert_true(store.read_link("c_b", "w_1") == null, "乙没去过世界一")
	var b := Body.new()
	LinkSave.apply(store.read_link("c_a", "w_1"), b, WorldShape.new())
	assert_eq(b.position.x, 5.0, "甲在世界一的位置还在")
	LinkSave.apply(store.read_link("c_a", "w_2"), b, WorldShape.new())
	assert_eq(b.position.x, 9.0)
	var r := WorldSave.deserialize(store.read("worlds", "w_2"), SimFixture.registry(), SimFixture.make_terrain)
	assert_eq(r.grid.get_fg(4, 90), SimFixture.registry().index_of("tile.red_shale"), "世界二的改动留在世界二")


func test_delete_one_side_keeps_the_other() -> void:
	store.commit({"characters": {"c_a": _char("c_a", 1.0)}, "worlds": {"w_1": _world("w_1", 1)},
		"links": {SaveStore.link_key("c_a", "w_1"): _link("c_a", "w_1", 1.0)}, "last": {"character": "c_a", "world": "w_1"}})
	assert_eq(store.commit({"delete_worlds": ["w_1"]}), "")
	assert_true(store.has("characters", "c_a"), "删世界不删角色")
	assert_true(store.read_link("c_a", "w_1") == null, "关联档随之删除")
	assert_true((store.manifest["last"] as Dictionary).is_empty(), "“继续”指向的世界没了")
	store.commit({"worlds": {"w_2": _world("w_2", 2)}})
	assert_eq(store.commit({"delete_characters": ["c_a"]}), "")
	assert_true(store.has("worlds", "w_2"), "删角色不删世界")


func test_interrupted_commit_at_every_write_point_keeps_a_complete_state() -> void:
	# 逐个写盘点模拟中断：重新打开后要么是旧的一代，要么是完整的新一代，绝不混合
	store.commit({"characters": {"c_a": _char("c_a", 10.0, {"item.lingshi.low": 1})}, "worlds": {"w_1": _world("w_1", 1)},
		"links": {SaveStore.link_key("c_a", "w_1"): _link("c_a", "w_1", 1.0)}})
	var points := 0
	for k in range(1, 40):
		var s := SaveStore.new(ROOT)
		var before := s.generation()
		s.fail_at = k
		var err := s.commit({"characters": {"c_a": _char("c_a", 99.0, {"item.lingshi.low": 5})},
			"worlds": {"w_1": _world("w_1", 1, Vector2i(7, 90))},
			"links": {SaveStore.link_key("c_a", "w_1"): _link("c_a", "w_1", 2.0)}})
		store = SaveStore.new(ROOT)
		var l := _lingji("c_a")
		var b := Body.new()
		LinkSave.apply(store.read_link("c_a", "w_1"), b, WorldShape.new())
		var r := WorldSave.deserialize(store.read("worlds", "w_1"), SimFixture.registry(), SimFixture.make_terrain)
		var edited := r.grid.get_fg(7, 90) == SimFixture.registry().index_of("tile.red_shale")
		if err == "":
			assert_eq(store.generation(), before + 1)
			assert_true(l == 99.0 and b.position.x == 2.0 and edited, "提交成功：全部是新的")
			break
		points += 1
		if store.generation() == before:
			assert_true(l == 10.0 and b.position.x == 1.0 and not edited, "第 %d 点中断：全部是旧的" % k)
		else:
			assert_true(l == 99.0 and b.position.x == 2.0 and edited, "第 %d 点中断（已发布）：全部是新的" % k)
		# 每次重试前回到“旧的一代”，下一轮在更晚的点中断
		if store.generation() != before:
			break
	assert_true(points >= 6, "至少模拟了 %d 个中断点" % points)


func test_corrupt_newest_manifest_falls_back() -> void:
	store.commit({"characters": {"c_a": _char("c_a", 1.0)}})
	store.commit({"characters": {"c_a": _char("c_a", 2.0)}})
	assert_eq(store.generation(), 2)
	var f := FileAccess.open(ROOT.path_join(SaveStore.SLOTS[0]), FileAccess.WRITE)   # 第 2 代在 a 槽
	f.store_string("坏了")
	f.close()
	store = SaveStore.new(ROOT)
	assert_eq(store.generation(), 1, "退回上一代")
	assert_false(store.warnings.is_empty())
	assert_eq(_lingji("c_a"), 1.0)


func test_legacy_slot_import_is_idempotent() -> void:
	var slot := SaveSlot.new("slot_legacy", "user://test_store_legacy")
	slot.remove()
	var g := SimFixture.terrain_grid(77)
	g.set_cell(2, 90, Cell.pack(SimFixture.registry().index_of("tile.red_shale")))
	var v2 := {"kind": "character", "version": 2, "position": [12, 34], "velocity": [0, 0], "flying": false,
		"cultivation": {"conversion": 0.6, "lingji": 42, "vitality": 100, "items": {}}}
	var wdoc := WorldSave.serialize(g)
	wdoc["version"] = 1
	assert_eq(slot.write(wdoc, v2), "")
	# 第一次在提交清单之前中断
	var s := SaveStore.new(ROOT)
	s.fail_at = 2
	var res := LegacyImport.run(s, slot, SimFixture.registry(), SimFixture.make_terrain, SimFixture.cultivation())
	assert_ne(str(res["error"]), "")
	store = SaveStore.new(ROOT)
	assert_eq(store.list("characters").size(), 0, "中断：存档库保持原样")
	assert_true(slot.exists(), "旧文件不动")
	res = LegacyImport.run(store, slot, SimFixture.registry(), SimFixture.make_terrain, SimFixture.cultivation())
	assert_eq(str(res["error"]), "")
	var cid := str(res["character"])
	res = LegacyImport.run(store, slot, SimFixture.registry(), SimFixture.make_terrain, SimFixture.cultivation())
	assert_true(bool(res["skipped"]), "导入过就不再导入")
	assert_eq(store.list("characters").size(), 1)
	assert_eq(_lingji(cid), 42.0)
	var b := Body.new()
	LinkSave.apply(store.read_link(cid, str(store.manifest["last"]["world"])), b, WorldShape.new())
	assert_eq(b.position, Vector2(12, 34))
	assert_true(FileAccess.file_exists(ROOT.path_join("legacy/slot_legacy/character.json")), "备份")
	slot.remove()
