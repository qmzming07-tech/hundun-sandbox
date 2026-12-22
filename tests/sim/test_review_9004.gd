extends TestCase
## 审查 9004：初遇限制只针对剪风鳐（F1）、安全带内出手会招来反击（F2）、伤不到主角的敌人不占起手名额（F3）。

const GROUND := 64
const STEP := 1.0 / 60.0

var grid: WorldGrid
var field: CreatureField
var cult: Cultivation
var rank: RankValue
var player: Body
var full := PowerTier.of(PowerTier.Tier.FULL)


func before_each() -> void:
	# 世界要够宽：安全带左右各 96 格，带外还得留出生成距离
	grid = SimFixture.flat_grid(GROUND, WorldShape.new(16, 4))
	rank = RankValue.new(1, 1)
	cult = SimFixture.cultivation(rank)
	field = CreatureField.new(grid, SimFixture.data().table("creatures"), 99)
	player = Body.new()
	player.position = Vector2(100, GROUND - player.size.y - 0.01)
	for cy in grid.shape.height_chunks:
		for cx in grid.shape.width_chunks:
			grid.ensure_chunk(cx, cy)


func _run(seconds: float) -> int:
	var hits := 0
	for i in roundi(seconds / STEP):
		hits += field.step(STEP, player, rank, cult).size()
	return hits


## 出生点放远，主角在安全带外；所有栖息带都允许生成。
func _open_field() -> void:
	field.spawn_x = player.center().x + 256
	for i in field.defs.size():
		field.defs[i] = field.defs[i].duplicate()
	for d in field.defs:
		if d.has("encounter"):
			d.encounter = d.encounter.duplicate()
			d.encounter.zone_chance = 100
	field._surface_zones = field.def_of("creature.m01_chiji").encounter


func test_f1_grey_enemies_spawn_before_first_nest() -> void:
	_open_field()
	var vein := SimFixture.registry().index_of("tile.lingshi_vein.low")
	field.vein_tiles = {vein: true}
	for x in grid.shape.width_cells:
		grid.set_cell(x, GROUND, Cell.pack(vein, 0))
	for i in 40:
		field._try_spawn(player)
	assert_false(field.seen_nest, "没有见过甲兽")
	assert_true(field.alive_count("creature.spirit_beast") > 0, "灵化兽照常出现")
	assert_true(field.alive_count("creature.sand_crawler") > 0, "砂甲虫照常出现")


func test_f1_air_still_waits_for_nest() -> void:
	_open_field()
	for i in 40:
		field._try_spawn(player)
	assert_eq(field.alive_count("creature.m05_jianfeng"), 0, "先见甲兽再见剪风鳐")
	field.seen_nest = true
	for i in 40:
		field._try_spawn(player)
	assert_eq(field.alive_count("creature.m05_jianfeng"), 1)


## 主角站在安全带边缘，自然个体在带外。
func _edge(id: String, gap: float) -> Creature:
	field.enabled = false
	field.spawn_x = player.center().x - field._safe_radius + 0.5
	var mob := field.spawn_at(id, Vector2(player.center().x + gap, GROUND), true)
	mob.attack_cd = 0.0
	assert_true(field._safe(player.center().x))
	assert_false(field._safe(mob.body.center().x))
	return mob


func test_f2_struck_creature_fights_back_from_safe_band() -> void:
	for id: String in ["creature.m01_chiji", "creature.spirit_beast"]:
		field.clear()
		var mob := _edge(id, 6.0 if id == "creature.m01_chiji" else 2.5)
		assert_eq(_run(3.0), 0, "没招惹时不起手：" + id)
		cult.lingji = 100.0
		assert_eq(field.strike(mob.body.center(), 0.0, full, rank, cult).size(), 1)
		assert_true(mob.alive())
		assert_true(_run(5.0) > 0, "挨打后反击：" + id)


func test_f2_grudge_expires() -> void:
	var mob := _edge("creature.spirit_beast", 2.5)
	cult.lingji = 100.0
	field.strike(mob.body.center(), 0.0, full, rank, cult)
	assert_true(mob.provoked_left > 0.0)
	_run(field._provoke_time + 0.5)
	assert_eq(mob.provoked_left, 0.0)
	assert_eq(_run(4.0), 0, "记仇时间过后恢复安全带保护")


func test_f2_starved_strike_does_not_provoke() -> void:
	var mob := _edge("creature.spirit_beast", 2.5)
	cult.lingji = 0.0
	assert_true(field.strike(mob.body.center(), 0.0, full, rank, cult)[0].starved)
	assert_eq(mob.provoked_left, 0.0)


func test_f3_harmless_attackers_do_not_take_slots() -> void:
	field.enabled = false
	for i in 3:
		field.spawn_at("creature.sand_crawler", player.feet()).attack_cd = 0.0
	for i in 3:
		field.spawn_at("creature.spirit_beast", player.feet()).attack_cd = 0.0
	field.boss_warning = true
	assert_eq(_run(0.05), 0, "首领预警时谁都不起手")
	field.boss_warning = false
	var by := {}
	for h in field.step(STEP, player, rank, cult):
		by[h.creature.id] = int(by.get(h.creature.id, 0)) + 1
	assert_eq(by.get("creature.sand_crawler", 0), 3, "被位格挡下的不受名额限制")
	assert_eq(by.get("creature.spirit_beast", 0), 2, "伤得到主角的最多两只同时起手")


func test_f3_mundane_player_counts_crawlers() -> void:
	field.enabled = false
	rank = RankValue.new(0, 0)
	var crawler := field.spawn_at("creature.sand_crawler", player.feet())
	assert_true(field._threatens(crawler, rank), "凡俗主角会被砂甲虫伤到，照常计入名额")
	assert_false(field._threatens(crawler, RankValue.new(1, 1)))


## 审查 9005 F1：灵化兽按脚底中心（列 + 0.5）判断安全带。出生点在半格、跨世界接缝时两侧都不能落进带内，
## 恰好在带边的一列也要挡住。
func test_9005_vein_cave_respects_half_cell_safe_edge() -> void:
	var vein := SimFixture.registry().index_of("tile.lingshi_vein.low")
	field.vein_tiles = {vein: true}
	for x in grid.shape.width_cells:
		grid.set_cell(x, GROUND, Cell.pack(vein, 0))
	var d := field.def_of("creature.spirit_beast")
	var w := float(grid.shape.width_cells)
	for spawn: float in [250.5, 250.0, 40.5, w - 40.5]:
		field.spawn_x = spawn
		for side: float in [-1.0, 1.0]:
			# 主角站在带边外侧，生成点有一部分会落到带边附近
			player.position.x = grid.shape.wrap_xf(spawn + side * (field._safe_radius + 54.0))
			var seen := 0
			for i in 400:
				field._spawn_vein_cave(d, player)
				for c in field.creatures:
					seen += 1
					assert_false(field._safe(c.body.center().x), "出生点 %s：%s 落在安全带内" % [spawn, c.body.center().x])
				field.clear()
			assert_true(seen > 0, "带外照常生成")
