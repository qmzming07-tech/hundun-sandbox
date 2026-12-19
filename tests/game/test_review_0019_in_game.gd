extends TestCase
## 审查 0019 回归（主场景建造模式）：
## F2 松开处超出建造距离整次拖动作废（保护区、采集蓝图、线段、移动选区），预览标出“终点太远”；接缝附近合法操作照常；
## F3 预览与确认反馈按原因列出跳过的格数，有产物的方块提示先化尘采集（全部跳过与部分成功两种）。

const STORE_ROOT := "user://test_store_review_0019"
const MainScene := preload("res://game/main.tscn")
const BRICK := "item.rock_brick"

var main: Node
var said: Array[String] = []


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new(STORE_ROOT)
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)
	main.cultivation.inventory.reset()
	said.clear()
	main._build.said.connect(func(t: String) -> void: said.append(t))


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


func _sky() -> Vector2i:
	return Vector2i(main.body.center().floor()) + Vector2i(3, -8)


func _tool(t: int) -> BuildMode:
	var bm: BuildMode = main._build
	if not bm.active():
		bm.toggle()
	while bm.tool != t:
		bm.cycle_tool()
	bm.item_index = bm.items.find(BRICK)
	return bm


func _far_release(bm: BuildMode, o: Vector2i) -> void:
	bm.press(o)
	var far := o + Vector2i(50, 0)
	bm.update(o + Vector2i(1, 0))
	bm.update(far)
	assert_true(bm.summary().contains("终点超出建造距离"), "预览标出终点太远：" + bm.summary())
	bm.release(far)


func test_far_release_is_cancelled_for_every_drag_tool() -> void:
	var o := _sky()
	main.grid.place_cell(o.x, o.y, main.session.place_tiles[BRICK])
	main.cultivation.inventory.add(BRICK, 5)
	for t: int in [BuildMode.T.ZONE, BuildMode.T.CAPTURE, BuildMode.T.LINE, BuildMode.T.MOVE]:
		var bm := _tool(t)
		bm.owner_id = main.character_id
		_far_release(bm, o)
		assert_eq(bm.pending, null, "工具 %d：没有计划" % t)
		assert_true(bm._move_cells.is_empty(), "工具 %d：没有移动选区" % t)
		assert_true(said[-1].contains("终点超出建造距离"), "工具 %d：提示 %s" % [t, said[-1]])
	assert_eq(main.session.zones.size(), 0, "没有新增 1×1 保护区")
	assert_eq(main.player.blueprints.size(), 0, "没有存单格蓝图")
	assert_eq(main.cultivation.inventory.count(BRICK), 5)
	_cleanup()


func test_release_near_seam_still_works() -> void:
	var w: int = main.grid.shape.width_cells
	main.body.position.x = w - 2.0
	var bm := _tool(BuildMode.T.ZONE)
	bm.owner_id = main.character_id
	var y := int(main.body.center().y) - 6
	bm.press(Vector2i(w - 4, y))
	bm.update(Vector2i(w + 2, y + 2))
	bm.release(Vector2i(w + 2, y + 2))
	assert_eq(main.session.zones.size(), 1, "跨接缝的合法保护区照常划定")
	_cleanup()


func test_skipped_reasons_are_shown() -> void:
	var o := _sky()
	var vein: int = main.registry.index_of("tile.lingshi_vein.low")
	main.grid.set_cell(o.x, o.y, Cell.pack(vein))
	main.cultivation.inventory.add(BRICK, 3)
	var bm := _tool(BuildMode.T.REPLACE)
	# 全部跳过：只框一格矿脉
	bm.press(o)
	bm.release(o)
	assert_true(bm.summary().contains("有产物的方块要先化尘采集 1"), bm.summary())
	bm.press(o)
	assert_true(said[-1].contains("有产物的方块要先化尘采集 1"), said[-1])
	bm.cancel()
	# 部分成功：矿脉 + 两格空气
	bm.press(o)
	bm.update(o + Vector2i(2, 0))
	bm.release(o + Vector2i(2, 0))
	assert_true(bm.summary().contains("落块 2、跳过 1（有产物的方块要先化尘采集 1）"), bm.summary())
	bm.press(o)
	assert_true(said[-1].begins_with("已建造 2 格"), said[-1])
	assert_true(said[-1].contains("跳过 1 格（有产物的方块要先化尘采集 1）"), said[-1])
	assert_eq(main.grid.get_fg(o.x, o.y), vein)
	_cleanup()
