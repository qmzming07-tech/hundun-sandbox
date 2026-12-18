extends TestCase

const STORE_ROOT := "user://test_store_game"
## 主场景里的出手链路：全力一击（化尘队列 + 顿帧 + 拉远）、收敛逐格、力场托举放下、存档前收尾。不跑帧，直接调用。

const MainScene := preload("res://game/main.tscn")

var main: Node
var slot: SaveSlot


func before_each() -> void:
	slot = SaveSlot.new("test_power", "user://test_saves")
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


## 主角脚下若干格的地下位置
func _underground(dx: int, depth: int) -> Vector2i:
	var gen := (main.grid as WorldGrid).generator as TerrainGenerator
	var x := floori((main.body as Body).center().x) + dx
	return Vector2i(x, gen.surface_y(x) + depth)


func _settle(power: PowerController) -> void:
	for i in 120:
		main.feel.update(1.0 / 60.0)
		power.update(1.0 / 60.0, Vector2i.ZERO, main.body)
		main.scheduler.run_frame()


func test_full_strike_dissolves_area_with_feel() -> void:
	var power: PowerController = main.power
	var grid: WorldGrid = main.grid
	var c := _underground(4, 14)
	var n := power.fire_full(c)
	assert_true(n > 100, "地下一击应削掉上百格（可能挖到洞穴），实际 %d" % n)
	assert_true(main.feel.frozen(), "全力一击触发顿帧")
	assert_true(main.feel.trauma > 0.5, "触发震屏")
	assert_true(main._fx.count() > 0, "有冲击波特效")
	_settle(power)
	assert_eq(power.queue.pending(), 0)
	assert_eq(grid.get_fg(c.x, c.y), TileRegistry.AIR)
	assert_true(power.queue.dissolved >= n - power.queue.resisted)
	assert_true(power.cooldown_left == 0.0)
	_cleanup()


func test_windup_then_fire_follows_cursor() -> void:
	var power: PowerController = main.power
	power.set_tier(PowerTier.Tier.FULL)
	var c := _underground(4, 14)
	assert_true(power.begin_full(c))
	assert_false(power.begin_full(c), "蓄力中不能再次出手")
	assert_eq(power.strikes, 0, "蓄力期间还没出手")
	var target := c + Vector2i(2, 0)
	for i in 30:
		power.update(1.0 / 60.0, target, main.body)
	assert_eq(power.strikes, 1)
	assert_false(power.begin_full(c), "冷却中")
	_cleanup()


func test_restrained_break_is_zero_cost() -> void:
	var power: PowerController = main.power
	var c := _underground(3, 2)
	power.restrained_break(c)
	main.scheduler.run_frame()
	assert_eq((main.grid as WorldGrid).get_fg(c.x, c.y), TileRegistry.AIR)
	assert_eq(power.spent(), 0)
	_cleanup()


func test_lift_and_drop_and_save_restores() -> void:
	var power: PowerController = main.power
	var grid: WorldGrid = main.grid
	var c := _underground(6, 4)
	var before := grid.get_fg(c.x, c.y)
	power.toggle_lift(c, main._body_rect())
	assert_true(power.lift.holding())
	assert_eq(grid.get_fg(c.x, c.y), TileRegistry.AIR)
	assert_true(main._lift_view.visible)
	# 存档前把托举中的地形放回原处，存档里不缺方块
	main._save_game()
	assert_false(power.lift.holding())
	assert_eq(grid.get_fg(c.x, c.y), before)
	assert_false(main._lift_view.visible)
	# 再托起，搬到高空放下
	power.toggle_lift(c, main._body_rect())
	var n := power.lift.piece.count
	var sky := Vector2i(c.x, 20)
	for i in 120:
		power.update(1.0 / 60.0, sky, main.body)
	var r := power.drop_lift(main._body_rect())
	assert_eq(int(r["placed"]) + int(r["crushed"]), n)
	assert_true(int(r["placed"]) > 0)
	_cleanup()


func test_new_world_clears_pending_power() -> void:
	var power: PowerController = main.power
	power.fire_full(_underground(4, 14))
	power.toggle_lift(_underground(-8, 4), main._body_rect())
	main._new_world(99)
	assert_eq(power.queue.pending(), 0)
	assert_false(power.lift.holding())
	assert_false(main._lift_view.visible)
	_cleanup()


func test_out_of_reach_full_strike_is_denied_with_feedback() -> void:
	var power: PowerController = main.power
	power.set_tier(PowerTier.Tier.FULL)
	var msgs: Array = []
	power.message.connect(func(t: String) -> void: msgs.append(t))
	var n: int = main._fx.count()
	power.deny_out_of_reach(_underground(40, 4))
	assert_eq(power.strikes, 0)
	assert_true(main._fx.count() > n, "超出距离时有红圈提示")
	assert_eq(msgs.size(), 1)
	assert_true(str(msgs[0]).contains("超出出手距离"))
	assert_true(PowerTier.of(PowerTier.Tier.FULL).reach > PowerTier.of(PowerTier.Tier.FULL).dissolve_radius + 6.0,
		"全力档出手距离要明显大于范围半径")
	_cleanup()


func test_drop_crush_counts_and_shows_fx() -> void:
	var power: PowerController = main.power
	var grid: WorldGrid = main.grid
	var c := _underground(6, 6)
	power.toggle_lift(c, main._body_rect())
	var n := power.lift.piece.count
	# 不移动直接按偏移放进地里：先把托举位置挪到下方 3 格（压进岩层）
	power._lift_px += Vector2(0, 3 * TileSetFactory.TILE_PX)
	var before: int = main._fx.count()
	var r := power.drop_lift(main._body_rect())
	assert_true(int(r["crushed"]) > 0)
	assert_eq(power.lift.crushed, int(r["crushed"]), "碾碎的格数单独计数")
	assert_true(main._fx.count() >= before + int(r["crushed"]), "每个碾碎的格子都有崩解特效")
	assert_eq(int(r["placed"]) + int(r["crushed"]), n)
	_cleanup()


func test_sky_bodies_do_not_slide_when_zooming() -> void:
	var bd: Backdrop = main._backdrop
	bd.set_view(Vector2(30000, 4000), 1.0, Vector2(1280, 720))
	var a := bd.body_shift(1.0)
	bd.set_view(Vector2(30000, 4000), 0.7, Vector2(1280, 720))
	assert_eq(bd.body_shift(1.0), a, "全力一击拉远镜头时日月不横移")
	_cleanup()
