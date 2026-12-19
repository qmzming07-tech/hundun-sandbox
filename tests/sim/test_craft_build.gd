extends TestCase
## B2 制作与逐格放置（T07，T10 的放置部分）：从地表走一遍（规格书第 3 章）、中途取消不多扣、
## 完成时材料被拿走则不出成品、重伤与换世界作废作业、放置原因分开、跨接缝、放下扣一件、方块与物品一一对应。

const GROUND := 64
const SAND := "item.weathered_sand"
const BRICK := "item.rock_brick"
const STONE := "item.lingshi.low"
const LAMP := "item.spirit_lamp"
const ALTAR := "item.rest_altar"
const DT := 1.0 / 60.0

var data: WorldData
var reg: TileRegistry
var s: WorldSession
var a: Actor
var finished: Array = []


func before_each() -> void:
	data = SimFixture.data()
	reg = SimFixture.registry()
	s = WorldSession.new(data, reg, FrameBudgetScheduler.new(100000))
	s.creatures_enabled = false
	s.install_grid(SimFixture.flat_grid(GROUND))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	a = Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)
	finished = []
	s.craft_finished.connect(func(_who: Actor, rid: String, reason: String) -> void: finished.append([rid, reason]))


func _inv() -> Inventory:
	return a.cultivation.inventory


func _run(seconds: float) -> void:
	for i in ceili(seconds / DT) + 1:
		s.step(DT, {})


## 开始并等它做完，返回结论原因码。
func _craft(rid: String) -> String:
	var err := s.start_craft(a, rid)
	if err != "":
		return err
	_run(s.recipes.get_recipe(rid).seconds)
	return str(finished[-1][1])


func test_session_data_has_no_problems() -> void:
	assert_eq(s.problems, PackedStringArray())
	assert_true(s.place_tiles.has(SAND) and s.place_tiles.has(BRICK), "砂岩与岩砖可放置")


func test_place_tiles_round_trip_to_the_same_item() -> void:
	# 放下再化尘得回原物：每种可放置物品的落块，化尘产物都是它自己
	for item: String in s.place_tiles:
		assert_eq(s.drops.get(s.place_tiles[item]), item, item)


func test_t07_walk_from_the_surface_with_one_cancel() -> void:
	# 规格书第 3 章“从地表走一遍”第 1 段：10 砂岩、3 下品灵石 → 8 砖、1 灯、1 台，两种原料都归零
	_inv().add(SAND, 10)
	_inv().add(STONE, 3)
	for i in 8:
		assert_eq(_craft("recipe.r01"), "", "第 %d 块砖" % (i + 1))
	assert_eq(_inv().carry.tally(), {SAND: 2, STONE: 3, BRICK: 8})
	assert_eq(_craft("recipe.r06"), "")
	assert_eq(_inv().carry.tally(), {STONE: 2, BRICK: 8, LAMP: 1})
	# 中途取消制台：保留 8 砖、2 石
	assert_eq(s.start_craft(a, "recipe.r07"), "")
	_run(s.recipes.get_recipe("recipe.r07").seconds * 0.5)
	assert_true(a.craft != null and a.craft.progress() > 0.3, "做到一半")
	assert_true(s.cancel_craft(a))
	_run(5.0)
	assert_eq(_inv().carry.tally(), {STONE: 2, BRICK: 8, LAMP: 1}, "取消不扣任何东西、不出成品")
	# 重做一次：原料归零，无多扣、无重复产物
	assert_eq(_craft("recipe.r07"), "")
	assert_eq(_inv().carry.tally(), {LAMP: 1, ALTAR: 1})
	assert_eq(finished.size(), 10, "每件只结算一次")
	assert_eq(a.behavior.count("craft.recipe.r01"), 8, "制作记进行为历史")


func test_start_refuses_when_missing_and_reports_reason() -> void:
	_inv().add(BRICK, 7)
	_inv().add(STONE, 2)
	assert_eq(s.start_craft(a, "recipe.r07"), CraftRule.MISSING)
	assert_eq(a.craft, null)
	assert_eq(s.start_craft(a, "recipe.nope"), CraftRule.UNKNOWN)


func test_only_one_job_at_a_time() -> void:
	_inv().add(SAND, 2)
	assert_eq(s.start_craft(a, "recipe.r01"), "")
	assert_eq(s.start_craft(a, "recipe.r01"), "busy")


func test_materials_taken_away_mid_job_give_no_product() -> void:
	_inv().add(SAND, 1)
	assert_eq(s.start_craft(a, "recipe.r01"), "")
	assert_true(_inv().remove(SAND, 1))
	_run(2.0)
	assert_eq(finished, [["recipe.r01", CraftRule.MISSING]])
	assert_eq(_inv().carry.tally(), {}, "没有凭空出成品")


func test_hitstop_pauses_crafting() -> void:
	_inv().add(SAND, 1)
	s.start_craft(a, "recipe.r01")
	for i in 120:
		s.step(DT, {}, true)
	assert_eq(a.craft.elapsed, 0.0, "顿帧时制作不推进")


func test_knockout_and_world_change_drop_the_job_without_cost() -> void:
	_inv().add(SAND, 4)
	s.start_craft(a, "recipe.r01")
	s.knockout(a, "creature.test")
	assert_eq(a.craft, null, "重伤作废")
	s.start_craft(a, "recipe.r01")
	s.install_grid(SimFixture.flat_grid(GROUND))
	assert_eq(a.craft, null, "换世界/读档作废")
	_run(2.0)
	assert_eq(finished.size(), 0)
	assert_eq(_inv().count(SAND), 4, "材料从未预扣")


func _free_cell() -> Vector2i:
	return Vector2i(a.body.center().floor()) + Vector2i(3, -6)


func test_place_reasons_are_separate() -> void:
	var c := _free_cell()
	assert_eq(s.place_item(a, c, BRICK), WorldSession.PLACE_NO_ITEM, "没有就不能放（禁止负库存）")
	_inv().add(STONE, 1)
	assert_eq(s.place_item(a, c, STONE), WorldSession.PLACE_NOT_PLACEABLE)
	_inv().add(BRICK, 3)
	assert_eq(s.place_item(a, Vector2i(c.x, -1), BRICK), WorldSession.PLACE_OUT_OF_WORLD)
	assert_eq(s.place_item(a, Vector2i(c.x, GROUND + 2), BRICK), WorldSession.PLACE_OCCUPIED, "地下已有方块")
	assert_eq(s.place_item(a, Vector2i(a.body.center().floor()), BRICK), WorldSession.PLACE_BODY)
	assert_eq(_inv().count(BRICK), 3, "失败都不扣")
	assert_eq(s.place_item(a, c, BRICK), WorldSession.PLACE_OK)
	assert_eq(_inv().count(BRICK), 2)
	assert_eq(s.grid.get_fg(c.x, c.y), reg.index_of("tile.ruin_brick"))
	assert_true(Cell.flags(s.grid.get_cell(c.x, c.y)) & Cell.FLAG_PLACED != 0, "标记为玩家放置")
	assert_eq(a.behavior.count("build.place"), 1)


func test_place_rank_is_checked() -> void:
	# 数据里还没有高位格的可放置方块：临时登记一种，只验证判定接上了位格
	var seal := reg.index_of("tile.dimai_seal_rock")
	s.place_tiles[STONE] = seal
	_inv().add(STONE, 1)
	assert_eq(s.place_item(a, _free_cell(), STONE), WorldSession.PLACE_RANK)
	assert_eq(_inv().count(STONE), 1)


func test_place_across_the_seam_is_one_cell() -> void:
	var w := s.grid.shape.width_cells
	_inv().add(BRICK, 2)
	var y := GROUND - 10
	assert_eq(s.place_item(a, Vector2i(w + 3, y), BRICK), WorldSession.PLACE_OK)
	assert_eq(s.place_item(a, Vector2i(3, y), BRICK), WorldSession.PLACE_OCCUPIED, "接缝两侧是同一格，不重复收费")
	assert_eq(_inv().count(BRICK), 1)
	# 修士站在接缝左侧，往接缝右侧放进他身体所在的格也算碰撞
	a.body.position = Vector2(float(w) - 0.5, float(y) - 1.0)
	assert_eq(s.place_item(a, Vector2i(w, y - 1), BRICK), WorldSession.PLACE_BODY)
	assert_eq(_inv().count(BRICK), 1)
