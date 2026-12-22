extends TestCase

const STORE_ROOT := "user://test_store_game"
## 主场景里的阶段 3 链路：灵机池接进出手、灵石脉收取与炼化、修炼突破、敌人攻击被位格挡下、重伤、存读档。不跑帧，直接调用。

const MainScene := preload("res://game/main.tscn")

var main: Node
var slot: SaveSlot


func before_each() -> void:
	slot = SaveSlot.new("test_cultivation", "user://test_saves")
	slot.remove()
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	slot.remove()
	main.store.remove_all()


func _underground(dx: int, depth: int) -> Vector2i:
	var gen := (main.grid as WorldGrid).generator as TerrainGenerator
	var x := floori((main.body as Body).center().x) + dx
	return Vector2i(x, gen.surface_y(x) + depth)


func _tile(id: String) -> int:
	return (main.registry as TileRegistry).index_of(id)


func test_cultivation_ready_at_start() -> void:
	var c: Cultivation = main.cultivation
	assert_true(c != null)
	assert_eq(c.conversion, 0.5)
	assert_true(c.rank == main.player_rank, "修行与出手共用同一份位格")
	assert_true(main.power.queue.cultivation == c)
	assert_eq(main._rank_text(), "蜕凡初期")
	_cleanup()


func test_restrained_vein_costs_and_collects_stone() -> void:
	var c: Cultivation = main.cultivation
	var cell := _underground(3, 2)
	(main.grid as WorldGrid).set_cell(cell.x, cell.y, Cell.pack(_tile("tile.lingshi_vein.low"), 0))
	var before := c.lingji
	main.power.restrained_break(cell)
	main.power.queue.flush()
	assert_eq((main.grid as WorldGrid).get_fg(cell.x, cell.y), TileRegistry.AIR)
	assert_eq(c.lingji, before - 1.0)
	assert_eq(c.item_count("item.lingshi.low"), 1)
	_cleanup()


func test_full_strike_on_seal_costs_once() -> void:
	var c: Cultivation = main.cultivation
	var g: WorldGrid = main.grid
	var center := _underground(4, 16)
	var seal := _tile("tile.dimai_seal_rock")
	for y in range(center.y - 13, center.y + 14):
		for x in range(center.x - 13, center.x + 14):
			g.set_cell(x, y, Cell.pack(seal, 0))
	c.lingji = 50.0
	main.power.fire_full(center)
	main.power.queue.flush()
	assert_true(main.power.queue.resisted > 100)
	assert_eq(c.lingji, 50.0 - PowerTier.of(PowerTier.Tier.FULL).blocked_cost, "被挡下的全力一击只扣一次")
	_cleanup()


func test_refine_then_cultivate_to_breakthrough() -> void:
	var c: Cultivation = main.cultivation
	c.lingji = 0.0
	c.add_item("item.lingshi.low", 3)
	var stone: Dictionary = main.data.entry("item.lingshi.low")
	for i in 200:
		c.refine_step(1.0 / 60.0, stone)
	# 一块回 80；第二块的 80 灵机池接不住（容量 120），不炼
	assert_eq(c.item_count("item.lingshi.low"), 2)
	assert_eq(c.lingji, c.refine_gain(stone))
	c.set_conversion(0.899)
	c.lingji = c.capacity()
	for i in 600:
		c.convert_step(1.0 / 60.0)
	assert_eq(main.player_rank.sub_rank, 2, "突破到中期")
	assert_true(main.power.queue.actor_rank.sub_rank == 2, "出手的位格同步提升")
	assert_eq(main._rank_text(), "蜕凡中期")
	_cleanup()


func test_crawler_attack_guarded_without_cost() -> void:
	var f: CreatureField = main.creatures
	f.enabled = false
	var b: Body = main.body
	f.spawn_at("creature.sand_crawler", b.feet() + Vector2(1.5, 0))
	var c: Cultivation = main.cultivation
	var l := c.lingji
	for i in 180:
		main._physics_process(1.0 / 60.0)
	assert_true(main.player_guarded >= 1, "砂甲虫贴身会攻击")
	assert_eq(main.player_hurt, 0)
	assert_eq(c.vitality, c.max_vitality())
	assert_eq(c.lingji, l, "以位格挡下不耗灵机")
	_cleanup()


func test_knockout_returns_to_spawn_and_keeps_half() -> void:
	var c: Cultivation = main.cultivation
	var b: Body = main.body
	c.lingji = 100.0
	var spawn := b.position
	b.position.x += 30.0
	main._knockout("creature.spirit_beast")
	assert_eq(c.lingji, 50.0, "B3 默认死亡损失一半")
	assert_eq(c.vitality, c.max_vitality())
	assert_true(absf(b.position.x - spawn.x) < 0.01, "回到出生点")
	assert_eq(main.knockouts, 1)
	_cleanup()


func test_save_and_load_keeps_cultivation() -> void:
	var c: Cultivation = main.cultivation
	c.set_conversion(0.72)
	c.lingji = 0.0
	c.gain(150.0)
	c.add_item("item.lingshi.low", 7)
	main._save_game()
	c.set_conversion(0.5)
	c.lingji = 1.0
	c.inventory.reset()
	assert_true(main._load_game())
	assert_true(absf(c.conversion - 0.72) < 1e-6)
	assert_eq(c.lingji, 150.0)
	assert_eq(c.item_count("item.lingshi.low"), 7)
	_cleanup()


func test_holding_on_seal_rock_charges_once() -> void:
	# 阶段 3 试玩反馈 bug 1：收敛档按住左键停在一格封岩上，每帧都算一次新的出手
	var c: Cultivation = main.cultivation
	var cell := _underground(2, 3)
	(main.grid as WorldGrid).set_cell(cell.x, cell.y, Cell.pack(_tile("tile.dimai_seal_rock"), 0))
	c.lingji = 100.0
	main._hover_cell = cell
	main._break_stroke.press_at(cell)
	Input.action_press("break_block")
	for i in 60:
		main._handle_edit_input()
		main.power.queue.flush()
	Input.action_release("break_block")
	main._handle_edit_input()
	assert_eq(main.power.queue.resisted, 1, "按住一秒只算一次出手")
	assert_eq(c.lingji, 99.0, "只扣一次")
	_cleanup()


func test_holding_on_spirit_beast_hits_once() -> void:
	var f: CreatureField = main.creatures
	f.enabled = false
	var b: Body = main.body
	var beast := f.spawn_at("creature.spirit_beast", b.feet() + Vector2(4, 0))
	var cell := Vector2i(beast.body.center().floor())
	main._hover_cell = cell
	main._break_stroke.press_at(cell)
	Input.action_press("break_block")
	for i in 60:
		main._handle_edit_input()
	Input.action_release("break_block")
	main._handle_edit_input()
	assert_eq(beast.hp, beast.max_hp - PowerTier.of(PowerTier.Tier.RESTRAINED).hit_damage, "按住不动只打一下")
	_cleanup()


func test_breakthrough_message_not_overwritten() -> void:
	# 阶段 3 试玩反馈 bug 2：按住 X 越过 90% 时，突破提示马上被“已到上限”盖掉
	var c: Cultivation = main.cultivation
	var b: Body = main.body
	c.set_conversion(0.899)
	c.lingji = c.capacity()
	b.velocity = Vector2.ZERO
	b.on_floor = true
	main._refresh_status_hud(1.0 / 60.0)
	Input.action_press("cultivate")
	for i in 240:
		main._update_cultivation(1.0 / 60.0)
		main._message_lock = maxf(0.0, main._message_lock - 1.0 / 60.0)
	Input.action_release("cultivate")
	assert_eq(main.player_rank.sub_rank, 2)
	assert_true(str(main._message).begins_with("突破"), "实际提示：%s" % main._message)
	assert_true(main._cult_hud.banner_left > 0.0, "屏幕中央的大字")
	assert_eq(main.activity, "")
	assert_eq(c.lingji, c.capacity(), "按住不放也不会把刚回满的灵机又投进去")
	assert_eq(main._cult_hud._banner_detail.text, "灵机上限 240 → 600\n体魄上限 100 → 250\n护体上限 80 → 200")
	var hud: StatusHud = main._status_hud
	assert_eq(hud.bar_width(), StatusHud.BAR_W_MIN, "突破前的长度")
	for i in 120:
		main._refresh_status_hud(1.0 / 60.0)
	assert_true(hud.bar_width() > StatusHud.BAR_W_MIN + 10.0, "突破后状态条变长")
	# 到 99%：松开再按，明确提示外物已至极限、需寻得一点真
	c.set_conversion_bp(9900)
	main._update_cultivation(1.0 / 60.0)
	main._message_lock = 0.0
	Input.action_press("cultivate")
	main._update_cultivation(1.0 / 60.0)
	Input.action_release("cultivate")
	assert_true(str(main._message).contains("一点真"), main._message)
	assert_eq(c.conversion_bp, 9900)
	_cleanup()


func test_first_contest_hit_explains_once() -> void:
	var f: CreatureField = main.creatures
	f.enabled = false
	var b: Body = main.body
	f.spawn_at("creature.spirit_beast", b.feet() + Vector2(2.5, 0))
	for i in 300:
		main._physics_process(1.0 / 60.0)
	assert_true(main.player_hurt >= 1)
	assert_true(main._contest_hint_shown)
	_cleanup()


## 审查 0008 F4：表现层只看 Hit.affected。零效命中（位格允许作用但伤害为 0）不闪红、不震屏、不击退。
func _attack_hit(src: RankValue, dmg: int, affected: bool) -> CreatureField.Hit:
	var f: CreatureField = main.creatures
	var h := CreatureField.Hit.new()
	h.creature = f.spawn_at("creature.spirit_beast", (main.body as Body).feet() + Vector2(2.0, 0))
	h.result = CombatRule.resolve(src, (main.cultivation as Cultivation).rank, dmg)
	h.affected = affected
	return h


func test_zero_effect_hit_gives_no_hurt_feedback() -> void:
	var b: Body = main.body
	b.velocity = Vector2.ZERO
	var h := _attack_hit(RankValue.new(1, 1), 0, false)
	assert_true(h.result.takes_effect(), "同阶：位格允许作用")
	main._on_player_attacked(null, h)
	assert_eq(main.player_hurt, 0, "零效命中不算受伤")
	assert_eq(b.velocity, Vector2.ZERO, "零效命中不击退")
	_cleanup()


func test_guard_only_hit_gives_hurt_feedback() -> void:
	var b: Body = main.body
	b.velocity = Vector2.ZERO
	main._on_player_attacked(null, _attack_hit(RankValue.new(1, 1), 9, true))
	assert_eq(main.player_hurt, 1, "只伤护体也算实际受击")
	assert_ne(b.velocity, Vector2.ZERO, "实际受击有击退")
	_cleanup()


func test_immune_hit_only_shows_guard_hint() -> void:
	var b: Body = main.body
	b.velocity = Vector2.ZERO
	main._on_player_attacked(null, _attack_hit(RankValue.new(0, 0), 9, false))
	assert_eq(main.player_hurt, 0)
	assert_eq(main.player_guarded, 1, "保留位格免疫提示")
	assert_eq(b.velocity, Vector2.ZERO)
	_cleanup()


func test_stone_grade_key_switches_refine_and_condense() -> void:
	var c: Cultivation = main.cultivation
	assert_eq(Array(main._stone_ids), ["item.lingshi.low", "item.lingshi.mid", "item.lingshi.high"], "按位格从低到高")
	var ev := InputEventAction.new()
	ev.action = "stone_grade"
	ev.pressed = true
	main._unhandled_input(ev)
	assert_eq(str(main.player.refine_item["id"]), "item.lingshi.mid")
	assert_eq(str(main.player.condense_item["id"]), "item.lingshi.mid")
	assert_true(main._no_room_text().contains("超过现在的灵机上限"), "初期上限接不住中品，说清楚原因")
	c.set_conversion_bp(9900)
	assert_true(main._no_room_text().contains("余量"))
	main._unhandled_input(ev)
	main._unhandled_input(ev)
	assert_eq(str(main.player.refine_item["id"]), "item.lingshi.low", "绕回下品")
	_cleanup()


func test_old_save_over_new_capacity_is_clipped_and_told() -> void:
	var c: Cultivation = main.cultivation
	c.set_conversion_bp(8000)
	main._save_game()
	var doc: Dictionary = main.store.read("characters", main.character_id)
	doc["version"] = 8
	doc["cultivation"]["lingji"] = 480.0   # 旧曲线 80% 时上限正是 480
	assert_eq(main.store.commit({"characters": {main.character_id: {"doc": doc, "name": "旧档"}}}), "")
	assert_true(main._load_game())
	assert_eq(c.lingji, 210.0, "收到新上限")
	assert_true(str(main._message).contains("270"), main._message)
	_cleanup()


## 审查 0048 F1：真实按键链路。按住 Z 快凝成下品时连按 N 切到上品，不能靠旧进度立刻得到上品
func test_grade_key_while_condensing_restarts() -> void:
	main.creatures.enabled = false
	var c: Cultivation = main.cultivation
	c.set_conversion_bp(9900)
	c.lingji = c.capacity()
	main.player.body.velocity = Vector2.ZERO
	main.player.body.on_floor = true
	var ev := InputEventAction.new()
	ev.action = "stone_grade"
	ev.pressed = true
	Input.action_press("condense")
	for i in 119:
		main._update_cultivation(1.0 / 60.0)
	main._unhandled_input(ev)
	main._unhandled_input(ev)
	for i in 300:
		main._update_cultivation(1.0 / 60.0)
	assert_eq(c.item_count("item.lingshi.high"), 0, "五秒还凝不成上品")
	assert_eq(c.condensed_spent_total, 0.0)
	for i in 185:
		main._update_cultivation(1.0 / 60.0)
	Input.action_release("condense")
	main._update_cultivation(1.0 / 60.0)
	assert_eq(c.item_count("item.lingshi.high"), 1, "满八秒凝成一枚")
	assert_eq(c.item_count("item.lingshi.low"), 0)
	_cleanup()


## 审查 0048 F4：越界修为的坏档读不进来，运行中的角色与库里的原档都不变
func test_out_of_range_save_is_refused_without_side_effects() -> void:
	var c: Cultivation = main.cultivation
	c.set_conversion_bp(7000)
	assert_true(main._save_game())
	var doc: Dictionary = main.store.read("characters", main.character_id)
	doc["cultivation"]["conversion_bp"] = 9999
	assert_eq(main.store.commit({"characters": {main.character_id: {"doc": doc, "name": "坏档"}}}), "")
	var raw := JSON.stringify(main.store.read("characters", main.character_id))
	c.lingji = 55.0
	var before := [c.to_dict(), c.inventory.to_dict(), main.character_id, main.world_id, main.body.position]
	var grid: WorldGrid = main.grid
	assert_false(main._load_game())
	assert_false(main._load_character_only(main.character_id))
	assert_true(str(main._message).contains("合法范围"), main._message)
	assert_eq([c.to_dict(), c.inventory.to_dict(), main.character_id, main.world_id, main.body.position], before)
	assert_true(main.grid == grid, "世界没有被换掉")
	main.store.reload()
	assert_eq(JSON.stringify(main.store.read("characters", main.character_id)), raw, "原档没有被改写")
	_cleanup()


## 修行粒子接进主场景：过程中有粒子；突破收、停之后才震屏；演出中保持打坐，一走动就放手；传送后清空。
func test_cultivation_fx_in_game() -> void:
	var c: Cultivation = main.cultivation
	var b: Body = main.body
	b.velocity = Vector2.ZERO
	b.on_floor = true
	main._player_view.on_floor = true
	var d: CultivationFxDriver = main._cult_fx
	main.player.activity = "convert"
	c.set_conversion_bp(5000)
	assert_eq(CultivationFxDriver.gate_progress(c), 0.0)
	for i in 60:
		d.update(1.0 / 60.0, false)
	assert_true(d.fx.particle_count() > 0, "修炼时有粒子")
	main.player.stop_activity()
	main._on_broke_through({"new_sub_rank": 2, "before": c.maxes(), "after": c.maxes()})
	assert_true(d.fx.breaking())
	assert_eq(main.feel.trauma, 0.0, "收与停的时候不震屏")
	assert_eq(d.shown_activity(""), "convert", "演出中保持打坐")
	assert_eq(d.shown_activity("absorb"), "absorb", "主动做别的不拦")
	b.velocity = Vector2(10, 0)
	assert_eq(d.shown_activity(""), "", "走动就起身")
	b.velocity = Vector2.ZERO
	for i in ceili(d.fx.release_time() * 60.0) + 1:
		d.update(1.0 / 60.0, false)
	assert_true(main.feel.trauma > 0.0, "爆发时震屏")
	main._after_teleport()
	assert_eq(d.fx.particle_count(), 0)
	assert_false(d.fx.breaking())
	assert_eq(main._renderer.modulate, Color.WHITE, "压暗复原")
	c.set_conversion_bp(9900)
	assert_eq(CultivationFxDriver.gate_progress(c), 1.0)
	_cleanup()


## 埋在土里的灵石脉从正上方的地面冒气，露头的从露头处；跨接缝时粒子跟着平移。
func test_cultivation_fx_veins_and_seam() -> void:
	var d: CultivationFxDriver = main._cult_fx
	main._player_view.position = (main.body as Body).position * 16.0
	d.update(1.0 / 60.0, false)
	var cell := _underground(3, 1)
	(main.grid as WorldGrid).set_cell(cell.x, cell.y, Cell.pack(_tile("tile.lingshi_vein.low"), 0))
	var found := d.find_veins(6)
	assert_true(found.size() >= 1)
	for p in found:
		assert_false(d.solid_at(p + Vector2(0, -2)), "从看得见的地方冒出来")
	var fx := CultivationFx.new()
	fx.wrap_px = 1000.0
	fx.core = Vector2(990, 100)
	fx.feet_y = 120.0
	fx.activity = "absorb"
	for i in 30:
		fx.advance(1.0 / 60.0)
	fx.activity = ""
	fx.core.x = 5.0
	fx.advance(1.0 / 60.0)
	for s in fx._strands:
		assert_true(absf(s.a.x - 5.0) < 250.0, "跨接缝后仍在身边")
	fx.free()
	_cleanup()
