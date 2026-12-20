extends TestCase
## 审查 0021 回归：
## F1 岩匣被外层库存事务记下时拒绝拆除（只覆盖箱子、另一角色拆箱再回滚），登记、内容、库存、行为都不变；
## F2/F3 设施占地与世界容器、前景方块的冲突检查读写共用（跨接缝归息台的非锚点、埋进地面的设施），承托被移除仍可读；
## F4 设施条目 owner 必须写出、ID 必须是规范正整数序号。

const GROUND := 64
const LAMP := "item.spirit_lamp"
const ALTAR := "item.rest_altar"
const CHEST := "item.rock_chest"

var reg: TileRegistry
var cat: ItemCatalog
var s: WorldSession
var a: Actor
var b: Actor
var gen: Callable


func before_each() -> void:
	reg = SimFixture.registry()
	s = WorldSession.new(SimFixture.data(), reg, FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	b = Actor.new("actor.b", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.add_actor(b)
	s.put_at_spawn(a)
	s.put_at_spawn(b)
	cat = s.catalog
	gen = func(_seed: int, sh: WorldShape) -> ChunkGenerator:
		return FlatGenerator.new(sh, GROUND, reg.index_of("tile.dense_basalt"))


func _doc() -> Dictionary:
	return JSON.parse_string(JSON.stringify(WorldSave.serialize(s.grid, "", {}, s.containers, s.world_drops, s.zones, s.facilities)))


func _load(d: Dictionary) -> WorldSave.LoadResult:
	return WorldSave.deserialize(d, reg, gen, cat)


# ---- F1 ----

func test_dismantle_refused_when_chest_is_inside_outer_transaction() -> void:
	var at := Vector2i(30, GROUND - 1)
	a.cultivation.inventory.add(CHEST, 1)
	assert_eq(s.place_item(a, at, CHEST, "c_a"), "")
	var box := s.containers.at(at)
	box.container.add(LAMP, 1)
	var got := [""]
	InventoryTx.run([box.container], func() -> String:
		box.container.remove(LAMP, 1)
		got[0] = s.placer.dismantle(b, at)   # 另一角色拆箱，b 的库存不在事务里
		return "cancel")
	assert_eq(got[0], WorldSession.PLACE_IN_TX, "箱子在外层事务里：拒绝")
	assert_eq(s.containers.at(at), box, "登记还在")
	assert_eq(box.container.count(LAMP), 1, "外层退回后灯回到世界里的箱子")
	assert_eq(b.cultivation.inventory.count(CHEST), 0, "拆箱的人没拿到岩匣")
	assert_eq(b.behavior.count("build.dismantle." + CHEST), 0)
	# 箱子被某个叠的内容间接记下也算：这里只验证没有事务时照常拆
	box.container.remove(LAMP, 1)
	assert_eq(s.placer.dismantle(b, at), "")
	assert_eq(b.cultivation.inventory.count(CHEST), 1)


# ---- F2 / F3 ----

func test_world_error_catches_container_overlap_on_non_anchor_across_seam() -> void:
	var w := s.grid.shape.width_cells
	assert_true(s.facilities.add(Vector2i(w - 1, GROUND - 1), ALTAR, "c_a") != null)
	s.containers.create(Vector2i(0, GROUND - 1), CHEST)   # 压在归息台右半格（跨接缝）
	assert_eq(s.facilities.validate(), "", "单表检查看不出")
	assert_true(s.facilities.world_error(s.grid, s.containers) != "", "跨表检查报出")
	assert_false(_load(_doc()).ok, "读档同样拒绝")


func test_buried_facility_is_rejected_but_unsupported_one_loads() -> void:
	assert_true(s.facilities.add(Vector2i(30, GROUND - 1), LAMP, "c_a") != null)
	var good := _doc()
	var bad := good.duplicate(true)
	bad["facilities"][0]["cell"] = [30, GROUND]   # 埋进地面
	var r := _load(bad)
	assert_false(r.ok, "设施格里有方块：拒绝")
	assert_true(r.error.contains("方块"), r.error)
	# 跨接缝第二格埋进方块
	var w := s.grid.shape.width_cells
	s.grid.place_cell(0, GROUND - 1, reg.index_of("tile.ruin_brick"))
	var seam := _doc()
	seam["facilities"].append({"id": "wf_9", "kind": ALTAR, "cell": [w - 1, GROUND - 1], "owner": "c_a"})
	assert_false(_load(seam).ok, "归息台右半格（0 列）有砖：拒绝")
	# 承托被化掉：悬浮的灯照样可读（作者定）
	s.grid.set_cell(30, GROUND, Cell.pack(TileRegistry.AIR))
	var floating := _load(_doc())
	assert_true(floating.ok, floating.error)
	assert_eq(floating.facilities.size(), 1)


# ---- F4 ----

func test_owner_and_id_are_strict() -> void:
	assert_true(s.facilities.add(Vector2i(30, GROUND - 1), LAMP, "") != null)
	var good := _doc()
	assert_true(_load(good).ok, "显式空串放置者仍接受")
	for mutate: Callable in [
		func(e: Dictionary) -> void: e.erase("owner"),
		func(e: Dictionary) -> void: e["owner"] = null,
		func(e: Dictionary) -> void: e["id"] = "wf_-1",
		func(e: Dictionary) -> void: e["id"] = "wf_0",
		func(e: Dictionary) -> void: e["id"] = "wf_01",
		func(e: Dictionary) -> void: e["id"] = "wf_+3",
		func(e: Dictionary) -> void: e["id"] = "wf_2147483647",
		func(e: Dictionary) -> void: e["id"] = "wf_99999999999",
		func(e: Dictionary) -> void: e["id"] = "wf_",
		func(e: Dictionary) -> void: e["id"] = 1,
	]:
		var d := good.duplicate(true)
		mutate.call(d["facilities"][0])
		assert_false(_load(d).ok, "拒绝：%s" % JSON.stringify(d["facilities"][0]))
	var max_ok := good.duplicate(true)
	max_ok["facilities"][0]["id"] = "wf_2147483646"
	var r := _load(max_ok)
	assert_true(r.ok, "上限序号可读：%s" % r.error)
