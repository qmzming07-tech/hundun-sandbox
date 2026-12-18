extends TestCase
## 差分存档：往返一致（含接缝）、只存改动、调色板重映射、错误输入。

var reg: TileRegistry
var shale: int
var basalt: int


func before_each() -> void:
	reg = SimFixture.registry()
	shale = reg.index_of("tile.red_shale")
	basalt = reg.index_of("tile.dense_basalt")


func _load(doc: Variant) -> WorldSave.LoadResult:
	return WorldSave.deserialize(doc, reg, SimFixture.make_terrain)


func _json_round_trip(doc: Dictionary) -> Variant:
	return JSON.parse_string(JSON.stringify(doc))


func test_unmodified_world_saves_no_chunks() -> void:
	var g := SimFixture.terrain_grid(5)
	for cx in 8:
		g.ensure_chunk(cx, 2)
	var doc := WorldSave.serialize(g)
	assert_eq(doc["chunks"].size(), 0, "没改动就不应存任何 chunk")
	assert_eq(doc["seed"], 5)


func test_seam_break_round_trip() -> void:
	# 完成标准：在接缝处破坏方块后存档、读档，结果一致
	var g := SimFixture.terrain_grid(4242)
	var gen := g.generator as TerrainGenerator
	var w := g.shape.width_cells
	var edited: Array[Vector2i] = []
	for x: int in [w - 2, w - 1, 0, 1]:
		for dy in range(1, 6):
			var y := gen.surface_y(x) + dy
			if g.break_cell(x, y, RankValue.new(1, 1)) == WorldGrid.BreakOutcome.BROKEN:
				edited.append(Vector2i(x, y))
	g.place_cell(w - 1, gen.surface_y(w - 1) - 3, shale)
	g.place_cell(0, gen.surface_y(0) - 3, shale)
	assert_true(edited.size() >= 8, "接缝处应能破坏若干方块")

	var doc: Variant = _json_round_trip(WorldSave.serialize(g, "test"))
	var r := _load(doc)
	assert_true(r.ok, r.error)
	assert_true(r.warnings.is_empty(), "\n".join(r.warnings))
	var g2 := r.grid
	# 接缝两侧的 chunk 全部逐格比较
	for cx: int in [g.shape.width_chunks - 1, 0]:
		for cy in g.shape.height_chunks:
			var a := g.ensure_chunk(cx, cy)
			var b := g2.ensure_chunk(cx, cy)
			assert_eq(b.cells, a.cells, "chunk (%d,%d) 读档后不一致" % [cx, cy])
	for p in edited:
		assert_eq(g2.get_fg(p.x, p.y), TileRegistry.AIR)
		assert_eq(g2.get_fg(p.x - w, p.y), TileRegistry.AIR, "从接缝另一侧读也一致")
	assert_eq(Cell.flags(g2.get_cell(0, gen.surface_y(0) - 3)) & Cell.FLAG_PLACED, Cell.FLAG_PLACED)


func test_only_modified_chunks_are_saved_sparsely() -> void:
	var g := SimFixture.terrain_grid(9)
	g.set_cell(5, 100, Cell.pack(shale))
	g.set_cell(6, 100, Cell.pack(shale))
	g.ensure_chunk(5, 5)   # 只是加载过，没有改动
	var doc := WorldSave.serialize(g)
	assert_eq(doc["chunks"].size(), 1)
	var e: Dictionary = doc["chunks"][0]
	assert_eq(e["enc"], "sparse")
	assert_eq([e["x"], e["y"]], [0, 3])


func test_heavily_modified_chunk_saved_full() -> void:
	var g := SimFixture.terrain_grid(9)
	for i in WorldShape.CHUNK_CELLS:
		g.set_cell(32 + i % 32, 64 + i / 32, Cell.pack(basalt, basalt, 3))
	var doc := WorldSave.serialize(g)
	assert_eq(doc["chunks"][0]["enc"], "full")
	var r := _load(_json_round_trip(doc))
	assert_true(r.ok, r.error)
	assert_eq(r.grid.get_cell(40, 70), Cell.pack(basalt, basalt, 3))


func test_reverted_edit_not_saved() -> void:
	var g := SimFixture.terrain_grid(9)
	var before := g.get_cell(20, 100)
	g.set_cell(20, 100, Cell.pack(shale))
	g.set_cell(20, 100, before)
	assert_eq(WorldSave.serialize(g)["chunks"].size(), 0)


func test_palette_remap_when_tile_order_changes() -> void:
	var g := SimFixture.terrain_grid(9)
	g.set_cell(5, 100, Cell.pack(shale, basalt))
	var doc: Dictionary = _json_round_trip(WorldSave.serialize(g))
	# 模拟数据版本把 shale 与 basalt 的序号对调：存档中的序号也对调，调色板随之对调
	var pal: Array = doc["palette"]
	var tmp: Variant = pal[shale]
	pal[shale] = pal[basalt]
	pal[basalt] = tmp
	var e: Dictionary = doc["chunks"][0]
	var vals := Marshalls.base64_to_raw(e["val"]).to_int32_array()
	for i in vals.size():
		var fg := Cell.fg(vals[i])
		var wl := Cell.wall(vals[i])
		var swap := func(t: int) -> int: return basalt if t == shale else (shale if t == basalt else t)
		vals[i] = Cell.pack(swap.call(fg), swap.call(wl), Cell.flags(vals[i]))
	e["val"] = Marshalls.raw_to_base64(vals.to_byte_array())
	var r := _load(doc)
	assert_true(r.ok, r.error)
	assert_eq(r.grid.get_cell(5, 100), Cell.pack(shale, basalt), "应按 id 而不是序号还原")


func test_unknown_tile_becomes_air_with_warning() -> void:
	var g := SimFixture.terrain_grid(9)
	g.set_cell(5, 100, Cell.pack(shale))
	var doc: Dictionary = _json_round_trip(WorldSave.serialize(g))
	doc["palette"][shale] = "tile.removed_in_future"
	var r := _load(doc)
	assert_true(r.ok, r.error)
	assert_eq(r.warnings.size(), 1)
	assert_eq(r.grid.get_fg(5, 100), TileRegistry.AIR)


func test_generator_version_change_warns() -> void:
	var doc: Dictionary = _json_round_trip(WorldSave.serialize(SimFixture.terrain_grid(9)))
	doc["generator"]["version"] = 0
	var r := _load(doc)
	assert_true(r.ok, r.error)
	assert_eq(r.warnings.size(), 1)


func test_bad_documents_rejected() -> void:
	var good: Dictionary = _json_round_trip(WorldSave.serialize(SimFixture.terrain_grid(9)))
	var cases := {
		"newer": func(d: Dictionary) -> void: d["version"] = WorldSave.FORMAT_VERSION + 1,
		"chunk_size": func(d: Dictionary) -> void: d["shape"]["chunk_size"] = 16,
		"generator_id": func(d: Dictionary) -> void: d["generator"]["id"] = "other",
		"coord": func(d: Dictionary) -> void: d["chunks"] = [{"x": 99, "y": 0, "enc": "sparse", "idx": "", "val": ""}],
		"enc": func(d: Dictionary) -> void: d["chunks"] = [{"x": 0, "y": 0, "enc": "zip"}],
		"length": func(d: Dictionary) -> void: d["chunks"] = [{"x": 0, "y": 0, "enc": "full", "cells": "AAAA"}],
		"index": func(d: Dictionary) -> void: d["chunks"] = [{"x": 0, "y": 0, "enc": "sparse",
			"idx": Marshalls.raw_to_base64(PackedInt32Array([5000]).to_byte_array()),
			"val": Marshalls.raw_to_base64(PackedInt32Array([1]).to_byte_array())}],
	}
	for name: String in cases:
		var d: Dictionary = good.duplicate(true)
		(cases[name] as Callable).call(d)
		var r := _load(d)
		assert_false(r.ok, "%s 应被拒绝" % name)
		assert_ne(r.error, "", name)


func test_character_round_trip() -> void:
	var shape := SimFixture.small_shape()
	var b := Body.new()
	b.position = Vector2(255.5, 40.25)
	b.velocity = Vector2(3, -2)
	b.flying = true
	# 位置属于“角色 × 世界”，在关联档里（角色档 v3 起）
	var doc: Variant = _json_round_trip(LinkSave.serialize("c_1", "w_1", b))
	var b2 := Body.new()
	assert_eq(LinkSave.apply(doc, b2, shape), "")
	assert_eq(b2.position, b.position)
	assert_eq(b2.velocity, b.velocity)
	assert_true(b2.flying)
	assert_ne(LinkSave.apply({"kind": "link", "version": 1, "position": "x"}, b2, shape), "")


func test_save_slot_files() -> void:
	var slot := SaveSlot.new("test_slot", "user://test_saves")
	slot.remove()
	assert_false(slot.exists())
	var g := SimFixture.terrain_grid(31)
	g.set_cell(0, 90, Cell.pack(shale))
	# 旧版存档槽只剩导入用途：写任意两份文档
	var cdoc := {"kind": "character", "version": 1, "position": [1, 2]}
	assert_eq(slot.write(WorldSave.serialize(g), cdoc), "")
	assert_true(slot.exists())
	# 再写一次覆盖旧档
	g.set_cell(1, 90, Cell.pack(shale))
	assert_eq(slot.write(WorldSave.serialize(g), cdoc), "")
	var docs := slot.read()
	assert_eq(docs["error"], "")
	var r := _load(docs["world"])
	assert_true(r.ok, r.error)
	assert_eq(r.grid.get_fg(1, 90), shale)
	slot.remove()
	assert_false(slot.exists())
	assert_ne(slot.read()["error"], "")
