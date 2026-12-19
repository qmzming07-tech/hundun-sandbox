class_name Builder
extends RefCounted
## 建造（B2b，规格书第 2 章 G 建造，验收 T10）：逐格、线、矩形、圆、替换、整体移动、蓝图复用，
## 库存与地形一起原子提交（ADR 0015）。
##
## 两步：plan_*() 按当前世界算出 BuildPlan（不改任何东西，界面预览用）；commit() 按同一意图重新计算后提交。
## 提交在一个 InventoryTx 里先扣材料、再收回替换下来的产物、再逐格写地形，并记下每格写之前的值；
## 任何一步失败（材料不够、产物放不下、某格写入失败），已写的格子按相反顺序恢复原值、库存整体退回，
## 行为记录只在成功后写。被同一角色的外层库存事务包裹时拒绝（审查 0016 F2）。
##
## 计费：同一格（跨接缝两种写法）只算一次；格子里已有同种块不扣（“去重后的实际落块数”）；
## 替换只换掉没有产物的普通岩土（化尘消散）；有产物的方块跳过并提示先化尘采集，采集一律走 B1 的灵机与额度结算
## （审查 0018 F2）。refund 字段保留给以后统一采集结算的替换，目前恒为空。
## 蓝图只存结构（Blueprint），复用时每格照常扣材料；世界容器所在的格子不能被写、不能被移动，所以蓝图与移动
## 都不可能复制容器或其内容。

const OK := ""
const NOTHING := "nothing"            # 没有任何格子要写
const SAME := "same"                  # 已有同种块（不写、不扣）
const CONTAINER := "container"        # 世界容器所在的格
const UNBUILDABLE := "unbuildable"    # 蓝图里的方块没有对应的可放置物品
const SPACE := "space"                # 替换收回的产物放不下
const WRITE_FAILED := "write_failed"
const TOO_BIG := "too_big"
const GATHER := "gather"
const FACILITY := "facility"          # 设施所在的格（B2c1）              # 替换遇到有产物的方块：先化尘采集

var session: WorldSession
## 测试用：写到第几格时模拟写入失败（-1 = 不模拟）
var fail_after_writes := -1


func _init(p_session: WorldSession) -> void:
	session = p_session


func _key(c: Vector2i) -> Vector2i:
	return Vector2i(session.grid.shape.wrap_x(c.x), c.y)


## 格子被谁占用：世界容器 → CONTAINER，设施 → FACILITY，都没有 → ""。占用的格不能写、不能被移动、不进蓝图。
func _occupant(k: Vector2i) -> String:
	if session.containers != null and session.containers.at(k) != null:
		return CONTAINER
	if session.facilities != null and session.facilities.at(k) != null:
		return FACILITY
	return ""


func _rank_ok(a: Actor, tile: int) -> bool:
	var r := RankCheck.resolve(a.rank, session.registry.rank_of(tile))
	return r.outcome != RankCheck.Outcome.INVALID and r.outcome != RankCheck.Outcome.NULLIFIED


func _hits_body(c: Vector2i) -> bool:
	var cell_rect := Rect2(Vector2(c), Vector2.ONE)
	for other in session.actors:
		var b := other.body
		var body_rect := Rect2(Vector2(float(c.x) + session.grid.shape.delta_x(float(c.x), b.position.x), b.position.y), b.size)
		if cell_rect.intersects(body_rect):
			return true
	return false


# ---- 计划 ----

## 逐格 / 线 / 矩形 / 圆：cells 全部放 item_id。replace 为真时把不同的方块换掉（替换工具）。
func plan_place(a: Actor, cells: Array[Vector2i], item_id: String, replace: bool = false) -> BuildPlan:
	var p := BuildPlan.new()
	p.kind = "replace" if replace else "place"
	p.item_id = item_id
	p.cells_in = cells.duplicate()
	return _compute(a, p)


## 整体移动：cells 中的非空格整体平移 offset。
func plan_move(a: Actor, cells: Array[Vector2i], offset: Vector2i) -> BuildPlan:
	var p := BuildPlan.new()
	p.kind = "move"
	p.cells_in = cells.duplicate()
	p.offset = offset
	return _compute(a, p)


## 蓝图复用：bp 放到 origin（左上角），mirror 为左右镜像。只往空格放，已有同种块不扣。
func plan_paste(a: Actor, bp: Blueprint, origin: Vector2i, mirror: bool = false) -> BuildPlan:
	var p := BuildPlan.new()
	p.kind = "paste"
	p.blueprint = bp
	p.origin = origin
	p.mirror = mirror
	return _compute(a, p)


func _compute(a: Actor, p: BuildPlan) -> BuildPlan:
	match p.kind:
		"place", "replace":
			if p.cells_in.size() > BuildShape.MAX_CELLS:
				p.error = TOO_BIG
				return p
			var want := {}
			for c in p.cells_in:
				want[c] = p.item_id
			_plan_items(a, p, want, p.kind == "replace")
		"paste":
			var want := {}
			if p.blueprint == null:
				p.error = NOTHING
				return p
			var tiles := p.blueprint.placed_at(p.origin, p.mirror)
			for c: Vector2i in tiles:
				var t := session.registry.index_of(str(tiles[c]))
				if t <= TileRegistry.AIR or not session.tile_items.has(t):
					p.error = UNBUILDABLE
					return p
				want[c] = session.tile_items[t]
			_plan_items(a, p, want, false)
		"move":
			_plan_move(a, p)
		_:
			p.error = NOTHING
	return p


## want：可视坐标 -> 物品 id。按可视坐标的输入顺序处理，跨接缝的重复格只取第一次。
func _plan_items(a: Actor, p: BuildPlan, want: Dictionary, replace: bool) -> void:
	var grid := session.grid
	for c: Vector2i in want:
		var k := _key(c)
		if p.cell_reasons.has(k):
			continue
		var item := str(want[c])
		if not grid.shape.in_bounds_y(c.y):
			p.skip(k, WorldSession.PLACE_OUT_OF_WORLD)
			continue
		if not session.place_tiles.has(item):
			p.skip(k, WorldSession.PLACE_NOT_PLACEABLE)
			continue
		var tile: int = session.place_tiles[item]
		var cur := grid.get_fg(k.x, k.y)
		if cur == tile:
			p.skip(k, SAME)
			continue
		if not _rank_ok(a, tile):
			p.skip(k, WorldSession.PLACE_RANK)
			continue
		var occ := _occupant(k)
		if occ != "":
			p.skip(k, occ)
			continue
		if cur != TileRegistry.AIR:
			if not replace:
				p.skip(k, WorldSession.PLACE_OCCUPIED)
				continue
			if not _rank_ok(a, cur):
				p.skip(k, WorldSession.PLACE_RANK)
				continue
			# 有产物的方块（灵石脉、砂、岩砖……）要先化尘采集：替换不收产物，也不替采集付灵机和额度（审查 0018 F2）
			if session.drops.has(cur):
				p.skip(k, GATHER)
				continue
		if _hits_body(c):
			p.skip(k, WorldSession.PLACE_BODY)
			continue
		p.accept(k, tile)
		p.cost[item] = int(p.cost.get(item, 0)) + 1
	_check_materials(a, p)


func _check_materials(a: Actor, p: BuildPlan) -> void:
	if p.writes.is_empty():
		p.error = NOTHING
		return
	var inv := a.cultivation.inventory if a.cultivation != null else null
	for id: String in p.cost:
		var have := inv.consumable_count(id) if inv != null else 0
		if have < int(p.cost[id]):
			p.short[id] = int(p.cost[id]) - have
	if not p.short.is_empty():
		p.error = WorldSession.PLACE_NO_ITEM


## 整体移动：先验证全部源与目标，任何一格不行整批不动（规格书“移动先验证全部源与目标，重叠部分只处理一次”）。
func _plan_move(a: Actor, p: BuildPlan) -> void:
	var grid := session.grid
	if p.cells_in.size() > BuildShape.MAX_CELLS:
		p.error = TOO_BIG
		return
	var src := {}   # 规整后的源格 -> [可视坐标, 方块]
	for c in p.cells_in:
		if not grid.shape.in_bounds_y(c.y):
			continue
		var k := _key(c)
		if src.has(k):
			continue
		# 世界容器独立于前景存在：先查容器再跳过空格，选区含容器（哪怕前景为空）整批拒绝（审查 0018 F6）
		var occ := _occupant(k)
		if occ != "":
			p.error = occ
			p.cell_reasons[k] = occ
			return
		var t := grid.get_fg(k.x, k.y)
		if t == TileRegistry.AIR:
			continue
		if not _rank_ok(a, t):
			p.error = WorldSession.PLACE_RANK
			p.cell_reasons[k] = WorldSession.PLACE_RANK
			return
		src[k] = [c, t]
	if src.is_empty() or p.offset == Vector2i.ZERO:
		p.error = NOTHING
		return
	var dst := {}
	for k: Vector2i in src:
		var c: Vector2i = src[k][0] + p.offset
		var dk := _key(c)
		var why := ""
		if not grid.shape.in_bounds_y(c.y):
			why = WorldSession.PLACE_OUT_OF_WORLD
		elif _occupant(dk) != "":
			why = _occupant(dk)
		elif not src.has(dk) and grid.get_fg(dk.x, dk.y) != TileRegistry.AIR:
			why = WorldSession.PLACE_OCCUPIED
		elif _hits_body(c):
			why = WorldSession.PLACE_BODY
		if why != "":
			p.error = why
			p.cell_reasons[dk] = why
			return
		dst[dk] = src[k][1]
	for k: Vector2i in src:
		p.accept(k, TileRegistry.AIR)
	for dk: Vector2i in dst:
		p.accept(dk, int(dst[dk]))


# ---- 采集蓝图 ----

## 把 cells 里能放置的方块（有对应物品）存成蓝图；世界容器、没有物品形态的方块不进蓝图。
func capture(cells: Array[Vector2i], bp_name: String) -> Blueprint:
	var tiles := {}
	var seen := {}
	for c in cells:
		if not session.grid.shape.in_bounds_y(c.y):
			continue
		var k := _key(c)
		if seen.has(k):
			continue
		seen[k] = true
		if _occupant(k) != "":
			continue
		var t := session.grid.get_fg(k.x, k.y)
		if t != TileRegistry.AIR and session.tile_items.has(t):
			tiles[c] = session.registry.id_of(t)
	return Blueprint.capture(bp_name, tiles)


# ---- 提交 ----

## 按 plan 的意图重新计算并原子提交。返回原因码，"" 表示全部写入。plan 的结果字段更新为这次计算的结果。
func commit(a: Actor, plan: BuildPlan) -> String:
	var p := _compute(a, plan.intent())
	plan.error = p.error
	plan.writes = p.writes
	plan.cost = p.cost
	plan.refund = p.refund
	plan.short = p.short
	plan.cell_reasons = p.cell_reasons
	plan.skipped = p.skipped
	if p.error != OK:
		return p.error
	var inv := a.cultivation.inventory
	if InventoryTx.covering(inv):
		return WorldSession.PLACE_IN_TX
	var grid := session.grid
	var keys: Array = p.writes.keys()
	keys.sort_custom(func(x: Vector2i, y: Vector2i) -> bool: return x.y < y.y if x.y != y.y else x.x < y.x)
	var written: Array = []   # [格子, 写之前的值]
	var err := InventoryTx.run([inv], func() -> String:
		for id: String in p.cost:
			if not inv.remove(id, int(p.cost[id])):
				return WorldSession.PLACE_NO_ITEM
		for id: String in p.refund:
			if inv.add(id, int(p.refund[id])) > 0:
				return SPACE
		for k: Vector2i in keys:
			if fail_after_writes >= 0 and written.size() >= fail_after_writes:
				return WRITE_FAILED
			var old := grid.get_cell(k.x, k.y)
			var tile: int = p.writes[k]
			var v := Cell.pack(TileRegistry.AIR, Cell.wall(old), Cell.flags(old) & ~Cell.FLAG_PLACED) if tile == TileRegistry.AIR \
				else Cell.pack(tile, Cell.wall(old), Cell.flags(old) | Cell.FLAG_PLACED)
			if v != old and not grid.set_cell(k.x, k.y, v):
				return WRITE_FAILED
			written.append([k, old])
		return OK)
	if err != OK:
		for i in range(written.size() - 1, -1, -1):
			var w: Array = written[i]
			var k: Vector2i = w[0]
			if grid.get_cell(k.x, k.y) != int(w[1]):
				grid.set_cell(k.x, k.y, int(w[1]))
		return err
	a.behavior.record("build." + p.kind, p.writes.size())
	return OK
