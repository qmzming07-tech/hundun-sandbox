extends TestCase
## 审查 0018 回归（模拟层）：
## F2 替换不能绕过采集：零灵机、零额度时替换灵石脉什么都拿不到，矿格保留；混选只换普通岩土；托举放下后照样跳过；
## F6 整体移动选区含前景为空的世界容器整批拒绝（含跨接缝写法），内容与行为记录不变；
## F7 保护区按“包含 + 所有者”删除：完全重合、部分重合、跨接缝、存读档后各自删自己的。

const GROUND := 64
const BRICK := "item.rock_brick"
const STONE := "item.lingshi.low"
const CHEST := "item.rock_chest"

var reg: TileRegistry
var s: WorldSession
var b: Builder
var a: Actor
var brick_tile: int
var vein_tile: int
var shale_tile: int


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
	b = s.builder
	brick_tile = reg.index_of("tile.ruin_brick")
	vein_tile = reg.index_of("tile.lingshi_vein.low")
	shale_tile = reg.index_of("tile.red_shale")


func _inv() -> Inventory:
	return a.cultivation.inventory


func _sky() -> Vector2i:
	return Vector2i(a.body.center().floor()) + Vector2i(4, -12)


func _fill(cells: Array[Vector2i], tile: int) -> void:
	for c in cells:
		s.grid.set_cell(c.x, c.y, Cell.pack(tile))


# ---- F2 ----

func test_replace_cannot_mine_veins_without_lingji_or_quota() -> void:
	var o := _sky()
	var cells := BuildShape.rect(o, o + Vector2i(4, 4))
	_fill(cells, vein_tile)
	a.cultivation.lingji = 0.0
	a.cultivation.quota.value = 0.0
	_inv().add(BRICK, 25)
	var p := b.plan_place(a, cells, BRICK, true)
	assert_eq(p.error, Builder.NOTHING, "全是矿脉：没有要换的格")
	assert_eq(p.skipped, {Builder.GATHER: 25})
	assert_eq(b.commit(a, p), Builder.NOTHING)
	assert_eq(_inv().count(STONE), 0, "拿不到灵石")
	assert_eq(_inv().count(BRICK), 25, "砖没扣")
	for c in cells:
		assert_eq(s.grid.get_fg(c.x, c.y), vein_tile, "矿格保留")
	assert_eq(a.cultivation.lingji, 0.0)
	assert_eq(a.cultivation.quota.value, 0.0)


func test_mixed_replace_swaps_only_plain_rock() -> void:
	var o := _sky()
	var cells := BuildShape.rect(o, o + Vector2i(3, 0))
	s.grid.set_cell(o.x, o.y, Cell.pack(vein_tile))
	s.grid.set_cell(o.x + 1, o.y, Cell.pack(shale_tile))
	s.grid.set_cell(o.x + 2, o.y, Cell.pack(brick_tile))   # 岩砖也有产物，同样先采集
	_inv().add(BRICK, 4)
	var p := b.plan_place(a, cells, BRICK, true)
	assert_eq(p.cost, {BRICK: 2}, "页岩一格 + 空气一格")
	assert_eq(p.refund, {})
	assert_eq(b.commit(a, p), "")
	assert_eq(_inv().carry.tally(), {BRICK: 2}, "包里只少了 2 块砖，没有多出任何产物")
	assert_eq(s.grid.get_fg(o.x, o.y), vein_tile)
	assert_eq(s.grid.get_fg(o.x + 1, o.y), brick_tile)
	assert_eq(s.grid.get_fg(o.x + 3, o.y), brick_tile)


func test_lifted_then_dropped_vein_is_still_skipped() -> void:
	var o := _sky()
	s.grid.set_cell(o.x, o.y, Cell.pack(vein_tile))
	var lift := TerrainLift.new(s.grid, a.rank)
	assert_true(lift.grab(o, PowerTier.of(PowerTier.Tier.RESTRAINED)) != null)
	var top := o + Vector2i(0, -6)
	assert_eq(lift.drop(top)["placed"], 1)
	var landed := Vector2i(-1, -1)
	for y in range(top.y - 4, top.y + 5):
		for x in range(top.x - 4, top.x + 5):
			if s.grid.get_fg(x, y) == vein_tile:
				landed = Vector2i(x, y)
	assert_true(landed.x >= 0, "矿脉托举后放下")
	_inv().add(BRICK, 1)
	var p := b.plan_place(a, [landed] as Array[Vector2i], BRICK, true)
	assert_eq(p.cell_reasons.get(landed), Builder.GATHER, "放下后的矿脉仍要先采集")
	assert_eq(b.commit(a, p), Builder.NOTHING)
	assert_eq(_inv().count(STONE), 0)


# ---- F6 ----

func test_move_with_empty_foreground_container_is_rejected() -> void:
	var o := _sky()
	for i in 3:
		s.grid.place_cell(o.x + i, o.y, brick_tile)
	var chest := s.containers.create(o + Vector2i(3, 0), CHEST)
	chest.container.add(BRICK, 7)
	var before_rec := a.behavior.to_dict()
	var cells := BuildShape.rect(o, o + Vector2i(3, 0))
	var p := b.plan_move(a, cells, Vector2i(0, -3))
	assert_eq(p.error, Builder.CONTAINER)
	assert_eq(b.commit(a, p), Builder.CONTAINER)
	for i in 3:
		assert_eq(s.grid.get_fg(o.x + i, o.y), brick_tile, "地形不动")
	assert_eq(s.containers.at(o + Vector2i(3, 0)), chest, "箱子还在原处")
	assert_eq(chest.container.count(BRICK), 7)
	assert_eq(a.behavior.to_dict(), before_rec, "不记行为")


func test_move_container_across_seam_is_rejected() -> void:
	var w := s.grid.shape.width_cells
	var y := _sky().y
	s.grid.place_cell(w - 1, y, brick_tile)
	s.containers.create(Vector2i(0, y), CHEST)
	# 选区用接缝右侧的可视写法：w-1 与 w（= 0）
	var cells: Array[Vector2i] = [Vector2i(w - 1, y), Vector2i(w, y)]
	assert_eq(b.plan_move(a, cells, Vector2i(0, -2)).error, Builder.CONTAINER)
	assert_eq(s.grid.get_fg(w - 1, y), brick_tile)


# ---- F7 ----

func test_overlapping_zones_are_removed_by_their_owners() -> void:
	var z := s.zones
	var c := Vector2i(40, 30)
	assert_eq(z.add(c, c + Vector2i(3, 3), "A"), "")
	assert_eq(z.add(c, c + Vector2i(3, 3), "B"), "", "完全重合")
	assert_true(z.remove_at(c, "B"), "B 删自己的区不被 A 的挡住")
	assert_eq(z.size(), 1)
	assert_eq(z.zones()[0].owner, "A")
	assert_false(z.remove_at(c, "B"), "B 删不了 A 的")
	# 部分重合：B 的区一部分压在 A 的区上
	assert_eq(z.add(c + Vector2i(2, 2), c + Vector2i(6, 6), "B"), "")
	assert_true(z.remove_at(c + Vector2i(3, 3), "B"))
	assert_eq(z.size(), 1)
	assert_true(z.remove_at(c + Vector2i(3, 3), "A"))
	assert_eq(z.size(), 0)


func test_zone_removal_across_seam_and_after_save_load() -> void:
	var w := s.grid.shape.width_cells
	var z := s.zones
	assert_eq(z.add(Vector2i(w - 2, 30), Vector2i(w + 2, 33), "A"), "")
	assert_eq(z.add(Vector2i(w - 1, 30), Vector2i(w + 1, 31), "B"), "")
	var restored := ProtectZones.new(s.grid.shape)
	assert_eq(restored.apply_array(JSON.parse_string(JSON.stringify(z.to_array()))), "")
	assert_true(restored.remove_at(Vector2i(1, 30), "B"), "存读档后跨接缝删 B")
	assert_true(restored.remove_at(Vector2i(w + 1, 30), "A"), "接缝右侧的可视写法删 A")
	assert_eq(restored.size(), 0)
