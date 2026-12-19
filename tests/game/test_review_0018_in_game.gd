extends TestCase
## 审查 0018 回归（主场景建造模式）：
## F3 换材料、换蓝图、切镜像后待确认计划按当前选择重算；
## F4 确认时按计划自己的点（起点、终点、移动目标、蓝图原点）检查角色当前距离，人走远了不扣不写；
## F5 换世界、读档成功后清掉拖动、移动第二步与待确认计划，读档失败保持原状。

const STORE_ROOT := "user://test_store_review_0018"
const MainScene := preload("res://game/main.tscn")
const BRICK := "item.rock_brick"
const SAND := "item.weathered_sand"

var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)
	var inv: Inventory = main.cultivation.inventory
	inv.reset()


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


func _sky() -> Vector2i:
	return Vector2i(main.body.center().floor()) + Vector2i(3, -8)


func _inv() -> Inventory:
	return main.cultivation.inventory


func _tool(t: int, item: String = BRICK) -> BuildMode:
	var bm: BuildMode = main._build
	if not bm.active():
		bm.toggle()
	while bm.tool != t:
		bm.cycle_tool()
	bm.item_index = bm.items.find(item)
	return bm


func _drag(bm: BuildMode, a: Vector2i, b: Vector2i) -> void:
	bm.press(a)
	bm.update(b)
	bm.release(b)


func _tile(item: String) -> int:
	return main.session.place_tiles[item]


func _shift_body(dx: float) -> void:
	main.body.position.x = main.grid.shape.wrap_xf(main.body.position.x + dx)


# ---- F3 ----

func test_changing_material_after_preview_builds_the_new_material() -> void:
	_inv().add(BRICK, 3)
	_inv().add(SAND, 3)
	var bm := _tool(BuildMode.T.LINE, SAND)
	var o := _sky()
	_drag(bm, o, o + Vector2i(2, 0))
	assert_eq(bm.pending.cost, {SAND: 3})
	# 光标不动，按 Q 一直换到岩砖
	while bm.item() != BRICK:
		bm.cycle_item()
	assert_eq(bm.pending.item_id, BRICK, "待确认计划跟着换材料")
	assert_eq(bm.pending.cost, {BRICK: 3}, "显示的花费也跟着换")
	bm.press(o + Vector2i(9, 9))
	assert_eq(_inv().count(BRICK), 0, "扣的是岩砖")
	assert_eq(_inv().count(SAND), 3, "砂岩没动")
	for i in 3:
		assert_eq(main.grid.get_fg(o.x + i, o.y), _tile(BRICK), "逐格铺的是岩砖")
	_cleanup()


func test_changing_blueprint_and_mirror_after_preview() -> void:
	var book: BlueprintBook = main.player.blueprints
	book.put(Blueprint.capture("左", {Vector2i(0, 0): "tile.ruin_brick", Vector2i(1, 0): "tile.weathered_sand"}))
	book.put(Blueprint.capture("单", {Vector2i(0, 0): "tile.weathered_sand"}))
	_inv().add(BRICK, 2)
	_inv().add(SAND, 2)
	var bm := _tool(BuildMode.T.PASTE)
	bm.bp_index = 0
	var o := _sky()
	bm.update(o)
	assert_eq(bm.pending.cost, {BRICK: 1, SAND: 1})
	bm.cycle_item()   # 换到“单”
	assert_eq(bm.pending.blueprint.name, "单", "待确认计划换成当前蓝图")
	assert_eq(bm.pending.cost, {SAND: 1})
	bm.cycle_item()   # 回到“左”
	bm.toggle_mirror()
	assert_true(bm.pending.mirror, "镜像写进待确认计划")
	bm.press(o)
	# 镜像后砖在右、砂在左（左右对调，原点不变）
	assert_eq(_inv().count(BRICK), 1)
	assert_eq(_inv().count(SAND), 1)
	var bp: Blueprint = book.items[0]
	var placed := bp.placed_at(o, true)
	for c: Vector2i in placed:
		assert_eq(main.grid.get_fg(c.x, c.y), main.registry.index_of(str(placed[c])), "按镜像落块 %s" % c)
	assert_eq(main.grid.get_fg(o.x, o.y), _tile(SAND), "镜像后原点处是砂岩")
	assert_eq(main.grid.get_fg(o.x + 1, o.y), _tile(BRICK))
	_cleanup()


# ---- F4 ----

func test_confirm_after_walking_away_does_nothing() -> void:
	_inv().add(BRICK, 3)
	var bm := _tool(BuildMode.T.LINE)
	var o := _sky()
	_drag(bm, o, o + Vector2i(2, 0))
	assert_true(bm.pending != null and bm.pending.error == "")
	_shift_body(60.0)
	var near := Vector2i(main.body.center().floor()) + Vector2i(1, -4)
	var near_before: int = main.grid.get_cell(near.x, near.y)
	bm.press(near)   # 新位置附近点一下
	assert_eq(_inv().count(BRICK), 3, "不扣料")
	for i in 3:
		assert_eq(main.grid.get_fg(o.x + i, o.y), TileRegistry.AIR, "远处不落块")
	assert_eq(main.grid.get_cell(near.x, near.y), near_before, "点击处也不落块")
	# 走回来再点确认就能建
	_shift_body(-60.0)
	bm.press(o + Vector2i(40, 40))
	assert_eq(_inv().count(BRICK), 0, "走回来后确认生效（点在哪里都只执行这份计划）")
	_cleanup()


func test_drag_start_must_still_be_in_reach_on_release() -> void:
	_inv().add(BRICK, 5)
	var bm := _tool(BuildMode.T.LINE)
	var o := _sky()
	bm.press(o)
	_shift_body(50.0)
	var end := Vector2i(main.body.center().floor()) + Vector2i(2, -4)
	bm.update(end)
	bm.release(end)
	assert_eq(bm.pending, null, "起点已超出建造距离，整次拖动作废")
	bm.press(end)
	assert_eq(_inv().count(BRICK), 5)
	_cleanup()


func test_move_target_and_paste_origin_are_checked_on_confirm() -> void:
	var o := _sky()
	main.grid.place_cell(o.x, o.y, _tile(BRICK))
	var bm := _tool(BuildMode.T.MOVE)
	_drag(bm, o, o)
	bm.update(o + Vector2i(1, -1))
	assert_true(bm.pending != null and bm.pending.error == "", "移动预览")
	_shift_body(60.0)
	bm.press(Vector2i(main.body.center().floor()))
	assert_eq(main.grid.get_fg(o.x, o.y), _tile(BRICK), "人走远了：移动不执行")
	assert_eq(main.grid.get_fg(o.x + 1, o.y - 1), TileRegistry.AIR)
	_shift_body(-60.0)
	bm.cancel()
	main.player.blueprints.put(Blueprint.capture("一", {Vector2i(0, 0): "tile.ruin_brick"}))
	_inv().add(BRICK, 1)
	bm = _tool(BuildMode.T.PASTE)
	var at := o + Vector2i(0, -3)
	bm.update(at)
	_shift_body(60.0)
	bm.press(at)
	assert_eq(_inv().count(BRICK), 1, "蓝图原点超出距离：不扣")
	assert_eq(main.grid.get_fg(at.x, at.y), TileRegistry.AIR)
	_cleanup()


func test_confirm_near_across_seam_still_works() -> void:
	# 角色站在接缝左侧，计划画在接缝右侧（可视坐标超出宽度）：按环形最短距离仍在范围内
	var w: int = main.grid.shape.width_cells
	main.body.position.x = w - 2.0
	_inv().add(BRICK, 2)
	var bm := _tool(BuildMode.T.LINE)
	var o := Vector2i(w + 1, int(main.body.center().y) - 6)
	_drag(bm, o, o + Vector2i(1, 0))
	bm.press(o)
	assert_eq(_inv().count(BRICK), 0, "跨接缝近距离确认照常")
	assert_eq(main.grid.get_fg(1, o.y), _tile(BRICK))
	_cleanup()


# ---- F5 ----

func test_world_change_clears_pending_drag_and_move() -> void:
	_inv().add(BRICK, 6)
	var o := _sky()
	# 待确认的替换
	var bm := _tool(BuildMode.T.REPLACE)
	_drag(bm, o, o + Vector2i(1, 0))
	assert_true(bm.pending != null)
	main._new_world(777)
	assert_eq(bm.pending, null, "换世界后没有待确认计划")
	assert_eq(bm.owner_id, main.character_id)
	# 移动第二步
	var p := _sky()
	main.grid.place_cell(p.x, p.y, _tile(BRICK))
	bm = _tool(BuildMode.T.MOVE)
	_drag(bm, p, p)
	bm.update(p + Vector2i(0, -1))
	assert_true(bm.pending != null)
	main._new_world(778)
	assert_eq(bm.pending, null)
	assert_true(bm._move_cells.is_empty(), "移动选区清空")
	# 拖动途中换世界：松开不产生计划，点击也不写旧计划
	bm = _tool(BuildMode.T.LINE)
	var q := _sky()
	bm.press(q)
	main._new_world(779)
	bm.release(q + Vector2i(2, 0))
	assert_eq(bm.pending, null, "拖动状态已清")
	assert_eq(_inv().count(BRICK), 6)
	_cleanup()


func test_failed_load_keeps_build_state() -> void:
	_inv().add(BRICK, 2)
	var bm := _tool(BuildMode.T.LINE)
	var o := _sky()
	_drag(bm, o, o + Vector2i(1, 0))
	var before: BuildPlan = bm.pending
	main._save_game()
	main.world_id = "w_missing"
	assert_false(main._load_game(), "存档库里没有这个世界")
	assert_eq(bm.pending, before, "读档失败：待确认计划保持原状")
	_cleanup()
