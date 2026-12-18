class_name InventoryTx
extends RefCounted
## 储物的整批改动：开始时记下涉及的空间（连同其中容器的内容）与每叠的数量，失败时整体退回。
##
## 规格书第 3 章：“转移与制作先模拟扣料后空间，整批成功才提交。”用法：
##   var err := InventoryTx.run([inv.carry], func() -> String: ...)   # 返回 "" 表示成功
## 回调里任何一步返回错误，所有空间回到开始时的样子（对象身份不变，界面持有的引用仍有效）。

var _slots: Array = []    # [ItemContainer, Array（slots 的浅拷贝）]
var _counts: Array = []   # [ItemStack, int]
var _seen: Dictionary = {}


func _init(roots: Array) -> void:
	for c: Variant in roots:
		if c != null:
			_snapshot(c)


func _snapshot(c: ItemContainer) -> void:
	if _seen.has(c.get_instance_id()):
		return
	_seen[c.get_instance_id()] = true
	_slots.append([c, c.slots.duplicate()])
	for s: Variant in c.slots:
		if s != null:
			var st: ItemStack = s
			_counts.append([st, st.count])
			if st.contents != null:
				_snapshot(st.contents)


func rollback() -> void:
	for e: Array in _slots:
		(e[0] as ItemContainer).slots = (e[1] as Array).duplicate()
	for e: Array in _counts:
		(e[0] as ItemStack).count = int(e[1])


## 在 roots 上执行 fn（返回错误信息，"" 表示成功）；失败时整体退回。返回 fn 的结果。
static func run(roots: Array, fn: Callable) -> String:
	var tx := InventoryTx.new(roots)
	var err := str(fn.call())
	if err != "":
		tx.rollback()
	return err
