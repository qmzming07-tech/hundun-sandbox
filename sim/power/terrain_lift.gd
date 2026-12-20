class_name TerrainLift
extends RefCounted
## 力场托举：把一片地形的前景方块整体从网格里取出，随力场移动，再整体放下。
##
## 取出时每格先过 PowerRule（action = "lift"），位格不足的格子留在原地（发出 cell_resisted）。
## 只搬前景方块，背景墙留在原处，所以搬走后能看到原来的轮廓。
## 放下时只填进空气格；目标格已有方块、或与 avoid 矩形（主角碰撞盒）重叠的格子被碾成尘（发出 cell_crushed），
## 所以放下永远成功，不会把主角卡进方块里。
## 托举中的方块不在网格里：存档前调用 cancel() 放回原处，避免丢失。

signal cell_resisted(x: int, y: int, tile: int)
## 超凡方块因灵机不足没有托起
signal cell_starved(x: int, y: int, tile: int)
signal cell_crushed(x: int, y: int, tile: int)

## 托举中的一片地形。cells 按 size 行优先排列，值为前景方块序号，0 表示空。
class Piece extends RefCounted:
	## 被取出时左上角所在的格（可视坐标，不取模）
	var origin := Vector2i.ZERO
	var size := Vector2i.ZERO
	var cells := PackedInt32Array()
	var count := 0
	var cost := 0

	func tile_at(lx: int, ly: int) -> int:
		if lx < 0 or ly < 0 or lx >= size.x or ly >= size.y:
			return 0
		return cells[ly * size.x + lx]

	## 每个非空格相对左上角的偏移
	func filled() -> Array[Vector2i]:
		var out: Array[Vector2i] = []
		for ly in size.y:
			for lx in size.x:
				if cells[ly * size.x + lx] != 0:
					out.append(Vector2i(lx, ly))
		return out


var grid: WorldGrid
var actor_rank: RankValue
var piece: Piece = null
## 灵机池；为 null 时只累计消耗、不限制（测试用）
var cultivation: Cultivation = null
## 累计消耗的灵机（按格）
var spent := 0
## 累计因放下时重叠而碾碎的格数
var crushed := 0
## 格子被世界容器或设施占用（B2c1）：func(cell: Vector2i) -> bool。放下时这些格算挡住、碾碎，不压到设施或箱子上。
var occupied: Callable = Callable()


func _init(p_grid: WorldGrid, p_actor_rank: RankValue) -> void:
	grid = p_grid
	actor_rank = p_actor_rank


func holding() -> bool:
	return piece != null


## 以 center 为圆心按档位的托举半径取出地形。已经在托举、或范围内没有可搬的方块时返回 null。
func grab(center: Vector2i, tier: PowerTier) -> Piece:
	if piece != null:
		return null
	var pat := BlastPattern.disc(tier.lift_radius)
	var r := ceili(tier.lift_radius)
	var action := cultivation.next_action() if cultivation != null else 0
	var p := Piece.new()
	p.origin = center - Vector2i(r, r)
	p.size = Vector2i(2 * r + 1, 2 * r + 1)
	p.cells.resize(p.size.x * p.size.y)
	for off: Vector2i in pat.offsets:
		var c := center + off
		if not grid.shape.in_bounds_y(c.y):
			continue
		var v := grid.get_cell(c.x, c.y)
		var fg := Cell.fg(v)
		if fg == TileRegistry.AIR:
			continue
		var res := PowerRule.resolve(actor_rank, grid.registry.rank_of(fg), tier, "lift")
		if not res.takes_effect():
			if cultivation != null and res.blocked_cost > 0:
				cultivation.action_report(action, ActionLedger.Kind.BLOCKED, res.blocked_cost)
			cell_resisted.emit(c.x, c.y, fg)
			continue
		if cultivation != null and not cultivation.pay(res.cost):
			cultivation.action_report(action, ActionLedger.Kind.STARVED)
			cell_starved.emit(c.x, c.y, fg)
			continue
		if cultivation != null:
			cultivation.action_report(action, ActionLedger.Kind.EFFECTIVE)
		var l := off + Vector2i(r, r)
		p.cells[l.y * p.size.x + l.x] = fg
		p.count += 1
		p.cost += res.cost
		grid.set_cell(c.x, c.y, Cell.pack(TileRegistry.AIR, Cell.wall(v), Cell.flags(v) & ~Cell.FLAG_PLACED))
	# 托举范围内的目标都登记完了：完全挡下才扣一次 blocked_cost（审查 0004 F4）
	if cultivation != null:
		cultivation.action_seal(action)
	if p.count == 0:
		return null
	spent += p.cost
	piece = p
	return p


## 把托举中的地形放到 top_left（可视坐标）。返回 {"placed": 放下的格数, "crushed": 碾碎的格数}。
func drop(top_left: Vector2i, avoid := Rect2()) -> Dictionary:
	var out := {"placed": 0, "crushed": 0}
	if piece == null:
		return out
	var p := piece
	piece = null
	for l: Vector2i in p.filled():
		var c := top_left + l
		var tile := p.tile_at(l.x, l.y)
		var blocked := not grid.shape.in_bounds_y(c.y) or grid.get_fg(c.x, c.y) != TileRegistry.AIR \
			or (occupied.is_valid() and bool(occupied.call(c)))
		if not blocked and avoid.has_area() and _overlaps(c, avoid):
			blocked = true
		if blocked or not grid.place_cell(c.x, c.y, tile):
			out["crushed"] += 1
			crushed += 1
			cell_crushed.emit(c.x, c.y, tile)
		else:
			out["placed"] += 1
	return out


## 放回原处（存档前、换世界前）。
func cancel() -> Dictionary:
	if piece == null:
		return {"placed": 0, "crushed": 0}
	return drop(piece.origin)


## 不放回，直接丢弃（换世界时，旧网格已不再使用）。
func discard() -> void:
	piece = null


## avoid 用可视坐标（不取模）给出；按最短路比较，接缝两侧都算。
func _overlaps(c: Vector2i, avoid: Rect2) -> bool:
	var dx := grid.shape.delta_x(avoid.position.x, float(c.x))
	var cell := Rect2(Vector2(avoid.position.x + dx, float(c.y)), Vector2.ONE)
	return cell.intersects(avoid)
