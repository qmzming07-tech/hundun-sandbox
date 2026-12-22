extends TestCase
## 修行与突破粒子：数量有上限、停下后散尽、突破按“收、停、发、余”走完并自己复位。

const DT := 1.0 / 60.0


func _fx() -> CultivationFx:
	var fx := CultivationFx.new()
	fx.art = ArtManifest.load_default()
	fx.core = Vector2(500, 300)
	fx.hand = Vector2(515, 295)
	fx.feet_y = 320.0
	return fx


func _run(fx: CultivationFx, seconds: float) -> void:
	for i in int(seconds / DT):
		fx.advance(DT)


func test_every_activity_emits_then_fades_out() -> void:
	for a: String in ["absorb", "refine", "condense", "convert"]:
		var fx := _fx()
		fx.activity = a
		fx.progress = 0.5
		_run(fx, 1.0)
		assert_true(fx.particle_count() > 0, "%s 过程中应有粒子" % a)
		fx.activity = ""
		_run(fx, 8.0)
		assert_eq(fx.particle_count(), 0, "%s 停下后应散尽" % a)
		fx.free()


func test_convert_denser_near_gate() -> void:
	var low := _fx()
	var high := _fx()
	low.activity = "convert"
	high.activity = "convert"
	high.progress = 1.0
	_run(low, 4.0)
	_run(high, 4.0)
	assert_true(high.particle_count() > low.particle_count() * 2, "越近门槛越密")
	assert_eq(low.outline, 0.0)
	assert_true(high.outline > 0.0, "临近门槛身上有光")
	low.free()
	high.free()


func test_breakthrough_phases() -> void:
	for tier in CultivationFx.TIERS.size():
		var fx := _fx()
		fx.breakthrough(tier)
		_run(fx, CultivationFx.GATHER_TIME + CultivationFx.HOLD_TIME * 0.5)
		assert_eq(fx.strand_count(), 0, "停：气全收进体内")
		assert_true(fx.holding_pose(), "爆发结束前保持打坐")
		assert_true(fx.dim < 1.0)
		_run(fx, CultivationFx.HOLD_TIME)
		assert_true(fx.strand_count() > 20, "发：向外迸发")
		_run(fx, 8.0)
		assert_false(fx.breaking())
		assert_false(fx.holding_pose())
		assert_eq(fx.dim, 1.0)
		assert_eq(fx.outline, 0.0)
		assert_eq(fx.particle_count(), 0, "余光散尽")
		fx.free()


func test_caps() -> void:
	var fx := _fx()
	fx.activity = "convert"
	fx.progress = 1.0
	for i in 60:
		fx.breakthrough(1)
		_run(fx, 0.2)
		fx._release(CultivationFx.TIERS[1])
		assert_true(fx.particle_count() <= CultivationFx.MAX_STRANDS + CultivationFx.MAX_GRAINS + CultivationFx.MAX_SPRITES)
	fx.free()


func test_no_ground_is_safe() -> void:
	var fx := _fx()
	fx.ground = func(_x: float) -> float: return INF
	fx.activity = "convert"
	fx.progress = 1.0
	_run(fx, 1.0)
	fx.breakthrough(1)
	_run(fx, 3.0)
	for s in fx._sprites:
		assert_true(is_finite(s.pos.y))
	fx.free()
