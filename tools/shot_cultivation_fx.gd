extends SceneTree
## 修行与突破特效的动态样张：真实主场景照常运行，脚本只按键、摆灵石脉和转化率，按固定 30 帧存图。
## xvfb-run -a godot --path . --rendering-driver opengl3 --fixed-fps 30 --resolution 960x540 \
##   -s res://tools/shot_cultivation_fx.gd -- --no-creatures --out=<目录> [--only=名字,名字] [--outfit=yuebai] [--hide-hud]

const FPS := 30.0

var main: Node
var out := ""
var only := PackedStringArray()
var outfit := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
		elif a.begins_with("--outfit="):
			outfit = a.trim_prefix("--outfit=")
	_run.call_deferred()


func _run() -> void:
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 90:
		await process_frame
	var pv: PlayerView = main._player_view
	if outfit != "":
		var look := pv.skin.look.duplicate()
		look["outfit"] = outfit
		pv.skin.set_look(look)
	var c: Cultivation = main.cultivation
	await _segment("absorb", "absorb", 3.0)
	_plant_vein()
	await _segment("absorb_vein", "absorb", 4.0)
	c.add_item("item.lingshi.low", 5)
	c.lingji = 0.0
	await _segment("refine", "refine", 2.4)
	c.lingji = c.capacity()
	await _segment("condense", "condense", 2.4)
	c.set_conversion_bp(5050)
	c.lingji = c.capacity()
	await _segment("convert_low", "cultivate", 3.0)
	c.set_conversion_bp(8965)
	c.lingji = c.capacity()
	await _segment("break_1", "cultivate", 8.0)
	c.set_conversion_bp(9894)
	c.lingji = c.capacity()
	await _segment("break_2", "cultivate", 9.0)
	quit()


## 在主角左侧的地里摆一小片灵石脉。
func _plant_vein() -> void:
	var id: int = main.registry.index_of("tile.lingshi_vein.low")
	var x0 := floori((main.body as Body).center().x)
	for d: Vector2i in [Vector2i(-5, 0), Vector2i(-6, 0), Vector2i(-7, 0), Vector2i(-6, 1), Vector2i(-5, 1), Vector2i(-7, 1)]:
		var g: float = main._cult_fx.ground_y((x0 + d.x + 0.5) * TileSetFactory.TILE_PX)
		var cell := Vector2i(x0 + d.x, floori(g / TileSetFactory.TILE_PX) + d.y)
		main.grid.set_cell(cell.x, cell.y, Cell.with_fg(main.grid.get_cell(cell.x, cell.y), id))


func _segment(name: String, action: String, seconds: float) -> void:
	if not only.is_empty() and not (name in only):
		return
	var dir := out.path_join(name)
	DirAccess.make_dir_recursive_absolute(dir)
	var peak := 0
	var spent: Array[int] = []
	Input.action_press(action)
	for i in int(seconds * FPS):
		await process_frame
		await RenderingServer.frame_post_draw
		var fx: CultivationFx = main._cult_fx.fx
		peak = maxi(peak, fx.particle_count())
		spent.append(main._cult_fx.last_usec + fx.paint_usec())
		root.get_texture().get_image().save_png("%s/%04d.png" % [dir, i])
	Input.action_release(action)
	for i in 30:
		await process_frame
	spent.sort()
	print("%s 粒子峰值 %d，脚本耗时 中位 %d / 最高 %d 微秒" % [name, peak, spent[spent.size() / 2], spent[-1]])
