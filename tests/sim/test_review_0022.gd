extends TestCase
## 审查 0022 F1 回归：设施序号分配与读档用同一范围。读到上限前一号的档后还能放一个（拿到上限号，可存可读），
## 读到上限号的档后放置在扣物与登记之前拒绝，库存、登记、行为都不变，世界仍可保存并读回。

const GROUND := 64
const LAMP := "item.spirit_lamp"

var reg: TileRegistry
var s: WorldSession
var a: Actor
var gen: Callable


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
	gen = func(_seed: int, sh: WorldShape) -> ChunkGenerator:
		return FlatGenerator.new(sh, GROUND, reg.index_of("tile.dense_basalt"))


func _doc() -> Dictionary:
	return JSON.parse_string(JSON.stringify(WorldSave.serialize(s.grid, "", {}, s.containers, s.world_drops, s.zones, s.facilities)))


## 世界里只有一盏序号为 seq 的灯，存档后读回并装进 session
func _world_with_lamp(seq: int) -> void:
	s.facilities.add(Vector2i(31, GROUND - 1), LAMP, "c_a")
	var d := _doc()
	d["facilities"][0]["id"] = "wf_%d" % seq
	var r := WorldSave.deserialize(d, reg, gen, s.catalog)
	assert_true(r.ok, r.error)
	s.install_grid(r.grid, r.containers, r.drops, r.zones, r.facilities)


func _round_trip_ok() -> bool:
	return s.facilities.validate() == "" and WorldSave.deserialize(_doc(), reg, gen, s.catalog).ok


func test_one_below_limit_still_places_and_saves() -> void:
	_world_with_lamp(WorldFacilities.MAX_SEQ - 1)
	a.cultivation.inventory.add(LAMP, 2)
	assert_eq(s.place_item(a, Vector2i(32, GROUND - 1), LAMP, "c_a"), "")
	assert_eq(s.facilities.at(Vector2i(32, GROUND - 1)).id, "wf_%d" % WorldFacilities.MAX_SEQ, "拿到上限号")
	assert_true(_round_trip_ok(), "可保存并读回")
	# 再放就用尽了
	assert_eq(s.place_item(a, Vector2i(34, GROUND - 1), LAMP, "c_a"), FacilityPlacer.IDS_EXHAUSTED)
	assert_eq(a.cultivation.inventory.count(LAMP), 1)
	assert_true(_round_trip_ok())


func test_at_limit_refuses_before_charging() -> void:
	_world_with_lamp(WorldFacilities.MAX_SEQ)
	assert_true(s.facilities.ids_exhausted())
	a.cultivation.inventory.add(LAMP, 1)
	var before := s.facilities.to_array()
	assert_eq(s.placer.check_place(a, Vector2i(32, GROUND - 1), LAMP), FacilityPlacer.IDS_EXHAUSTED, "预判就拒绝")
	assert_eq(s.place_item(a, Vector2i(32, GROUND - 1), LAMP, "c_a"), FacilityPlacer.IDS_EXHAUSTED)
	assert_eq(a.cultivation.inventory.count(LAMP), 1, "不扣物")
	assert_eq(s.facilities.to_array(), before, "不登记")
	assert_eq(a.behavior.count("build.facility." + LAMP), 0, "不记行为")
	assert_true(s.facilities.add(Vector2i(34, GROUND - 1), LAMP, "c_a") == null, "底层登记同样拒绝")
	assert_true(_round_trip_ok(), "仍可保存并读回")
	# 拆掉旧灯不会让编号回收成重复的
	assert_eq(s.placer.dismantle(a, Vector2i(31, GROUND - 1)), "")
	assert_eq(s.place_item(a, Vector2i(32, GROUND - 1), LAMP, "c_a"), FacilityPlacer.IDS_EXHAUSTED)
