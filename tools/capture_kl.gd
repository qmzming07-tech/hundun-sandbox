extends SceneTree
## 隔离的演示世界。只改变测试场地和玩家输入，生灵由真实模拟推进。
var main: Node


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	main = load("res://game/main.tscn").instantiate()
	main.store = SaveStore.new("user://capture_kl")
	root.add_child(main)
	if main.grid == null:
		quit(2)
		return
	main.set_physics_process(false)
	var x := floori(main.body.center().x)
	var y := ceili(main.body.feet().y)
	var rock: int = main.grid.registry.index_of("tile.dense_basalt")
	for i in range(x - 20, x + 21):
		for j in range(y - 10, y + 4):
			main.grid.set_cell(i, j, Cell.pack(rock, 0) if j >= y else 0)
	main.body.position = Vector2(x, y) - Vector2(0, main.body.size.y + 0.01)
	main._after_teleport()
	for i in 65:
		await process_frame
	var field: CreatureField = main.creatures
	field.enabled = false
	field.player_invulnerable = true
	for name: String in ["m01_chiji", "m05_jianfeng", "m09_jiling", "m13_jingji"]:
		var group := "K" if name == "m01_chiji" else "L"
		var folder := "res://docs/art/batch-03/ingame/" + group
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
		field.clear()
		if name == "m13_jingji":
			for j in range(y - 4, y):
				main.grid.set_cell(x - 7, j, Cell.pack(rock, 0))
		var feet := Vector2(x - 5.5, y)
		if name == "m05_jianfeng":
			feet.y -= 4
		if name == "m09_jiling":
			feet.x += 4
			main.body.velocity.x = 1
		var mob := field.spawn_at("creature." + name, feet)
		mob.attack_cd = 0
		mob.encounter.wave = 0.5
		for step in 105:
			field.step(1.0 / 60, main.body, main.player.rank, main.cultivation)
			if step in [12, 24, 36, 48, 60, 72, 84, 96]:
				await process_frame
				await RenderingServer.frame_post_draw
				var img := root.get_texture().get_image()
				var part := img.get_region(Rect2i(img.get_size() / 2 - Vector2i(340, 160), Vector2i(680, 320)))
				var stem := "%s/%s_%03d_%s" % [folder, name, step, mob.encounter.phase]
				part.save_png(stem + ".png")
				for py in part.get_height():
					for px in part.get_width():
						var lum := part.get_pixel(px, py).get_luminance()
						part.set_pixel(px, py, Color(lum, lum, lum))
				part.save_png(stem + "_gray.png")
		main.body.velocity = Vector2.ZERO
	quit()
