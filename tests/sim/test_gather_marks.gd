extends TestCase
## DissolveQueue.cell_routes：把预览的分类计数分到格子上（第三批 C 组采集去向标记）。


func test_cell_routes_assign_in_pattern_order() -> void:
	var cells: Array = [[Vector2i(0, 0), "item.a"], [Vector2i(1, 0), ""], [Vector2i(2, 0), "#blocked"],
		[Vector2i(3, 0), "item.a"], [Vector2i(4, 0), "item.a"]]
	var routes := {"item.a": ["keep", "keep", "keep_block"]}
	var out := DissolveQueue.cell_routes(cells, routes, 1)
	var keys := out.map(func(e: Array) -> String: return str(e[1]))
	assert_eq(keys, ["keep", "dust", "blocked", "queued", "keep_block"], "超出瞬时额度的产物格排队；包满留原块不算排队")
