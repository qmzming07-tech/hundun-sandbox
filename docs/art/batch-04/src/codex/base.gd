extends SceneTree
func _initialize() -> void:
	run.call_deferred()
func clear_type(n: Node) -> void:
	if n is Label: n.visible=false
	if n is Button: n.text=""
	if n is LineEdit: n.placeholder_text=""
	for a in n.get_children(): clear_type(a)
func run() -> void:
	var out: String=OS.get_cmdline_user_args()[0]
	root.size=Vector2i(1920,1080)
	DisplayServer.window_set_size(Vector2i(1920,1080))
	var page:=CreationPage.new()
	root.add_child(page)
	page.setup(SimFixture.cultivation().params.origin)
	page.reset()
	page.set_process(false)
	page._time=2.6
	page._spark=-10
	var blank:=Image.create_empty(56,56,false,Image.FORMAT_RGBA8)
	blank.fill(Color.TRANSPARENT)
	var old:=page._sprite
	page._sprite=ImageTexture.create_from_image(blank)
	for mode in ["m","n"]:
		if mode=="n":
			page._sprite=old
			clear_type(page)
		page._actor.queue_redraw()
		for i in 6: await process_frame
		root.get_texture().get_image().save_png(out.path_join(mode+".png"))
	quit()
