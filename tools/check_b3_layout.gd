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


func _run() -> void:
	var view := SubViewport.new()
	root.add_child(view)
	var c := SimFixture.cultivation()
	c.inventory.add("item.lingshi.low", 7)
	var menu := StartScreen.new()
	menu.setup(SaveStore.new("user://b3_layout_empty"), c.params.origin)
	view.add_child(menu)
	var pack := JourneyPanel.new()
	view.add_child(pack)
	pack.pack(c, SimFixture.data())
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
		for zoom: float in [0.75, 1.0, 1.25]:
			pack.zoom = zoom
			pack._fit()
			await process_frame
			_check(view, pack, str([dims, zoom]))
			print(dims, " ", zoom, " panel=", pack._box.size, " scale=", pack._box.scale.x)
	print("B3 buttons=", count, " errors=", errors)
	quit(1 if errors > 0 or count == 0 else 0)
