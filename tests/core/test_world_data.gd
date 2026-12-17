extends TestCase
## 游戏能正确消费设定仓库的数据。

var data: WorldData


func before_each() -> void:
	data = WorldData.new()
	data.load_from()


func test_schema_version_supported() -> void:
	assert_eq(data.schema_version, WorldData.SUPPORTED_SCHEMA_VERSION)
	assert_ne(data.data_version, "")


func test_every_tile_has_valid_rank_and_text() -> void:
	var tiles := data.table("tiles")
	assert_true(tiles.size() > 0, "tiles 表为空")
	for t: Dictionary in tiles:
		var rv := data.rank_of(t["id"])
		assert_true(rv.is_valid(), "%s 位格非法：%s" % [t["id"], rv.validate()])
		assert_eq(rv.is_mundane(), t["is_mundane"], "%s is_mundane 与 rank 不一致" % t["id"])
		assert_ne(data.text(t["name_key"]), t["name_key"], "%s 缺少中文名" % t["id"])


func test_first_rank_lock_exists() -> void:
	# 首发只做蜕凡：数据里必须至少有一种蜕凡打不动的方块，作为第一道位格锁。
	var tuifan_peak := RankValue.new(1, 3)
	var locked := 0
	for t: Dictionary in data.table("tiles"):
		var r := RankCheck.resolve(tuifan_peak, data.rank_of(t["id"]))
		if r.outcome == RankCheck.Outcome.NULLIFIED:
			locked += 1
	assert_true(locked > 0, "没有任何方块能挡住蜕凡后期")


func test_missing_root_reports_error() -> void:
	var bad := WorldData.new()
	assert_false(bad.load_from("res://no_such_dir"))
	assert_false(bad.errors.is_empty())


func test_only_tuifan_is_open() -> void:
	for r: Dictionary in data.table("realms"):
		assert_eq(r.get("in_game", false), r["rank"] == 1, "%s 的 in_game" % r["id"])
