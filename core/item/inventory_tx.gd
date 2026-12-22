class_name InventoryTx
extends RefCounted
## 储物的整批改动：开始时记下涉及的空间（连同其中容器的内容）与每叠的状态，失败时整体退回。
##
## 规格书第 3 章：“转移与制作先模拟扣料后空间，整批成功才提交。”用法：
##   var err := InventoryTx.run([inv], func() -> String: ...)   # 返回 "" 表示成功
## 回调里任何一步返回错误，所有空间回到开始时的样子（对象身份不变，界面持有的引用仍有效）。
##
## roots 里可以放 ItemContainer，也可以放整个 Inventory（推荐）：传 Inventory 时连同它的随身包、各装备位
## 与待领取 pending 一起快照（审查 0011 F4）。只传了容器（如 inv.roots()）而回调里改了该角色的 pending
## （claim_pending / stash）时，Inventory 改动前会通知正在进行的事务补记 pending，回滚同样退回，
## 不会出现“格子退回、待领已清”的丢物。
##
## 退回的范围（审查 0010 F6、0011 F5）：开始时涉及的每个空间的格位排列，以及其中每一叠的 id、数量、
## 实例数据 extra（同时记原字典引用与深拷贝：先把引用换回原字典，再原位恢复内容，所以回调里替换引用、
## 跨叠共用引用都能退回）与自带空间 contents 的引用；自带空间按同样规则递归。
## 回调里新建的叠被退回时直接丢弃。不在 roots 里的空间（如世界容器）要一并传进来才会被退回。

## 正在进行（未结束）的事务，嵌套时按开始顺序
static var _active: Array = []
## 等全部事务结束后再做的事（after_all），按登记顺序。不属于任何快照，提交与回滚都会执行
static var _after: Array[Callable] = []

var _slots: Array = []    # [ItemContainer, Array（slots 的浅拷贝）]
var _stacks: Array = []   # [ItemStack, id, count, extra 原引用, extra 的深拷贝, contents]
var _pending: Array = []  # [Inventory, pending 原引用, pending 的拷贝]
var _seen: Dictionary = {}


func _init(roots: Array) -> void:
	for r: Variant in roots:
		if r is Inventory:
			_snapshot_pending(r)
			for c: Variant in (r as Inventory).roots():
				_snapshot(c)
		elif r != null:
			_snapshot(r)


func _snapshot(c: ItemContainer) -> void:
	if _seen.has(c.get_instance_id()):
		return
	_seen[c.get_instance_id()] = true
	_slots.append([c, c.slots.duplicate()])
	for s: Variant in c.slots:
		if s != null:
			var st: ItemStack = s
			_stacks.append([st, st.id, st.count, st.extra, st.extra.duplicate(true), st.contents])
			if st.contents != null:
				_snapshot(st.contents)


func _snapshot_pending(inv: Inventory) -> void:
	var key := "p%d" % inv.get_instance_id()
	if _seen.has(key):
		return
	_seen[key] = true
	_pending.append([inv, inv.pending, inv.pending.duplicate()])


## 事务是否覆盖了 inv 的随身包（只传容器时用来判断要不要补记 pending）。
func _covers(inv: Inventory) -> bool:
	return inv.carry != null and _seen.has(inv.carry.get_instance_id())


## 是否有进行中的事务记下了 inv 的任何一部分：随身包、任一装备位、其中任一叠的自带空间（储物袋内）或 pending。
## 两类操作在这种情况下必须拒绝：
## - 会同时改库存以外的状态（地形、世界容器、灵机、行为记录）的，外层退回库存时那边的改动留下，造成复制（审查 0016 F2）；
## - 会在库存各部分之间搬物品的（穿脱、取料），外层可能只记下其中一头，退回一头就复制或丢失（审查 0041 F1）。
static func covering(inv: Inventory) -> bool:
	if inv == null or _active.is_empty():
		return false
	for tx: Variant in _active:
		if (tx as InventoryTx)._seen.has("p%d" % inv.get_instance_id()):
			return true
	for c: Variant in inv.roots():
		if _covering_deep(c):
			return true
	return false


## 容器 c 或其中任一叠的自带空间被进行中的事务记下。
static func _covering_deep(c: ItemContainer) -> bool:
	if covering_container(c):
		return true
	if c != null:
		for s: Variant in c.slots:
			if s != null and _covering_deep((s as ItemStack).contents):
				return true
	return false


## 是否有进行中的事务记下了容器 c（直接作为根，或是某个被记下的叠里的内容）。世界容器（岩匣）被拆除时
## 登记会注销，外层事务退回时内容只会恢复到脱离世界的对象上，所以拆除前必须检查（审查 0021 F1）。
static func covering_container(c: ItemContainer) -> bool:
	if c == null:
		return false
	for tx: Variant in _active:
		if (tx as InventoryTx)._seen.has(c.get_instance_id()):
			return true
	return false


## Inventory 改 pending 之前调用：凡是覆盖了它的容器、还没记 pending 的进行中事务，现在补记。
static func note_pending_change(inv: Inventory) -> void:
	for tx: Variant in _active:
		if (tx as InventoryTx)._covers(inv):
			(tx as InventoryTx)._snapshot_pending(inv)


func rollback() -> void:
	for e: Array in _slots:
		(e[0] as ItemContainer).slots = (e[1] as Array).duplicate()
	# 先把所有引用换回原对象，再原位恢复内容（跨叠共用引用时不会互相覆盖）
	for e: Array in _stacks:
		var st: ItemStack = e[0]
		st.id = e[1]
		st.count = int(e[2])
		st.extra = e[3]
		st.contents = e[5]
	for e: Array in _stacks:
		var ref: Dictionary = e[3]
		ref.clear()
		ref.merge((e[4] as Dictionary).duplicate(true))
	for e: Array in _pending:
		var inv: Inventory = e[0]
		var ref: Dictionary = e[1]
		ref.clear()
		ref.merge(e[2])
		inv.pending = ref


## 等进行中的事务全部结束（提交或回滚都算）后执行 fn 一次；现在没有事务就立即执行。
## 给“来源已经没了、又没有别处可放”的产物用：直接入包会被外层回滚抹掉（审查 0044 F1）。
static func after_all(fn: Callable) -> void:
	_after.append(fn)
	_run_after()


static func _run_after() -> void:
	while _active.is_empty() and not _after.is_empty():
		(_after.pop_front() as Callable).call()


## 在 roots 上执行 fn（返回错误信息，"" 表示成功）；失败时整体退回。返回 fn 的结果。
static func run(roots: Array, fn: Callable) -> String:
	var tx := InventoryTx.new(roots)
	_active.append(tx)
	var err := str(fn.call())
	_active.erase(tx)
	if err != "":
		tx.rollback()
	_run_after()
	return err
