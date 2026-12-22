extends TestCase
## B2c1 设施（ADR 0016）：引灵灯、归息台、岩匣的放置与拆除。库存与登记一次提交、失败整笔退回；占地前景为空、
## 不与容器或别的设施重叠、下方要有实心方块；设施格不能落块、不能被移动、不进蓝图、托举放下的地形会被挡住；
## 岩匣只拆空的、包满不拆；跨接缝占地；物品总数（随身 + 设施 + 容器）守恒；世界档 v6 往返与严格校验。

const GROUND := 64
const LAMP := "item.spirit_lamp"
const ALTAR := "item.rest_altar"
const CHEST := "item.rock_chest"
const BRICK := "item.rock_brick"

var reg: TileRegistry
var cat: ItemCatalog
var s: WorldSession
var a: Actor
var pl: FacilityPlacer
var brick_tile: int


func before_each() -> void:
	reg = SimFixture.registry()
	s = WorldSession.new(SimFixture.data(), reg, FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)
	cat = s.catalog
	pl = s.placer
	brick_tile = reg.index_of("tile.ruin_brick")


func _inv() -> Inventory:
	return a.cultivation.inventory


## 地面上一格（下方是实心地面）
func _floor(dx: int) -> Vector2i:
	return Vector2i(30 + dx, GROUND - 1)


## 随身 + 设施 + 世界容器（含箱内物）的物品总账
func _ledger() -> Dictionary:
	var t := _inv().tally()
	for k: String in s.facilities.tally():
		t[k] = int(t.get(k, 0)) + int(s.facilities.tally()[k])
	for e in s.containers.entries():
		t[e.kind] = int(t.get(e.kind, 0)) + 1
	for k: String in s.containers.tally():
		t[k] = int(t.get(k, 0)) + int(s.containers.tally()[k])
	return t


func test_place_lamp_charges_one_and_registers() -> void:
	_inv().add(LAMP, 2)
	var before := _ledger()
	assert_eq(s.place_item(a, _floor(0), LAMP, "c_1"), "")
	assert_eq(_inv().count(LAMP), 1, "扣一件")
	var e := s.facilities.at(_floor(0))
	assert_true(e != null and e.kind == LAMP and e.owner == "c_1")
	assert_eq(e.light_radius(cat), 7.0, "照亮半径来自物品表")
	assert_eq(s.grid.get_fg(_floor(0).x, _floor(0).y), TileRegistry.AIR, "设施不是方块")
	assert_eq(a.behavior.count("build.facility." + LAMP), 1)
	assert_eq(_ledger(), before, "物品守恒")


func test_place_rules() -> void:
	_inv().add(LAMP, 5)
	_inv().add(ALTAR, 2)
	var sky := _floor(0) + Vector2i(0, -5)
	assert_eq(pl.check_place(a, sky, LAMP), FacilityPlacer.NO_FLOOR, "悬空")
	s.grid.place_cell(_floor(1).x, _floor(1).y, brick_tile)
	assert_eq(pl.check_place(a, _floor(1), LAMP), WorldSession.PLACE_OCCUPIED, "格里有方块")
	# 岩匣 2×1（作者 2026-12-20）：锚点 3，占 3、4 两格
	s.containers.create(_floor(3), CHEST)
	assert_eq(pl.check_place(a, _floor(3), LAMP), Builder.CONTAINER)
	assert_eq(pl.check_place(a, _floor(4), LAMP), Builder.CONTAINER, "岩匣右半格也占用")
	assert_eq(s.place_item(a, _floor(6), LAMP), "")
	assert_eq(pl.check_place(a, _floor(6), LAMP), FacilityPlacer.FACILITY)
	assert_eq(pl.check_place(a, _floor(5), ALTAR), FacilityPlacer.FACILITY, "2×1 的右半格压到灯")
	assert_eq(pl.check_place(a, _floor(2), ALTAR), Builder.CONTAINER, "右半格压到岩匣")
	assert_eq(pl.check_place(a, _floor(0), ALTAR), WorldSession.PLACE_OCCUPIED, "右半格压到砖")
	# 2×1 只要有一格下方悬空就不能放
	s.grid.set_cell(_floor(11).x, GROUND, Cell.pack(TileRegistry.AIR))
	assert_eq(pl.check_place(a, _floor(10), ALTAR), FacilityPlacer.NO_FLOOR)
	assert_eq(pl.check_place(a, _floor(8), "item.weathered_sand"), FacilityPlacer.NOT_WORLD)
	assert_eq(pl.check_place(a, _floor(20), "item.storage_bag"), FacilityPlacer.NOT_WORLD)
	_inv().reset()
	assert_eq(pl.check_place(a, _floor(8), LAMP), WorldSession.PLACE_NO_ITEM)
	# 设施不挡人：可以放在人站的地方
	_inv().add(LAMP, 1)
	var feet := Vector2i(a.body.center().floor())
	feet.y = GROUND - 1
	assert_eq(s.place_item(a, feet, LAMP), "", "人站着的地方也能放灯")


func test_failed_registration_rolls_back_inventory() -> void:
	_inv().add(LAMP, 1)
	pl.fail_register = true
	assert_eq(s.place_item(a, _floor(0), LAMP), FacilityPlacer.REGISTER_FAILED)
	assert_eq(_inv().count(LAMP), 1, "整笔退回")
	assert_eq(s.facilities.size(), 0)
	assert_eq(a.behavior.count("build.facility." + LAMP), 0, "失败不记行为")
	pl.fail_register = false
	assert_eq(s.place_item(a, _floor(0), LAMP), "")
	pl.fail_register = true
	assert_eq(pl.dismantle(a, _floor(0)), FacilityPlacer.REGISTER_FAILED)
	assert_eq(_inv().count(LAMP), 0, "拆除失败：物品不进包")
	assert_eq(s.facilities.size(), 1, "设施还在")


func test_outer_transaction_is_refused() -> void:
	_inv().add(LAMP, 2)
	assert_eq(s.place_item(a, _floor(0), LAMP), "")
	var got := [""]
	InventoryTx.run([_inv()], func() -> String:
		got[0] = s.place_item(a, _floor(2), LAMP)
		return "cancel")
	assert_eq(got[0], WorldSession.PLACE_IN_TX)
	InventoryTx.run([_inv()], func() -> String:
		got[0] = pl.dismantle(a, _floor(0))
		return "cancel")
	assert_eq(got[0], WorldSession.PLACE_IN_TX)
	assert_eq(s.facilities.size(), 1)
	assert_eq(_inv().count(LAMP), 1)


func test_dismantle_returns_item_and_chest_must_be_empty() -> void:
	_inv().add(LAMP, 1)
	_inv().add(CHEST, 1)
	assert_eq(s.place_item(a, _floor(0), LAMP), "")
	assert_eq(s.place_item(a, _floor(2), CHEST), "")
	var box := s.containers.at(_floor(2))
	assert_true(box != null, "岩匣放下后成为世界容器")
	box.container.add(BRICK, 7)
	var before := _ledger()
	assert_eq(pl.dismantle(a, _floor(2)), FacilityPlacer.NOT_EMPTY, "先清空才能拆")
	assert_eq(box.container.count(BRICK), 7)
	assert_eq(pl.dismantle(a, _floor(5)), FacilityPlacer.NOTHING_HERE)
	assert_eq(pl.dismantle(a, _floor(0)), "")
	assert_eq(_inv().count(LAMP), 1, "灯收回")
	assert_eq(s.facilities.size(), 0)
	box.container.remove(BRICK, 7)
	_inv().add(BRICK, 7)
	assert_eq(pl.dismantle(a, _floor(2)), "")
	assert_eq(_inv().count(CHEST), 1)
	assert_eq(s.containers.size(), 0)
	assert_eq(_ledger(), before, "物品守恒")


func test_full_bag_keeps_facility() -> void:
	_inv().add(ALTAR, 1)
	assert_eq(s.place_item(a, _floor(0), ALTAR), "")
	for i in _inv().carry.size():
		_inv().carry.add(BRICK, 99)
	var before := _ledger()
	assert_eq(pl.dismantle(a, _floor(1)), FacilityPlacer.SPACE, "点右半格也认得是归息台，但包满不拆")
	assert_eq(s.facilities.size(), 1)
	assert_eq(_ledger(), before)


func test_altar_across_seam() -> void:
	var w := s.grid.shape.width_cells
	_inv().add(ALTAR, 1)
	var at := Vector2i(w - 1, GROUND - 1)
	assert_eq(s.place_item(a, at, ALTAR), "")
	assert_eq(s.facilities.at(Vector2i(0, GROUND - 1)).kind, ALTAR, "右半格跨到 0 列")
	assert_eq(s.facilities.at(Vector2i(w, GROUND - 1)).kind, ALTAR, "可视写法 w 也是同一格")
	assert_eq(s.facilities.respawn_points().size(), 1)
	_inv().add(BRICK, 1)
	assert_eq(s.place_item(a, Vector2i(0, GROUND - 1), BRICK), WorldSession.PLACE_OCCUPIED, "设施格不能落块")
	assert_eq(pl.dismantle(a, Vector2i(w, GROUND - 1)), "")
	assert_eq(s.facilities.size(), 0)


func test_builder_treats_facility_cells_as_occupied() -> void:
	_inv().add(LAMP, 1)
	var f := _floor(0)
	assert_eq(s.place_item(a, f, LAMP), "")
	var b := s.builder
	_inv().add(BRICK, 10)
	var row := BuildShape.rect(f + Vector2i(-1, 0), f + Vector2i(1, 0))
	var p := b.plan_place(a, row, BRICK)
	assert_eq(p.cell_reasons.get(f), Builder.FACILITY, "矩形跳过设施格")
	assert_eq(p.cost, {BRICK: 2})
	# 移动：选区含设施、或目标落到设施上，整批拒绝
	s.grid.place_cell(f.x - 1, f.y, brick_tile)
	assert_eq(b.plan_move(a, row, Vector2i(0, -2)).error, Builder.FACILITY)
	assert_eq(b.plan_move(a, [f + Vector2i(-1, 0)] as Array[Vector2i], Vector2i(1, 0)).error, Builder.FACILITY)
	# 蓝图不收设施
	var bp := b.capture(row, "含灯")
	assert_eq(bp.cells.size(), 1, "只收那块砖")
	# 替换也跳过
	assert_eq(b.plan_place(a, [f] as Array[Vector2i], BRICK, true).cell_reasons.get(f), Builder.FACILITY)


func test_lifted_terrain_is_crushed_on_facility() -> void:
	_inv().add(LAMP, 1)
	var f := _floor(0)
	assert_eq(s.place_item(a, f, LAMP), "")
	var src := f + Vector2i(0, -8)
	s.grid.set_cell(src.x, src.y, Cell.pack(brick_tile))
	var lift := TerrainLift.new(s.grid, a.rank)
	lift.occupied = s.occupied
	var piece := lift.grab(src, PowerTier.of(PowerTier.Tier.RESTRAINED))
	assert_true(piece != null)
	var l: Vector2i = piece.filled()[0]
	var out := lift.drop(f - l)
	assert_eq(out["crushed"], 1, "落到设施格上的地形被挡住碾碎")
	assert_eq(s.grid.get_fg(f.x, f.y), TileRegistry.AIR)
	assert_eq(s.facilities.size(), 1)


func test_world_save_v6_round_trip_and_strict_checks() -> void:
	_inv().add(LAMP, 1)
	_inv().add(ALTAR, 1)
	assert_eq(s.place_item(a, _floor(0), LAMP, "c_1"), "")
	assert_eq(s.place_item(a, _floor(3), ALTAR, "c_1"), "")
	s.containers.create(_floor(6), CHEST)
	var doc: Dictionary = JSON.parse_string(JSON.stringify(WorldSave.serialize(s.grid, "", {}, s.containers, s.world_drops, s.zones, s.facilities)))
	assert_eq(int(doc["version"]), WorldSave.FORMAT_VERSION)
	var gen := func(_seed: int, sh: WorldShape) -> ChunkGenerator:
		return FlatGenerator.new(sh, GROUND, reg.index_of("tile.dense_basalt"))
	var r := WorldSave.deserialize(doc, reg, gen, cat)
	assert_true(r.ok, r.error)
	assert_eq(r.facilities.tally(), {LAMP: 1, ALTAR: 1})
	assert_eq(r.facilities.at(_floor(4)).kind, ALTAR)
	assert_eq(r.facilities.at(_floor(0)).owner, "c_1")
	# 读档后新设施的 ID 不与旧的重复
	assert_eq(r.facilities.add(_floor(10), LAMP, "c_1").id, "wf_3")
	var bads: Array = []
	for mutate: Callable in [
		func(d: Dictionary) -> void: d["facilities"][0]["kind"] = "item.weathered_sand",
		func(d: Dictionary) -> void: d["facilities"][0]["kind"] = "item.nope",
		func(d: Dictionary) -> void: d["facilities"][0]["id"] = "wf_x",
		func(d: Dictionary) -> void: d["facilities"][1]["id"] = d["facilities"][0]["id"],
		func(d: Dictionary) -> void: d["facilities"][0]["cell"] = [0.5, 10],
		func(d: Dictionary) -> void: d["facilities"][0]["cell"][1] = -1,
		func(d: Dictionary) -> void: d["facilities"][1]["cell"] = [_floor(-1).x, _floor(-1).y],
		func(d: Dictionary) -> void: d["facilities"][0]["cell"] = [_floor(6).x, _floor(6).y],
		func(d: Dictionary) -> void: d["facilities"][0]["owner"] = 3,
		func(d: Dictionary) -> void: d["facilities"] = {},
		func(d: Dictionary) -> void: d.erase("facilities"),
	]:
		var d: Dictionary = doc.duplicate(true)
		mutate.call(d)
		bads.append(d)
	for d: Dictionary in bads:
		var rr := WorldSave.deserialize(d, reg, gen, cat)
		assert_false(rr.ok, "拒绝：%s" % JSON.stringify(d.get("facilities")))
	# v5 迁移补空设施
	var old: Dictionary = doc.duplicate(true)
	old["version"] = 5
	old.erase("facilities")
	for row: Dictionary in old["containers"]:
		row.erase("size")   # 占地字段 v9 才有
	var mr := WorldSave.deserialize(old, reg, gen, cat)
	assert_true(mr.ok, mr.error)
	assert_eq(mr.facilities.size(), 0)
