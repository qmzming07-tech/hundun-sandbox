class_name BuildPlan
extends RefCounted
## 一次建造的计划（B2b）：意图 + 按当前世界算出的结果。界面拿它画预览、显示花费；
## 提交时 Builder 按同一意图重新计算一遍再写（预览之后世界可能变了），所以计划本身不能被“过期使用”。
##
## 结果是“最终状态”表：writes 为 规整后的格子 -> 写入后的前景方块序号（AIR 表示清空），同一格只出现一次，
## 跨接缝的两种写法是同一格，只计一次费。cost 只按实际要落块的格数计（已有同种块不扣），refund 为替换掉的
## 方块的产物（回到随身包）。

## 意图
var kind := ""                  # place / replace / move / paste
var item_id := ""
var cells_in: Array[Vector2i] = []
var offset := Vector2i.ZERO     # move
var blueprint: Blueprint = null # paste
var origin := Vector2i.ZERO     # paste
var mirror := false             # paste

## 结果
var error := ""                 # 整批不能提交的原因（""：可以提交）
var writes: Dictionary = {}     # Vector2i（x 已规整）-> 方块序号
var cost: Dictionary = {}       # 物品 id -> 数量
var refund: Dictionary = {}     # 物品 id -> 数量
var short: Dictionary = {}      # 物品 id -> 还差多少（error 为 no_item 时）
var cell_reasons: Dictionary = {} # Vector2i（规整）-> 原因码（"" 表示会写）
var skipped: Dictionary = {}    # 原因码 -> 格数（不写、不收费的格子）


func skip(cell: Vector2i, reason: String) -> void:
	cell_reasons[cell] = reason
	skipped[reason] = int(skipped.get(reason, 0)) + 1


func accept(cell: Vector2i, tile: int) -> void:
	cell_reasons[cell] = ""
	writes[cell] = tile


## 复制意图（不含结果），提交时重算用。
func intent() -> BuildPlan:
	var p := BuildPlan.new()
	p.kind = kind
	p.item_id = item_id
	p.cells_in = cells_in.duplicate()
	p.offset = offset
	p.blueprint = blueprint
	p.origin = origin
	p.mirror = mirror
	return p
