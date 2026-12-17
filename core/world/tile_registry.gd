class_name TileRegistry
extends RefCounted
## 方块登记表：把 world-data 中方块的字符串 id 映射为运行期紧凑序号。
##
## 序号只在本次运行内有效（随 tiles.json 的条目顺序变化），因此存档里存的是 id 调色板，
## 读档时按 id 重新映射（见 sim/save/world_save.gd）。序号 0 固定为空气（AIR），不对应任何数据条目。
## 序号最多 4095 个，受 sim/world/cell.gd 的位宽限制。

const AIR := 0
const AIR_ID := ""
const MAX_TILES := 4096

var _ids: PackedStringArray = [AIR_ID]
var _index: Dictionary = {}           # id -> 序号
var _solid: PackedByteArray = [0]
var _ranks: Array[RankValue] = [RankValue.new()]
## 构建过程中遇到的问题；为空表示成功。
var errors: PackedStringArray = []


## 从已加载的 WorldData 构建。调用方应检查返回值的 errors 是否为空。
static func from_world_data(data: WorldData) -> TileRegistry:
	var reg := TileRegistry.new()
	for t: Dictionary in data.table("tiles"):
		reg._add(str(t.get("id", "")), bool(t.get("solid", true)), data.rank_of(str(t.get("id", ""))))
	return reg


func _add(id: String, solid: bool, rank: RankValue) -> void:
	if id == AIR_ID:
		errors.append("方块条目缺少 id")
		return
	if _index.has(id):
		errors.append("方块 id 重复：%s" % id)
		return
	if _ids.size() >= MAX_TILES:
		errors.append("方块数超过上限 %d" % (MAX_TILES - 1))
		return
	if not rank.is_valid():
		errors.append("%s 位格非法：%s" % [id, rank.validate()])
	_index[id] = _ids.size()
	_ids.append(id)
	_solid.append(1 if solid else 0)
	_ranks.append(rank)


## 方块总数（含空气）。
func size() -> int:
	return _ids.size()


## 找不到时返回 -1。空字符串返回 AIR。
func index_of(id: String) -> int:
	if id == AIR_ID:
		return AIR
	return int(_index.get(id, -1))


func has_id(id: String) -> bool:
	return id == AIR_ID or _index.has(id)


## 越界序号返回空字符串（视为空气）。
func id_of(index: int) -> String:
	if index < 0 or index >= _ids.size():
		return AIR_ID
	return _ids[index]


## 空气与越界序号都不是实心。
func is_solid(index: int) -> bool:
	if index <= AIR or index >= _solid.size():
		return false
	return _solid[index] == 1


## 空气返回凡俗位格；越界序号返回非法位格。
func rank_of(index: int) -> RankValue:
	if index < 0 or index >= _ranks.size():
		return RankValue.new(-1, 0)
	return _ranks[index]


## 按序号排列的 id 表（序号 0 为空字符串），存档时作为调色板写入。
func palette() -> PackedStringArray:
	return _ids.duplicate()
