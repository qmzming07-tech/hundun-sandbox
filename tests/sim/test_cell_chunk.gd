extends TestCase
## 单格位压缩与 chunk 数据模型。


func test_pack_round_trip() -> void:
	for fg: int in [0, 1, 7, 4095]:
		for wall: int in [0, 3, 4095]:
			for flags: int in [0, 1, 0x80, 0xFF]:
				var v := Cell.pack(fg, wall, flags)
				assert_eq(Cell.fg(v), fg)
				assert_eq(Cell.wall(v), wall)
				assert_eq(Cell.flags(v), flags)


func test_pack_survives_packed_int32_array() -> void:
	var a := PackedInt32Array([Cell.pack(4095, 4095, 0xFF), Cell.pack(1, 2, 0x81)])
	assert_eq(Cell.fg(a[0]), 4095)
	assert_eq(Cell.flags(a[0]), 0xFF)
	assert_eq(Cell.wall(a[1]), 2)
	assert_eq(Cell.flags(a[1]), 0x81)


func test_with_fg_keeps_other_fields() -> void:
	var v := Cell.pack(3, 5, Cell.FLAG_PLACED)
	var w := Cell.with_fg(v, 9)
	assert_eq([Cell.fg(w), Cell.wall(w), Cell.flags(w)], [9, 5, Cell.FLAG_PLACED])


func test_chunk_storage() -> void:
	var c := Chunk.new(Vector2i(2, 3))
	assert_eq(c.cells.size(), 32 * 32)
	assert_false(c.modified)
	assert_true(c.set_local(31, 31, 5))
	assert_eq(c.get_local(31, 31), 5)
	assert_eq(c.cells[1023], 5)
	assert_true(c.modified)
	assert_eq(c.revision, 1)
	assert_false(c.set_local(31, 31, 5), "写入相同的值不算改动")
	assert_eq(c.revision, 1)
