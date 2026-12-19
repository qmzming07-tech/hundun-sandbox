extends TestCase
## 审查 0014 的回归（模拟层）：
## F1 角色档按源版本校验（v5 原有字段必填，只有 gather_quota 可缺；v6 全部必填；v1–v4 维持旧规则）；
## F2 存档前只处理已到时的化尘格，未到时的不提前完成，存档里的额度按“未执行作业退还”写；
## F3 旧角色登记的作业不把额度退给新读入的角色；
## F5 预览花费按实际去向累计，保留原块的格不计。

const GROUND := 64
const STONE := "item.lingshi.low"
const SAND := "item.weathered_sand"
const V5_KEYS: Array[String] = ["realm", "conversion_bp", "lingji", "guard", "vitality",
	"guard_slow_left", "body_slow_left", "rebuild_left"]

var data: WorldData
var reg: TileRegistry
var grid: WorldGrid
var sched: FrameBudgetScheduler
var q: DissolveQueue
var cult: Cultivation
var low := PowerTier.of(PowerTier.Tier.RESTRAINED)
var vein: int
var sand: int


func before_each() -> void:
	data = SimFixture.data()
	reg = SimFixture.registry()
	grid = SimFixture.flat_grid(GROUND)
	sched = FrameBudgetScheduler.new(100000)
	cult = SimFixture.cultivation(RankValue.new(1, 1))
	cult.lingji = 100.0
	q = DissolveQueue.new(grid, sched, cult.rank)
	q.cultivation = cult
	q.catalog = cult.inventory.catalog
	vein = reg.index_of("tile.lingshi_vein.low")
	sand = reg.index_of("tile.weathered_sand")
	q.drops = {vein: STONE, sand: SAND}
	for p: Dictionary in data.table("gather_presets"):
		q.presets[str(p["tier"])] = p
	q.world_drops = WorldDrops.new(q.catalog, grid.shape)


func _json(d: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(d))


func _put(c: Vector2i, tile: int) -> void:
	grid.set_cell(c.x, c.y, Cell.pack(tile, 0))


# ---- F1：按源版本校验 ----

## 一份合法的 v5 角色档（A2 当时的写法：八项修行字段、顶层 inventory，没有 gather_quota）
func _v5_doc() -> Dictionary:
	var c := SimFixture.cultivation()
	c.set_conversion_bp(8200)
	c.lingji = 37.0
	assert_eq(c.inventory.add(STONE, 11), 0)
	var d: Dictionary = _json(CharacterSave.serialize("c_v5", "甲", c, BehaviorLog.new()))
	d["version"] = 5
	(d["cultivation"] as Dictionary).erase("gather_quota")
	return d


func _live() -> Cultivation:
	var c := SimFixture.cultivation()
	c.set_conversion_bp(6100)
	c.lingji = 12.0
	c.quota.value = 2.5
	assert_eq(c.inventory.add(SAND, 5), 0)
	c.refine_left = 0.5
	return c


func _assert_rejected_untouched(doc: Variant, why: String) -> void:
	var live := _live()
	var fired: Array[int] = [0]
	live.sub_rank_changed.connect(func(_a: int, _b: int) -> void: fired[0] += 1)
	var keep_cult := live.to_dict()
	var keep_inv := live.inventory.to_dict()
	var epoch := live.load_epoch
	var r := CharacterSave.apply(doc, live, BehaviorLog.new())
	assert_ne(r.error, "", why + "：应拒绝")
	assert_eq(live.to_dict(), keep_cult, why + "：修行不变")
	assert_eq(live.inventory.to_dict(), keep_inv, why + "：储物不变")
	assert_eq(live.refine_left, 0.5, why + "：炼化计时不变")
	assert_eq(live.load_epoch, epoch, why + "：没有提交")
	assert_eq(fired[0], 0, why + "：不发信号")


func test_v5_missing_any_original_field_is_rejected() -> void:
	for k: String in V5_KEYS:
		var d := _v5_doc()
		(d["cultivation"] as Dictionary).erase(k)
		_assert_rejected_untouched(d, "v5 缺 %s" % k)


func test_v5_missing_conversion_bp_does_not_default_to_start() -> void:
	# 审查复现：原 8200 基点不能被默认成 5000 后再固化
	var d := _v5_doc()
	(d["cultivation"] as Dictionary).erase("conversion_bp")
	var live := _live()
	assert_true(CharacterSave.apply(d, live, BehaviorLog.new()).error.contains("conversion_bp"))
	assert_eq(live.conversion_bp, 6100)


func test_v5_missing_structures_rejected() -> void:
	for k: String in ["cultivation", "inventory"]:
		var d := _v5_doc()
		d.erase(k)
		_assert_rejected_untouched(d, "v5 缺 %s" % k)
	var empty := _v5_doc()
	empty["cultivation"] = {}
	_assert_rejected_untouched(empty, "v5 空修行")


func test_v6_missing_any_field_is_rejected() -> void:
	var good: Dictionary = _json(CharacterSave.serialize("c_1", "甲", SimFixture.cultivation(), BehaviorLog.new()))
	for k: String in Cultivation.SAVE_KEYS:
		var d: Dictionary = good.duplicate(true)
		(d["cultivation"] as Dictionary).erase(k)
		_assert_rejected_untouched(d, "v6 缺 %s" % k)
	for k: String in ["cultivation", "inventory"]:
		var d: Dictionary = good.duplicate(true)
		d.erase(k)
		_assert_rejected_untouched(d, "v6 缺 %s" % k)


func test_valid_v5_upgrades_then_spent_quota_survives_reopen() -> void:
	var d := _v5_doc()
	var c := SimFixture.cultivation()
	c.quota.value = 0.0
	assert_eq(CharacterSave.apply(d, c, BehaviorLog.new()).error, "")
	assert_eq(c.conversion_bp, 8200)
	assert_eq(c.lingji, 37.0)
	assert_eq(c.item_count(STONE), 11)
	assert_eq(c.quota.value, c.quota.max_value, "v5 补满额（角色配置上限）")
	for i in 5:
		assert_true(c.quota.take())
	var v6: Dictionary = _json(CharacterSave.serialize("c_v5", "甲", c, BehaviorLog.new()))
	assert_eq(int(v6["version"]), CharacterSave.FORMAT_VERSION)
	var c2 := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(v6, c2, BehaviorLog.new()).error, "")
	assert_eq(c2.quota.value, c.quota.max_value - 5.0, "升级后消耗的额度随档保存，重开不刷新")
	assert_eq(c2.conversion_bp, 8200)


func test_each_historical_version_keeps_its_rules() -> void:
	# v1：开局；v2–v4：合法非空修行宽松迁移（缺字段补默认）；v5：八项齐全即可；v6：全部
	var base := {"id": "c_old", "name": "甲", "start_rewards_granted": true,
		"behavior": {"version": BehaviorLog.VERSION, "since": "migrated"}, "legacy_motion": {}}
	var v1 := {"kind": "character", "version": 1, "position": [1, 2]}
	var c1 := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(v1, c1, BehaviorLog.new()).error, "", "v1")
	assert_eq(c1.conversion_bp, c1.start_bp())
	var v2 := {"kind": "character", "version": 2, "position": [1, 2], "cultivation": {"conversion": 0.7, "lingji": 4.0}}
	var c2 := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(v2, c2, BehaviorLog.new()).error, "", "v2")
	assert_eq(c2.conversion_bp, 7000)
	for v: int in [3, 4]:
		var d: Dictionary = base.duplicate(true)
		d["kind"] = "character"
		d["version"] = v
		# 只带 conversion 与 lingji，缺 guard 等：旧规则下按默认补
		d["cultivation"] = {"conversion": 0.66, "lingji": 2.0, "items": {STONE: 3}}
		var c := SimFixture.cultivation()
		assert_eq(CharacterSave.apply(d, c, BehaviorLog.new()).error, "", "v%d 宽松迁移" % v)
		assert_eq(c.conversion_bp, 6600, "v%d 修为" % v)
		assert_eq(c.vitals.guard, c.max_guard(), "v%d 缺 guard 按满护体" % v)
		assert_eq(c.quota.value, c.quota.max_value, "v%d 额度满" % v)
		assert_eq(c.item_count(STONE), 3, "v%d 物品" % v)
	var c5 := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(_v5_doc(), c5, BehaviorLog.new()).error, "", "v5")
	assert_eq(CharacterSave.required_cultivation_keys(5), V5_KEYS)
	assert_eq(CharacterSave.required_cultivation_keys(CharacterSave.FORMAT_VERSION), Cultivation.SAVE_KEYS)
	assert_true(CharacterSave.required_cultivation_keys(4).is_empty())


# ---- F2：存档不提前完成未到时的采集 ----

func test_process_due_does_not_complete_future_jobs() -> void:
	# 审查复现：额度 0 时登记 8 格收敛采矿，存档前处理不能让它们立刻完成
	cult.quota.value = 0.0
	for i in 8:
		var c := Vector2i(20 + i, GROUND + 1)
		_put(c, vein)
		q.strike(c, low)
	sched.run_until_idle()
	assert_eq(q.pending(), 8)
	var lingji := cult.lingji
	for i in 3:
		q.process_due()   # 反复保存
	assert_eq(q.pending(), 8, "未到时的作业仍在排队")
	assert_eq(cult.item_count(STONE), 0, "没有凭空完成采集")
	assert_eq(cult.lingji, lingji, "没有提前扣费")
	assert_eq(q.reserved_quota(), 0, "排队的作业没占额度")
	var doc: Dictionary = _json(CharacterSave.serialize("c_1", "甲", cult, BehaviorLog.new(), "default", q.reserved_quota()))
	assert_eq(float(doc["cultivation"]["gather_quota"]), 0.0, "额度照实写")
	# 世界时间推进后照常按持续速度处理
	q.advance(cult.quota.sustain_interval() * 8.0 + 1e-4)
	sched.run_until_idle()
	assert_eq(cult.item_count(STONE), 8)


func test_process_due_finishes_jobs_already_due() -> void:
	var c := Vector2i(20, GROUND + 1)
	_put(c, vein)
	q.strike(c, low)        # 有额度：立刻到时
	assert_eq(q.pending(), 1)
	q.process_due()
	assert_eq(q.pending(), 0)
	assert_eq(cult.item_count(STONE), 1, "已到时的照常结算")


## 一个化尘波很慢的收敛档：用了额度但要过一会儿才到时
func _slow_tier() -> PowerTier:
	var t := PowerTier.of(PowerTier.Tier.RESTRAINED)
	t.dissolve_radius = 2.0
	t.wave_speed = 1.0
	return t


func test_saved_quota_refunds_reserved_future_jobs() -> void:
	var t := _slow_tier()
	var center := Vector2i(40, GROUND + 4)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			_put(center + Vector2i(dx, dy), vein)
	var before := cult.quota.value
	var n := q.strike(center, t)
	q.process_due()
	var reserved := q.reserved_quota()
	assert_true(reserved > 0, "有已扣额度、未到时的作业")
	var done := cult.item_count(STONE)
	assert_true(done < n, "存档前没有把未到时的全做完")
	assert_eq(cult.quota.value, before - float(done) - float(reserved))
	var doc: Dictionary = _json(CharacterSave.serialize("c_1", "甲", cult, BehaviorLog.new(), "default", reserved))
	var re := SimFixture.cultivation()
	assert_eq(CharacterSave.apply(doc, re, BehaviorLog.new()).error, "")
	assert_eq(re.quota.value, before - float(done), "读档：未执行作业的额度退还，执行过的照扣")
	assert_eq(re.item_count(STONE), done)


# ---- F3：旧作业不把额度退给新角色 ----

func test_clear_after_reload_does_not_refund_new_character() -> void:
	var t := _slow_tier()
	var center := Vector2i(40, GROUND + 4)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			_put(center + Vector2i(dx, dy), vein)
	q.strike(center, t)
	assert_true(q.reserved_quota() > 0)
	# 同一个 cultivation 读入另一个角色（额度 0.25）
	var other := SimFixture.cultivation()
	other.quota.value = 0.25
	var doc: Dictionary = _json(CharacterSave.serialize("c_2", "乙", other, BehaviorLog.new()))
	assert_eq(CharacterSave.apply(doc, cult, BehaviorLog.new()).error, "")
	assert_eq(cult.quota.value, 0.25)
	assert_eq(q.reserved_quota(), 0, "旧作业不再算当前角色的预留")
	q.clear()
	assert_eq(cult.quota.value, 0.25, "额度精确等于存档值")


func test_clear_before_reload_refunds_old_character() -> void:
	var t := _slow_tier()
	var center := Vector2i(40, GROUND + 4)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			_put(center + Vector2i(dx, dy), vein)
	var before := cult.quota.value
	q.strike(center, t)
	q.clear()
	assert_eq(cult.quota.value, before, "取消的作业把额度退回原角色")


# ---- F5：预览花费按实际去向 ----

func test_preview_cost_excludes_keep_block_when_bag_full() -> void:
	for i in cult.inventory.carry.size():
		cult.inventory.carry.add(STONE, 99)
	assert_eq(cult.item_count(STONE), 3960)
	var c := Vector2i(30, GROUND + 1)
	_put(c, vein)
	var p := q.preview(c, low)
	assert_eq(p["keep_block"], {STONE: 1}, "预览：保留原块")
	assert_eq(float(p["cost"]), 0.0, "保留原块不计花费")
	var lingji := cult.lingji
	q.strike(c, low)
	q.flush()
	assert_eq(grid.get_fg(c.x, c.y), vein)
	assert_eq(cult.lingji, lingji, "实际也不扣")
	assert_eq(q.spent, 0)


func test_preview_cost_excludes_keep_block_when_refine_full() -> void:
	q.presets["restrained"] = {"id": "test.refine", "mode": "gather", "refine": [STONE], "discard": []}
	cult.lingji = cult.capacity()
	var c := Vector2i(30, GROUND + 1)
	_put(c, vein)
	var p := q.preview(c, low)
	assert_eq(p["keep_block"], {STONE: 1})
	assert_eq(float(p["cost"]), 0.0)
	q.strike(c, low)
	q.flush()
	assert_eq(q.spent, 0, "实际也不扣")


func test_preview_cost_matches_normal_gather() -> void:
	var cells: Array[Vector2i] = [Vector2i(30, GROUND + 1), Vector2i(31, GROUND + 1)]
	_put(cells[0], vein)
	_put(cells[1], sand)
	var total := 0.0
	for c in cells:
		total += float(q.preview(c, low)["cost"])
	for c in cells:
		q.strike(c, low)
	q.flush()
	assert_eq(float(q.spent), total, "正常采集：预览花费 = 实际花费")
	assert_true(total > 0.0)
