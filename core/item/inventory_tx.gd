class_name InventoryTx
extends RefCounted
## 储物的整批改动：开始时记下涉及的空间（连同其中容器的内容）与每叠的状态，失败时整体退回。
##
## 规格书第 3 章：“转移与制作先模拟扣料后空间，整批成功才提交。”用法：
##   var err := InventoryTx.run([inv.carry], func() -> String: ...)   # 返回 "" 表示成功
## 回调里任何一步返回错误，所有空间回到开始时的样子（对象身份不变，界面持有的引用仍有效）。
##
## 退回的范围（审查 0010 F6）：开始时涉及的每个空间的格位排列，以及其中每一叠的 id、数量、
## 实例数据 extra（深拷贝，原位恢复：同一个字典对象）与自带空间 contents 的引用；自带空间按同样规则递归。
## 回调里新建的叠被退回时直接丢弃。不在 roots 里的空间（如世界容器）要一并传进来才会被退回。

var _slots: Array = []    # [ItemContainer, Array（slots 的浅拷贝）]
var _stacks: Array = []   # [ItemStack, id, count, extra 的深拷贝, contents]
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
			_stacks.append([st, st.id, st.count, st.extra.duplicate(true), st.contents])
			if st.contents != null:
				_snapshot(st.contents)


func rollback() -> void:
	for e: Array in _slots:
		(e[0] as ItemContainer).slots = (e[1] as Array).duplicate()
	for e: Array in _stacks:
		var st: ItemStack = e[0]
		st.id = e[1]
		st.count = int(e[2])
		st.extra.clear()
		st.extra.merge((e[3] as Dictionary).duplicate(true))
		st.contents = e[4]


## 在 roots 上执行 fn（返回错误信息，"" 表示成功）；失败时整体退回。返回 fn 的结果。
static func run(roots: Array, fn: Callable) -> String:
	var tx := InventoryTx.new(roots)
	var err := str(fn.call())
	if err != "":
		tx.rollback()
	return err
