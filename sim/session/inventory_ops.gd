class_name InventoryOps
extends RefCounted
## 背包界面（第三批 F 组，紧凑版 V2）发出的库存操作：移动 / 互换 / 合并、装备与卸下、整理、从岩匣全部取回。
## 规则都在 core（Inventory.move、equip_from、unequip、ItemContainer.sort、refuse_reason 禁止递归储物）；
## 这里只负责按引用找到容器、检查世界容器的距离，并把每次操作包进 InventoryTx（失败整体退回，不留半步），
## 成功后按新的装备重算护体、体魄上限（Cultivation.sync_gear）。
##
## 容器引用（界面用字符串）：
## - "carry"：随身包；"bag"：储物位里装备着的储物袋的内容；"equip:<种类>"：装备位（apparel / artifact / storage）；
## - "world:<x>,<y>"：该格的世界容器（岩匣），修士身体中心离它占地内最近的一格不超过
##   CONTAINER_REACH 格才能存取。

## 存取世界容器的距离（格）。提案值，试玩再调
const CONTAINER_REACH := 5.0

const ERR_NO_CONTAINER := "找不到这个容器"
const ERR_TOO_FAR := "离岩匣太远"
const ERR_IN_TX := "正在进行别的库存操作"
const ERR_FALLEN := "重伤未归，不能动用行囊"


static func world_ref(cell: Vector2i) -> String:
	return "world:%d,%d" % [cell.x, cell.y]


## 按引用取容器；取不到（没有储物袋、没有这格岩匣、离得太远）返回 null，原因写进 why[0]。
static func resolve(session: WorldSession, a: Actor, ref: String, why: Array = []) -> ItemContainer:
	var inv := a.cultivation.inventory if a != null and a.cultivation != null else null
	if inv == null:
		why.append(ERR_NO_CONTAINER)
		return null
	if ref == "carry":
		return inv.carry
	if ref == "bag":
		var slot: ItemContainer = inv.equip.get("storage")
		var s := slot.at(0) if slot != null and slot.size() > 0 else null
		if s == null or s.contents == null:
			why.append("没有装备储物袋")
			return null
		return s.contents
	if ref.begins_with("equip:"):
		var c: ItemContainer = inv.equip.get(ref.trim_prefix("equip:"))
		if c == null:
			why.append(ERR_NO_CONTAINER)
		return c
	if ref.begins_with("world:"):
		var xy := ref.trim_prefix("world:").split(",")
		if xy.size() != 2 or session == null or session.containers == null:
			why.append(ERR_NO_CONTAINER)
			return null
		var cell := Vector2i(int(xy[0]), int(xy[1]))
		var e := session.containers.at(cell)
		if e == null:
			why.append(ERR_NO_CONTAINER)
			return null
		if not _in_reach(session, a, e):
			why.append(ERR_TOO_FAR)
			return null
		return e.container
	why.append(ERR_NO_CONTAINER)
	return null


## 按占地内最近的一格量距离（审查 0039 F2）：多格容器从哪一侧靠近都一样远。
## 占地取自物品表，再逐格核对确实属于它（改为多格之前放下的旧岩匣只占一格）。
static func _in_reach(session: WorldSession, a: Actor, e: WorldContainers.Entry) -> bool:
	var sz := session.catalog.world_footprint(e.kind)
	for dy in sz.y:
		for dx in sz.x:
			var c := e.cell + Vector2i(dx, dy)
			if session.containers.at(c) == e and session.in_reach(a, c, CONTAINER_REACH):
				return true
	return false


static func _roots(a: Actor, extra: Array) -> Array:
	var out: Array = [a.cultivation.inventory]
	for c in extra:
		if c != null and not out.has(c):
			out.append(c)
	return out


## 所有操作的共同出口：死亡结算未完成、或外层事务已记下角色库存的任何一部分（含装备位、袋内）或涉及的
## 容器（含岩匣）时拒绝；
## 整批提交成功后同步装备加成（穿脱可能来自装备、卸下，也可能来自拖放互换）。
static func _commit(session: WorldSession, a: Actor, touched: Array, fn: Callable) -> String:
	if session != null and session.fallen == a:
		return ERR_FALLEN
	if InventoryTx.covering(a.cultivation.inventory):
		return ERR_IN_TX
	for c: ItemContainer in touched:
		if InventoryTx.covering_container(c):
			return ERR_IN_TX
	var err := InventoryTx.run(_roots(a, touched), fn)
	if err == "":
		a.cultivation.sync_gear()
	return err


## 把 src 第 i 格整叠移到 dst 第 j 格（j < 0 为任意合法位置）。返回错误信息，"" 表示成功。
static func move(session: WorldSession, a: Actor, src_ref: String, i: int, dst_ref: String, j: int = -1) -> String:
	var why: Array = []
	var src := resolve(session, a, src_ref, why)
	var dst := resolve(session, a, dst_ref, why)
	if src == null or dst == null:
		return str(why[0])
	return _commit(session, a, [src, dst], func() -> String: return Inventory.move(src, i, dst, j))


## 装备 src 第 i 格的物品（同种装备位满时与第一格互换）。
static func equip(session: WorldSession, a: Actor, src_ref: String, i: int) -> String:
	var why: Array = []
	var src := resolve(session, a, src_ref, why)
	if src == null:
		return str(why[0])
	var inv := a.cultivation.inventory
	return _commit(session, a, [src], func() -> String: return inv.equip_from(src, i))


## 服用 src 第 i 格的丹药一枚。
static func use(session: WorldSession, a: Actor, src_ref: String, i: int) -> String:
	var why: Array = []
	var src := resolve(session, a, src_ref, why)
	if src == null:
		return str(why[0])
	return _commit(session, a, [src], func() -> String: return a.cultivation.take_pill(src, i))


## 卸下 kind 装备位第 i 格到 dst（默认随身包）的空格。
static func unequip(session: WorldSession, a: Actor, kind: String, i: int, dst_ref: String = "carry") -> String:
	var why: Array = []
	var dst := resolve(session, a, dst_ref, why)
	if dst == null:
		return str(why[0])
	var inv := a.cultivation.inventory
	return _commit(session, a, [dst], func() -> String: return inv.unequip(kind, i, dst))


## 一键整理（合并同种、按物品表排序）。
static func sort(session: WorldSession, a: Actor, ref: String) -> String:
	var why: Array = []
	var c := resolve(session, a, ref, why)
	if c == null:
		return str(why[0])
	return _commit(session, a, [c], func() -> String:
		c.sort()
		return "")


## 从 src（通常是岩匣）把每一叠尽量移进随身包；放不下的留在原处。返回 [移动的叠数, 错误信息]。
static func take_all(session: WorldSession, a: Actor, src_ref: String) -> Array:
	var why: Array = []
	var src := resolve(session, a, src_ref, why)
	if src == null:
		return [0, str(why[0])]
	var carry := a.cultivation.inventory.carry
	var moved := [0]
	var err := _commit(session, a, [src], func() -> String:
		for i in src.size():
			if src.at(i) != null and Inventory.move(src, i, carry, -1) == "":
				moved[0] += 1
		return "")
	return [int(moved[0]), err]
