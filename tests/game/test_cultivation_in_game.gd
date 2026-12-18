extends TestCase
## 主场景里的阶段 3 链路：灵机池接进出手、灵石脉收取与炼化、修炼突破、敌人攻击被位格挡下、重伤、存读档。不跑帧，直接调用。

const MainScene := preload("res://game/main.tscn")

var main: Node
var slot: SaveSlot


func before_each() -> void:
	slot = SaveSlot.new("test_cultivation", "user://test_saves")
	slot.remove()
	main = MainScene.instantiate()
	main.slot = slot
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	slot.remove()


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
	assert_eq(c.item_count("item.lingshi.low"), 1)
	assert_eq(c.lingji, 20.0)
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
	assert_eq(c.lingji, 50.0)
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
	c.items = {}
	assert_true(main._load_game())
	assert_true(absf(c.conversion - 0.72) < 1e-6)
	assert_eq(c.lingji, 150.0)
	assert_eq(c.item_count("item.lingshi.low"), 7)
	_cleanup()
