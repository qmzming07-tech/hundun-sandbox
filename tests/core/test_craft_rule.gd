extends TestCase
## 制作结算（B2，T07）：黄金用例、配方数据合法、预览与提交一致、失败整批退回、从袋中取料整批提交。

const GOLDEN := "res://tests/core/golden/craft.json"
const SAND := "item.weathered_sand"
const BRICK := "item.rock_brick"
const STONE := "item.lingshi.low"
const BAG := "item.storage_bag"

var cat: ItemCatalog
var book: RecipeBook
var inv: Inventory
var early := RankValue.new(1, 1)


func before_each() -> void:
	cat = ItemCatalog.from_data(SimFixture.data())
	book = RecipeBook.from_data(SimFixture.data(), cat)
	inv = Inventory.from_layout(cat)


func _golden() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))


## JSON 数字都读成 float：比较前把数量统一成 int。
static func _ints(d: Variant) -> Dictionary:
	var out := {}
	for k: Variant in (d as Dictionary):
		out[str(k)] = int(d[k])
	return out


func test_rule_version_matches_golden() -> void:
	assert_eq(_golden().get("rule_version"), CraftRule.RULE_VERSION)


func test_all_golden_cases() -> void:
	var cases: Array = _golden().get("cases", [])
	assert_true(cases.size() >= 8, "黄金用例太少")
	for c: Dictionary in cases:
		var got := CraftRule.resolve_dict(c["input"], cat)
		var expect: Dictionary = c["expect"]
		for key: String in expect:
			var want: Variant = expect[key]
			if typeof(want) == TYPE_DICTIONARY:
				assert_eq(_ints(got.get(key, {})), _ints(want), "%s %s — %s" % [c["id"], key, c["desc"]])
			else:
				assert_eq(got.get(key), want, "%s %s — %s" % [c["id"], key, c["desc"]])


func test_data_recipes_load_without_problems_and_cover_r01_to_r16() -> void:
	assert_eq(book.problems(), PackedStringArray(), "配方表无问题")
	var codes := {}
	for id in book.ids():
		codes[book.get_recipe(id).code] = true
	for i in range(1, 17):
		assert_true(codes.has("R%02d" % i), "R%02d 已登记" % i)


func test_every_recipe_material_has_a_recipe_or_is_a_raw_material() -> void:
	# 连通性：材料要么有配方产出，要么是原料（material/lingshi 类）
	for id in book.ids():
		var r := book.get_recipe(id)
		for m in r.input_order:
			var raw := cat.category(m) in ["material", "lingshi"]
			assert_true(raw or not book.makers_of(m).is_empty(), "%s 的材料 %s 有来源" % [id, m])


func test_preview_matches_commit_and_does_not_touch_inventory() -> void:
	var r := book.get_recipe("recipe.r06")
	inv.add(SAND, 2)
	inv.add(STONE, 1)
	var before := inv.carry.to_dict()
	var c := CraftRule.check(r, inv, early)
	assert_eq(c["reason"], CraftRule.OK)
	assert_eq(inv.carry.to_dict(), before, "预览不改库存")
	assert_eq(CraftRule.commit(r, inv, early), CraftRule.OK)
	assert_eq(inv.carry.tally(), {"item.spirit_lamp": 1})


func test_failed_commit_keeps_slot_layout_and_object_identity() -> void:
	inv.carry.slots.resize(2)
	inv.add("item.xuan_sand", 198)
	var s0: ItemStack = inv.carry.at(0)
	var before := inv.carry.to_dict()
	assert_eq(CraftRule.commit(book.get_recipe("recipe.r03"), inv, early), CraftRule.SPACE)
	assert_eq(inv.carry.to_dict(), before)
	assert_true(inv.carry.at(0) == s0, "退回后还是原来那一叠")


func test_bag_with_contents_is_never_eaten_as_material() -> void:
	# 储物袋本身不是任何配方的材料；这里构造一条以储物袋为材料的配方，装着东西的袋子不能被吃掉
	var data := WorldData.new()
	data._tables["recipes"] = [{"id": "recipe.test_bag", "output": {"item": BRICK, "count": 1},
		"inputs": [{"item": BAG, "count": 1}], "requires": {"rank": {"rank": 1, "sub_rank": 1}}, "seconds": 1}]
	var r := RecipeBook.from_data(data, cat).get_recipe("recipe.test_bag")
	var bag := ItemStack.make(cat, BAG)
	bag.contents.add(STONE, 5)
	inv.carry.slots[0] = bag
	assert_eq(CraftRule.commit(r, inv, early), CraftRule.MISSING)
	assert_eq(int(inv.carry.tally().get(STONE, 0)), 5, "袋内物品还在")


func test_fetch_from_bags_is_all_or_nothing() -> void:
	var r := book.get_recipe("recipe.r06")
	var bag := ItemStack.make(cat, BAG)
	bag.contents.add(STONE, 3)
	bag.contents.add(SAND, 2)
	(inv.equip["storage"] as ItemContainer).slots[0] = bag
	# 随身包只有 1 格且被占满：取回的两种材料放不下，什么都不动
	inv.carry.slots.resize(1)
	inv.add("item.xuan_sand", 99)
	var res := CraftRule.fetch_from_bags(r, inv)
	assert_eq(res["reason"], CraftRule.SPACE)
	assert_eq(bag.contents.tally(), {STONE: 3, SAND: 2}, "袋子不动")
	assert_eq(inv.carry.tally(), {"item.xuan_sand": 99})
	# 腾出空间后只取缺的数量
	inv.carry.slots.resize(3)
	inv.carry.slots[0] = null
	res = CraftRule.fetch_from_bags(r, inv)
	assert_eq(res["reason"], CraftRule.OK)
	assert_eq(_ints(res["moved"]), {STONE: 1, SAND: 2})
	assert_eq(bag.contents.tally(), {STONE: 2})


func test_uses_and_makers_lookup() -> void:
	assert_true(book.uses_of(SAND).has("recipe.r01"), "砂岩可制砖")
	assert_true(book.uses_of(SAND).has("recipe.r06"), "砂岩可制灯")
	assert_eq(book.makers_of(BRICK), ["recipe.r01"] as Array[String])


func test_bad_recipe_rows_are_reported() -> void:
	var data := WorldData.new()
	data._tables["recipes"] = [
		{"id": "recipe.bad1", "output": {"item": "item.nope"}, "inputs": [{"item": SAND, "count": 1}]},
		{"id": "recipe.bad2", "output": {"item": BRICK}, "inputs": [{"item": SAND, "count": 0}]},
		{"id": "recipe.bad3", "output": {"item": BRICK}, "inputs": [{"item": SAND, "count": 1}, {"item": SAND, "count": 1}]},
		{"id": "recipe.bad4", "output": {"item": BRICK}, "inputs": [{"item": BRICK, "count": 1}]},
		{"id": "recipe.bad5", "output": {"item": BRICK}, "inputs": [{"item": SAND, "count": 1}], "seconds": -1},
	]
	var b := RecipeBook.from_data(data, cat)
	assert_eq(b.problems().size(), 5)
	assert_eq(b.ids().size(), 0, "有问题的配方不登记")
