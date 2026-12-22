extends TestCase
## 提示文字显示在正式 HUD（2026-12-22 试玩反馈第 1、2 条）：不依赖 F3 调试面板，重要提示不被普通提示盖掉，
## 转化率到上限时常驻标出。

const MainScript := preload("res://game/main.gd")
const MainScene := preload("res://game/main.tscn")

var main: Node


func before_each() -> void:
	main = MainScene.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(main)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(main):
		main.free()


func _cleanup() -> void:
	main.get_parent().remove_child(main)
	main.free()


func test_notice_visible_with_debug_panel_hidden() -> void:
	assert_true(not main._hud.visible, "正常启动时调试面板是收起的")
	main._say("灵机不足")
	main._step_notices(0.1)
	var n: NoticeHud = main._notice_hud
	assert_true(n.visible and n.main_label.visible)
	assert_eq(n.main_label.text, "灵机不足")
	assert_true(not n.minor_label.visible)
	main._step_notices(MainScript.NOTICE_SECONDS)
	assert_true(not n.main_label.visible, "到时消失")
	_cleanup()


func test_important_and_ordinary_show_together() -> void:
	var n: NoticeHud = main._notice_hud
	main._say("突破：蜕凡中期", MainScript.IMPORTANT_MESSAGE_HOLD)
	main._say("拾取灵石")
	main._step_notices(0.1)
	assert_eq(n.main_label.text, "突破：蜕凡中期")
	assert_eq(n.main_label.label_settings.font_color, NoticeHud.GOLD)
	assert_true(n.minor_label.visible, "普通提示在下一行，不丢也不盖")
	assert_eq(n.minor_label.text, "拾取灵石")
	# 重要提示保留期过后，普通提示回到主提示行，次提示清掉
	main._step_notices(MainScript.IMPORTANT_MESSAGE_HOLD)
	main._say("已存档")
	main._step_notices(0.1)
	assert_eq(n.main_label.text, "已存档")
	assert_eq(n.main_label.label_settings.font_color, NoticeHud.TEXT)
	assert_true(not n.minor_label.visible)
	_cleanup()


func test_bag_pauses_notice() -> void:
	main._say("已存档")
	main._step_notices(0.1)
	var left: float = main._message_time
	main._process_bag_open(1.0)
	assert_true(not main._notice_hud.visible, "背包开着时收起")
	assert_eq(main._message_time, left, "不计时")
	main._step_notices(0.1)
	assert_true(main._notice_hud.visible, "关背包后接着显示")
	_cleanup()


func test_build_status_line_without_debug_panel() -> void:
	var n: NoticeHud = main._notice_hud
	main._build.toggle()
	main._step_notices(0.1)
	assert_true(n.hint_label.visible and n.hint_label.text.begins_with("建造："), n.hint_label.text)
	main._build.toggle()
	main._step_notices(0.1)
	assert_true(not n.hint_label.visible)
	_cleanup()


func test_cap_mark_follows_basis_points() -> void:
	var c: Cultivation = main.cultivation
	c.set_conversion(c.stage_cap() - 0.0001)
	main._refresh_status_hud(0.0)
	assert_true(not main._status_hud.at_cap, "差一个基点不标")
	c.set_conversion(c.stage_cap())
	main._refresh_status_hud(0.0)
	assert_true(main._status_hud.at_cap)
	_cleanup()
