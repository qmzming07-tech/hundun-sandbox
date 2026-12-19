extends TestCase
## B2b 建造（T10）：库存与地形原子提交、批量失败完整回滚、跨接缝耗材去重、已有同种块不扣、替换收回产物、
## 整体移动先验证全部源与目标、蓝图只存结构（不复制容器、每格照扣材料）、预览过期后按当前世界重算。

const GROUND := 64
const SAND := "item.weathered_sand"
const BRICK := "item.rock_brick"
const STONE := "item.lingshi.low"
const CHEST := "item.rock_chest"

var reg: TileRegistry
var s: WorldSession
var b: Builder
var a: Actor
var brick_tile: int
var sand_tile: int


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
	sand_tile = reg.index_of("tile.weathered_sand")


func _inv() -> Inventory:
	return a.cultivation.inventory


## 主角头顶上方一块空地的左上角
func _sky() -> Vector2i:
	return Vector2i(a.body.center().floor()) + Vector2i(4, -12)


func _snapshot(cells: Array[Vector2i]) -> Array:
	var out: Array = []
	for c in cells:
		out.append(s.grid.get_cell(c.x, c.y))
	return out


func test_rect_charges_only_actual_new_blocks() -> void:
	var o := _sky()
	var cells := BuildShape.rect(o, o + Vector2i(2, 2))
	s.grid.place_cell(o.x, o.y, brick_tile)
	s.grid.place_cell(o.x + 1, o.y, brick_tile)
	_inv().add(BRICK, 20)
	var p := b.plan_place(a, cells, BRICK)
	assert_eq(p.writes.size(), 7)
	assert_eq(p.cost, {BRICK: 7}, "已有同种块不扣")
	assert_eq(p.skipped, {Builder.SAME: 2})
	assert_eq(b.commit(a, p), "")
	assert_eq(_inv().count(BRICK), 13)
	for c in cells:
		assert_eq(s.grid.get_fg(c.x, c.y), brick_tile)
	assert_eq(a.behavior.count("build.place"), 7)


func test_seam_cells_are_charged_once() -> void:
	var w := s.grid.shape.width_cells
	var y := GROUND - 20
	# 线段从接缝左侧画到右侧，再额外列出同一格的两种写法
	var cells := BuildShape.line(Vector2i(w - 2, y), Vector2i(w + 1, y))
	cells.append(Vector2i(-1, y))
	cells.append(Vector2i(1, y))
	_inv().add(BRICK, 10)
	var p := b.plan_place(a, cells, BRICK)
	assert_eq(p.writes.size(), 4, "w-2、w-1、0、1 四格")
	assert_eq(p.cost, {BRICK: 4})
	assert_eq(b.commit(a, p), "")
	assert_eq(_inv().count(BRICK), 6)
	assert_eq(s.grid.get_fg(-1, y), brick_tile)
	assert_eq(s.grid.get_fg(w + 1, y), brick_tile)


func test_not_enough_material_fails_whole_batch() -> void:
	var o := _sky()
	var cells := BuildShape.rect(o, o + Vector2i(3, 0))
	_inv().add(BRICK, 3)
	var before := _snapshot(cells)
	var p := b.plan_place(a, cells, BRICK)
	assert_eq(p.error, WorldSession.PLACE_NO_ITEM)
	assert_eq(p.short, {BRICK: 1})
	assert_eq(b.commit(a, p), WorldSession.PLACE_NO_ITEM)
	assert_eq(_snapshot(cells), before, "一格都没写")
	assert_eq(_inv().count(BRICK), 3, "禁止负库存，什么都不扣")


func test_write_failure_rolls_back_terrain_inventory_and_behavior() -> void:
	var o := _sky()
	var cells := BuildShape.rect(o, o + Vector2i(2, 2))
	_inv().add(BRICK, 9)
	var before := _snapshot(cells)
	b.fail_after_writes = 4
	assert_eq(b.commit(a, b.plan_place(a, cells, BRICK)), Builder.WRITE_FAILED)
	assert_eq(_snapshot(cells), before, "已写的四格恢复原值")
	assert_eq(_inv().count(BRICK), 9, "库存退回")
	assert_eq(a.behavior.count("build.place"), 0, "失败不记行为")
	b.fail_after_writes = -1
	assert_eq(b.commit(a, b.plan_place(a, cells, BRICK)), "")


func test_commit_inside_outer_inventory_tx_is_refused() -> void:
	var o := _sky()
	_inv().add(BRICK, 2)
	var got := [""]
	InventoryTx.run([_inv()], func() -> String:
		got[0] = b.commit(a, b.plan_place(a, [o, o + Vector2i(1, 0)] as Array[Vector2i], BRICK))
		return "cancel")
	assert_eq(got[0], WorldSession.PLACE_IN_TX)
	assert_eq(s.grid.get_fg(o.x, o.y), TileRegistry.AIR)
	assert_eq(_inv().count(BRICK), 2)


func test_replace_returns_products_and_fails_whole_when_no_room() -> void:
	var o := _sky()
	var cells := BuildShape.rect(o, o + Vector2i(2, 0))
	for c in cells:
		s.grid.set_cell(c.x, c.y, Cell.pack(sand_tile))
	_inv().add(BRICK, 3)
	var p := b.plan_place(a, cells, BRICK, true)
	assert_eq(p.cost, {BRICK: 3})
	assert_eq(p.refund, {SAND: 3}, "换下的砂岩收回")
	# 随身包只剩 1 格且被占：扣掉 3 砖后腾出这一格，3 砂岩能放下
	assert_eq(b.commit(a, p), "")
	assert_eq(_inv().carry.tally(), {SAND: 3})
	# 再换回去，但包里放不下换下来的砖：整批失败，地形不动
	_inv().carry.slots.resize(1)
	_inv().carry.slots[0] = null
	_inv().add(SAND, 3)
	var before := _snapshot(cells)
	var tagged := ItemStack.make(_inv().catalog, STONE, 1)
	_inv().carry.slots.resize(2)
	_inv().carry.slots[1] = tagged
	tagged.extra = {"mark": 1}
	_inv().add(SAND, 96)   # 填满第一格到 99
	var p2 := b.plan_place(a, cells, SAND, true)
	assert_eq(b.commit(a, p2), Builder.SPACE)
	assert_eq(_snapshot(cells), before)
	assert_eq(_inv().count(SAND), 99)


func test_replace_respects_rank() -> void:
	var o := _sky()
	s.grid.set_cell(o.x, o.y, Cell.pack(reg.index_of("tile.dimai_seal_rock")))
	_inv().add(BRICK, 1)
	var p := b.plan_place(a, [o] as Array[Vector2i], BRICK, true)
	assert_eq(p.cell_reasons[o], WorldSession.PLACE_RANK, "封岩换不动")
	assert_eq(p.error, Builder.NOTHING)


func test_stale_preview_is_recomputed_at_commit() -> void:
	var o := _sky()
	var cells := BuildShape.rect(o, o + Vector2i(3, 0))
	_inv().add(BRICK, 4)
	var p := b.plan_place(a, cells, BRICK)
	assert_eq(p.cost, {BRICK: 4})
	s.grid.place_cell(o.x, o.y, brick_tile)   # 预览之后世界变了
	assert_eq(b.commit(a, p), "")
	assert_eq(p.cost, {BRICK: 3}, "按提交时的世界重算")
	assert_eq(_inv().count(BRICK), 1)


func test_move_validates_everything_and_handles_overlap_once() -> void:
	var o := _sky()
	var cells := BuildShape.rect(o, o + Vector2i(2, 0))
	for c in cells:
		s.grid.place_cell(c.x, c.y, brick_tile)
	# 右移 1 格：与自身重叠，最终只占 o+1..o+3
	assert_eq(b.commit(a, b.plan_move(a, cells, Vector2i(1, 0))), "")
	assert_eq(s.grid.get_fg(o.x, o.y), TileRegistry.AIR)
	for dx in range(1, 4):
		assert_eq(s.grid.get_fg(o.x + dx, o.y), brick_tile)
	# 目标被占：整批不动
	s.grid.place_cell(o.x + 1, o.y - 1, sand_tile)
	var moved := BuildShape.rect(o + Vector2i(1, 0), o + Vector2i(3, 0))
	var before := _snapshot(moved)
	var p := b.plan_move(a, moved, Vector2i(0, -1))
	assert_eq(p.error, WorldSession.PLACE_OCCUPIED)
	assert_eq(b.commit(a, p), WorldSession.PLACE_OCCUPIED)
	assert_eq(_snapshot(moved), before)
	assert_eq(_inv().carry.tally(), {}, "移动不产生也不消耗物品")


func test_move_refuses_containers_and_seal_rock() -> void:
	var o := _sky()
	s.grid.place_cell(o.x, o.y, brick_tile)
	s.containers.create(o + Vector2i(1, 0), CHEST)
	var cells := BuildShape.rect(o, o + Vector2i(1, 0))
	assert_eq(b.plan_move(a, cells, Vector2i(0, -2)).error, "", "容器所在格是空气，不算源格：只移砖")
	s.grid.place_cell(o.x + 1, o.y, brick_tile)
	assert_eq(b.plan_move(a, cells, Vector2i(0, -2)).error, Builder.CONTAINER)
	var seal := o + Vector2i(5, 0)
	s.grid.set_cell(seal.x, seal.y, Cell.pack(reg.index_of("tile.dimai_seal_rock")))
	assert_eq(b.plan_move(a, [seal] as Array[Vector2i], Vector2i(0, -1)).error, WorldSession.PLACE_RANK)


func test_blueprint_stores_structure_only_and_paste_charges_materials() -> void:
	var o := _sky()
	s.grid.place_cell(o.x, o.y, brick_tile)
	s.grid.place_cell(o.x + 1, o.y, sand_tile)
	s.grid.place_cell(o.x + 2, o.y, reg.index_of("tile.red_shale"))   # 没有物品形态，不进蓝图
	var chest := s.containers.create(o + Vector2i(0, 1), CHEST)
	chest.container.add(STONE, 50)
	var bp := b.capture(BuildShape.rect(o, o + Vector2i(2, 1)), "小屋")
	assert_eq(bp.cells, [[0, 0, "tile.ruin_brick"], [1, 0, "tile.weathered_sand"]], "只存可放置方块的结构")
	var json := JSON.stringify(bp.to_dict())
	assert_false(json.contains(STONE) or json.contains(CHEST), "不存容器与物品")
	# 复用：没有材料就放不了
	var at := o + Vector2i(0, -5)
	var p := b.plan_paste(a, bp, at)
	assert_eq(p.error, WorldSession.PLACE_NO_ITEM)
	assert_eq(p.short, {BRICK: 1, SAND: 1})
	_inv().add(BRICK, 1)
	_inv().add(SAND, 1)
	assert_eq(b.commit(a, b.plan_paste(a, bp, at)), "")
	assert_eq(_inv().carry.tally(), {}, "每格照扣")
	assert_eq(s.containers.size(), 1, "容器没被复制")
	# 镜像
	_inv().add(BRICK, 1)
	_inv().add(SAND, 1)
	var m := o + Vector2i(0, -8)
	assert_eq(b.commit(a, b.plan_paste(a, bp, m, true)), "")
	assert_eq(s.grid.get_fg(m.x, m.y), sand_tile)
	assert_eq(s.grid.get_fg(m.x + 1, m.y), brick_tile)


func test_paste_over_existing_same_blocks_is_free() -> void:
	var o := _sky()
	var bp := Blueprint.capture("一排", {o: "tile.ruin_brick", o + Vector2i(1, 0): "tile.ruin_brick"})
	s.grid.place_cell(o.x, o.y, brick_tile)
	_inv().add(BRICK, 1)
	var p := b.plan_paste(a, bp, o)
	assert_eq(p.cost, {BRICK: 1})
	assert_eq(b.commit(a, p), "")


func test_blueprint_with_unbuildable_tile_is_rejected() -> void:
	var bp := Blueprint.capture("坏", {Vector2i.ZERO: "tile.red_shale"})
	assert_eq(b.plan_paste(a, bp, _sky()).error, Builder.UNBUILDABLE)


func test_shapes_are_bounded() -> void:
	assert_eq(BuildShape.rect(Vector2i.ZERO, Vector2i(100, 100)).size(), 0, "超过上限返回空")
	assert_eq(BuildShape.line(Vector2i.ZERO, Vector2i(3, 0)).size(), 4)
	assert_eq(BuildShape.rect(Vector2i.ZERO, Vector2i(2, 2), false).size(), 8)
	assert_true(BuildShape.circle(Vector2i.ZERO, Vector2i(2, 0)).has(Vector2i(0, 2)))
