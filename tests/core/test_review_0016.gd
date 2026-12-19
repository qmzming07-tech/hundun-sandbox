extends TestCase
## 审查 0016 回归（规则层）：F3 缺料、袋中可取、取料与扣料同一口径（只数普通叠）；F5 配方必须明确写位格要求。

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


func _tagged(id: String, n: int) -> ItemStack:
	var s := ItemStack.make(cat, id, n)
	s.extra = {"mark": "实例数据"}
	return s


func _bag() -> ItemContainer:
	var b := ItemStack.make(cat, BAG)
	(inv.equip["storage"] as ItemContainer).slots[0] = b
	return b.contents


func test_f3_tagged_stack_counts_as_missing_and_bag_plain_stack_is_fetchable() -> void:
	# Codex 复现：随身一份带实例数据的砂岩、袋中一份普通砂岩
	inv.carry.slots[0] = _tagged(SAND, 1)
	_bag().add(SAND, 1)
	var r := book.get_recipe("recipe.r01")
	var c := CraftRule.check(r, inv, early)
	assert_eq(c["reason"], CraftRule.MISSING)
	assert_eq(c["missing"], {SAND: 1}, "实例叠不算材料，缺口如实列出")
	assert_eq(c["in_bags"], {SAND: 1}, "袋中普通叠可取")
	var res := CraftRule.fetch_from_bags(r, inv)
	assert_eq(res["reason"], CraftRule.OK)
	assert_eq(res["moved"], {SAND: 1}, "真的取回一份")
	assert_eq(CraftRule.commit(r, inv, early), CraftRule.OK)
	assert_eq(inv.carry.at(0).extra, {"mark": "实例数据"}, "带实例数据的那一叠没被吃掉")
	assert_eq(inv.carry.consumable_count(BRICK), 1)


func test_f3_tagged_stacks_in_bag_are_not_offered() -> void:
	_bag().slots[0] = _tagged(STONE, 3)
	inv.add(SAND, 2)
	var r := book.get_recipe("recipe.r06")
	var c := CraftRule.check(r, inv, early)
	assert_eq(c["missing"], {STONE: 1})
	assert_eq(c["in_bags"], {}, "袋中只有实例叠：不提示可取")
	var res := CraftRule.fetch_from_bags(r, inv)
	assert_eq(res["moved"], {})
	assert_eq(_bag_tally(), {STONE: 3})


func test_f3_partial_fetch_with_mixed_bag() -> void:
	var b := _bag()
	b.slots[0] = _tagged(STONE, 5)
	b.add(STONE, 1)
	inv.add(SAND, 2)
	var r := book.get_recipe("recipe.r07")   # 8 砖 2 石：只差石头也差砖
	inv.add(BRICK, 8)
	var c := CraftRule.check(r, inv, early)
	assert_eq(c["missing"], {STONE: 2})
	assert_eq(c["in_bags"], {STONE: 1}, "只有一份普通灵石可取")
	CraftRule.fetch_from_bags(r, inv)
	assert_eq(inv.carry.consumable_count(STONE), 1)
	assert_eq(b.consumable_count(STONE), 0)
	assert_eq(CraftRule.check(r, inv, early)["reason"], CraftRule.MISSING, "还差一份")


func test_f3_fetch_rolls_back_when_carry_full() -> void:
	_bag().add(STONE, 2)
	inv.carry.slots.resize(1)
	inv.carry.slots[0] = _tagged(SAND, 2)
	var res := CraftRule.fetch_from_bags(book.get_recipe("recipe.r06"), inv)
	assert_eq(res["reason"], CraftRule.SPACE)
	assert_eq(_bag_tally(), {STONE: 2}, "袋子不动")


func _bag_tally() -> Dictionary:
	var out := {}
	for b in inv.bags():
		b.tally_into(out)
	return out


func _book_with(requires: Variant, has_key: bool = true) -> RecipeBook:
	var e := {"id": "recipe.t", "output": {"item": BRICK, "count": 1}, "inputs": [{"item": SAND, "count": 1}], "seconds": 1}
	if has_key:
		e["requires"] = requires
	var data := WorldData.new()
	data._tables["recipes"] = [e]
	return RecipeBook.from_data(data, cat)


func test_f5_requires_rank_is_mandatory() -> void:
	for bad: Array in [[null, false], [{}, true], ["初", true], [{"rank": "初"}, true], [{"rank": {"rank": 1, "sub_rank": 0}}, true]]:
		var b := _book_with(bad[0], bad[1])
		assert_eq(b.ids().size(), 0, "不登记：%s" % str(bad))
		assert_eq(b.problems().size(), 1, str(bad))
	var ok := _book_with({"rank": {"rank": 1, "sub_rank": 2}})
	assert_eq(ok.problems(), PackedStringArray())
	assert_eq(ok.get_recipe("recipe.t").requires_rank.sub_rank, 2)
	var mundane := _book_with({"rank": {"rank": 0, "sub_rank": 0}})
	assert_eq(mundane.problems(), PackedStringArray(), "明确写凡俗是合法的")
