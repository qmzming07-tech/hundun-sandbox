extends TestCase

const MainScene := preload("res://game/main.tscn")
const LOW := "item.lingshi.low"
const LAMP := "item.spirit_lamp"
var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	main.store = SaveStore.new("user://test_store_b3")
	main.store.remove_all()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _cleanup() -> void:
	main.queue_free()
	(Engine.get_main_loop() as SceneTree).root.remove_child(main)
	main.store.remove_all()


func test_confirmation_keeps_draft_and_grants_once() -> void:
	main._show_start_screen()
	var screen: StartScreen = main._start_screen
	screen._name.text = "行脚人"
	screen._creation.choose("past", 2)
	screen._seed.text = "123"
	screen._confirm("", "", 2)
	assert_eq(main.store.generation(), 0)
	screen._show(2)
	assert_eq(screen._seed.text, "123")
	screen._confirm("", "", 2)
	screen.chosen.emit("", screen.role_name(), "", screen._number)
	assert_eq(main._start_screen, null)
	assert_eq(main.grid.world_seed, 123)
	assert_eq(main.cultivation.inventory.count(LAMP), 1)
	assert_eq(main.store.list("characters").size(), 1)
	var cid: String = main.character_id
	main._show_start_screen()
	main._on_start_chosen(cid, "", "", 321)
	assert_eq(main.store.list("worlds").size(), 2)
	assert_eq(main.cultivation.inventory.count(LAMP), 1)
	assert_eq(main.cultivation.origin, ["plain", "walker"])
	_cleanup()


func test_chosen_look_enters_game_and_survives_reload() -> void:
	main._show_start_screen()
	var screen: StartScreen = main._start_screen
	screen._creation.choose_robe(1)
	screen._creation.choose_tone(0, 2)
	var look := screen.look()
	screen.chosen.emit("", "月下人", "", 123)
	assert_eq(main._start_screen, null)
	assert_eq(main.character_look, look)
	assert_eq(main._player_view._prefix(), "char.player_yuebai.")
	assert_true(main._inv_panel.skin == main._player_view.skin, "背包立像与主角同一份外观")
	main._wear(Look.DEFAULT)
	assert_true(main._load_game())
	assert_eq(main.character_look, look, "读档换回存下的外观")
	assert_eq(main._player_view.skin.look, look)
	_cleanup()


func test_t11_cross_world_and_same_name_actor() -> void:
	var cid: String = main.character_id
	var wid: String = main.world_id
	var inv: Inventory = main.cultivation.inventory
	inv.reset()
	inv.add(LOW, 7)
	main.cultivation.lingji = 31.0
	main.body.position.x -= 32
	main._knockout("creature.spirit_beast")
	assert_true(main._journey != null)
	assert_false(main._save_game())
	main._journey.revive.emit("")
	assert_true(main._save_game())
	main._new_world(456)
	assert_eq(main.session.world_drops.size(), 0)
	assert_true(main._save_game())
	main._show_start_screen()
	main._on_start_chosen("", main.character_name, wid, 0)
	assert_ne(main.character_id, cid)
	var e: WorldDrops.Entry = main.session.world_drops.entries()[0]
	var pos := Vector2(e.cell) + Vector2(0.5, 0.5)
	assert_eq(main.session.world_drops.pickup(pos, inv, main.character_id, wid), {})
	assert_true(main._enter(cid, wid))
	assert_eq(inv.count(LOW), 4)
	assert_eq(main.cultivation.lingji, 16.0)
	main.body.position = pos - main.body.size * 0.5
	main.session.creatures_enabled = false
	main.session.step(0.01, {})
	assert_eq(inv.count(LOW), 7)
	assert_eq(main.session.world_drops.size(), 0)
	assert_true(main._save_game())
	assert_true(main._enter(cid, wid))
	main.session.step(0.01, {})
	assert_eq(inv.count(LOW), 7)
	assert_eq(main.session.world_drops.size(), 0)
	_cleanup()


func test_menu_write_error_does_not_publish_half_pair() -> void:
	main._show_start_screen()
	main.store.fail_at = 2
	main._on_start_chosen("", "新角色", "", 771)
	assert_true(main._start_screen != null)
	main.store.reload()
	assert_eq(main.store.list("characters").size(), 0)
	assert_eq(main.store.list("worlds").size(), 0)
	_cleanup()


func test_chest_panel_and_close() -> void:
	var cell := Vector2i(main.body.center().floor())
	var e: WorldContainers.Entry = main.session.containers.create(cell, "item.rock_chest")
	main.cultivation.inventory.reset()
	main.cultivation.inventory.add(LOW, 2)
	assert_true(main._try_open_chest(cell))
	assert_eq(main._journey, null, "岩匣只走正式界面")
	main._inv_panel.quick_action("carry", 0)
	assert_eq(e.container.count(LOW), 2)
	main._inv_panel.quick_action(InventoryOps.world_ref(cell), 0)
	assert_eq(e.container.count(LOW), 0)
	assert_eq(main.cultivation.inventory.count(LOW), 2)
	main._inv_panel.toggle()
	assert_false(main._modal_open())
	_cleanup()


func test_compact_pack_and_gather_preference() -> void:
	main.cultivation.inventory.reset()
	main.cultivation.inventory.add("item.storage_bag", 1)
	main._inv_panel.toggle()
	main._inv_panel.quick_action("carry", 0)
	assert_eq(main.cultivation.inventory.bags().size(), 1)
	main._inv_panel.toggle()
	main._open_gather()
	main._journey.route_changed.emit(true)
	assert_true(main.power.queue.presets["restrained"].refine.has("category:lingshi"))
	assert_true(main._save_game())
	main.cultivation.refine_stones = false
	assert_true(main._load_game())
	assert_true(main.cultivation.refine_stones)
	_cleanup()


func test_respawn_commits_before_reload_and_pickup_once() -> void:
	var inv: Inventory = main.cultivation.inventory
	inv.reset()
	inv.add(LOW, 7)
	main.cultivation.lingji = 31
	assert_true(main._save_game())
	main._knockout("creature.spirit_beast")
	main._journey.revive.emit("")
	assert_true(main._load_game())
	assert_eq(main.cultivation.lingji, 16.0)
	assert_eq(inv.count(LOW), 4)
	var drops: WorldDrops = main.session.world_drops
	assert_eq(drops.size(), 1)
	var pos := Vector2(drops.entries()[0].cell) + Vector2(0.5, 0.5)
	assert_eq(drops.pickup(pos, inv, main.character_id, main.world_id), {LOW: 3})
	assert_eq(drops.pickup(pos, inv, main.character_id, main.world_id), {})
	_cleanup()


func test_respawn_interrupted_commit_retries_without_second_loss() -> void:
	var inv: Inventory = main.cultivation.inventory
	inv.reset()
	inv.add(LOW, 7)
	main.cultivation.lingji = 31
	assert_true(main._save_game())
	main._knockout("creature.spirit_beast")
	main.store.fail_at = 2
	main._journey.revive.emit("missing_altar")
	assert_true(main._journey.retrying_save)
	assert_true(main._journey._note.text.contains("重试"))
	assert_false(main._load_game())
	assert_eq(main.cultivation.lingji, 16.0)
	assert_eq(inv.count(LOW), 4)
	var drop_id: String = main.session.world_drops.entries()[0].id
	main.store.fail_at = 0
	main._journey._revive_button.pressed.emit()
	assert_eq(main._journey, null)
	assert_true(main._load_game())
	assert_eq(main.cultivation.lingji, 16.0)
	assert_eq(inv.count(LOW), 4)
	assert_eq(main.session.world_drops.entries()[0].id, drop_id)
	_cleanup()


func test_modal_pauses_world_enemy_and_quota_until_closed() -> void:
	main.session.creatures_enabled = true
	var mob: Creature = main.creatures.spawn_at("creature.sand_crawler", main.body.center() + Vector2(4, 0))
	var cell := Vector2i(main.body.center().floor())
	main.session.containers.create(cell, "item.rock_chest")
	for mode: String in ["pack", "chest", "gather"]:
		match mode:
			"pack": main._inv_panel.toggle()
			"chest": assert_true(main._try_open_chest(cell))
			"gather": main._open_gather()
		var now: float = main.session.world_time
		mob.immune_left = 1.0
		main.cultivation.quota.value = 0.0
		main._physics_process(0.05)
		assert_eq(main.session.world_time, now)
		assert_eq(mob.immune_left, 1.0)
		assert_eq(main.cultivation.quota.value, 0.0)
		if mode == "gather":
			main._journey.closed.emit()
		else:
			main._inv_panel.toggle()
		main._physics_process(0.05)
		assert_true(main.session.world_time > now)
		assert_true(mob.immune_left < 1.0)
		assert_true(main.cultivation.quota.value > 0.0)
	_cleanup()


func test_personal_route_preserves_table_and_busy_panel() -> void:
	main.power.gather_presets = main.power.gather_presets.duplicate(true)
	main.power.gather_presets.restrained.refine = [LAMP]
	var original: Dictionary = main.power.gather_presets.duplicate(true)
	for enabled: bool in [true, false]:
		main._open_gather()
		main._journey.route_changed.emit(enabled)
		assert_eq(main.power.gather_presets, original)
		var effective: Array = main.power.queue.presets.restrained.refine
		assert_true(effective.has(LAMP))
		assert_eq(effective.has("category:lingshi"), enabled)
	main._open_gather()
	main.power.queue._schedule(10.0, Vector2i.ZERO, 0, 1)
	main._journey.route_changed.emit(true)
	assert_true(main._journey._note.text.contains("作业未清，暂不能切换"))
	assert_false(main.cultivation.refine_stones)
	assert_eq(main.power.gather_presets, original)
	main._journey.closed.emit()
	_cleanup()


func test_b3_input_defaults() -> void:
	var defaults := {"toggle_pack": KEY_I, "open_chest": KEY_O, "open_gather": KEY_P, "return_start": KEY_F2}
	for action: String in defaults:
		var event := InputEventKey.new()
		event.physical_keycode = defaults[action]
		event.pressed = true
		assert_true(event.is_action_pressed(action), action)
	_cleanup()
