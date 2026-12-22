extends SceneTree
## 修行与突破特效的动态样张：在真实主场景里摆好人物，逐段播放并按固定 30 帧存图。
## xvfb-run -a godot --path . --rendering-driver opengl3 --fixed-fps 30 --resolution 960x540 \
##   -s res://tools/shot_cultivation_fx.gd -- --zoom=1 --hide-hud --no-creatures --out=<目录> [--only=名字]
## 只用于看风格：活动、进度、地上的灵石脉由脚本摆出，不经过修行规则。

const PX := TileSetFactory.TILE_PX
const FPS := 30.0

var main: Node
var fx: CultivationFx
var mat := ShaderMaterial.new()
var out := ""
var only := ""
var stats := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	_run.call_deferred()


func _run() -> void:
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 90:
		await process_frame
	main.set_process(false)
	main.set_physics_process(false)
	(main._cursor as Node2D).visible = false
	fx = CultivationFx.new()
	fx.art = main.art
	fx.ground = _ground
	main.add_child(fx)
	mat.shader = load("res://game/fx/body_glow.gdshader")
	main._player_view.material = mat
	var pv: PlayerView = main._player_view
	pv.on_floor = true
	pv.velocity = Vector2.ZERO
	pv.flying = false
	pv.facing = 1
	# 站到地面整像素上
	var feet := _ground(pv.position.x + pv.size_px.x * 0.5)
	pv.position = Vector2(roundf(pv.position.x), feet - pv.size_px.y)
	var tile: int = main.grid.get_fg(floori((pv.position.x + 10) / PX), floori((feet + 2) / PX))
	fx.dust_ramp = main._fx._ramp(tile)

	await _segment("absorb", "absorb", 4.5, func(_t: float) -> float: return 0.0)
	_plant_vein()
	await _segment("absorb_vein", "absorb", 5.0, func(_t: float) -> float: return 0.0)
	fx.veins = PackedVector2Array()
	await _segment("refine", "refine", 3.6, func(t: float) -> float: return fmod(t, 1.8) / 1.8)
	await _segment("condense", "condense", 3.4, func(t: float) -> float: return clampf(t / 2.6, 0.0, 1.0))
	await _segment("convert_low", "convert", 5.0, func(_t: float) -> float: return 0.1)
	await _segment("convert_high", "convert", 6.0, func(_t: float) -> float: return 0.97)
	await _segment("break_1", "convert", 7.0, func(_t: float) -> float: return 0.97, 0)
	await _segment("break_2", "convert", 8.6, func(_t: float) -> float: return 0.97, 1)
	print(JSON.stringify(stats))
	quit()


func _ground(x: float) -> float:
	var c := floori(x / PX)
	var y0 := floori((main.body as Body).center().y)
	for y in range(y0 - 5, y0 + 9):
		if main.grid.is_solid(c, y) and not main.grid.is_solid(c, y - 1):
			return y * PX
	return INF


## 在人物左侧的地里摆一小片灵石脉。
func _plant_vein() -> void:
	var id: int = main.registry.index_of("tile.lingshi_vein.low")
	var c := floori(fx.core.x / PX)
	var pts := PackedVector2Array()
	for d: Vector2i in [Vector2i(-6, 0), Vector2i(-7, 0), Vector2i(-8, 0), Vector2i(-7, 1), Vector2i(-6, 1), Vector2i(-8, 1), Vector2i(-9, 1), Vector2i(-7, 2), Vector2i(-8, 2)]:
		var g := _ground((c + d.x + 0.5) * PX)
		var cell := Vector2i(c + d.x, floori(g / PX) + d.y)
		main.grid.set_cell(cell.x, cell.y, Cell.with_fg(main.grid.get_cell(cell.x, cell.y), id))
		if d.y == 0:
			pts.append(Vector2(cell) * PX + Vector2(8, 2))
	fx.veins = pts
	main._renderer.update_view(main._view_rect())


func _segment(name: String, act: String, seconds: float, prog: Callable, tier := -1) -> void:
	if only != "" and not (name in only.split(",")):
		return
	var pv: PlayerView = main._player_view
	var dir := out.path_join(name)
	DirAccess.make_dir_recursive_absolute(dir)
	fx.clear()
	pv.activity = ""
	await process_frame
	pv.activity = act
	if act == "condense":
		pv.attach_fx("fx.condense")
	var warm := 3.0 if tier >= 0 else 0.0
	var started := false
	var refine_round := -1
	var peak := 0
	var peak_px := 0
	var usec: Array[int] = []
	var spent := 0
	var n := int((seconds + warm) * FPS)
	for i in n:
		var t := i / FPS - warm
		fx.progress = prog.call(maxf(t, 0.0))
		fx.activity = act
		if tier >= 0 and t >= 0.7 and not started:
			started = true
			fx.breakthrough(tier)
		if started and not fx.holding_pose():
			fx.activity = ""
			pv.activity = ""
		if act == "refine":
			var r := int(t / 1.8)
			if r != refine_round:
				refine_round = r
				if r > 0:
					pv.attach_fx("fx.refine")
		if act == "condense" and fx.progress >= 1.0 and pv.activity != "":
			pv.release_fx("fx.condense")
			fx.activity = ""
			pv.activity = ""
		elif act == "condense" and pv.activity == "":
			fx.activity = ""
		var seated := act == "convert"
		fx.core = pv.frame_point("meditate", Vector2(29, 40)) if seated else pv.frame_point("absorb", Vector2(26, 27))
		fx.hand = pv.frame_point("condense", Vector2(44, 27)) if act == "condense" else pv.frame_point("absorb", Vector2(38, 27))
		fx.feet_y = pv.position.y + pv.size_px.y
		var t0 := Time.get_ticks_usec()
		fx.advance(1.0 / FPS)
		spent = Time.get_ticks_usec() - t0
		if started and absf(fx._bt - fx.release_time()) < 0.5 / FPS:
			main.feel.shake(0.55 + 0.25 * tier)
		main.feel.update(1.0 / FPS)
		main._camera.position = pv.position + Vector2(10, -34)
		main._camera.offset = (main.feel.offset / main._camera.zoom.x).round()
		mat.set_shader_parameter("strength", fx.outline)
		mat.set_shader_parameter("flash", fx.flash)
		var tint := Color(fx.dim, fx.dim, minf(1.0, fx.dim * 1.08))
		main._backdrop.modulate = tint
		main._renderer.modulate = tint
		await process_frame
		await RenderingServer.frame_post_draw
		usec.append(spent + fx.paint_usec())
		peak = maxi(peak, fx.particle_count())
		peak_px = maxi(peak_px, fx.drawn_pixels())
		if t >= 0.0:
			root.get_texture().get_image().save_png("%s/%04d.png" % [dir, roundi(t * FPS)])
	usec.sort()
	stats[name] = {"particles": peak, "pixels": peak_px, "cpu_usec_avg": usec.reduce(func(a: int, b: int) -> int: return a + b) / usec.size(), "cpu_usec_max": usec[-1]}
