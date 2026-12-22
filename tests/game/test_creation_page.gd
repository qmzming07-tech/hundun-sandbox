extends TestCase
## 创角 V1 页面接入：草稿、点数、互斥、返回保留与页面切换。

var screen: StartScreen


func _make() -> StartScreen:
	var s := StartScreen.new()
	s.setup(SaveStore.new("user://creation_page_test"), SimFixture.cultivation().params.origin)
	(Engine.get_main_loop() as SceneTree).root.add_child(s)
	return s


func _free(s: StartScreen) -> void:
	(Engine.get_main_loop() as SceneTree).root.remove_child(s)
	s.store.remove_all()
	s.free()


func test_default_plan_is_valid_and_matches_old_default() -> void:
	var s := _make()
	var page := s._creation
	assert_eq(s.plan(), ["plain", "unknown"])
	assert_eq(page.error(), "")
	assert_eq(page.left(), int(s.rules.budget))
	assert_false(page.next_button.disabled)
	assert_eq(s.role_name(), CharacterSave.DEFAULT_NAME)
	_free(s)


func test_exclusive_traits_switch_and_overspend_blocks_next() -> void:
	var s := _make()
	var page := s._creation
	page.choose("trait", OriginPlan.TRAITS.find("strong"))
	page.choose("trait", OriginPlan.TRAITS.find("frail"))
	assert_eq(page.traits, ["frail"] as Array[String])
	page.choose("trait", OriginPlan.TRAITS.find("frail"))
	assert_eq(page.traits.size(), 0)
	page.choose("apt", OriginPlan.APTITUDE.find("clear"))
	page.choose("trait", OriginPlan.TRAITS.find("sense"))
	page.choose("trait", OriginPlan.TRAITS.find("swift"))
	assert_true(page.left() < 0)
	assert_true(page.next_button.disabled)
	assert_true(page.error() != "")
	page.next_button.pressed.emit()
	assert_false(s._pages[2].visible)
	_free(s)


func test_flow_keeps_draft_between_pages() -> void:
	var s := _make()
	var page := s._creation
	s._show(1)
	s._chars.select(0)
	s._chars.item_selected.emit(0)
	s._pages[1].get_child(s._pages[1].get_child_count() - 2).pressed.emit()
	assert_true(page.visible)
	page.name_edit.text = "沈照夜"
	page.choose("past", OriginPlan.PAST.find("builder"))
	page.robe = 1
	page.next_button.pressed.emit()
	assert_true(s._pages[2].visible)
	assert_false(page.visible)
	# 世界页“返回角色”回到创角页，草稿不丢
	s._pages[2].get_child(s._pages[2].get_child_count() - 1).pressed.emit()
	assert_true(page.visible)
	assert_eq(s.role_name(), "沈照夜")
	assert_eq(s.plan(), ["plain", "builder"])
	assert_eq(page.robe, 1)
	page.back_requested.emit()
	assert_true(s._pages[1].visible)
	_free(s)


func test_look_follows_choices_and_cloth_sticks_once_picked() -> void:
	var s := _make()
	var page := s._creation
	assert_eq(s.look(), Look.DEFAULT)
	page.choose_robe(1)
	assert_eq(s.look(), {"outfit": "yuebai", "hair": "ink", "skin": "warm_jade", "cloth": "frost_blue"}, "没选过衣色：跟着衣装")
	page.choose_tone(2, 6)
	page.choose_robe(0)
	assert_eq(s.look()["cloth"], "cinnabar", "选过衣色：换衣装不改")
	page.reset()
	assert_eq(s.look(), Look.DEFAULT)
	_free(s)


func test_descriptions_follow_rates() -> void:
	var s := _make()
	var page := s._creation
	for id: String in OriginPlan.APTITUDE + OriginPlan.TRAITS + OriginPlan.PAST:
		assert_true(page.describe(id) != "", id)
	assert_true(page.describe("clear").contains("15%"))
	_free(s)


func test_world_confirm_frame_keeps_seed_and_scale() -> void:
	var s := _make()
	s._show(2)
	s._seed.text = "1234"
	s._size.select(1)
	for dims: Vector2 in [Vector2(960,540), Vector2(1280,720), Vector2(1920,1080)]:
		s._frame.size = dims
		s._frame._fit()
		var stage := s._frame.stage
		assert_eq(stage.scale.x, stage.scale.y)
		assert_true((stage.position + stage.size * stage.scale * 0.5).distance_to(dims * 0.5) < 2)
	s._confirm("", "", 2)
	assert_eq(s._number, 1234)
	assert_true(s._summary.text.contains("4800"))
	s._show(2)
	assert_eq(s._seed.text, "1234")
	assert_eq(s._size.selected, 1)
	_free(s)
