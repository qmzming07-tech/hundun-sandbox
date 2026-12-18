extends TestCase
## 全力范围预览：只贴在圆盘边缘格子上；合法/超距两组帧各自交替、不跨组。

const Main := preload("res://game/main.gd")


func test_frames_stay_in_group() -> void:
	for k in 20:
		var t := k * 0.13
		var a := Main.range_preview_frame(true, t)
		var b := Main.range_preview_frame(false, t)
		assert_true(a == 0 or a == 1, "可出手只用 0–1 帧")
		assert_true(b == 2 or b == 3, "超距只用 2–3 帧")
	assert_eq(Main.range_preview_frame(true, 0.0), 0)
	assert_eq(Main.range_preview_frame(true, 0.3), 1)
	assert_eq(Main.range_preview_frame(false, 0.3), 3)


func test_ring_is_boundary_only() -> void:
	var r := 11.5
	var ring := Main.range_ring(r)
	assert_true(ring.size() > 40)
	assert_false(ring.has(Vector2i.ZERO), "圆心不在边缘")
	assert_true(ring.has(Vector2i(11, 0)) and ring.has(Vector2i(-11, 0)) and ring.has(Vector2i(0, 11)))
	for c: Vector2i in ring:
		assert_true(c.x * c.x + c.y * c.y <= r * r, "边缘格都在圆内")
	assert_eq(Main.range_ring(0.0), [Vector2i.ZERO] as Array[Vector2i], "半径 0 只有中心一格")
