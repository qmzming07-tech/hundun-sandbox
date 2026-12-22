extends Node2D
## 主场景：把模拟层（网格、流式加载、物理、存档、调度器、化尘队列、力场托举、敌人）接到表现层。
## 本文件只做组装与输入，规则在 core/，世界数据与物理在 sim/，出手与打击感在 game/power、game/fx。

## 进入高速飞行（音爆）时的震屏 trauma
const BOOM_SHAKE := 0.45
## 超距范围预览外圈（调色板 熔光）
const OUT_OF_REACH_COLOR := Color("#f08a2c")
const PLAYER_RANK := Vector2i(1, 1)   # 蜕凡初期
const DEFAULT_SEED := 20261217
const FRAME_BUDGET_USEC := 3000
const REACH_CELLS := 14.0
const SKY_COLOR := Color("#24303f")   # 调色板“夜空蓝”
const ZOOM_LEVELS: Array[float] = [0.5, 0.75, 1.0, 1.5, 2.0, 3.0]
## 世界逻辑画布 960×540（STYLE v1.2）：视口按 1920×1080 布局，镜头 1 倍时世界 1 像素 = 屏幕 2 像素（整数倍、最近邻）。
## ZOOM_LEVELS 是相对这个基准的倍数：1 倍看到 960×540 世界像素，0.5 倍看到 1920×1080。
const WORLD_PX_SCALE := 2.0
const CULTIVATION_ID := "cultivation.tuifan"
const STONE_ID := "item.lingshi.low"
## 纳灵、修炼时身体要基本静止（格/秒）
## 纳灵时每隔多久重新数一次附近的灵石脉（秒）
## 被同阶敌人打中：震屏、击退（格/秒）、受击变红多久
const PLAYER_HIT_SHAKE := 0.3
const PLAYER_KNOCKBACK := Vector2(14.0, -10.0)
const PLAYER_HURT_FLASH := 0.25
## 突破到新的小境界时的演出：震屏、顿帧、镜头拉远、屏幕中央大字（阶段 3 试玩反馈：要比全力一击更有分量）
const BREAKTHROUGH_SHAKE := 0.8
const BREAKTHROUGH_HITSTOP := 0.18
const BREAKTHROUGH_ZOOM := 0.6
const BREAKTHROUGH_ZOOM_HOLD := 0.9
const BREAKTHROUGH_BANNER := 4.0   # 三行上限要来得及读完
## 重要提示（突破、第一次同阶受伤）至少保留多久不被别的提示盖掉（秒）
const IMPORTANT_MESSAGE_HOLD := 3.0
## 一条提示显示多久（秒）
const NOTICE_SECONDS := 4.0
## 调试键 F6 一次给多少灵机、多少块灵石
const DEBUG_LINGJI := 200.0
const DEBUG_STONES := 5

var data := WorldData.new()
var registry: TileRegistry
var scheduler := FrameBudgetScheduler.new(FRAME_BUDGET_USEC)
## 模拟统一从 session 推进（审查 0004 F7）；本节点只负责输入、表现与提示
var session: WorldSession
## 本地主角（1c 起 id 为角色档的稳定 ID）
var player: Actor
var body: Body:
	get: return player.body
var player_rank: RankValue:
	get: return player.rank
var cultivation: Cultivation:
	get: return player.cultivation
var activity: String:
	get: return player.activity
var grid: WorldGrid:
	get: return session.grid if session != null else null
var streamer: ChunkStreamer:
	get: return session.streamer
var creatures: CreatureField:
	get: return session.creatures
## 旧版 slot0 存档：只用来导入存档库（LegacyImport）
var slot := SaveSlot.new()
## 存档库（角色 / 世界 / 关联档，ADR 0011）；测试在 add_child 之前换成临时目录
var store: SaveStore
var character_id := ""
var character_name := CharacterSave.DEFAULT_NAME
## 当前角色的外观 id（ADR 0023），随角色档保存，只影响画面
var character_look: Dictionary = Look.DEFAULT.duplicate()
var world_id := ""
var world_name := WorldSave.DEFAULT_NAME
var _start_screen: StartScreen
var _journey: JourneyPanel
var _wait_release := false
var autopilot := Autopilot.new()
var feel := CameraFeel.new(DEFAULT_SEED)
var settings := GameSettings.new()
var power: PowerController
## 纳灵 / 炼化 / 修炼中的哪一个（"" 表示都没有）

var art := ArtManifest.load_default()
var _renderer: ChunkRenderer
var _tile_art: TileArt
var _fx: FxLayer
var _lift_view: LiftView
var _power_hud: PowerHud
var _cult_hud: CultivationHud
## 灵石品级（按位格从低到高），炼化与凝聚共用当前选中的一级（N 键切换）
var _stone_ids: PackedStringArray = []
var _stone_id := STONE_ID
var _status_hud: StatusHud
var _notice_hud: NoticeHud
var _creature_view: CreatureView
var _drops_view: DropsView
var _facility_view: FacilityView
## 采集预览刷新计时（不必每帧算）
var _preview_left := 0.0
var _preview_cell := Vector2i(1 << 30, 0)
var _boost_msg_left := 0.0
var _backdrop: Backdrop
var _player_view: PlayerView
var _camera: Camera2D
var _cursor: Node2D
var _hud: DebugHud
var _error_label: Label

var _prev_pos := Vector2.ZERO
## 镜头 x 的连续累计值（格，不取模），给视差背景用；_cam_last 为上一帧取模后的镜头 x
var _cam_unwrapped := 0.0
var _cam_last := 0.0
var _curr_pos := Vector2.ZERO
var _zoom_index := 2
## 可放置的物品 id（数据顺序，Q 切换；B2 起放置消耗随身包里的这种物品）
var _place_choices: Array[String] = []
var _place_index := 0
## 上一次放置失败的原因与时间（拖动经过多格时同一原因不重复提示）
var _place_fail := ""
var _place_fail_at := -10.0
var _craft_panel: CraftPanel
var _inv_panel: InventoryPanel
var _map_panel: WorldMapPanel
## 大地图打开时临时收起的界面层，关闭后恢复
var _hidden_by_map: Array[CanvasLayer] = []
var _build: BuildMode
var _break_stroke := EditStroke.new()
var _place_stroke := EditStroke.new()
## 主提示与剩余秒数；_message_important 为重要提示（金字）
var _message := ""
var _message_time := 0.0
var _message_important := false
## 次提示：重要提示保留期间来的普通提示显示在它下面一行
var _minor_message := ""
var _minor_time := 0.0
var _last_frame_usec := 0
var _hover_cell := Vector2i.ZERO
var _cli := {}
var _barrage := {}
## 本帧脚本工作耗时（物理步 + 每帧逻辑 + 调度器），不含引擎渲染
var _work_usec := 0
## 方块序号 -> 化尘时收取的物品 id；能算作灵石脉的方块序号
var _hurt_flash := 0.0
var _last_guard_msg_ms := -10000
## 重要提示还要保留多久（秒）；期间普通提示改走次提示，不覆盖
var _message_lock := 0.0
## 自动停下的修行（转化率到上限、灵石炼完）：按键松开前不再重新开始，也不再提示
## 本次运行是否已经提示过“同阶相争会受伤”
var _contest_hint_shown := false
## 敌人打中主角的累计统计（HUD 与测试用）
var player_guarded := 0
var player_hurt := 0
var knockouts := 0


class ErrorCounter extends Logger:
	var count := 0

	func _log_error(_f: String, _file: String, _line: int, _code: String, _r: String,
			_n: bool, error_type: int, _bt: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			count += 1


var _errors := ErrorCounter.new()


func _ready() -> void:
	OS.add_logger(_errors)
	RenderingServer.set_default_clear_color(SKY_COLOR)
	_parse_cli()
	InputSetup.ensure_actions()
	settings.load_file()
	settings.apply(feel)
	if not data.load_from():
		_fatal("world-data 加载失败：\n" + "\n".join(data.errors) + "\n\n请先执行 git submodule update --init")
		return
	if not data.load_overlay():
		_fatal("draft-data 加载失败：\n" + "\n".join(data.errors))
		return
	var rank := RankValue.new(PLAYER_RANK.x, PLAYER_RANK.y)
	var cult := Cultivation.from_data(data, CULTIVATION_ID, rank)
	if not cult.problems().is_empty():
		_fatal("修行参数有误：\n" + "\n".join(cult.problems()))
		return
	player = Actor.new("actor.local", rank, cult)
	_stone_ids = cultivation.stone_grades(data.table("items"))
	_select_stone(STONE_ID)
	if _cli.has("conversion"):
		cultivation.set_conversion(float(_cli["conversion"]))
		cultivation.vitals.reset()
	if _cli.has("lingji"):
		cultivation.lingji = clampf(float(_cli["lingji"]), 0.0, cultivation.capacity())
	cultivation.broke_through.connect(_on_broke_through)
	registry = TileRegistry.from_world_data(data)
	if not registry.errors.is_empty():
		_fatal("方块表有误：\n" + "\n".join(registry.errors))
		return
	session = WorldSession.new(data, registry, scheduler)
	if not session.problems.is_empty():
		_fatal("配方或放置数据有误：\n" + "\n".join(session.problems))
		return
	for item: Dictionary in data.table("items"):
		# 方块与设施、世界容器（B2c1：引灵灯、归息台、岩匣）都能用 Q 选中放置
		if session.place_tiles.has(str(item["id"])) or session.catalog.world_footprint(str(item["id"])) != Vector2i.ZERO:
			_place_choices.append(str(item["id"]))
	session.creatures_enabled = not _cli.has("no_creatures")
	session.add_actor(player)
	session.attacked.connect(_on_player_attacked)
	session.knocking_out.connect(func(_a: Actor) -> void: power.cancel_lift())
	session.knocked_out.connect(_on_knocked_out)
	session.pending_claimed.connect(func(_a: Actor, got: Dictionary) -> void:
		for item: String in got:
			_say("从待领取收回%s ×%d" % [data.text(item), got[item]]))
	session.drops_picked.connect(func(_a: Actor, got: Dictionary) -> void:
		for item: String in got:
			_say("拾取%s ×%d" % [data.text(item), got[item]]))
	session.craft_finished.connect(_on_craft_finished)

	var back_layer := CanvasLayer.new()
	back_layer.layer = -10
	add_child(back_layer)
	_backdrop = Backdrop.new()
	_backdrop.art = art
	back_layer.add_child(_backdrop)
	_renderer = ChunkRenderer.new()
	add_child(_renderer)
	_tile_art = TileSetFactory.build(registry)
	_lift_view = LiftView.new()
	_lift_view.setup(_tile_art, art)
	add_child(_lift_view)
	_player_view = PlayerView.new()
	_player_view.size_px = body.size * TileSetFactory.TILE_PX
	_player_view.art = art
	# 破音障：一下短促的镜头冲击（受 F4 震屏强度控制）
	_player_view.boomed.connect(func() -> void: feel.shake(BOOM_SHAKE))
	add_child(_player_view)
	_facility_view = FacilityView.new()
	add_child(_facility_view)
	_drops_view = DropsView.new()
	_drops_view.art = art
	add_child(_drops_view)
	_creature_view = CreatureView.new()
	_creature_view.art = art
	_creature_view.data = data
	add_child(_creature_view)
	_fx = FxLayer.new()
	_fx.art = art
	_fx.registry = registry
	add_child(_fx)
	power = PowerController.new(scheduler, player_rank, feel)
	power.cultivation = cultivation
	power.drops = session.drops
	power.catalog = session.catalog
	for preset: Dictionary in data.table("gather_presets"):
		power.gather_presets[str(preset.get("tier", ""))] = preset
	power.creatures_hit.connect(_on_creatures_hit)
	power.fx = _fx
	power.lift_view = _lift_view
	power.tile_art = _tile_art
	power.message.connect(_say)
	power.describe = data.text
	_setup_mouse_cursor()
	_cursor = Node2D.new()
	_cursor.draw.connect(_draw_cursor)
	add_child(_cursor)
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.make_current()
	_hud = DebugHud.new()
	add_child(_hud)
	_hud.visible = not _cli.has("hide_hud")
	_power_hud = PowerHud.new()
	_power_hud.art = art
	add_child(_power_hud)
	_power_hud.visible = not _cli.has("hide_hud")
	_cult_hud = CultivationHud.new()
	add_child(_cult_hud)
	_cult_hud.visible = not _cli.has("hide_hud")
	_status_hud = StatusHud.new()
	_status_hud.art = art
	var map_colors := MapColors.new(art, registry)
	_status_hud.colors = map_colors
	add_child(_status_hud)
	_status_hud.visible = not _cli.has("hide_hud") and _status_hud.has_art()
	_cult_hud.compact = _status_hud.has_art()
	# 调试信息与正式快捷栏同在左上角：有正式 HUD 时默认收起，F3 打开
	if _status_hud.has_art():
		_hud.visible = false
	_power_hud.compact = _status_hud.has_art()
	_notice_hud = NoticeHud.new()
	add_child(_notice_hud)
	_notice_hud.visible = not _cli.has("hide_hud")
	_build = BuildMode.new()
	add_child(_build)
	_build.setup(session, player, data, _place_choices, TileSetFactory.TILE_PX)
	_build.said.connect(_say)
	_craft_panel = CraftPanel.new()
	add_child(_craft_panel)
	_craft_panel.setup(session, player, data)
	_inv_panel = InventoryPanel.new()
	_inv_panel.art = art
	_inv_panel.skin = _player_view.skin
	_wear(character_look)
	add_child(_inv_panel)
	_inv_panel.setup(session, player, data)
	# 背包开着时世界暂停（作者定），制作要世界时间才推进（审查 0039 F1）：两个面板互斥。
	# 点背包上的“制作”= 关背包、开制作面板，世界恢复；再开背包或岩匣时收起制作面板，作业保留、只是暂停。
	_inv_panel.craft_toggled.connect(func() -> void:
		_inv_panel.toggle()
		_craft_panel.toggle())
	_inv_panel.visibility_changed.connect(func() -> void:
		if _inv_panel.visible:
			_craft_panel.visible = false)
	# 不管怎么关（按键、Esc、点叉）：等鼠标松开再接收挖掘与放置
	_inv_panel.closed.connect(_clear_strokes)
	_craft_panel.craft_requested.connect(_on_craft_requested)
	_craft_panel.fetch_requested.connect(_on_fetch_requested)
	_craft_panel.cancel_requested.connect(func() -> void:
		if session.cancel_craft(player):
			_say("已取消制作，材料未扣"))

	_map_panel = WorldMapPanel.new()
	_map_panel.art = art
	_map_panel.colors = map_colors
	add_child(_map_panel)
	_map_panel.closed.connect(_on_map_closed)

	if store == null:
		store = SaveStore.new()
	character_id = SaveStore.new_id("c")
	# 正常启动（有窗口、没有调试参数）显示开始页面；无窗口测试、截图与自动绕星直接进新世界，不读档
	var debug_start := DisplayServer.get_name() == "headless" or not _cli.is_empty()
	if not debug_start:
		_show_start_screen()
		return
	_new_world(int(_cli.get("seed", DEFAULT_SEED)))
	if _cli.has("autopilot"):
		_start_autopilot()
		_say("自动绕星一圈开始")


func _exit_tree() -> void:
	OS.remove_logger(_errors)


func _parse_cli() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			_cli["seed"] = int(a.trim_prefix("--seed="))
		elif a == "--autopilot":
			_cli["autopilot"] = true
		elif a == "--quit":
			_cli["quit"] = true
		elif a.begins_with("--x="):
			_cli["x"] = float(a.trim_prefix("--x="))
		elif a == "--hide-hud":
			_cli["hide_hud"] = true
		elif a.begins_with("--y="):
			_cli["y"] = float(a.trim_prefix("--y="))
		elif a.begins_with("--zoom="):
			_cli["zoom"] = float(a.trim_prefix("--zoom="))
		elif a.begins_with("--demo="):
			_cli["demo"] = a.trim_prefix("--demo=")
		elif a.begins_with("--screenshot-frame="):
			_cli["screenshot_frame"] = int(a.trim_prefix("--screenshot-frame="))
		elif a.begins_with("--screenshot="):
			_cli["screenshot"] = a.trim_prefix("--screenshot=")
		elif a.begins_with("--lingji="):
			_cli["lingji"] = float(a.trim_prefix("--lingji="))
		elif a.begins_with("--conversion="):
			_cli["conversion"] = float(a.trim_prefix("--conversion="))
		elif a.begins_with("--capture="):
			# 连续帧：--capture=目录,起始帧,间隔帧,张数（动态验收用，存完退出）
			_cli["capture"] = a.trim_prefix("--capture=").split(",")
		elif a.begins_with("--outfit="):   # 调试：换衣装看效果（hongling / yuebai），不存档
			_cli["outfit"] = a.trim_prefix("--outfit=")
		elif a == "--no-creatures":
			_cli["no_creatures"] = true


func _fatal(text: String) -> void:
	_error_label = Label.new()
	_error_label.text = text
	_error_label.position = Vector2(24, 24)
	var layer := CanvasLayer.new()
	layer.add_child(_error_label)
	add_child(layer)
	printerr(text)
	set_process(false)
	set_physics_process(false)


# ---- 世界的建立与替换 ----

## 有库存事务在进行时，存档、读档、换世界一律拒绝：这时库存可能还会退回，写出去或换掉都会与世界对不上
## （InventoryTx.busy，审查 0046 F1、F2）。
func _tx_blocks(what: String) -> bool:
	if InventoryTx.busy():
		_say("%s失败：正在进行别的库存操作" % what)
		return true
	return false


func _new_world(seed: int, requested: WorldShape = null) -> void:
	if _tx_blocks("新建世界"):
		return
	# 出生点放在接缝左侧不远处，向右走几步就能验证接缝
	var shape := requested if requested != null else WorldShape.new()
	session.new_world(seed, float(_cli.get("x", shape.width_cells - 40)), shape)
	world_id = SaveStore.new_id("w")
	world_name = "%s（种子 %d）" % [WorldSave.DEFAULT_NAME, seed]
	_bind_grid()
	session.put_at_spawn(player)
	if _cli.has("y"):
		# 调试截图用：指定高度并悬停飞行
		body.position.y = float(_cli["y"])
		body.flying = true
	_after_teleport()
	_say("新世界：种子 %d" % seed)


## 背景墙被破坏时去掉那一格的焦痕（第三批 J 组）。
func _on_grid_cell_changed(x: int, y: int) -> void:
	if _fx != null and _fx.decal_count() > 0 and Cell.wall(grid.get_cell(x, y)) == 0:
		_fx.forget_scorch(Vector2i(grid.shape.wrap_x(x), y))


## session 换了网格之后，把表现层接上新网格。
func _bind_grid() -> void:
	if not grid.cell_changed.is_connected(_on_grid_cell_changed):
		grid.cell_changed.connect(_on_grid_cell_changed)
	player.character_id = character_id
	player.apply_flight_params()
	session.world_id = world_id
	_drops_view.character_id = character_id
	_drops_view.world = world_id
	session.set_invulnerable(autopilot.active)
	if _renderer.grid == null:
		_renderer.setup(grid, scheduler, _tile_art)
	else:
		_renderer.bind_grid(grid)
	power.creatures = creatures
	power.world_drops = session.world_drops
	power.set_world(grid, session.zones, session.occupied)
	_sync_route()
	_drops_view.drops = session.world_drops
	_drops_view.shape = grid.shape
	_facility_view.facilities = session.facilities
	_facility_view.containers = session.containers
	_facility_view.sources = session.sources
	_facility_view.shape = grid.shape
	_creature_view.field = creatures
	_creature_view.shape = grid.shape
	_player_view.shape = grid.shape
	_set_backdrop_levels()
	# 换世界或换角色成功后丢掉一切建造交互状态：旧世界的拖动、移动选区、待确认计划都不能写进新世界（审查 0018 F5）
	_build.rebind(character_id)


func _after_teleport() -> void:
	_prev_pos = body.position
	_curr_pos = body.position
	_cam_last = body.center().x
	_cam_unwrapped = _cam_last
	_update_camera(body.position)
	streamer.update(body.center(), true)
	_renderer.update_view(_view_rect())
	scheduler.run_until_idle()


## 一次原子提交：角色档、世界档、关联档一起发布（ADR 0011）。
func _save_game() -> bool:
	if session.fallen != null or _tx_blocks("存档"):
		return false
	power.before_save()
	var meta := {"id": world_id, "name": world_name, "spawn_x": session.spawn_x, "world_time": session.world_time}
	# 读不回来的世界容器状态不得成为最新提交（审查 0010 F1）
	var bad := session.containers.validate()
	if bad == "":
		bad = session.containers.world_error(grid)
	if bad == "":
		bad = session.world_drops.validate(world_id)
	if bad == "":
		bad = session.facilities.validate()
	if bad == "":
		bad = session.facilities.world_error(grid, session.containers)
	if bad == "":
		bad = session.sources.validate()
	if bad != "":
		_say("存档失败：" + bad)
		return false
	var err := store.commit({
		"characters": {character_id: {"doc": CharacterSave.serialize(character_id, character_name, cultivation, player.behavior,
			CharacterSave.DEFAULT_DIFFICULTY, power.save_quota_refund(), player.blueprints, character_look), "name": character_name}},
		"worlds": {world_id: {"doc": WorldSave.serialize(grid, data.data_version, meta, session.containers, session.world_drops, session.zones, session.facilities, session.sources), "name": world_name}},
		"links": {SaveStore.link_key(character_id, world_id): LinkSave.serialize(character_id, world_id, body)},
		"last": {"character": character_id, "world": world_id},
	})
	_say("已存档（%d 个改动过的 chunk）" % grid.modified_chunks().size() if err == "" else "存档失败：" + err)
	return err == ""


## 读当前角色与当前世界的最近一次存档。
func _load_game() -> bool:
	if session.fallen != null or (_journey != null and _journey.retrying_save):
		return false
	store.reload()
	return _enter(character_id, world_id)


## 让角色 cid 进入世界 wid（都必须已在存档库里）。角色第一次进这个世界时站在世界的出生点。
## 先全部读进临时对象，校验通过才替换当前状态。
func _enter(cid: String, wid: String, draft: Variant = null) -> bool:
	if _tx_blocks("读档"):
		return false
	var cdoc: Variant = draft if draft != null else store.read("characters", cid)
	var wdoc: Variant = store.read("worlds", wid)
	if cdoc == null or wdoc == null:
		_say("读档失败：存档库里没有这个%s" % ("角色" if cdoc == null else "世界"))
		return false
	var r := WorldSave.deserialize(wdoc, registry, session.make_generator, session.catalog, session.source_kinds)
	if not r.ok or (r.id != "" and r.id != wid):
		_say("读档失败：" + (r.error if not r.ok else "世界标识不一致"))
		return false
	var probe_cult := Cultivation.from_data(data, CULTIVATION_ID)
	var probe_log := BehaviorLog.new()
	var probe_bp := BlueprintBook.new()
	var cr := CharacterSave.apply(cdoc, probe_cult, probe_log, probe_bp, registry.has_id)
	if cr.error != "" or (cr.id != "" and cr.id != cid):
		_say("读档失败：" + (cr.error if cr.error != "" else "角色标识不一致"))
		return false
	var probe := Body.new()
	var ldoc: Variant = store.read_link(cid, wid)
	if ldoc != null:
		if not ldoc is Dictionary or ldoc.get("character") != cid or ldoc.get("world") != wid:
			_say("关联档与角色或世界不匹配")
			return false
		var err := LinkSave.apply(ldoc, probe, r.grid.shape)
		if err != "":
			_say("读档失败：" + err)
			return false
	# 全部校验通过：先丢弃旧队列（额度退给旧角色），再覆盖当前角色（审查 0014 F3）
	power.discard_pending()
	cultivation.apply_dict(probe_cult.to_dict(), [], probe_cult.inventory)
	cultivation.inventory.apply_dict(probe_cult.inventory.to_dict())
	player.behavior.apply_dict(probe_log.to_dict())
	player.blueprints.items = probe_bp.items
	player.stop_activity()
	character_id = cid
	character_name = cr.name
	_wear(cr.look)
	world_id = wid
	world_name = r.name
	session.install_grid(r.grid, r.containers, r.drops, r.zones, r.facilities, r.sources)
	session.world_time = r.world_time
	session.spawn_x = float(r.spawn_x) if r.spawn_x != null else r.grid.shape.wrap_xf(r.grid.shape.width_cells - 40.0)
	# v6 及更早的世界第一次进来：按地形补生成材料产地（B2c2）
	session.ensure_sources()
	_bind_grid()
	if ldoc != null:
		body.position = probe.position
		body.velocity = probe.velocity
		body.flying = probe.flying
	else:
		session.put_at_spawn(player)
	_after_teleport()
	var notes: PackedStringArray = r.warnings.duplicate()
	if probe_cult.load_clipped >= 1.0:
		notes.append("灵机上限已按新的境界成长调整，超出的 %d 点灵机未保留" % floori(probe_cult.load_clipped))
	_say("已进入：%s · %s（种子 %d）%s" % [character_name, world_name, grid.world_seed,
		"" if notes.is_empty() else "\n" + "\n".join(notes)])
	return true


## 换上角色的外观。--outfit= 只改画面上的衣装，不进存档。
func _wear(look: Dictionary) -> void:
	character_look = look.duplicate()
	var shown := character_look.duplicate()
	if _cli.has("outfit"):
		shown["outfit"] = _cli["outfit"]
		shown["cloth"] = PlayerSkin.BASE_CLOTH.get(shown["outfit"], shown["cloth"])
	_player_view.skin.set_look(shown)
	_player_view.skin.warm()


func _show_start_screen() -> void:
	if LegacyImport.pending(store, slot):
		var res := LegacyImport.run(store, slot, registry, session.make_generator, Cultivation.from_data(data, CULTIVATION_ID))
		if str(res["error"]) != "":
			store.warnings.append("旧存档导入失败（旧文件未改动）：" + str(res["error"]))
	_start_screen = StartScreen.new()
	_start_screen.setup(store, cultivation.params.origin)
	_start_screen.chosen.connect(_on_start_chosen)
	add_child(_start_screen)


func _on_start_chosen(cid: String, new_name: String, wid: String, new_seed: int) -> void:
	var draft: Variant = null
	if cid == "":
		var fresh := Cultivation.from_data(data, CULTIVATION_ID)
		var why := fresh.start_as(_start_screen.plan())
		if why != "":
			_start_screen.fail(why)
			return
		var book := BlueprintBook.new()
		OriginPlan.grant(fresh, book)
		cid = SaveStore.new_id("c")
		draft = CharacterSave.serialize(cid, new_name, fresh, BehaviorLog.new(), CharacterSave.DEFAULT_DIFFICULTY, 0.0, book, _start_screen.look())
	if wid == "":
		if not _load_character_only(cid, draft):
			_start_screen.fail("角色存档无效，未写入")
			return
		_new_world(new_seed, _start_screen.shape())
	elif not _enter(cid, wid, draft):
		_start_screen.fail("组合加载失败，请检查存档")
		return
	if (draft != null or wid.is_empty()) and not _save_game():
		_start_screen.fail("写档失败，未发布新组合。请重试")
		return
	_start_screen.queue_free()
	_start_screen = null
	_clear_strokes()


## 只读角色（去新世界时）。
func _load_character_only(cid: String, draft: Variant = null) -> bool:
	if _tx_blocks("读取角色"):
		return false
	var probe_cult := Cultivation.from_data(data, CULTIVATION_ID)
	var probe_log := BehaviorLog.new()
	var probe_bp := BlueprintBook.new()
	var cr := CharacterSave.apply(draft if draft != null else store.read("characters", cid), probe_cult, probe_log, probe_bp, registry.has_id)
	if cr.error != "" or (cr.id != "" and cr.id != cid):
		_say("读取角色失败：" + cr.error)
		return false
	power.discard_pending()
	cultivation.apply_dict(probe_cult.to_dict(), [], probe_cult.inventory)
	cultivation.inventory.apply_dict(probe_cult.inventory.to_dict())
	player.behavior.apply_dict(probe_log.to_dict())
	player.blueprints.items = probe_bp.items
	character_id = cid
	character_name = cr.name
	_wear(cr.look)
	return true


# ---- 每帧 ----

## 模态界面打开时世界暂停（审查 0033 F1：正式背包、岩匣、大地图与 B3 的重生、采集面板用同一条判定）：
## 不推进模拟（敌人、世界时间、采集额度、制作），也不把输入透传给世界。
func _modal_open() -> bool:
	return _start_screen != null or _journey != null or bag_open() or map_open()


## 第三批 F 组的正式背包 / 岩匣界面是否开着。
func bag_open() -> bool:
	return _inv_panel != null and _inv_panel.visible


## 大地图（M）是否开着。
func map_open() -> bool:
	return _map_panel != null and _map_panel.visible


## 打开大地图：世界暂停，其余界面先收起，免得透过半透明底板叠在一起。
func _open_map() -> void:
	for l: CanvasLayer in [_status_hud, _power_hud, _cult_hud, _craft_panel, _hud]:
		if l.visible:
			_hidden_by_map.append(l)
			l.visible = false
	_map_panel.open(grid, body.center())


func _on_map_closed() -> void:
	for l in _hidden_by_map:
		l.visible = true
	_hidden_by_map.clear()
	# 地图上按着的鼠标松开之前，不接收挖掘与放置
	_clear_strokes()


func _physics_process(dt: float) -> void:
	if _modal_open():
		return
	if grid == null:
		return
	var t0 := Time.get_ticks_usec()
	creatures.concealed = Input.is_action_pressed("conceal")
	var intent := Actor.Intent.new()
	if autopilot.active:
		autopilot.drive(body, grid, intent)
	else:
		intent.move = Vector2(Input.get_axis("move_left", "move_right"), Input.get_axis("move_up", "move_down"))
		intent.jump = Input.is_action_pressed("jump")
		intent.boost = Input.is_action_pressed("boost")
		intent.toggle_fly = Input.is_action_just_pressed("toggle_fly")
	_prev_pos = body.position
	# 顿帧：主角与物理停住一瞬（特效同样暂停，震屏照常）
	session.step(dt, {player.id: intent}, feel.frozen())
	_curr_pos = body.position
	if autopilot.active and autopilot.after_step(body, grid):
		_finish_autopilot()

	_work_usec += Time.get_ticks_usec() - t0


func _process(delta: float) -> void:
	if _start_screen != null or _journey != null:
		return
	if grid == null:
		return
	if bag_open():
		_process_bag_open(delta)
		return
	if map_open():
		_run_demo()
		# 提示先收起、不计时，关地图后接着显示（同背包）
		_notice_hud.visible = false
		_map_panel.refresh()
		_debug_shots()
		return
	var now := Time.get_ticks_usec()
	var t0 := now
	var frame_ms := 0.0 if _last_frame_usec == 0 else (now - _last_frame_usec) / 1000.0
	_last_frame_usec = now

	# 物理 60Hz、画面可能更高：按插值系数画在两个物理步之间。x 方向走最短路，跨接缝也平滑。
	var f := Engine.get_physics_interpolation_fraction()
	var d := Vector2(grid.shape.delta_x(_prev_pos.x, _curr_pos.x), _curr_pos.y - _prev_pos.y)
	var render_pos := _prev_pos + d * f
	feel.update(delta, body.velocity.length(), body.flying)
	_fx.frozen = feel.frozen()
	_update_camera(render_pos)
	_player_view.position = render_pos * TileSetFactory.TILE_PX
	_player_view.flying = body.flying
	_player_view.on_floor = body.on_floor
	_player_view.velocity = body.velocity
	_player_view.holding = power.lift.holding()
	_player_view.activity = activity
	_player_view.boosting = -1 if not body.flying else (1 if player.flight_mode == FlightRule.Mode.BOOST else 0)
	_update_body_fx(delta)
	_hurt_flash = maxf(0.0, _hurt_flash - delta)
	# 有正式受伤动作时不再给主角整体染红（第三批 B 组 hurt / hurt_heavy 自带受击表现）
	var hurt_art := _player_view.art != null and _player_view.art.has("char.player.hurt")
	_player_view.modulate = Color(1.0, 0.55, 0.5) if _hurt_flash > 0.0 and not hurt_art else Color.WHITE
	# 护体重构特效跟着身体中心；Vitals 重构结束时转入收尾段
	if _fx.rebuilding_fx():
		_fx.rebuild_center = (render_pos + body.size * 0.5) * TileSetFactory.TILE_PX
		if not cultivation.vitals.rebuilding():
			_fx.rebuild_done()
	_creature_view.camera_x = _camera.position.x
	_drops_view.camera_x = _camera.position.x
	_facility_view.camera_x = _camera.position.x
	_drops_view.player_center = render_pos + body.size * 0.5
	_drops_view.chest_px = _player_view.frame_point(_player_view.anim, Vector2(29, 26)) if _player_view.has_art() \
		else (render_pos + body.size * 0.5) * TileSetFactory.TILE_PX
	_update_backdrop(render_pos)
	var view := _view_rect()
	_player_view.view_rect = view
	_renderer.update_view(view)
	streamer.update(body.center())
	# 先登记本帧的出手，再跑调度器：收敛化尘在同一帧就能看到
	_hover_cell = _mouse_cell()
	_cursor.queue_redraw()
	_build.update(_hover_cell)
	_handle_edit_input()
	_run_demo()
	power.update(delta, _hover_cell, body)
	_update_cultivation(delta)
	var st := scheduler.run_frame()
	_power_hud.tier = power.tier.tier
	_power_hud.spent = power.spent()
	_power_hud.holding = power.lift.holding()
	_power_hud.ready_ratio = 1.0 - power.cooldown_left / maxf(0.001, PowerTier.of(PowerTier.Tier.FULL).cooldown)
	_update_gather_preview(delta)
	_boost_msg_left -= delta
	if player.boost_denied and _boost_msg_left <= 0.0:
		_boost_msg_left = 3.0
		_say("灵机不足以高速飞行，已降回常速（常速在最低浓度下收支平衡）")
	_power_hud.refresh()
	_refresh_cult_hud(delta)

	_work_usec += Time.get_ticks_usec() - t0
	if frame_ms > 0.0:
		_hud.record_frame(frame_ms, _work_usec / 1000.0)
		if autopilot.active:
			autopilot.record_frame(frame_ms, _work_usec / 1000.0, _renderer.visible_unpainted(), st.pending)
	_work_usec = 0
	_step_notices(delta)
	_hud.refresh(delta, _hud_lines(st))
	_debug_shots()


## 背包开着：世界暂停，只刷新状态区（数值不再变化）、调试演示与截图。
func _process_bag_open(delta: float) -> void:
	_run_demo()
	_refresh_status_hud(delta)
	# 背包盖住画面中下部：提示先收起、不计时，关背包后接着显示
	_notice_hud.visible = false
	_debug_shots()


## 调试用：到了指定帧就截图。
func _debug_shots() -> void:
	if _cli.has("screenshot") and Engine.get_process_frames() == int(_cli.get("screenshot_frame", 30)):
		_save_screenshot(str(_cli["screenshot"]))
	if _cli.has("capture"):
		_capture_frame()


## 调试用：按 --capture 的参数每隔若干帧存一张 PNG（frame_0000.png …），存满张数后退出。
func _capture_frame() -> void:
	var c: PackedStringArray = _cli["capture"]
	var start := int(c[1]) if c.size() > 1 else 30
	var every := maxi(1, int(c[2]) if c.size() > 2 else 2)
	var count := int(c[3]) if c.size() > 3 else 30
	var f := Engine.get_process_frames() - start
	if f < 0 or f % every != 0:
		return
	var k := f / every
	if k >= count:
		get_tree().quit()
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/frame_%04d.png" % [c[0], k])


## 调试用：--screenshot=路径 在第 30 帧（或 --screenshot-frame=N）截图后退出
## （可配合 --x= / --y= / --zoom= / --hide-hud 摆镜头，--demo=full|lift 演示出手）。
func _save_screenshot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(path)
	print("截图 %s：%s" % [path, error_string(err)])
	get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	# 正式背包开着：只有 B / I（开关）与 Esc（逐层返回）起作用，其余输入不透传给世界（审查 0033 F1）
	if bag_open():
		if event.is_action_pressed("craft_panel") or event.is_action_pressed("toggle_pack"):
			_inv_panel.toggle()
		elif event.is_action_pressed("ui_cancel"):
			_inv_panel.back()
		return
	# 大地图开着：M / Esc 关闭，+ / - 缩放；鼠标由地图自己处理，其余输入不透传
	if map_open():
		if event.is_action_pressed("world_map") or event.is_action_pressed("ui_cancel"):
			_map_panel.close()
		elif event.is_action_pressed("zoom_in"):
			_map_panel.step_zoom(1)
		elif event.is_action_pressed("zoom_out"):
			_map_panel.step_zoom(-1)
		return
	if _journey != null and not _journey.retrying_save and session.fallen == null and event.is_action_pressed("ui_cancel"):
		_close_journey()
		return
	if _start_screen != null or _journey != null:
		return
	if grid == null:
		return
	if event.is_action_pressed("return_start") and not autopilot.active:
		if _save_game():
			_clear_strokes()
			_show_start_screen()
		return
	if event.is_action_pressed("world_map"):
		_open_map()
		return
	if event.is_action_pressed("open_gather") and not _build.active():
		_open_gather()
		return
	if event.is_action_pressed("open_chest") and not _build.active():
		if not _try_open_chest(_mouse_cell()):
			_say("请靠近并指向岩匣，再按 O 或右键")
		return
	if _build.active() and _build_input(event):
		return
	if event.is_action_pressed("break_block"):
		if power.lift.holding():
			power.drop_lift(_body_rect())
		elif power.tier.is_area():
			if autopilot.active:
				pass
			elif not _in_reach(_mouse_cell(), power.tier.reach):
				power.deny_out_of_reach(_mouse_cell())
			elif power.begin_full(_mouse_cell()):
				_player_view.play_once("cast", int(signf(grid.shape.delta_x(body.center().x, _mouse_cell().x + 0.5))))
		else:
			_break_stroke.press_at(_mouse_cell())
	elif event.is_action_pressed("place_block"):
		if power.lift.holding():
			power.cancel_lift()
		elif _try_open_chest(_mouse_cell()):
			pass
		else:
			_place_stroke.press_at(_mouse_cell())
	elif event.is_action_pressed("lift_terrain"):
		if power.lift.holding() or _in_reach(_mouse_cell(), power.tier.reach):
			power.toggle_lift(_mouse_cell(), _body_rect())
		else:
			power.deny_out_of_reach(_mouse_cell())
	elif event.is_action_pressed("switch_power"):
		power.toggle_tier()
		_say("出力：" + ("全力" if power.tier.is_area() else "收敛"))
	elif event.is_action_pressed("power_restrained"):
		power.set_tier(PowerTier.Tier.RESTRAINED)
	elif event.is_action_pressed("power_full"):
		power.set_tier(PowerTier.Tier.FULL)
	elif event.is_action_pressed("save_game"):
		_save_game()
	elif event.is_action_pressed("load_game"):
		_load_game()
	elif event.is_action_pressed("new_world"):
		if _save_game():
			_new_world(randi() & 0x7FFFFFFF)
	elif event.is_action_pressed("cycle_shake"):
		settings.cycle_shake()
		settings.apply(feel)
		settings.save_file()
		_say("震屏强度：%d%%（F4 切换，已保存）" % roundi(settings.shake * 100.0))
		feel.shake(0.5)
	elif event.is_action_pressed("toggle_hud"):
		_hud.visible = not _hud.visible
	elif event.is_action_pressed("debug_lingji"):
		cultivation.gain(DEBUG_LINGJI)
		cultivation.add_item(STONE_ID, DEBUG_STONES)
		_say("调试：灵机 +%d、下品灵石 +%d（F6）" % [DEBUG_LINGJI, DEBUG_STONES])
	elif event.is_action_pressed("debug_materials"):
		_debug_materials()
	elif event.is_action_pressed("craft_panel") or event.is_action_pressed("toggle_pack"):
		# 第三批 F 组：B / I 开关背包（紧凑版 V2 原型）；制作面板从背包上的“制作”按钮打开
		if _inv_panel.has_art():
			_inv_panel.toggle()
		else:
			_craft_panel.toggle()
	elif event.is_action_pressed("ui_cancel") and _craft_panel.visible:
		_craft_panel.visible = false
	elif event.is_action_pressed("build_mode"):
		_build.owner_id = character_id
		_build.toggle()
	elif event.is_action_pressed("autopilot"):
		_start_autopilot()
		_say("自动绕星一圈开始（再按 F10 无效，等它飞完）")
	elif event.is_action_pressed("cycle_tile") and _build.active():
		_build.cycle_item()
	elif event.is_action_pressed("cycle_tile") and not _place_choices.is_empty():
		_place_index = (_place_index + 1) % _place_choices.size()
		var item := _place_choices[_place_index]
		_say("放置：%s（随身 %d）" % [data.text(item), cultivation.item_count(item)])
	elif event.is_action_pressed("stone_grade"):
		_select_stone(_stone_ids[(_stone_ids.find(_stone_id) + 1) % _stone_ids.size()])
		_say("炼化与凝聚：%s（随身 %d，炼化得 %d，凝聚要 %d）" % [data.text(_stone_id), cultivation.item_count(_stone_id),
			roundi(cultivation.refine_gain(player.refine_item)), roundi(cultivation.condense_cost(player.condense_item))])
	elif event.is_action_pressed("zoom_in"):
		_cli.erase("zoom")
		_zoom_index = mini(_zoom_index + 1, ZOOM_LEVELS.size() - 1)
	elif event.is_action_pressed("zoom_out"):
		_cli.erase("zoom")
		_zoom_index = maxi(_zoom_index - 1, 0)


## 每帧处理挖掘与放置：点击在输入事件里登记，拖动时补上两帧之间经过的格子。
func _handle_edit_input() -> void:
	if _wait_release:
		_wait_release = Input.is_action_pressed("break_block") or Input.is_action_pressed("place_block")
		return
	# 收敛档：逐格化尘（经化尘队列与帧预算）；全力档的出手在 _unhandled_input 里登记
	var over_ui := (_craft_panel != null and _craft_panel.has_mouse()) or (_build != null and _build.active()) \
		or (_inv_panel != null and _inv_panel.has_mouse())
	var breaking := not autopilot.active and not over_ui and not power.tier.is_area() and not power.lift.holding() \
		and Input.is_action_pressed("break_block")
	for c in _break_stroke.collect(breaking, _hover_cell):
		if not _in_reach(c):
			continue
		if _player_view.anim != "cast":
			_player_view.play_once("cast", int(signf(grid.shape.delta_x(body.center().x, c.x + 0.5))))
		# 产地点（韧草、凝露、风翎）：徒手收取一件，不化尘（B2c2）
		if session.sources.at(c) != null and not session.source_blocked(c):
			_harvest(c)
			continue
		power.restrained_break(c)
	var placing := not autopilot.active and not over_ui and not power.lift.holding() and Input.is_action_pressed("place_block")
	for c in _place_stroke.collect(placing, _hover_cell):
		if _place_choices.is_empty():
			continue
		var item := _place_choices[_place_index]
		var reason := "out_of_reach" if not _in_reach(c) else session.place_item(player, c, item, character_id)
		if reason != WorldSession.PLACE_OK:
			_say_place_fail(reason, item)


## 主角碰撞盒（格，逻辑坐标），托举放下时避让用。
func _body_rect() -> Rect2:
	return Rect2(body.position, body.size)


## --demo=full：第 10 帧在主角右下方全力一击；--demo=lift：第 5 帧托起脚下右侧的地形，然后举到头顶上方。
## --demo=preview / preview_far：切到全力档，光标停在出手距离内 / 外，看范围预览与档位图标；
## --demo=build：建造模式矩形预览（材料不够时整批标红）与一块保护区。
## --demo=facility：主角右侧放下引灵灯、归息台、岩匣，看设施画法。
## --demo=map / map_far / map_near：第 20 帧打开大地图，默认档 / 整颗星 / 最大档。
## --demo=craft：打开制作面板、放入原料并开始做一件，看面板布局。
## 第 20 帧在主角身上放一次位格抵挡（阶段 3 有敌人后才会真正触发，这里只为看素材）。
## --demo=barrage：压力测试，每 0.5 秒在附近全力一击一次，共 20 次，结束时打印 BARRAGE 统计（配合 --quit 退出）。
func _run_demo() -> void:
	if not _cli.has("demo"):
		return
	var f := Engine.get_process_frames()
	var c := Vector2i(body.center().floor())
	match str(_cli["demo"]):
		"build":
			# B2b：建造模式矩形预览与保护区（截图用）
			if f == 2:
				cultivation.add_item("item.rock_brick", 10)
				_build.owner_id = character_id
				session.zones.add(c + Vector2i(-12, -6), c + Vector2i(-4, 2), character_id)
				_build.toggle()
				_build.cycle_tool()
				_build.cycle_tool()
				_build.item_index = maxi(0, _place_choices.find("item.rock_brick"))
				_build.press(c + Vector2i(3, -6))
				_build.update(c + Vector2i(7, -3))
				_build.release(c + Vector2i(7, -3))
		"facility":
			# B2c1：主角右侧放一盏灯、一座归息台、一个岩匣（截图用）
			if f == 2:
				for item: String in ["item.spirit_lamp", "item.rest_altar", "item.rock_chest"]:
					cultivation.add_item(item, 1)
				var x := c.x + 3
				for item: String in ["item.spirit_lamp", "item.rest_altar", "item.rock_chest"]:
					var y := 0
					while y < grid.shape.height_cells - 1 and grid.get_fg(x, y + 1) == TileRegistry.AIR:
						y += 1
					var why := session.place_item(player, Vector2i(x, y), item, character_id)
					if why != "":
						_say("demo 放置 %s 失败：%s" % [item, why])
					x += 3
		"map", "map_far", "map_near":
			# 大地图：默认档 / 缩到整颗星 / 放到最大（截图用）
			if f == 20:
				_open_map()
				for i in 8 if str(_cli["demo"]) != "map" else 0:
					_map_panel.step_zoom(-1 if str(_cli["demo"]) == "map_far" else 1)
		"craft":
			# B2：打开制作面板并放入原料，看面板布局（截图用）
			if f == 2:
				_debug_materials()
				cultivation.add_item(STONE_ID, 6)
				_craft_panel.toggle()
				_on_craft_requested("recipe.r06")
		"drops":
			# 第三批 C 组：身边放三类掉落（真实 WorldDrops），走过去拾取；随后塞满随身包再放一堆，看空心包
			var fy := floori(body.feet().y - 0.5)
			if f == 2:
				session.world_drops.add(Vector2i(c.x + 4, fy), STONE_ID, 12)
				session.world_drops.add(Vector2i(c.x + 9, fy), "item.weathered_sand", 4)
				session.world_drops.add(Vector2i(c.x + 14, fy), "item.xingyun_robe", 1)
				session.world_drops.add(Vector2i(c.x - 6, fy), "item.rock_brick", 15)
			if f == 40:
				Input.action_press("move_right")
			if f == 130:
				Input.action_release("move_right")
			if f == 150:
				# 用岩砖把随身包每一格都占满（加到放不下为止，余数丢弃）
				cultivation.inventory.carry.add("item.rock_brick", 1 << 20)
				session.world_drops.add(Vector2i(c.x + 1, fy), "item.storage_bag", 1)
		"bag":
			# 第三批 F 组：随身包放入物品、装上储物袋、身边放一个岩匣并打开（截图用）
			if f == 2:
				for id in ["item.lingshi.low", "item.lingshi.mid", "item.lingshi.high", "item.weathered_sand", "item.rock_brick",
						"item.xingyun_robe", "item.rock_chest"]:
					cultivation.add_item(id, 5 if id.begins_with("item.lingshi") else 1)
				cultivation.add_item("item.storage_bag", 1)
				var carry := cultivation.inventory.carry
				for i in carry.size():
					if carry.at(i) != null and carry.at(i).id == "item.storage_bag":
						InventoryOps.equip(session, player, "carry", i)
						break
				var cell := Vector2i(c.x + 2, floori(body.feet().y - 0.5))
				var chest := session.containers.create(cell, "item.rock_chest")
				if chest != null:
					chest.container.add("item.rock_brick", 30)
					chest.container.add("item.weathered_sand", 12)
					_inv_panel.open_chest(InventoryOps.world_ref(cell))
			if f == 20:
				# 固定一格详情（点击固定的效果），鼠标放在背包右侧
				_inv_panel._pinned = {"ref": "carry", "i": 2}
				_inv_panel._mouse = Vector2(560, 300)
		"moves":
			# 第三批 B/D 组：按时间表模拟按键（走真实输入路径）演示跑、转身、跳、落地、纳灵、凝聚、修炼、出掌、常速与高速飞行
			_demo_moves(f, c)
		"hud":
			# 第三批 E/G 组：随身包放入物品、同阶受击两次（真实结算），看三条、损失段、快捷栏图标（截图用）
			if f == 2:
				cultivation.add_item(STONE_ID, 12)
				for id in ["item.weathered_sand", "item.rock_brick", "item.lingshi.mid"]:
					cultivation.add_item(id, 7)
				cultivation.gain(200.0)
			if f == 20 or f == 40:
				var h := CreatureField.Hit.new()
				h.result = CombatRule.resolve(player_rank, player_rank, 50)
				h.path = cultivation.take_attack(player_rank, 50.0)
				h.affected = h.path.any_effect()
				_defense_fx(h, body.center() * TileSetFactory.TILE_PX, body.center().x * TileSetFactory.TILE_PX + 80.0)
		"barrage":
			if f == 1:
				_barrage = {"frames": 0, "work_max_ms": 0.0, "cells": 0, "fx_max": 0}
			elif f > 1 and f <= 1220:
				var fs := _hud.frame_stats()
				_barrage["frames"] += 1
				_barrage["work_max_ms"] = maxf(float(_barrage["work_max_ms"]), float(fs["work_max"]))
				_barrage["fx_max"] = maxi(int(_barrage["fx_max"]), _fx.count())
				if f % 30 == 0 and f <= 1200:
					var k := f / 30
					_barrage["cells"] += power.fire_full(c + Vector2i((k * 7) % 21 - 10, 4 + (k * 3) % 8))
			elif f == 1221:
				var fs := _hud.frame_stats()
				_barrage["last120_avg_ms"] = fs["avg"]
				_barrage["last120_max_ms"] = fs["max"]
				_barrage["dissolved"] = power.queue.dissolved
				_barrage["spent"] = power.spent()
				_barrage["script_errors"] = _errors.count
				print("BARRAGE " + JSON.stringify(_barrage))
				if _cli.has("quit"):
					get_tree().quit(0 if _errors.count == 0 else 1)
		"full":
			if f == 10:
				power.fire_full(c + Vector2i(6, 6))
		"creatures":
			# 主角两侧各放敌人：右边一群砂甲虫（看位格抵挡），左边一只灵化兽（看同阶相争）
			if f == 5:
				var feet := body.feet()
				for k in 3:
					creatures.spawn_at("creature.sand_crawler", Vector2(feet.x + 4.0 + k * 2.6, feet.y))
				creatures.spawn_at("creature.spirit_beast", Vector2(feet.x - 7.0, feet.y))
		"lift":
			if f == 5:
				power.toggle_lift(c + Vector2i(8, 6), _body_rect())
		"preview", "preview_far":
			if f == 2:
				power.set_tier(PowerTier.Tier.FULL)
			if f == 20:
				_fx.guarded(body.center() * TileSetFactory.TILE_PX, body.center().x * TileSetFactory.TILE_PX + 100.0)
	if str(_cli["demo"]) == "lift" and power.lift.holding():
		_hover_cell = c + Vector2i(4, -10)
	elif str(_cli["demo"]) == "preview":
		_hover_cell = c + Vector2i(8, 5)
	elif str(_cli["demo"]) == "preview_far":
		_hover_cell = c + Vector2i(26, 4)


# ---- 修行与敌人 ----

func _start_autopilot() -> void:
	autopilot.start(body, scheduler)
	session.set_invulnerable(true)


## 每帧：按住 C 纳灵、V 炼化、X 修炼（三者互斥，按优先顺序取一个）；体魄恢复。规则在 Actor，这里只读按键、出提示。
func _update_cultivation(delta: float) -> void:
	var intent := Actor.Intent.new()
	for a: String in Actor.ACTIVITIES:
		if Input.is_action_pressed(_action_of(a)):
			intent.held.append(a)
		if Input.is_action_just_pressed(_action_of(a)):
			intent.pressed.append(a)
	var allowed := not autopilot.active and not power.lift.holding()
	var events: Dictionary = session.update_activities(delta, {player.id: intent}, {player.id: allowed})
	for e: Dictionary in events.get(player.id, []):
		match str(e["code"]):
			"need_still":
				_say("纳灵、炼化、修炼都要静下来（站定或悬停）")
			"absorb_boosting":
				_say("高速飞行时不能纳灵，先松开 Shift")
			"no_item":
				_say("没有%s可以炼化（化尘灵石脉或击败灵化兽获得）" % data.text(_stone_id))
			"lingji_full":
				_say(_no_room_text())
			"at_cap":
				_say("外物积累已至极限（%s），灵机再多也推不动了，需寻得一点真" % Cultivation.format_bp(cultivation.stage_cap_bp()), IMPORTANT_MESSAGE_HOLD)
			"no_lingji":
				_say("没有灵机可以投入转化")
			"refined":
				_player_view.attach_fx("fx.refine")
				_say("炼化一块%s，得灵机 %d" % [data.text(_stone_id), roundi(float(e["amount"]))])
			"rank":
				_say("这块灵石的位格高于你，炼化不了")
			"condensed":
				_condense_done = true
				_player_view.release_fx("fx.condense")
				_say("凝聚一枚%s，花灵机 %d（按住 Z）" % [data.text(str(e["item"])), roundi(cultivation.condense_cost(player.condense_item))])
			"condense_no_lingji":
				_say("灵机不够凝聚%s（要 %d）" % [data.text(_stone_id), roundi(cultivation.condense_cost(player.condense_item))])
			"condense_bag_full":
				_say("随身包满了，凝聚的灵石放不下")
			"condense_rank", "not_condensable":
				_say("现在的位格凝聚不了%s" % data.text(_stone_id))


## 光标处的采集预览，每 0.15 秒或光标换格时刷新一次。
func _update_gather_preview(delta: float) -> void:
	_preview_left -= delta
	if _preview_left > 0.0 and _hover_cell == _preview_cell:
		return
	_preview_left = 0.15
	_preview_cell = _hover_cell
	var show := not autopilot.active and _in_reach(_hover_cell, power.tier.reach)
	var p := power.preview(_hover_cell) if show else {}
	_power_hud.preview_text = power.preview_text_of(p)
	_preview_routes = p.get("cells_routes", [])


func _select_stone(id: String) -> void:
	_stone_id = id
	player.refine_item = data.entry(id)
	player.condense_item = data.entry(id)
	# 换品级会从头凝聚，凝聚特效也重放
	if _prev_activity == "condense":
		_player_view.drop_fx("fx.condense")
		_prev_activity = ""


## 接不住整块灵石时说清楚原因：这一品级本来就超过现在的灵机上限，还是只是余量不够。
func _no_room_text() -> String:
	var gain := roundi(cultivation.refine_gain(player.refine_item))
	if gain > cultivation.capacity() + 1e-6:
		return "%s一块有灵机 %d，超过现在的灵机上限，还炼化不了（N 键换品级）" % [data.text(_stone_id), gain]
	return "灵机余量接不住整块%s（要空出 %d），先用掉一些再炼化" % [data.text(_stone_id), gain]


func _action_of(a: String) -> String:
	return {"absorb": "absorb", "refine": "refine", "condense": "condense", "convert": "cultivate"}[a]


func _refresh_cult_hud(delta: float) -> void:
	_cult_hud.rank_text = _rank_text()
	_cult_hud.conversion = cultivation.conversion
	_cult_hud.conversion_text = Cultivation.format_bp(cultivation.conversion_bp)
	_cult_hud.stage_cap = cultivation.stage_cap()
	_cult_hud.lingji = cultivation.lingji
	_cult_hud.capacity = cultivation.capacity()
	_cult_hud.guard = cultivation.guard
	_cult_hud.max_guard = cultivation.max_guard()
	_cult_hud.guard_rebuilding = cultivation.vitals.rebuilding()
	_cult_hud.vitality = cultivation.vitality
	_cult_hud.max_vitality = cultivation.max_vitality()
	_cult_hud.stones = cultivation.item_count(_stone_id)
	_cult_hud.stone_name = data.text(_stone_id)
	_cult_hud.activity = activity
	_cult_hud.refine_progress = 0.0 if cultivation.refine_left < 0.0 else 1.0 - cultivation.refine_left / maxf(0.001, cultivation.refine_seconds())
	_cult_hud.refresh(delta)
	_refresh_status_hud(delta)


## 动作演示时间表：[帧, 动作, 按下 true / 松开 false]
const DEMO_MOVES := [
	[10, "move_right", true], [55, "move_right", false], [56, "move_left", true], [90, "move_left", false],
	[100, "jump", true], [108, "jump", false],
	[160, "absorb", true], [250, "absorb", false],
	[260, "condense", true], [420, "condense", false],
	[430, "condense", true], [450, "condense", false],
	[470, "cultivate", true], [560, "cultivate", false],
	[620, "toggle_fly", true], [622, "toggle_fly", false], [630, "move_right", true],
	[700, "boost", true], [800, "boost", false], [820, "move_right", false],
]


func _demo_moves(f: int, c: Vector2i) -> void:
	if f == 2:
		cultivation.gain(400.0)
		cultivation.add_item(STONE_ID, 3)
	for e: Array in DEMO_MOVES:
		if int(e[0]) == f:
			if bool(e[2]):
				Input.action_press(str(e[1]))
			else:
				Input.action_release(str(e[1]))
	if f == 580:
		power.fire_full(c + Vector2i(6, 3))
		_player_view.play_once("cast", 1)


## 右键点到世界容器（岩匣）：在存取距离内就打开岩匣与背包（第三批 F 组）。返回是否打开了。
func _try_open_chest(cell: Vector2i) -> bool:
	if _inv_panel == null or not _inv_panel.has_art() or session.containers == null:
		return false
	var e := session.containers.at(cell)
	if e == null:
		return false
	var ref := InventoryOps.world_ref(e.cell)
	if InventoryOps.resolve(session, player, ref) == null:
		_say("离岩匣太远")
		return true
	_inv_panel.open_chest(ref)
	return true


## 正式状态区：只读模拟层的数值（护体、体魄、灵机、修为、额度、随身包），不改任何东西。
func _refresh_status_hud(delta: float) -> void:
	if _status_hud == null or not _status_hud.has_art():
		return
	var h := _status_hud
	h.guard = cultivation.guard
	h.max_guard = cultivation.max_guard()
	h.guard_rebuilding = cultivation.vitals.rebuilding()
	h.vitality = cultivation.vitality
	h.max_vitality = cultivation.max_vitality()
	h.lingji = cultivation.lingji
	h.capacity = cultivation.capacity()
	h.conversion = cultivation.conversion
	h.rank_text = _rank_text()
	h.at_cap = cultivation.at_cap()
	h.conversion_text = Cultivation.format_bp(cultivation.conversion_bp)
	h.tier = power.tier.tier
	h.holding = power.lift.holding()
	h.full_ready = power.cooldown_left <= 0.0
	h.activity = activity
	h.stones = cultivation.item_count(_stone_id)
	h.stone_grade = data.text(_stone_id).left(1)
	h.growth = cultivation.growth_ratio()
	h.quota = cultivation.quota.value
	h.quota_max = cultivation.quota.max_value
	h.carry = cultivation.inventory.carry
	h.grid = grid
	h.player_cell = Vector2i(body.center().floor())
	h.panel_open = _inv_panel != null and _inv_panel.visible
	if h.panel_open:
		_inv_panel.rank_text = h.rank_text
	h.refresh(delta)


func _rank_text() -> String:
	for s: Dictionary in cultivation.realm.get("sub_ranks", []):
		if int(s["sub_rank"]) == player_rank.sub_rank:
			return data.text(str(cultivation.realm.get("name_key", ""))) + data.text(str(s.get("name_key", "")))
	return data.text(str(cultivation.realm.get("name_key", "")))


func _on_broke_through(change: Dictionary) -> void:
	player.behavior.milestone("breakthrough.%s.%d" % [str(cultivation.realm.get("id", "")), int(change["new_sub_rank"])])
	_say("突破：%s！转化率 %d%%" % [_rank_text(), floori(cultivation.conversion_bp / 100.0)], IMPORTANT_MESSAGE_HOLD)
	feel.shake(BREAKTHROUGH_SHAKE)
	feel.hitstop(BREAKTHROUGH_HITSTOP)
	feel.punch_zoom(BREAKTHROUGH_ZOOM, BREAKTHROUGH_ZOOM_HOLD)
	if _cult_hud != null:
		_cult_hud.banner("突破 · " + _rank_text(), BREAKTHROUGH_BANNER, _growth_text(change))
	if _fx != null:
		var c := body.center() * TileSetFactory.TILE_PX
		_fx.shockwave(c, true)


## 突破横幅第二行：三项上限“旧值 → 新值”。
static func _growth_text(change: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k: Array in [["灵机上限", "lingji"], ["体魄上限", "vitality"], ["护体上限", "guard"]]:
		parts.append("%s %d → %d" % [k[0], roundi(float(change["before"][k[1]])), roundi(float(change["after"][k[1]]))])
	return "\n".join(parts)


## 敌人打主角：被位格挡下（不耗灵机）或同阶伤到体魄。
func _on_player_attacked(_a: Actor, h: CreatureField.Hit) -> void:
	var from_px := h.creature.body.center().x * TileSetFactory.TILE_PX
	var me_px := body.center() * TileSetFactory.TILE_PX
	# 敌人的 x 按最短路搬到主角这一侧
	from_px = me_px.x + grid.shape.delta_x(body.center().x, h.creature.body.center().x) * TileSetFactory.TILE_PX
	if h.result.guarded():
		player_guarded += 1
		_fx.guarded(me_px, from_px)
		_player_view.play_once("guard", 1 if from_px >= me_px.x else -1)
		var now := Time.get_ticks_msec()
		if now - _last_guard_msg_ms > 1500:
			_last_guard_msg_ms = now
			_say("%s的攻击被你的位格挡下（不耗灵机）" % data.text(h.creature.id))
		return
	# 实际受击才有受伤反馈与击退；位格允许作用但零效的命中什么都不做（审查 0008 F4）
	if not h.affected or creatures.player_invulnerable:
		return
	_defense_fx(h, me_px, from_px)
	player_hurt += 1
	if not _contest_hint_shown:
		_contest_hint_shown = true
		_say("同阶相争：%s与你同为一阶，它的攻击会伤到体魄（只有凡俗的攻击才会被位格挡下）" % data.text(h.creature.id), IMPORTANT_MESSAGE_HOLD)
	_hurt_flash = PLAYER_HURT_FLASH
	feel.shake(PLAYER_HIT_SHAKE)
	var away := signf(me_px.x - from_px)
	body.velocity = Vector2(PLAYER_KNOCKBACK.x * (away if away != 0.0 else 1.0), PLAYER_KNOCKBACK.y)


## 三层防御的表现分流（第三批 A 组）：只读 DefensePath 结果与 Vitals 状态，不改任何数值。
## 护体有实际抵消 → 护体受击；这一下把护体打空（Vitals 进入重构）→ 护体破碎并开始重构循环；
## 余伤到达体魄 → 体魄受伤（对准 hurt 的受击点）；体魄归零 → 重伤扬尘（固定在受击时的脚底）。
func _defense_fx(h: CreatureField.Hit, me_px: Vector2, from_px: float) -> void:
	var guard_loss := 0.0
	var body_dmg := 0
	if h.path != null:
		guard_loss = h.path.absorbed[0] if h.path.absorbed.size() > 0 else 0.0
		body_dmg = h.path.damage()
	if guard_loss > 0.0:
		if cultivation.vitals.rebuilding():
			_fx.guard_break(me_px, from_px)
		else:
			_fx.guard_hit(me_px, from_px)
	if body_dmg > 0 or h.path == null:
		var face := 1 if from_px >= me_px.x else -1
		_player_view.play_once("hurt_heavy" if h.knocked_out else "hurt", face)
		_fx.body_hit(_player_view.art_point("hurt", "hit_px", me_px), from_px)
	if h.knocked_out:
		_fx.heavy_wound(Vector2(me_px.x, (body.position.y + body.size.y) * TileSetFactory.TILE_PX), from_px)


## 重伤（测试与调试也直接调用）：规则在 WorldSession.knockout，表现在 _on_knocked_out。
func _knockout(by_id: String) -> void:
	session.knockout(player, by_id)


func _on_knocked_out(_a: Actor, by_id: String, lost: float) -> void:
	knockouts += 1
	_after_teleport()
	_say("被%s打成重伤，失去 %d 灵机" % [data.text(by_id), int(lost)], IMPORTANT_MESSAGE_HOLD)
	_clear_strokes()
	_journey = JourneyPanel.new()
	add_child(_journey)
	_journey.death(session, player, data, world_name, lost)
	_journey.revive.connect(_revive)


func _clear_strokes() -> void:
	_break_stroke = EditStroke.new()
	_place_stroke = EditStroke.new()
	_wait_release = true


func _close_journey() -> void:
	_journey.queue_free()
	_journey = null
	_clear_strokes()


func _revive(id: String) -> void:
	if _journey == null:
		return
	var fallback := false
	if not _journey.retrying_save:
		if session.fallen != player:
			return
		fallback = not session.respawn(player, id)
		_after_teleport()
	if not _save_game():
		_journey.show_save_retry()
		return
	if fallback:
		_say("归息台失效，已回到初始安全点并存档")
	_close_journey()


func _sync_route() -> void:
	# 预览和执行共用队列副本，角色切换时从未修改的表重新派生。
	var presets: Dictionary = power.gather_presets.duplicate(true)
	var refine: Array = presets["restrained"]["refine"]
	for item: String in session.catalog.ids():
		if session.catalog.category(item) == "lingshi":
			refine.erase(item)
	refine.erase("category:lingshi")
	if cultivation.refine_stones:
		refine.append("category:lingshi")
	power.queue.presets = presets


func _open_gather() -> void:
	_journey = JourneyPanel.new()
	add_child(_journey)
	var cell := _mouse_cell()
	var preview := power.preview_text(cell) if _in_reach(cell, power.tier.reach) else "目标超出范围"
	_journey.gather(preview, cultivation.refine_stones, power.queue.pending() > 0)
	_journey.closed.connect(_close_journey, CONNECT_ONE_SHOT)
	_journey.route_changed.connect(func(enabled: bool) -> void:
		if power.queue.pending() > 0:
			_journey.show_busy()
			return
		cultivation.set_refine_stones(enabled)
		_sync_route()
		_close_journey())


## 出手打到敌人：被挡下放位格无效特效，击杀放化尘。
func _on_creatures_hit(hits: Array) -> void:
	for h: CreatureField.Hit in hits:
		var c := h.creature
		var cell := Vector2i(c.body.center().floor())
		if h.result.guarded():
			_fx.resisted(cell, 0)
		else:
			# 命中火花对准敌方身体上离主角最近的点
			var me := body.center() * TileSetFactory.TILE_PX
			var r := Rect2(c.body.position * TileSetFactory.TILE_PX, c.body.size * TileSetFactory.TILE_PX)
			# 敌人的 x 按最短路搬到主角这一侧（接缝两侧）
			r.position.x = me.x + grid.shape.delta_x(body.center().x, c.body.center().x) * TileSetFactory.TILE_PX - r.size.x * 0.5
			_fx.hit_spark(Vector2(clampf(me.x, r.position.x, r.end.x), clampf(me.y, r.position.y, r.end.y)), me.x)
		if h.result.guarded():
			pass
		elif h.killed:
			player.behavior.record("kill.%s" % c.id)
			var dust := registry.index_of(str(CreatureView.DUST_TILE.get(c.id, "tile.weathered_sand")))
			for y in range(floori(c.body.position.y), ceili(c.body.position.y + c.body.size.y)):
				for x in range(floori(c.body.position.x), ceili(c.body.position.x + c.body.size.x)):
					_fx.dissolve(Vector2i(x, y), dust, c.body.center() * TileSetFactory.TILE_PX, false)
			for item: String in h.drops:
				_say("%s化尘，收取%s ×%d" % [data.text(c.id), data.text(item), h.drops[item]])
			for item: String in h.stashed:
				_say("随身包满了：%s ×%d 记入待领取，腾出空位后自动收回" % [data.text(item), h.stashed[item]])
			for item: String in h.dropped:
				_say("随身包满了：%s ×%d 落在原地，腾出空位后走过去拾取" % [data.text(item), h.dropped[item]])
			for item: String in h.discarded:
				_say("待领取也满了：%s ×%d 已消散" % [data.text(item), h.discarded[item]])


func _in_reach(c: Vector2i, reach: float = REACH_CELLS) -> bool:
	return session.in_reach(player, c, reach)


func _mouse_cell() -> Vector2i:
	return Vector2i((get_global_mouse_position() / TileSetFactory.TILE_PX).floor())


func _finish_autopilot() -> void:
	var rep := autopilot.report(scheduler)
	rep["script_errors"] = _errors.count
	var ok: bool = bool(rep["lap_completed"]) and float(rep["max_step_cells"]) < 2.0 and _errors.count == 0
	if int(rep["unpainted_frames"]) > 0:
		push_warning("绕星途中有 %d 帧画面未画完（调度预算跟不上）" % int(rep["unpainted_frames"]))
	rep["ok"] = ok
	var line := "AUTOPILOT " + JSON.stringify(rep)
	print(line)
	_say("绕星一圈完成：帧间隔平均 %.2f ms、最慢 %.1f ms，掉帧（超过 %.0f ms）%d 帧；脚本平均 %.2f ms、最慢 %.1f ms；画面空洞帧 %d" % [
		rep["avg_ms"], rep["max_ms"], rep["hitch_threshold_ms"], rep["hitch_frames"], rep["work_avg_ms"],
		rep["work_max_ms"], rep["unpainted_frames"]])
	if _cli.has("quit"):
		get_tree().quit(0 if ok else 1)


# ---- 镜头、光标与面板 ----

## 玩家用滚轮选的缩放（屏幕像素 / 世界像素），不含出手与飞行的临时拉远。
func _base_zoom() -> float:
	return float(_cli.get("zoom", ZOOM_LEVELS[_zoom_index])) * WORLD_PX_SCALE


func _update_camera(pos_cells: Vector2) -> void:
	_camera.zoom = Vector2.ONE * _base_zoom() * feel.zoom_mul
	_camera.position = (pos_cells + body.size * 0.5) * TileSetFactory.TILE_PX
	_camera.offset = feel.offset / _camera.zoom.x


func _view_rect() -> Rect2:
	var size := get_viewport_rect().size / _camera.zoom
	return Rect2(_camera.position - size * 0.5, size)


## 采集去向标记（第三批 C 组 ui.gather_mark）：预览里每格的去向，按变体取一对帧、在对内 4 fps 交替。
const GATHER_MARK_ID := "ui.gather_mark"
const GATHER_MARK_VARIANT := {"keep": "bag", "refine": "refine", "world_drop": "ground", "discard": "disperse",
	"dissipate": "disperse", "keep_block": "full_keep", "blocked": "rank_block", "queued": "queued", "dust": "dust"}
var _preview_routes: Array = []


func _draw_gather_marks() -> void:
	if _preview_routes.is_empty() or art == null or not art.has(GATHER_MARK_ID):
		return
	var tex := art.texture(GATHER_MARK_ID)
	var k := int(Time.get_ticks_msec() / 1000.0 * art.fps(GATHER_MARK_ID))
	for e: Array in _preview_routes:
		var v := art.variant_frame(GATHER_MARK_ID, str(GATHER_MARK_VARIANT.get(str(e[1]), "dust")), k)
		if v < 0:
			continue
		var src := art.frame_rect(GATHER_MARK_ID, v)
		_cursor.draw_texture_rect_region(tex, Rect2(Vector2(e[0] as Vector2i) * TileSetFactory.TILE_PX, src.size), src)


func _draw_cursor() -> void:
	_draw_motes()
	_draw_gather_marks()
	if activity != "":
		if not _player_view.has_art():
			_draw_activity_aura()
	var pos := Vector2(_hover_cell * TileSetFactory.TILE_PX)
	# 全力档：预览化尘范围。合法取 ui.range_preview 0–1 帧，超距取 2–3 帧；只贴在范围边缘的格子上。
	if power != null and power.tier.is_area() and not power.lift.holding():
		var ok := _in_reach(_hover_cell, power.tier.reach)
		var ready := power.cooldown_left <= 0.0
		var preview := art.texture("ui.range_preview")
		if preview != null:
			var i := range_preview_frame(ok, Time.get_ticks_msec() / 1000.0)
			var src := art.frame_rect("ui.range_preview", i)
			var mod := Color(1, 1, 1, 1.0 if ready or not ok else 0.4)
			for d: Vector2i in _range_ring(power.tier.dissolve_radius):
				_cursor.draw_texture_rect_region(preview, Rect2(Vector2((_hover_cell + d) * TileSetFactory.TILE_PX), src.size), src, mod)
			if not ok:
				# 超距：素材的红虚线在赤褐页岩和黄昏天空前太淡，外加一圈熔光实线
				var center := pos + Vector2.ONE * TileSetFactory.TILE_PX * 0.5
				_cursor.draw_arc(center, power.tier.dissolve_radius * TileSetFactory.TILE_PX, 0.0, TAU, 96, OUT_OF_REACH_COLOR, 2.0)
		else:
			var center := pos + Vector2.ONE * TileSetFactory.TILE_PX * 0.5
			var r := power.tier.dissolve_radius * TileSetFactory.TILE_PX
			# 灵光：可以出手；暗：冷却中；地火红：超出出手距离
			var col := Color("#8ce0c8", 0.45 if ready else 0.15)
			if not ok:
				col = Color("#b83a1e", 0.6)
			for k in 48:
				if k % 2 == 0:
					_cursor.draw_arc(center, r, TAU * k / 48.0, TAU * (k + 1) / 48.0, 4, col, 1.5)
	var tex := art.texture("ui.tile_select")
	if tex == null:
		_cursor.draw_rect(Rect2(pos, Vector2.ONE * TileSetFactory.TILE_PX), Color(1, 1, 1, 0.8), false, 1.0)
		return
	var n := art.frame_count("ui.tile_select")
	var i := int(Time.get_ticks_msec() / 1000.0 * art.fps("ui.tile_select")) % n
	var src := art.frame_rect("ui.tile_select", i)
	_cursor.draw_texture_rect_region(tex, Rect2(pos, src.size), src)


## 第三批 D 组：凝聚（持续段循环、完成段在 condensed 事件后播、中途松手换失败散开）、
## 纳灵光点（从附近已加载的灵石脉飘向胸口）、高速付不起降回常速时的断流。只读模拟状态。
const MOTE_ID := "fx.absorb_mote"
const MOTE_EVERY := 0.18
const MOTE_RADIUS := 7
var _condense_done := false
var _prev_activity := ""
var _was_boost_denied := false
var _mote_left := 0.0
var _motes: Array = []   # [起点像素, 已飞时间, 总时间]


func _update_body_fx(delta: float) -> void:
	var a := activity
	if a == "condense" and _prev_activity != "condense":
		_condense_done = false
		_player_view.attach_fx("fx.condense")
	elif _prev_activity == "condense" and a != "condense" and not _condense_done:
		_player_view.drop_fx("fx.condense")
		_player_view.attach_fx("fx.condense_fail")
	_prev_activity = a
	if player.boost_denied and not _was_boost_denied and body.flying:
		_player_view.attach_fx("fx.boost_fail", false)
	_was_boost_denied = player.boost_denied
	# 纳灵光点：按真实灵石脉位置生成，飞向胸口（只取已加载 chunk 的格，不触发生成）
	var chest := _player_view.frame_point("absorb", Vector2(29, 26)) if _player_view.has_art() else body.center() * TileSetFactory.TILE_PX
	if a == "absorb" and art != null and art.has(MOTE_ID):
		_mote_left -= delta
		if _mote_left <= 0.0:
			_mote_left = MOTE_EVERY
			var c := Vector2i(body.center().floor())
			var cell := c + Vector2i(randi_range(-MOTE_RADIUS, MOTE_RADIUS), randi_range(-MOTE_RADIUS, MOTE_RADIUS))
			var cx := floori(float(grid.shape.wrap_x(cell.x)) / WorldShape.CHUNK_SIZE)
			var cy := floori(float(cell.y) / WorldShape.CHUNK_SIZE)
			if grid.shape.in_bounds_y(cell.y) and grid.is_loaded(cx, cy) and registry.id_of(grid.get_fg(cell.x, cell.y)).begins_with("tile.lingshi_vein"):
				var from := (Vector2(cell) + Vector2(0.5, 0.5)) * TileSetFactory.TILE_PX
				from.x = chest.x + grid.shape.delta_x(chest.x / TileSetFactory.TILE_PX, from.x / TileSetFactory.TILE_PX) * TileSetFactory.TILE_PX
				_motes.append([from, 0.0, 0.6 + randf() * 0.4])
	var keep: Array = []
	for m: Array in _motes:
		m[1] += delta
		if m[1] < m[2]:
			keep.append(m)
	_motes = keep
	if not _motes.is_empty() or a == "absorb":
		_cursor.queue_redraw()
	_mote_chest = chest


var _mote_chest := Vector2.ZERO


func _draw_motes() -> void:
	if _motes.is_empty() or art == null or not art.has(MOTE_ID):
		return
	var tex := art.texture(MOTE_ID)
	var n := art.frame_count(MOTE_ID)
	for m: Array in _motes:
		var k: float = m[1] / m[2]
		var p: Vector2 = (m[0] as Vector2).lerp(_mote_chest, k * k)
		var src := art.frame_rect(MOTE_ID, int((m[1] + float(m[2])) * art.fps(MOTE_ID)) % n)
		_cursor.draw_texture_rect_region(tex, Rect2((p - src.size * 0.5).round(), src.size), src)


## 纳灵、炼化、修炼时主角周围的灵光（灰盒：没有正式动作素材时才画）。
## 纳灵与炼化：光点由外向内汇聚；修炼：光点贴着身体缓缓旋转。
func _draw_activity_aura() -> void:
	var c := _player_view.position + body.size * TileSetFactory.TILE_PX * 0.5
	var t := Time.get_ticks_msec() / 1000.0
	var glow := Color("#8ce0c8")
	for i in 10:
		var ph := fposmod(t * 0.7 + i / 10.0, 1.0)
		var a := TAU * i / 10.0 + t * 0.6
		var r := 18.0 + 40.0 * (1.0 - ph) if activity != "convert" else 22.0 + 3.0 * sin(t * 3.0 + i)
		var alpha := ph if activity != "convert" else 0.6
		_cursor.draw_circle(c + Vector2.from_angle(a) * r, 1.5 if activity != "refine" else 2.0, Color(glow, alpha))


## ui.range_preview 的帧：合法 0–1、超距 2–3，两帧一组按 4 FPS 交替，组与组之间不连播。
static func range_preview_frame(in_reach: bool, t: float) -> int:
	return (0 if in_reach else 2) + (floori(t * 4.0) % 2)


## 半径 radius（格）的圆盘边缘格子（相对圆心）：圆内、且上下左右至少一个邻格在圆外。
static func range_ring(radius: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var n := ceili(radius)
	var r2 := radius * radius
	for y in range(-n, n + 1):
		for x in range(-n, n + 1):
			if x * x + y * y > r2:
				continue
			for d: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
				var q := Vector2i(x, y) + d
				if q.x * q.x + q.y * q.y > r2:
					out.append(Vector2i(x, y))
					break
	return out


var _ring_cache := {}

func _range_ring(radius: float) -> Array[Vector2i]:
	if not _ring_cache.has(radius):
		_ring_cache[radius] = range_ring(radius)
	return _ring_cache[radius]


func _setup_mouse_cursor() -> void:
	var tex := art.texture("ui.cursor")
	if tex != null:
		Input.set_custom_mouse_cursor(tex, Input.CURSOR_ARROW, art.vec2("ui.cursor", "hotspot", Vector2.ZERO))


## 视差背景的基准高度：平均地平线、地壳远景起点（地表下 cave_min_depth 格）、深层远景起点（地脉封层顶部）。
func _set_backdrop_levels() -> void:
	var h := float(grid.shape.height_cells)
	var p := TerrainGenerator.PARAMS
	var px := float(TileSetFactory.TILE_PX)
	_backdrop.horizon_y = h * float(p["surface_ratio"]) * px
	_backdrop.crust_y = (h * float(p["surface_ratio"]) + float(p["surface_amp"]) + float(p["cave_min_depth"])) * px
	_backdrop.deep_y = h * float(p["seal_ratio"]) * px


func _update_backdrop(render_pos: Vector2) -> void:
	var cx := render_pos.x + body.size.x * 0.5
	_cam_unwrapped += grid.shape.delta_x(_cam_last, cx)
	_cam_last = cx
	var c := Vector2(_cam_unwrapped * TileSetFactory.TILE_PX, _camera.position.y)
	_backdrop.sky_seed = grid.world_seed
	_backdrop.set_view(c, _camera.zoom.x, get_viewport_rect().size, _base_zoom())


## 建造模式下的鼠标与按键（B2b）。返回是否已处理。
func _build_input(event: InputEvent) -> bool:
	if event.is_action_pressed("break_block"):
		_build.press(_mouse_cell())
	elif event.is_action_released("break_block"):
		_build.release(_mouse_cell())
	elif event.is_action_pressed("place_block"):
		_build.cancel_or_remove(_mouse_cell())
	elif event.is_action_pressed("build_tool"):
		_build.cycle_tool()
	elif event.is_action_pressed("build_mirror"):
		_build.toggle_mirror()
	else:
		return false
	return true


# ---- 制作与放置（B2） ----

const PLACE_FAIL_TEXT := {
	"not_placeable": "%s不能作为方块放置",
	"no_item": "随身包里没有%s（B 打开背包，点“制作”）",
	"out_of_world": "超出世界上下边界，放不了%s",
	"occupied": "那里已有方块，放不了%s",
	"body": "会压到人，放不了%s",
	"rank": "位格不足，放不了%s",
	"out_of_reach": "太远了，放不了%s",
	"container": "那里有岩匣，放不了%s",
	"facility": "那里已有设施，放不了%s",
	"no_floor": "%s下面要有实心方块承托",
	"not_world": "%s不能放进世界",
	"ids_exhausted": "这个世界的设施编号已用尽，放不了%s",
	"in_transaction": "正在进行别的库存操作，放不了%s",
}
const CRAFT_FAIL_TEXT := {
	"missing": "材料不够",
	"rank": "位格不足",
	"space": "随身包放不下成品",
	"busy": "正在制作别的东西（可先取消）",
	"unknown": "没有这个配方",
	"no_inventory": "没有储物",
	"in_transaction": "正在进行别的库存操作",
}


func _harvest(c: Vector2i) -> void:
	var e := session.sources.at(c)
	var k := session.sources.kind_of(e)
	var why := session.harvest(player, c)
	match why:
		"":
			_say("收取 %s ×1（此处还剩 %d/%d）" % [data.text(k.item), e.stock, k.stock_max])
		"empty":
			_say("%s已采空，留根再生（约 %d 秒补一件）" % [data.text(k.item), ceili(k.regen_seconds - e.progress)])
		"space":
			_say("随身包放不下%s" % data.text(k.item))
		_:
			_say("收不了：%s" % why)


func _say_place_fail(reason: String, item: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if reason == _place_fail and now - _place_fail_at < 1.5:
		return
	_place_fail = reason
	_place_fail_at = now
	_say(str(PLACE_FAIL_TEXT.get(reason, "放不了%s（" + reason + "）")) % data.text(item))


func _on_craft_requested(recipe_id: String) -> void:
	var reason := session.start_craft(player, recipe_id)
	var rname := data.text(session.recipes.get_recipe(recipe_id).name_key) if session.recipes.has(recipe_id) else recipe_id
	if reason == CraftRule.OK:
		_say("开始制作：%s" % rname)
	else:
		_say("不能制作%s：%s" % [rname, str(CRAFT_FAIL_TEXT.get(reason, reason))])
	_craft_panel.refresh()


func _on_fetch_requested(recipe_id: String) -> void:
	var res := CraftRule.fetch_from_bags(session.recipes.get_recipe(recipe_id), cultivation.inventory)
	if str(res["reason"]) != CraftRule.OK:
		_say("取料失败：%s" % str(CRAFT_FAIL_TEXT.get(str(res["reason"]), res["reason"])))
	else:
		var parts: PackedStringArray = []
		for id: String in res["moved"]:
			parts.append("%s×%d" % [data.text(id), int(res["moved"][id])])
		_say("从储物袋取回：" + ("、".join(parts) if not parts.is_empty() else "无"))
	_craft_panel.refresh()


func _on_craft_finished(_a: Actor, recipe_id: String, reason: String) -> void:
	var r := session.recipes.get_recipe(recipe_id)
	if reason == CraftRule.OK:
		var tail := ""
		if _craft_panel.repeating():
			var again := session.start_craft(player, recipe_id)
			if again != CraftRule.OK:
				tail = "（连续制作停下：%s）" % str(CRAFT_FAIL_TEXT.get(again, again))
		_say("制成%s ×%d%s" % [data.text(r.output_item), r.output_count, tail])
	else:
		_say("%s没有做成：%s（材料未扣）" % [data.text(r.name_key), str(CRAFT_FAIL_TEXT.get(reason, reason))])
	_craft_panel.refresh()


## 调试：F8 给一套 R01–R16 的原料（只为试制作省时间；正常游玩都能采到，ADR 0020）。
func _debug_materials() -> void:
	var raw := {}
	for rid in session.recipes.ids():
		var r := session.recipes.get_recipe(rid)
		for id in r.input_order:
			if session.catalog.category(id) == "material" and session.recipes.makers_of(id).is_empty():
				raw[id] = maxi(int(raw.get(id, 0)), int(r.inputs[id]) * 3)
	for id: String in raw:
		cultivation.receive_item(id, int(raw[id]))
	_say("调试：各种原料已放进随身包（F8，放不下的进待领取）")


## 在 NoticeHud 显示一条提示。hold > 0 表示重要提示：至少保留 hold 秒，期间普通提示显示在下一行、不覆盖。
func _say(text: String, hold: float = 0.0) -> void:
	print(text)
	if _message_lock > 0.0 and hold <= 0.0:
		_minor_message = text
		_minor_time = NOTICE_SECONDS
		return
	_message = text
	_message_time = maxf(NOTICE_SECONDS, hold)
	_message_lock = hold
	_message_important = hold > 0.0
	# 普通提示重新回到主提示行：旧的次提示已经过时
	if hold <= 0.0:
		_minor_time = 0.0


## 每帧：提示计时并刷新显示。
func _step_notices(delta: float) -> void:
	_message_time = maxf(0.0, _message_time - delta)
	_minor_time = maxf(0.0, _minor_time - delta)
	_message_lock = maxf(0.0, _message_lock - delta)
	_notice_hud.visible = not _cli.has("hide_hud")
	_notice_hud.offset.x = 400.0 if _craft_panel.visible else 0.0      # 制作面板占着左半边，提示让到右边
	_notice_hud.refresh(_message, _message_time, _message_important, _minor_message, _minor_time,
		_build.summary() if _build.active() else "")


func _hud_lines(st: FrameBudgetScheduler.FrameStats) -> PackedStringArray:
	var fs := _hud.frame_stats()
	var cx := floori(body.center().x)
	var cy := floori(body.center().y)
	var chunk := grid.shape.chunk_of(cx, cy)
	var seam := mini(cx, grid.shape.width_cells - cx)
	var hover_id := registry.id_of(grid.get_fg(_hover_cell.x, _hover_cell.y))
	var lines: PackedStringArray = [
		"FPS %d   帧间隔 %.2f ms（最慢 %.1f）  脚本 %.2f ms（最慢 %.1f）  调度 %.2f/%.1f ms  步数 %d  排队 %d" % [
			Engine.get_frames_per_second(), fs["avg"], fs["max"], fs["work_avg"], fs["work_max"], st.used_usec / 1000.0,
			scheduler.budget_usec / 1000.0, st.steps, st.pending],
		"种子 %d   已加载 chunk %d（改动 %d）  渲染 chunk %d  画面空洞 %d" % [
			grid.world_seed, grid.loaded_count(), grid.modified_chunks().size(),
			_renderer.view_count(), _renderer.visible_unpainted()],
		"位置 (%d, %d)  chunk (%d, %d)  距接缝 %d 格  %s  缩放 %.2f" % [
			cx, cy, chunk.x, chunk.y, seam, "飞行" if body.flying else ("着地" if body.on_floor else "空中"),
			_camera.zoom.x],
		"光标 (%d, %d) %s   放置：%s   自身位格：%s" % [
			grid.shape.wrap_x(_hover_cell.x), _hover_cell.y, data.text(hover_id) if hover_id != "" else "空",
			"%s ×%d" % [data.text(_place_choices[_place_index]), cultivation.item_count(_place_choices[_place_index])] \
				if not _place_choices.is_empty() else "-", _rank_text()],
		"出力 %s   化尘队列 %d 格   已化尘 %d  托举碾碎 %d  位格挡下 %d   灵机消耗 %d   全力一击 %d 次（上次 %d 格）   震屏 %d%%" % [
			"全力" if power.tier.is_area() else "收敛", power.queue.pending(), power.queue.dissolved,
			power.lift.crushed, power.queue.resisted, power.spent(), power.strikes, power.last_strike_cells,
			roundi(settings.shake * 100.0)],
		"敌人 %d（砂甲虫 %d、灵化兽 %d）  击杀 %d   挨打：挡下 %d、受伤 %d、重伤 %d   纳灵 %.0f  炼化 %.0f  投入转化 %.0f  附近灵石脉 %d" % [
			creatures.alive_count(), creatures.alive_count("creature.sand_crawler"), creatures.alive_count("creature.spirit_beast"),
			creatures.killed, player_guarded, player_hurt, knockouts, cultivation.absorbed_total, cultivation.refined_total,
			cultivation.invested_total, player.veins_near],
	]
	if autopilot.active:
		lines.append("自动绕星：%.0f / %d 格" % [autopilot.travelled, grid.shape.width_cells])
	return lines
