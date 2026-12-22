extends TestCase
## 审查 0016 回归（模拟层）：F2 放置被外层库存事务包裹时拒绝、不写世界；F3 放置判定与扣除同一口径；
## F4 重复 from_tile 两种顺序都报错。

const GROUND := 64
const SAND := "item.weathered_sand"
const BRICK := "item.rock_brick"

var data: WorldData
var reg: TileRegistry
var s: WorldSession
var a: Actor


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


func _inv() -> Inventory:
	return a.cultivation.inventory


func _air_cell(dx: int) -> Vector2i:
	return Vector2i(a.body.center().floor()) + Vector2i(dx, -6)


## 世界里玩家放置的岩砖格数 + 随身包岩砖数（拆回总量）。
func _brick_total(cells: Array[Vector2i]) -> int:
	var n := _inv().count(BRICK)
	for c in cells:
		if s.grid.get_fg(c.x, c.y) == s.place_tiles[BRICK]:
			n += 1
	return n


func test_f2_codex_repro_outer_cancel_does_not_duplicate() -> void:
	_inv().add(BRICK, 1)
	var c := _air_cell(3)
	var got := [""]
	var err := InventoryTx.run([_inv()], func() -> String:
		got[0] = s.place_item(a, c, BRICK)
		return "cancel")
	assert_eq(err, "cancel")
	assert_eq(got[0], WorldSession.PLACE_IN_TX, "被包裹时拒绝")
	assert_eq(s.grid.get_fg(c.x, c.y), TileRegistry.AIR, "世界没写")
	assert_eq(_inv().count(BRICK), 1)
	assert_eq(a.behavior.count("build.place"), 0, "行为没记")
	assert_eq(_brick_total([c]), 1, "总量不变")


func test_f2_multi_cell_in_outer_tx_first_ok_second_fail_then_cancel() -> void:
	_inv().add(BRICK, 2)
	var w := s.grid.shape.width_cells
	var c1 := Vector2i(w + 2, GROUND - 10)   # 跨接缝写法
	var c2 := Vector2i(2, GROUND - 10)       # 同一格
	var codes: Array = []
	InventoryTx.run([_inv()], func() -> String:
		codes.append(s.place_item(a, c1, BRICK))
		codes.append(s.place_item(a, c2, BRICK))
		return "cancel")
	assert_eq(codes, [WorldSession.PLACE_IN_TX, WorldSession.PLACE_IN_TX])
	assert_eq(_brick_total([c2]), 2)
	# 不包裹时逐格放置照常：跨接缝第二次被拒，总量仍守恒
	assert_eq(s.place_item(a, c1, BRICK), WorldSession.PLACE_OK)
	assert_eq(s.place_item(a, c2, BRICK), WorldSession.PLACE_OCCUPIED)
	assert_eq(_brick_total([c2]), 2, "放下一格、包里一件")


## 审查 0046 后的统一守卫：任何事务进行中都不动世界，别人的也一样；事务结束后照常放。
func test_f2_tx_on_other_inventory_also_waits() -> void:
	_inv().add(BRICK, 1)
	var other := Inventory.from_layout(_inv().catalog)
	var got := [""]
	InventoryTx.run([other], func() -> String:
		got[0] = s.place_item(a, _air_cell(3), BRICK)
		return "")
	assert_eq(got[0], WorldSession.PLACE_IN_TX)
	assert_eq(_inv().count(BRICK), 1, "什么都没动")
	assert_eq(s.place_item(a, _air_cell(3), BRICK), WorldSession.PLACE_OK)


func test_f3_place_check_agrees_with_place_item_for_tagged_stack() -> void:
	var st := ItemStack.make(_inv().catalog, BRICK, 1)
	st.extra = {"mark": "实例数据"}
	_inv().carry.slots[0] = st
	var c := _air_cell(3)
	assert_eq(s.place_check(a, c, BRICK), WorldSession.PLACE_NO_ITEM, "实例叠不能当耗材")
	assert_eq(s.place_item(a, c, BRICK), WorldSession.PLACE_NO_ITEM)
	assert_eq(s.grid.get_fg(c.x, c.y), TileRegistry.AIR)


## 复制一份数据，把 item_id 的 from_tile 改成 tile_id。
func _data_with_from_tile(item_id: String, tile_id: String) -> WorldData:
	var d := WorldData.new()
	d.load_from()
	d.load_overlay()
	var items: Array = (d._tables["items"] as Array).duplicate(true)
	for e: Dictionary in items:
		if str(e["id"]) == item_id:
			e["from_tile"] = tile_id
	d._tables["items"] = items
	return d


func test_f4_duplicate_from_tile_is_reported_in_either_order() -> void:
	# 下品灵石在砂岩之前、归元丹在砂岩之后：两种顺序都要报错
	for other: String in ["item.lingshi.low", "item.guiyuan_pill"]:
		var ss := WorldSession.new(_data_with_from_tile(other, "tile.weathered_sand"), reg, FrameBudgetScheduler.new(1000))
		var text := "\n".join(ss.problems)
		assert_true(text.contains("tile.weathered_sand") and text.contains(other) and text.contains(SAND), "%s：%s" % [other, text])
