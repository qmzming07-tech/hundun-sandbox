extends TestCase
## 力场托举：整片取出（保留背景墙）、位格不足的格子留在原地、整体放下、撞上已有方块的格子碾碎、接缝、放回原处。

const GROUND := 64

var reg: TileRegistry
var grid: WorldGrid
var lift: TerrainLift
var crushed: Array = []
var resisted: Array = []
var low := PowerTier.of(PowerTier.Tier.RESTRAINED)
var full := PowerTier.of(PowerTier.Tier.FULL)


func before_each() -> void:
	reg = SimFixture.registry()
	grid = SimFixture.flat_grid(GROUND)
	lift = TerrainLift.new(grid, RankValue.new(1, 1))
	crushed = []
	resisted = []
	lift.cell_crushed.connect(func(x: int, y: int, t: int) -> void: crushed.append(Vector2i(x, y)))
	lift.cell_resisted.connect(func(x: int, y: int, t: int) -> void: resisted.append(Vector2i(x, y)))


func _solid_count(center: Vector2i, r: int) -> int:
	var n := 0
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if grid.get_fg(center.x + dx, center.y + dy) != TileRegistry.AIR:
				n += 1
	return n


func test_grab_removes_foreground_keeps_walls() -> void:
	var c := Vector2i(50, GROUND + 6)
	var shale := reg.index_of("tile.red_shale")
	grid.set_cell(c.x, c.y, Cell.pack(shale, shale))
	var p := lift.grab(c, low)
	assert_true(p != null)
	assert_true(lift.holding())
	assert_eq(p.count, BlastPattern.disc(low.lift_radius).size(), "地下整片都是实心，圆盘内全部托起")
	assert_eq(p.cost, 0, "凡俗零消耗")
	assert_eq(grid.get_fg(c.x, c.y), TileRegistry.AIR)
	assert_eq(Cell.wall(grid.get_cell(c.x, c.y)), shale, "背景墙留在原处")
	var r := ceili(low.lift_radius)
	assert_eq(p.tile_at(r, r), shale, "托起的地形记住了每格的方块")
	assert_true(lift.grab(c + Vector2i(20, 0), low) == null, "一次只能托一片")


func test_grab_air_returns_null() -> void:
	assert_true(lift.grab(Vector2i(50, 10), full) == null)
	assert_false(lift.holding())


func test_drop_into_air_places_everything() -> void:
	var c := Vector2i(50, GROUND + 6)
	var p := lift.grab(c, full)
	var n := p.count
	var at := Vector2i(80, 10)   # 高空，全是空气
	var r := lift.drop(at)
	assert_eq(r, {"placed": n, "crushed": 0})
	assert_false(lift.holding())
	for l: Vector2i in p.filled():
		var v := grid.get_cell(at.x + l.x, at.y + l.y)
		assert_eq(Cell.fg(v), p.tile_at(l.x, l.y))
		assert_true(Cell.flags(v) & Cell.FLAG_PLACED != 0, "放下的方块标记为玩家放置")


func test_drop_into_ground_crushes_overlap() -> void:
	var p := lift.grab(Vector2i(50, GROUND + 6), low)
	var n := p.count
	# 放到地表上，下半截插进地里
	var r := lift.drop(Vector2i(90, GROUND - p.size.y / 2))
	assert_eq(int(r["placed"]) + int(r["crushed"]), n)
	assert_true(int(r["crushed"]) > 0)
	assert_eq(crushed.size(), int(r["crushed"]))


func test_drop_avoids_player_body() -> void:
	var p := lift.grab(Vector2i(50, GROUND + 6), low)
	var at := Vector2i(80, 10)
	var body := Rect2(Vector2(at.x + 2, at.y + 2), Vector2(1.25, 2.75))
	var r := lift.drop(at, body)
	assert_true(int(r["crushed"]) > 0, "压到主角的格子碾碎")
	for y in range(at.y + 2, at.y + 5):
		for x in range(at.x + 2, at.x + 4):
			assert_eq(grid.get_fg(x, y), TileRegistry.AIR, "主角所在的格子不能放方块")


func test_seal_rock_stays_behind() -> void:
	var c := Vector2i(50, GROUND + 6)
	var seal := reg.index_of("tile.dimai_seal_rock")
	grid.set_cell(c.x + 1, c.y, Cell.pack(seal))
	var p := lift.grab(c, low)
	assert_eq(grid.get_fg(c.x + 1, c.y), seal, "二阶封岩托不动")
	assert_eq(resisted, [Vector2i(c.x + 1, c.y)] as Array)
	var r := ceili(low.lift_radius)
	assert_eq(p.tile_at(r + 1, r), 0)


func test_vein_costs_lingji() -> void:
	var c := Vector2i(50, GROUND + 6)
	grid.set_cell(c.x, c.y, Cell.pack(reg.index_of("tile.lingshi_vein.low")))
	var p := lift.grab(c, full)
	assert_eq(p.cost, full.supra_cost)
	assert_eq(lift.spent, full.supra_cost)


func test_cancel_restores_original_terrain() -> void:
	var c := Vector2i(50, GROUND + 6)
	var before := []
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			before.append(grid.get_fg(c.x + dx, c.y + dy))
	lift.grab(c, low)
	var r := lift.cancel()
	assert_eq(int(r["crushed"]), 0)
	var after := []
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			after.append(grid.get_fg(c.x + dx, c.y + dy))
	assert_eq(after, before)


func test_lift_across_seam() -> void:
	var w := grid.shape.width_cells
	var p := lift.grab(Vector2i(0, GROUND + 6), low)
	assert_eq(grid.get_fg(w - 1, GROUND + 6), TileRegistry.AIR, "接缝另一侧的格子也被托起")
	var n := p.count
	# 放到接缝另一侧的可视坐标（w + 10），等价于逻辑 10
	var r := lift.drop(Vector2i(w + 10, 5))
	assert_eq(r, {"placed": n, "crushed": 0})
	assert_eq(_solid_count(Vector2i(10 + p.size.x / 2, 5 + p.size.y / 2), p.size.x / 2), n)
