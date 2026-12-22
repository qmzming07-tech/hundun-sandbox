extends SceneTree
## 独立检查 B3 控件的实际布局，不需要窗口或个人存档。
var errors := 0
var count := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(view: SubViewport, panel: CanvasLayer, tag: String) -> void:
	var area := Rect2(Vector2.ZERO, Vector2(view.size))
	for child in panel.find_children("*", "BaseButton", true, false):
		var b := child as BaseButton
		if not b.is_visible_in_tree():
			continue
		count += 1
		var rect := b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size)
		if not area.encloses(rect) or rect.size.y < 15:
			print("越界 ", tag, " ", b.name, " ", rect)
			errors += 1


## 正式背包按 1920×1080 画布绘制（窗口缩放由 project.godot 的 canvas_items 统一处理），
## 只需在这一个尺寸上查：按钮和格子都在画布内、互不重叠（含打开岩匣时）。
func _check_bag() -> void:
	var s := WorldSession.new(SimFixture.data(), SimFixture.registry(), FrameBudgetScheduler.new(100000))
	s.install_grid(SimFixture.flat_grid(64))
	s.spawn_x = 40.0
	var rank := RankValue.new(1, 1)
	var a := Actor.new("actor.a", rank, SimFixture.cultivation(rank))
	s.add_actor(a)
	s.put_at_spawn(a)
	var cell := Vector2i(int(a.body.center().x) + 2, 63)
	s.containers.create(cell, "item.rock_chest")
	var bag := InventoryPanel.new()
	bag.setup(s, a, SimFixture.data())
	bag.chest_ref = InventoryOps.world_ref(cell)
	var rects: Array[Rect2] = []
	for r: Rect2 in bag._buttons().values():
		rects.append(bag.SR(r))
	for slot: Array in bag._slots():
		rects.append(bag.SR(slot[2]))
	var area := Rect2(0, 0, 1920, 1080)
	for i in rects.size():
		count += 1
		if not area.encloses(rects[i]):
			print("越界 正式背包 ", rects[i])
			errors += 1
		for j in i:
			if rects[i].intersects(rects[j]):
				print("重叠 正式背包 ", rects[i], " ", rects[j])
				errors += 1
	print("正式背包 按钮与格子=", rects.size())
	bag.free()


func _run() -> void:
	var view := SubViewport.new()
	root.add_child(view)
	var c := SimFixture.cultivation()
	c.inventory.add("item.lingshi.low", 7)
	var menu := StartScreen.new()
	menu.setup(SaveStore.new("user://b3_layout_empty"), c.params.origin)
	view.add_child(menu)
	_check_bag()
	for dims: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1536, 864), Vector2i(1920, 1080)]:
		view.size = dims
		for page in 5:
			if page == 3:
				menu._confirm("", "", 2)
			else:
				menu._show(page)
			await process_frame
			await process_frame
			_check(view, menu, str([dims, page]))
	print("B3 buttons=", count, " errors=", errors)
	quit(1 if errors > 0 or count == 0 else 0)
