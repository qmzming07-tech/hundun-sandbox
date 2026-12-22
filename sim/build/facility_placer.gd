class_name FacilityPlacer
extends RefCounted
## 设施与世界容器的放置与拆除（B2c1，ADR 0016）：库存与登记在一次提交里完成。
##
## 放置：物品表 places 决定放下后成为什么（world_container → WorldContainers，facility → WorldFacilities）。
## 占地每格前景必须为空、没有世界容器或别的设施，下方要有实心方块承托（places.support = floor，默认）。
## 先判全部条件，再在一个 InventoryTx 里扣一件、登记；登记失败整笔退回。设施不阻挡行走，可以放在人站的地方。
## 拆除：任何角色都能拆（设施属于世界），物品收回随身包，放不下就不拆；岩匣只拆空的（作者 2026-12-19 定：先清空才能拆）。
## 被同一角色的外层库存事务包裹时拒绝（沿用 in_transaction）。成功才写行为记录。

const OK := ""
const NOT_WORLD := "not_world"          # 这件物品放不进世界成为设施或容器
const FACILITY := "facility"            # 占地里已有设施
const NO_FLOOR := "no_floor"            # 下方没有实心方块承托
const NOTHING_HERE := "nothing_here"    # 拆除：这里没有设施或容器
const NOT_EMPTY := "not_empty"          # 拆除：岩匣里还有东西
const SPACE := "space"                  # 拆除：随身包放不下
const REGISTER_FAILED := "register_failed"
const IDS_EXHAUSTED := "ids_exhausted"  # 这个世界的设施或岩匣编号已用尽（审查 0022 F1、0043 F2）

var session: WorldSession
## 测试用：登记那一步模拟失败
var fail_register := false


func _init(p_session: WorldSession) -> void:
	session = p_session


func _catalog() -> ItemCatalog:
	return session.catalog


## 放置 item_id 时占的格子（锚点为左上角）。不能放进世界时为空。
func footprint(anchor: Vector2i, item_id: String) -> Array[Vector2i]:
	var sz := _catalog().world_footprint(item_id)
	if sz == Vector2i.ZERO:
		return []
	return WorldFacilities.footprint(anchor, sz)


## 放置判定（不改任何东西）。返回原因码，"" 表示可以放。距离由调用方判断。
func check_place(a: Actor, anchor: Vector2i, item_id: String) -> String:
	var cat := _catalog()
	var sz := cat.world_footprint(item_id)
	if sz == Vector2i.ZERO:
		return NOT_WORLD
	var inv := a.cultivation.inventory if a.cultivation != null else null
	if inv == null or inv.consumable_count(item_id) < 1:
		return WorldSession.PLACE_NO_ITEM
	var grid := session.grid
	if sz.x > grid.shape.width_cells:
		return WorldSession.PLACE_OUT_OF_WORLD
	for c in WorldFacilities.footprint(anchor, sz):
		if not grid.shape.in_bounds_y(c.y):
			return WorldSession.PLACE_OUT_OF_WORLD
		if grid.get_fg(c.x, c.y) != TileRegistry.AIR:
			return WorldSession.PLACE_OCCUPIED
		if session.containers != null and session.containers.at(c) != null:
			return Builder.CONTAINER
		if session.facilities != null and session.facilities.at(c) != null:
			return FACILITY
	if cat.needs_floor(item_id):
		for dx in sz.x:
			var below := anchor + Vector2i(dx, sz.y)
			if not grid.shape.in_bounds_y(below.y) or grid.get_fg(below.x, below.y) == TileRegistry.AIR:
				return NO_FLOOR
	if not cat.world_container_spec(item_id).is_empty() and session.containers.ids_exhausted():
		return IDS_EXHAUSTED
	if not cat.facility_spec(item_id).is_empty():
		if session.facilities.ids_exhausted():
			return IDS_EXHAUSTED
		var why := session.facilities.add_error(anchor, item_id)
		if why != "":
			return FACILITY
	return OK


## 放置：判定通过后在一次库存事务里扣一件并登记。owner 为放置者的角色 id（存进设施，供“营造”行为核对）。
## 返回原因码，"" 表示已放下。
func place(a: Actor, anchor: Vector2i, item_id: String, owner: String = "") -> String:
	var why := check_place(a, anchor, item_id)
	if why != OK:
		return why
	var inv := a.cultivation.inventory
	if InventoryTx.covering(inv):
		return WorldSession.PLACE_IN_TX
	var is_container := not _catalog().world_container_spec(item_id).is_empty()
	var err := InventoryTx.run([inv], func() -> String:
		if not inv.remove(item_id, 1):
			return WorldSession.PLACE_NO_ITEM
		if fail_register:
			return REGISTER_FAILED
		var made: Variant = session.containers.create(anchor, item_id) if is_container \
			else session.facilities.add(anchor, item_id, owner)
		return OK if made != null else REGISTER_FAILED)
	if err != OK:
		return err
	a.behavior.record("build.facility." + item_id)
	return OK


## 拆除 cell 上的设施或世界容器，物品收回 a 的随身包。返回原因码，"" 表示已拆。距离由调用方判断。
func dismantle(a: Actor, cell: Vector2i) -> String:
	var inv := a.cultivation.inventory if a.cultivation != null else null
	if inv == null:
		return SPACE
	var box := session.containers.at(cell) if session.containers != null else null
	var fac := session.facilities.at(cell) if session.facilities != null else null
	if box == null and fac == null:
		return NOTHING_HERE
	if box != null and not box.container.is_empty():
		return NOT_EMPTY
	# 操作者的库存或岩匣本身被外层事务记下时都拒绝：拆除会注销世界登记，外层退回救不回来（审查 0021 F1）
	if InventoryTx.covering(inv) or (box != null and InventoryTx.covering_container(box.container)):
		return WorldSession.PLACE_IN_TX
	var kind := box.kind if box != null else fac.kind
	var err := InventoryTx.run([inv], func() -> String:
		if inv.add(kind, 1) > 0:
			return SPACE
		if fail_register:
			return REGISTER_FAILED
		var gone := session.containers.remove(box.cell) if box != null else session.facilities.remove(fac)
		return OK if gone else REGISTER_FAILED)
	if err != OK:
		return err
	a.behavior.record("build.dismantle." + kind)
	return OK
