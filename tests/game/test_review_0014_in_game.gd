extends TestCase
## 审查 0014 的回归（主场景）：
## F2 存档不提前完成未到时的采集，反复存档、读档后不凭空多出产物或额度；
## F3 读档时旧队列的预留额度不退给新读入的角色，读档失败时什么都不变；
## F4 全力档预览与真实出手共用下一击种子，多次预览、取消蓄力、连续两击都逐格一致。

const STORE_ROOT := "user://test_store_review_0014"
const MainScene := preload("res://game/main.tscn")
const STONE := "item.lingshi.low"

var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


func _underground(dx: int, depth: int) -> Vector2i:
	var gen := (main.grid as WorldGrid).generator as TerrainGenerator
	var x := floori((main.body as Body).center().x) + dx
	return Vector2i(x, gen.surface_y(x) + depth)


func _vein() -> int:
	return (main.grid as WorldGrid).registry.index_of("tile.lingshi_vein.low")


func _put_veins(cells: Array[Vector2i]) -> void:
	for c in cells:
		(main.grid as WorldGrid).set_cell(c.x, c.y, Cell.pack(_vein(), 0))


func _row(n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var base := _underground(3, 6)
	for i in n:
		out.append(base + Vector2i(i, 0))
	return out


## 用了额度、要过一会儿才到时的作业（化尘波很慢的收敛档）
func _reserve_slow(center: Vector2i) -> void:
	var cells: Array[Vector2i] = []
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			cells.append(center + Vector2i(dx, dy))
	_put_veins(cells)
	var t := PowerTier.of(PowerTier.Tier.RESTRAINED)
	t.dissolve_radius = 2.0
	t.wave_speed = 0.5
	(main.power as PowerController).queue.strike(center, t)


func test_save_does_not_complete_queued_mining() -> void:
	var power: PowerController = main.power
	var cult: Cultivation = main.cultivation
	cult.lingji = 100.0
	cult.quota.value = 0.0
	var cells := _row(8)
	_put_veins(cells)
	for c in cells:
		power.restrained_break(c)
	main.scheduler.run_until_idle()
	assert_eq(power.queue.pending(), 8)
	var stones := cult.item_count(STONE)
	for i in 3:
		main._save_game()
	assert_eq(power.queue.pending(), 8, "反复存档也不提前完成")
	assert_eq(cult.item_count(STONE), stones, "灵石没有凭空出现")
	assert_eq(cult.lingji, 100.0, "灵机没有提前扣")
	for c in cells:
		assert_eq((main.grid as WorldGrid).get_fg(c.x, c.y), _vein(), "原块还在")
	# 重开：作业不存在，原块仍在，额度仍为 0（不能靠存读档刷新）
	assert_true(main._load_game())
	assert_eq(power.queue.pending(), 0)
	assert_eq(cult.item_count(STONE), stones)
	assert_eq(cult.quota.value, 0.0)
	for c in cells:
		assert_eq((main.grid as WorldGrid).get_fg(c.x, c.y), _vein(), "读档后原块还在")
	_cleanup()


func test_save_failure_keeps_queue() -> void:
	var power: PowerController = main.power
	var cult: Cultivation = main.cultivation
	main._save_game()
	var saved: Dictionary = main.store.read("characters", main.character_id)
	cult.quota.value = 0.0
	var stones := cult.item_count(STONE)
	var cells := _row(4)
	_put_veins(cells)
	for c in cells:
		power.restrained_break(c)
	main.scheduler.run_until_idle()
	# 让世界掉落读不回来 → 存档失败；队列、额度、库里的档都不受影响
	var drops: WorldDrops = main.session.world_drops
	var e := drops.add(_underground(0, -3), STONE, 1)
	assert_true(e != null)
	e.items["item.not_exist"] = 1
	main._save_game()
	assert_eq(power.queue.pending(), 4)
	assert_eq(cult.quota.value, 0.0)
	assert_eq(cult.item_count(STONE), stones, "没有凭空完成")
	assert_eq(main.store.read("characters", main.character_id), saved, "失败的存档没有提交")
	_cleanup()


func test_reload_does_not_refund_old_reservations_to_loaded_character() -> void:
	var cult: Cultivation = main.cultivation
	cult.quota.value = 0.25
	main._save_game()
	cult.quota.value = cult.quota.max_value
	_reserve_slow(_underground(2, 10))
	assert_true((main.power as PowerController).queue.reserved_quota() > 0)
	assert_true(main._load_game())
	assert_eq(cult.quota.value, 0.25, "额度精确等于存档值")
	assert_eq((main.power as PowerController).queue.pending(), 0)
	_cleanup()


func test_saved_quota_includes_refund_of_future_jobs() -> void:
	var cult: Cultivation = main.cultivation
	cult.quota.value = cult.quota.max_value
	_reserve_slow(_underground(2, 10))
	var power: PowerController = main.power
	main._save_game()
	var done := int(cult.item_count(STONE))
	var reserved := power.queue.reserved_quota()
	assert_true(reserved > 0)
	var expect := cult.quota.value + float(reserved)
	assert_true(main._load_game())
	assert_eq(cult.quota.value, expect, "存档按未执行作业退还额度写")
	assert_eq(int(cult.item_count(STONE)), done, "执行过的照常保留，未执行的没有凭空出现")
	_cleanup()


func test_failed_load_changes_nothing() -> void:
	var cult: Cultivation = main.cultivation
	main._save_game()
	cult.quota.value = 5.0
	_reserve_slow(_underground(2, 10))
	var power: PowerController = main.power
	var pending := power.queue.pending()
	var quota := cult.quota.value
	assert_false(main._enter(main.character_id, "w_missing"))
	assert_eq(power.queue.pending(), pending, "读档失败：旧队列不动")
	assert_eq(cult.quota.value, quota, "读档失败：额度不动")
	_cleanup()


## 队列里登记的格子（可视坐标）
func _queued_cells(q: DissolveQueue) -> Dictionary:
	var out := {}
	for job: Array in q._scheduled + q._ready:
		out[Vector2i(int(job[1]), int(job[2]))] = true
	return out


func _preview_cells(center: Vector2i, seed: int) -> Dictionary:
	var grid: WorldGrid = main.grid
	var full := PowerTier.of(PowerTier.Tier.FULL)
	var pat := BlastPattern.disc(full.dissolve_radius, full.wave_speed, full.edge_jitter, seed)
	var out := {}
	for o: Vector2i in pat.offsets:
		var c := center + o
		if grid.shape.in_bounds_y(c.y) and grid.get_fg(c.x, c.y) != TileRegistry.AIR:
			out[c] = true
	return out


## 找一个“用当前种子与下一击种子预览出来格数不同”的位置，这样测试能分辨预览用错了种子
func _discriminating_center(seed: int, from_dx: int) -> Vector2i:
	for k in 40:
		var c := _underground(from_dx + k * 3, 12 + (k % 5))
		if _preview_cells(c, seed).size() != _preview_cells(c, seed - 1).size():
			return c
	fail("找不到能区分种子的位置")
	return Vector2i.ZERO


func test_full_preview_matches_actual_strike() -> void:
	var power: PowerController = main.power
	power.set_tier(PowerTier.Tier.FULL)
	var full := PowerTier.of(PowerTier.Tier.FULL)
	for k in 2:   # 连续两击
		var s0 := power.next_strike_seed(full)
		var c := _discriminating_center(s0, 4 + k * 60)
		# 多次预览不推进种子
		var p := {}
		for i in 3:
			p = power.preview(c)
			power.preview_text(c)
		assert_eq(power.next_strike_seed(full), s0, "预览只读")
		# 取消蓄力（换档）也不推进
		power.cooldown_left = 0.0
		assert_true(power.begin_full(c))
		power.set_tier(PowerTier.Tier.FULL)
		assert_eq(power.next_strike_seed(full), s0, "取消蓄力不推进种子")
		assert_eq(power.preview(c), p, "取消蓄力后预览不变")
		var want := _preview_cells(c, s0)
		assert_eq(int(p["cells"]), want.size(), "第 %d 击：预览格数" % (k + 1))
		power.queue.clear()
		power.fire_full(c)
		assert_eq(_queued_cells(power.queue), want, "第 %d 击：预览范围逐格等于实际登记" % (k + 1))
		assert_eq(int(p["cells"]), power.queue.pending(), "第 %d 击：预览格数 = 实际登记" % (k + 1))
		assert_eq(power.next_strike_seed(full), s0 + 1, "出手后才推进")
		power.queue.flush()
		power.cooldown_left = 0.0
	_cleanup()


func test_restrained_preview_uses_strike_seed() -> void:
	var power: PowerController = main.power
	assert_eq(power.next_strike_seed(PowerTier.of(PowerTier.Tier.RESTRAINED)), 0, "收敛档逐格开采固定种子 0")
	_cleanup()
