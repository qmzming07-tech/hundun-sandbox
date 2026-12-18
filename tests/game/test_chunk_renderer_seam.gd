extends TestCase
## 表现层的接缝逻辑：主角穿过接缝、镜头瞬移一整圈时，新画面需要的 chunk 必须早已在绘制集合内。

var shape: WorldShape


func before_each() -> void:
	shape = WorldShape.new(75, 28)


func _rect(center_x: float, w: float = 80.0, h: float = 45.0) -> Rect2:
	return Rect2(Vector2(center_x - w * 0.5, 400.0 - h * 0.5), Vector2(w, h))


func _as_set(a: Array[Vector2i]) -> Dictionary:
	var d := {}
	for v in a:
		d[v] = true
	return d


func test_middle_of_world_has_no_aliases() -> void:
	var n := ChunkRenderer.compute_needed(_rect(1200.0), shape, 1)
	for v in n:
		assert_true(v.x >= 0 and v.x < shape.width_chunks, "远离接缝时不应有幽灵副本：%s" % str(v))


func test_rect_across_seam_draws_other_side() -> void:
	var n := _as_set(ChunkRenderer.compute_needed(_rect(5.0), shape, 0))
	assert_true(n.has(Vector2i(-1, 12)), "左侧应以可视坐标 -1 画出逻辑 chunk 74")
	assert_true(n.has(Vector2i(0, 12)))


func test_wrap_jump_is_pre_rendered() -> void:
	var w := float(shape.width_cells)
	for zoom: float in [0.5, 1.0, 2.0, 3.0]:
		var vw := 1280.0 / 16.0 / zoom
		var vh := 720.0 / 16.0 / zoom
		for before: float in [0.01, 0.3, 1.0]:
			# 向左越过接缝：逻辑 x 从 before 变为 w - 一点点，镜头瞬移约一整圈
			var have := _as_set(ChunkRenderer.compute_needed(_rect(before, vw, vh), shape, 1))
			for v in ChunkRenderer.compute_needed(_rect(w - 0.05, vw, vh), shape, 0):
				assert_true(have.has(v), "缩放 %.1f：向左穿越后 %s 尚未绘制" % [zoom, str(v)])
			# 向右越过接缝
			have = _as_set(ChunkRenderer.compute_needed(_rect(w - before, vw, vh), shape, 1))
			for v in ChunkRenderer.compute_needed(_rect(0.05, vw, vh), shape, 0):
				assert_true(have.has(v), "缩放 %.1f：向右穿越后 %s 尚未绘制" % [zoom, str(v)])


func test_rows_clamped_to_world() -> void:
	var n := ChunkRenderer.compute_needed(Rect2(Vector2(100, -500), Vector2(80, 200)), shape, 2)
	for v in n:
		assert_true(v.y >= 0 and v.y < shape.height_chunks)
