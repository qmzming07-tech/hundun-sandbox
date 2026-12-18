extends TestCase
## 敌人：生成、追击与攻击结算（低位格被挡下不扣体魄）、主角出手（凡俗一触即散、同阶按小境界差、被挡下照样耗灵机）。

const GROUND := 64

var grid: WorldGrid
var field: CreatureField
var cult: Cultivation
var rank := RankValue.new(1, 1)
var player := Body.new()
var full := PowerTier.of(PowerTier.Tier.FULL)
var low := PowerTier.of(PowerTier.Tier.RESTRAINED)


func before_each() -> void:
	grid = SimFixture.flat_grid(GROUND)
	rank = RankValue.new(1, 1)
	cult = SimFixture.cultivation(rank)
	field = CreatureField.new(grid, SimFixture.data().table("creatures"), 99)
	player = Body.new()
	player.position = Vector2(100, GROUND - player.size.y - 0.01)
	_load_around(Vector2i(100, GROUND))


func _load_around(c: Vector2i) -> void:
	for cy in range(0, grid.shape.height_chunks):
		for cx in range(0, grid.shape.width_chunks):
			grid.ensure_chunk(cx, cy)


func _run(seconds: float) -> Array:
	var hits: Array = []
	var t := 0.0
	while t < seconds:
		hits.append_array(field.step(1.0 / 60.0, player, rank, cult))
		t += 1.0 / 60.0
	return hits


func test_defs_loaded() -> void:
	assert_eq(field.defs.size(), 2)
	assert_true(field.spawn_at("creature.sand_crawler", Vector2(110, GROUND)) != null)
	assert_true(field.spawn_at("creature.nope", Vector2(110, GROUND)) == null)


func test_mundane_crawler_attack_is_guarded_and_free() -> void:
	field.enabled = false
	field.spawn_at("creature.sand_crawler", Vector2(104, GROUND))
	var l := cult.lingji
	var hits := _run(4.0)
	assert_true(hits.size() >= 1, "砂甲虫会爬过来攻击")
	for h: CreatureField.Hit in hits:
		assert_true(h.result.guarded(), "凡俗的攻击被位格挡下")
	assert_eq(cult.vitality, cult.max_vitality(), "体魄不减")
	assert_eq(cult.lingji, l, "以位格挡下别人的攻击不消耗灵机")
	assert_true(field.guarded >= 1)


func test_spirit_beast_contest_hurts() -> void:
	field.enabled = false
	field.spawn_at("creature.spirit_beast", Vector2(105, GROUND))
	var hits := _run(4.0)
	assert_true(hits.size() >= 1)
	assert_true(cult.guard < cult.max_guard() or cult.vitality < cult.max_vitality(), "同阶的灵化兽能伤到蜕凡初期（先伤护体）")
	for h: CreatureField.Hit in hits:
		assert_true(h.path != null and h.path.any_effect(), "生效的攻击沿护体 → 体魄结算")


func test_invulnerable_player_takes_no_damage() -> void:
	field.enabled = false
	field.player_invulnerable = true
	field.spawn_at("creature.spirit_beast", Vector2(105, GROUND))
	_run(4.0)
	assert_eq(cult.vitality, cult.max_vitality())
	assert_eq(cult.guard, cult.max_guard())


func test_player_dissolves_crawler_for_free() -> void:
	var c := field.spawn_at("creature.sand_crawler", Vector2(110, GROUND))
	var l := cult.lingji
	var hits := field.strike(c.body.center(), 0.0, low, rank, cult)
	assert_eq(hits.size(), 1)
	assert_true(hits[0].killed)
	assert_eq(cult.lingji, l)


func test_full_strike_hits_area_and_beast_drops_stones() -> void:
	cult.lingji = 100.0
	var b := field.spawn_at("creature.spirit_beast", Vector2(120, GROUND))
	field.spawn_at("creature.sand_crawler", Vector2(126, GROUND))
	field.spawn_at("creature.sand_crawler", Vector2(160, GROUND))
	var hits := field.strike(Vector2(122, GROUND - 1), full.dissolve_radius, full, rank, cult)
	assert_eq(hits.size(), 2, "范围外的不算")
	assert_eq(b.hp, b.max_hp - full.hit_damage)
	assert_eq(cult.lingji, 100.0 - full.supra_cost, "超凡目标按档位扣，凡俗目标零消耗")
	hits = field.strike(Vector2(122, GROUND - 1), full.dissolve_radius, full, rank, cult)
	var drops := 0
	for h: CreatureField.Hit in hits:
		if h.creature == b:
			assert_true(h.killed, "60 点生命挨两下全力")
			drops = int(h.drops.get("item.lingshi.low", 0))
	assert_true(drops >= 2 and drops <= 3)
	assert_eq(cult.item_count("item.lingshi.low"), drops)


func test_middle_rank_gets_no_bonus() -> void:
	# 设计总纲第 2 节：高位格没有额外倍率（v1 时中期打初期是 1.5 倍）
	var b := field.spawn_at("creature.spirit_beast", Vector2(120, GROUND))
	rank.sub_rank = 2
	cult.lingji = 10.0
	field.strike(b.body.center(), 0.0, low, rank, cult)
	assert_eq(b.hp, b.max_hp - low.hit_damage)


func test_starved_strike_does_nothing() -> void:
	var b := field.spawn_at("creature.spirit_beast", Vector2(120, GROUND))
	cult.lingji = 0.0
	var hits := field.strike(b.body.center(), 0.0, full, rank, cult)
	assert_true(hits[0].starved)
	assert_eq(b.hp, b.max_hp)


func test_higher_rank_creature_blocks_and_costs_once() -> void:
	var d := field.def_of("creature.spirit_beast").duplicate(true)
	d["id"] = "creature.test_rank2"
	d["rank"] = {"rank": 2, "sub_rank": 1}
	field.defs.append(d)
	var g1 := field.spawn_at("creature.test_rank2", Vector2(120, GROUND))
	field.spawn_at("creature.test_rank2", Vector2(124, GROUND))
	cult.lingji = 50.0
	var action := cult.next_action()
	var hits := field.strike(Vector2(122, GROUND - 1), full.dissolve_radius, full, rank, cult, action)
	assert_eq(cult.lingji, 50.0, "给了出手序号时，登记完（seal）才结算")
	cult.action_seal(action)
	assert_eq(hits.size(), 2)
	assert_eq(g1.hp, g1.max_hp, "越阶无效")
	assert_eq(cult.lingji, 50.0 - full.blocked_cost, "两只都挡下，这一次出手只扣一次")


func test_spawner_puts_crawlers_on_surface_offscreen() -> void:
	_run(6.0)
	assert_true(field.alive_count("creature.sand_crawler") > 0, "平地上会刷出砂甲虫")
	for c in field.creatures:
		var d := absf(grid.shape.delta_x(player.center().x, c.body.center().x))
		assert_true(d >= CreatureField.MIN_SPAWN_DIST - 20.0, "在屏幕外刷出（%f）" % d)
	assert_eq(field.alive_count("creature.spirit_beast"), 0, "没有灵石脉的地方不刷灵化兽")


func test_far_creatures_despawn() -> void:
	field.enabled = false
	field.spawn_at("creature.sand_crawler", Vector2(100 + 128, GROUND))
	player.position.x = 100
	_run(0.1)
	assert_eq(field.creatures.size(), 0)


func test_beast_spawns_near_veins() -> void:
	var vein := SimFixture.registry().index_of("tile.lingshi_vein.low")
	field.vein_tiles = {vein: true}
	# 在主角周围一圈铺灵石脉地面
	for x in range(0, grid.shape.width_cells):
		for y in range(GROUND, GROUND + 3):
			grid.set_cell(x, y, Cell.pack(vein, 0))
	var t := 0.0
	while t < 20.0 and field.alive_count("creature.spirit_beast") == 0:
		field.step(1.0 / 30.0, player, rank, cult)
		t += 1.0 / 30.0
	assert_true(field.alive_count("creature.spirit_beast") > 0)
	assert_true(field.count_veins(Vector2i(100, GROUND), 6) > 10)


## 审查 0008 F4：Hit.affected 是实际受击标志（零伤害、仅损护体、全免三组）。
func _beast_with_damage(dmg: int) -> Creature:
	var c := field.spawn_at("creature.spirit_beast", Vector2(101.2, GROUND))
	c.def = c.def.duplicate(true)
	c.def["attack_damage"] = dmg
	c.attack_cd = 0.0
	return c


func _first_hit(seconds: float = 3.0) -> CreatureField.Hit:
	var hits := _run(seconds)
	return hits[0] if not hits.is_empty() else null


func test_zero_damage_hit_is_not_affected() -> void:
	field.enabled = false
	_beast_with_damage(0)
	var h := _first_hit()
	assert_true(h != null)
	assert_true(h.result.takes_effect(), "同阶：位格允许作用")
	assert_false(h.affected, "零伤害：没有实际受击")
	assert_eq(cult.guard, cult.max_guard())
	assert_eq(cult.vitality, cult.max_vitality())


func test_guard_only_hit_is_affected() -> void:
	field.enabled = false
	_beast_with_damage(9)
	var h := _first_hit()
	assert_true(h != null and h.affected, "只伤护体也是实际受击")
	assert_true(cult.guard < cult.max_guard())
	assert_eq(cult.vitality, cult.max_vitality(), "护体未破，体魄无损")


func test_immune_hit_is_not_affected() -> void:
	field.enabled = false
	rank = RankValue.new(2, 1)
	_beast_with_damage(9)
	var h := _first_hit()
	assert_true(h != null)
	assert_true(h.result.guarded())
	assert_false(h.affected)


## 审查 0008 F1：两只敌人同一步命中，只有体魄从正值降到零的那一下算重伤，之后的命中不再结算。
func test_two_hits_same_step_knock_out_once() -> void:
	field.enabled = false
	_beast_with_damage(9)
	_beast_with_damage(9)
	cult.vitals.guard = 0.0
	cult.vitals.rebuild_left = 5.0
	cult.vitality = 1.0
	var hits := field.step(1.0 / 60.0, player, rank, cult)
	var downs := 0
	for h: CreatureField.Hit in hits:
		if h.knocked_out:
			downs += 1
	assert_eq(hits.size(), 1, "首个致命命中后本步不再结算后续命中")
	assert_eq(downs, 1)
