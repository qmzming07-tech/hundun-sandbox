extends TestCase
## 视口基准（STYLE v1.2，作者 2026-12-19 确认视野）：按 1920×1080 布局，镜头 1 倍时世界逻辑画布 960×540、整数 2 倍。

const MainScript := preload("res://game/main.gd")


func test_world_canvas_is_960x540_at_zoom_1() -> void:
	var vp := Vector2(ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height"))
	assert_eq(vp, Vector2(1920, 1080))
	assert_eq(MainScript.ZOOM_LEVELS[2], 1.0, "默认镜头档为 1 倍")
	assert_eq(vp / MainScript.WORLD_PX_SCALE, Vector2(960, 540))
	assert_eq(MainScript.WORLD_PX_SCALE, roundf(MainScript.WORLD_PX_SCALE), "世界放大倍数必须是整数")
	assert_eq(str(ProjectSettings.get_setting("display/window/stretch/aspect")), "keep")
