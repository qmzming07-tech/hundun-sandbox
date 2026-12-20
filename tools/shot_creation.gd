extends SceneTree
## 创角 V1 截图：godot --path . --rendering-driver opengl3 -s res://tools/shot_creation.gd -- <输出目录>
## 在亮/暗/选择不同状态下各截一张，供人工对照 docs/art/creation-v1/creation.png。


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "user://"
	var page := CreationPage.new()
	root.add_child(page)
	page.setup(SimFixture.cultivation().params.origin)
	for dims: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720)]:
		root.size = dims
		DisplayServer.window_set_size(dims)
		page.reset()
		await _settle()
		root.get_texture().get_image().save_png(out.path_join("creation-%dx%d.png" % [dims.x, dims.y]))
	page.name_edit.text = "沈照夜"
	page.robe = 1
	page.tones = [2, 1, 1]
	page.choose("apt", 1)
	page.choose("trait", 0)
	page.choose("trait", 1)
	page.choose("past", 2)
	await _settle()
	root.get_texture().get_image().save_png(out.path_join("creation-moon-over.png"))
	page.choose("trait", 4)
	await _settle()
	root.get_texture().get_image().save_png(out.path_join("creation-moon-frail.png"))
	print("plan=", page.plan(), " left=", page.left(), " err=", page.error())
	quit()


func _settle() -> void:
	for i in 8:
		await process_frame
