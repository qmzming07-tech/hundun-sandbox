extends TestCase
## 大地图用的岩层轮廓 column_strata：与真实生成结果的大层一致，不透露洞穴、矿与遗迹。


func test_outline_matches_generated_layers() -> void:
	var data := WorldData.new()
	assert_true(data.load_from())
	assert_true(data.load_overlay())
	var reg := TileRegistry.from_world_data(data)
	var gen := TerrainGenerator.new(20261217, WorldShape.new(), reg)
	var layers: Array[int] = []
	for id: String in [TerrainGenerator.TILE_SAND, TerrainGenerator.TILE_SHALE, TerrainGenerator.TILE_BASALT, TerrainGenerator.TILE_SEAL]:
		layers.append(reg.index_of(id))
	for x in range(0, gen.shape.width_cells, 37):
		var s := gen.column_strata(x)
		assert_eq(s, gen.column_strata(x - gen.shape.width_cells), "环形一致")
		assert_eq(s[0], gen.surface_y(x))
		for k in range(0, s.size(), 2):
			assert_true(layers.has(s[k + 1]), "只有大层")
			var y1 := s[k + 2] if k + 2 < s.size() else gen.shape.height_cells
			assert_true(y1 > s[k], "自上而下")
			for y in range(s[k], y1, 5):
				var fg := Cell.fg(gen.cell_at(x, y))
				if layers.has(fg):
					assert_eq(fg, s[k + 1], "列 %d 行 %d" % [x, y])


func test_base_generator_has_no_outline() -> void:
	assert_true(ChunkGenerator.new().column_strata(3).is_empty())
