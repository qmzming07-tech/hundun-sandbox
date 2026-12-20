extends SceneTree


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var menu := StartScreen.new()
	menu.setup(SaveStore.new("user://b3_layout_empty"), SimFixture.cultivation().params.origin)
	root.add_child(menu)
	menu._name.text = "沈照夜"
	menu._seed.text = "20261217"
	var folder := "res://docs/art/creation-v1/world/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	for i in [2, 3]:
		if i == 2:
			menu._show(i)
		else:
			menu._confirm("", "", 2)
		for t in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(folder + "page%d.png" % i)
	quit()
