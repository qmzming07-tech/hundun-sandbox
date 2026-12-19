extends TestCase
## 世界掉落的表现（第三批 C 组）：按类别与件数选堆图，拾取时出光迹再出胸口闪光，包满时显示空心包。

var view: DropsView
var drops: WorldDrops
var inv: Inventory


func before_each() -> void:
	var c := SimFixture.cultivation()
	inv = c.inventory
	var grid := SimFixture.terrain_grid()
	drops = WorldDrops.new(inv.catalog, grid.shape)
	view = DropsView.new()
	view.art = ArtManifest.load_default()
	view.drops = drops
	view.shape = grid.shape


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(view):
		view.free()


func test_pile_ids_by_category_and_count() -> void:
	assert_eq(DropsView.pile_id("lingshi", 9), "fx.drop.lingshi")
	assert_eq(DropsView.pile_id("lingshi", 10), "fx.drop.lingshi_big", "10 件起大堆")
	assert_eq(DropsView.pile_id("material", 10), "fx.drop.material_big")
	assert_eq(DropsView.pile_id("equipment", 50), "fx.drop.item", "其他物品一律包裹")
	for id in ["fx.drop.lingshi", "fx.drop.lingshi_big", "fx.drop.material", "fx.drop.material_big", "fx.drop.item"]:
		assert_true(view.art.has(id), id)


func test_pickup_streak_then_flash() -> void:
	drops.add(Vector2i(10, 80), "item.lingshi.low", 3)
	view.player_center = Vector2(10.5, 80.0)
	view.chest_px = Vector2(10.5, 79.5) * 16.0
	view.advance(0.016)
	assert_eq(view.streak_count(), 0)
	var got := drops.pickup(Vector2(10.5, 80.5), inv)
	assert_eq(int(got.get("item.lingshi.low", 0)), 3, "真实拾取")
	view.advance(0.016)
	assert_eq(view.streak_count(), 1, "堆在身边消失 → 光迹")
	view.advance(1.0)
	assert_eq(view.streak_count(), 0)
	assert_eq(view.flash_count(), 1, "光迹到胸口后闪一下")
	view.advance(1.0)
	assert_eq(view.flash_count(), 0)


func test_far_pile_change_no_streak() -> void:
	drops.add(Vector2i(10, 80), "item.lingshi.low", 3)
	view.player_center = Vector2(40.0, 80.0)
	view.advance(0.016)
	drops.pickup(Vector2(10.5, 80.5), inv)
	view.advance(0.016)
	assert_eq(view.streak_count(), 0, "离主角远的堆变化不出光迹")
