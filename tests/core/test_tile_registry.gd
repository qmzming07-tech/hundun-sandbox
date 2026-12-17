extends TestCase
## 方块登记表：world-data 的 id 与运行期序号互相映射。

var data: WorldData
var reg: TileRegistry


func before_each() -> void:
	data = WorldData.new()
	data.load_from()
	reg = TileRegistry.from_world_data(data)


func test_builds_without_errors() -> void:
	assert_true(reg.errors.is_empty(), "\n".join(reg.errors))
	assert_eq(reg.size(), data.table("tiles").size() + 1, "序号 0 留给空气")


func test_air_is_index_zero() -> void:
	assert_eq(reg.index_of(""), TileRegistry.AIR)
	assert_eq(reg.id_of(TileRegistry.AIR), "")
	assert_false(reg.is_solid(TileRegistry.AIR))
	assert_true(reg.rank_of(TileRegistry.AIR).is_mundane())


func test_round_trip_every_tile() -> void:
	for t: Dictionary in data.table("tiles"):
		var i := reg.index_of(t["id"])
		assert_true(i > 0, "%s 没有序号" % t["id"])
		assert_eq(reg.id_of(i), t["id"])
		assert_eq(reg.is_solid(i), t["solid"])
		assert_eq(reg.rank_of(i).to_dict(), t["rank"])


func test_unknown_ids_and_indices() -> void:
	assert_eq(reg.index_of("tile.no_such_tile"), -1)
	assert_eq(reg.id_of(9999), "")
	assert_eq(reg.id_of(-1), "")
	assert_false(reg.is_solid(9999))
	assert_false(reg.rank_of(9999).is_valid())


func test_palette_matches_indices() -> void:
	var p := reg.palette()
	assert_eq(p.size(), reg.size())
	for i in p.size():
		assert_eq(reg.index_of(p[i]), i)


func test_duplicate_id_reported() -> void:
	var r := TileRegistry.new()
	r._add("tile.a", true, RankValue.new())
	r._add("tile.a", true, RankValue.new())
	assert_eq(r.size(), 2)
	assert_eq(r.errors.size(), 1)
