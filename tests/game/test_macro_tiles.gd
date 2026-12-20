extends TestCase
## 地脉封岩大图案（第三批 H 组）：只铺完整内部区、3×3 优先、块内一致、稳定种子、挖空后退回普通块。

const SEEDS := [317, 725, 1209]
var art: TileArt
var seal: int
var reg: TileRegistry


func before_each() -> void:
	reg = SimFixture.registry()
	art = TileSetFactory.build(reg)
	seal = reg.index_of("tile.dimai_seal_rock")


func _region(w: int, h: int, holes: Array = []) -> Callable:
	# 0..w-1 × 0..h-1 全是封岩，外面一圈是空气；holes 里的格挖空
	return func(x: int, y: int) -> int:
		if x < 0 or y < 0 or x >= w or y >= h or holes.has(Vector2i(x, y)):
			return 0
		return seal


func _layout(w: int, h: int, read: Callable) -> Dictionary:
	var out := {}
	var memo := {}
	for y in h:
		for x in w:
			var m := art.macro_cell(seal, x, y, 4096, read, memo)
			if not m.is_empty():
				out[Vector2i(x, y)] = m
	return out


func test_seal_rock_has_both_macro_sizes() -> void:
	assert_true(art.has_macro(seal))
	assert_eq(int(art.macro_src[seal][3][1]), 4, "3×3 四幅")
	assert_eq(int(art.macro_src[seal][2][1]), 4, "2×2 四幅")


func test_blocks_consistent_complete_and_seeded() -> void:
	var layouts := []
	for sd: int in SEEDS:
		art.macro_seed = sd
		var lay := _layout(60, 40, _region(60, 40))
		assert_true(lay.size() > 60, "种子 %d：大片封岩里铺了大图案（%d 格）" % [sd, lay.size()])
		for c: Vector2i in lay:
			var m: Array = lay[c]
			var n := 3 if int(m[0]) == int(art.macro_src[seal][3][0]) else 2
			var a: Vector2i = m[1]
			# 同一块里的格子用同一幅，图集格 = 幅 × n + 块内偏移
			var bx := floori(float(c.x) / n)
			var by := floori(float(c.y) / n)
			assert_eq(a.x % n, c.x - bx * n)
			assert_eq(a.y, c.y - by * n)
			for dy in n:
				for dx in n:
					var o: Vector2i = Vector2i(bx * n + dx, by * n + dy)
					assert_true(lay.has(o), "块 %s 完整铺满" % str(Vector2i(bx, by)))
					assert_eq((lay[o][1] as Vector2i).x / n, a.x / n, "同一块同一幅")
			# 不碰区域边缘：块外一圈必须也是封岩
			assert_true(c.x >= 1 and c.y >= 1 and c.x <= 58 and c.y <= 38, "只在完整内部区")
		layouts.append(lay)
	assert_ne(layouts[0].keys(), layouts[1].keys(), "换种子换布局")
	art.macro_seed = SEEDS[0]
	assert_eq(_layout(60, 40, _region(60, 40)).keys(), layouts[0].keys(), "同种子稳定")


func test_three_by_three_wins_over_two_by_two() -> void:
	art.macro_seed = SEEDS[1]
	var lay := _layout(60, 40, _region(60, 40))
	var s3 := int(art.macro_src[seal][3][0])
	var s2 := int(art.macro_src[seal][2][0])
	var n3 := 0
	var n2 := 0
	for c: Vector2i in lay:
		if int(lay[c][0]) == s3:
			n3 += 1
		elif int(lay[c][0]) == s2:
			n2 += 1
	assert_true(n3 > 0 and n2 > 0, "两种都出现（3×3 %d 格、2×2 %d 格）" % [n3, n2])
	assert_eq(n3 % 9, 0)
	assert_eq(n2 % 4, 0, "2×2 不会被 3×3 切掉一半")


func test_dig_hole_breaks_block() -> void:
	art.macro_seed = SEEDS[2]
	var lay := _layout(60, 40, _region(60, 40))
	var any: Vector2i = lay.keys()[0]
	var lay2 := _layout(60, 40, _region(60, 40, [any]))
	assert_false(lay2.has(any))
	for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var q := any + d
		if lay.has(q) and lay[q][0] == lay[any][0]:
			assert_false(lay2.has(q) and lay2[q] == lay[q], "挖空一格后整块退回普通内部块")


func test_unknown_neighbor_is_not_complete() -> void:
	art.macro_seed = SEEDS[0]
	var read := func(x: int, y: int) -> int:
		return TileArt.UNKNOWN if x >= 30 else seal
	var lay := _layout(40, 40, read)
	for c: Vector2i in lay:
		assert_true(c.x <= 28, "读不到的 chunk 旁边先不铺，加载后重画")


func test_macro_source_ids_fit_tilemap_cell() -> void:
	# TileMapLayer 的格子只存 16 位源 id：超过 32767 会画成空格（实机曾出现大图案处一片空洞）
	for t: int in art.macro_src:
		for n: int in art.macro_src[t]:
			assert_true(int(art.macro_src[t][n][0]) < 32768)
			assert_true(art.fg_set.has_source(int(art.macro_src[t][n][0])))
