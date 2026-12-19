class_name ItemContainer
extends RefCounted
## 一块固定格数的储物空间：随身包、储物袋内、装备位、世界里的岩匣都是它（ADR 0012）。
##
## 规则：
## - 每格一叠（ItemStack）或空。同 id 的普通物品先补满已有的叠，再占空格。
## - 容器类物品（储物袋、岩匣）只能放进 holds_containers 为 true 的空间；物品自带的空间一律为 false，
##   所以不会出现袋中袋、自包含或递归储物（T09）。
## - accept_slot 非空时只收能装进该装备位的物品（装备位用）。
## - 所有会失败的改动都先检查后修改：失败时什么都不变。多步改动用 InventoryTx 整批提交。

var catalog: ItemCatalog
var slots: Array = []   # ItemStack 或 null
var holds_containers := false
var accept_slot := ""

## 存档里格数的上限（防止坏档让读档分配巨大数组）
const MAX_SAVED_SLOTS := 4096


func _init(p_catalog: ItemCatalog = null, n: int = 0, p_holds_containers: bool = false, p_accept_slot: String = "") -> void:
	catalog = p_catalog
	slots.resize(maxi(0, n))
	holds_containers = p_holds_containers
	accept_slot = p_accept_slot


## spec：{"slots": n, "holds_containers": bool}（数据里的 container / carry 字段）
static func from_spec(p_catalog: ItemCatalog, spec: Dictionary, p_accept_slot: String = "") -> ItemContainer:
	return ItemContainer.new(p_catalog, int(spec.get("slots", 0)), bool(spec.get("holds_containers", false)), p_accept_slot)


func size() -> int:
	return slots.size()


func at(i: int) -> ItemStack:
	return slots[i] if i >= 0 and i < slots.size() else null


func is_empty() -> bool:
	for s: Variant in slots:
		if s != null:
			return false
	return true


func free_slots() -> int:
	var n := 0
	for s: Variant in slots:
		if s == null:
			n += 1
	return n


func first_free() -> int:
	return slots.find(null)


func count(id: String) -> int:
	var n := 0
	for s: Variant in slots:
		if s != null and (s as ItemStack).id == id:
			n += (s as ItemStack).count
	return n


## 能当材料消耗的数量：与 remove 同一口径，只数普通叠（不带实例数据、不装东西；审查 0016 F3）。
func consumable_count(id: String) -> int:
	var n := 0
	for s: Variant in slots:
		if s != null and (s as ItemStack).id == id and (s as ItemStack).plain():
			n += (s as ItemStack).count
	return n


## 这一格能不能放 stack（不看格子是否已占）。返回原因，空字符串表示可以。
func refuse_reason(stack: ItemStack) -> String:
	if stack == null:
		return ""
	if not catalog.has(stack.id):
		return "未知物品 %s" % stack.id
	if catalog.is_container(stack.id) and not holds_containers:
		return "这里不能放容器类物品"
	if stack.contents == self:
		return "容器不能装进自己"
	if accept_slot != "" and catalog.equip_slot(stack.id) != accept_slot:
		return "这个位置只能放%s类物品" % accept_slot
	return ""


func accepts(stack: ItemStack) -> bool:
	return refuse_reason(stack) == ""


## 还能放进多少个 id（按普通物品补叠 + 空格计）。
func space_for(id: String) -> int:
	if not catalog.has(id) or not accepts(ItemStack.new(id, 1)):
		return 0
	if catalog.is_container(id):
		return free_slots()
	var max_n := catalog.stack_max(id)
	var room := 0
	for s: Variant in slots:
		if s == null:
			room += max_n
		elif (s as ItemStack).id == id and (s as ItemStack).plain():
			room += max_n - (s as ItemStack).count
	return room


## 放进 n 个 id 的新物品（补叠再占空格）。返回放不下的个数（调用方负责处理，不能悄悄丢掉）。
func add(id: String, n: int) -> int:
	if n <= 0:
		return 0
	if not catalog.has(id) or not accepts(ItemStack.new(id, 1)):
		return n
	if catalog.is_container(id):
		# 容器类物品各带自己的空间，逐个占空格
		var left := n
		while left > 0:
			var i := first_free()
			if i < 0:
				break
			slots[i] = ItemStack.make(catalog, id, 1)
			left -= 1
		return left
	var max_n := catalog.stack_max(id)
	var left := n
	for s: Variant in slots:
		if left <= 0:
			break
		if s != null and (s as ItemStack).id == id and (s as ItemStack).plain() and (s as ItemStack).count < max_n:
			var put := mini(left, max_n - (s as ItemStack).count)
			(s as ItemStack).count += put
			left -= put
	while left > 0:
		var i := first_free()
		if i < 0:
			break
		var put := mini(left, max_n)
		slots[i] = ItemStack.new(id, put)
		left -= put
	return left


## 把一整叠放进空格或补进可合并的叠。全部放下才改动，返回是否成功。
func add_stack(stack: ItemStack) -> bool:
	if stack == null or not accepts(stack):
		return false
	if stack.plain() and stack.contents == null:
		if space_for(stack.id) < stack.count:
			return false
		return add(stack.id, stack.count) == 0
	var i := first_free()
	if i < 0:
		return false
	slots[i] = stack
	return true


## 取走 n 个 id：够才取（全有或全无），从后面的格子先取。返回是否成功。
## 带内容或实例数据的叠不参与（不能把装着东西的袋子当材料吃掉）。
func remove(id: String, n: int) -> bool:
	if n <= 0:
		return true
	var have := 0
	for s: Variant in slots:
		if s != null and (s as ItemStack).id == id and (s as ItemStack).plain():
			have += (s as ItemStack).count
	if have < n:
		return false
	var left := n
	for i in range(slots.size() - 1, -1, -1):
		var s: ItemStack = slots[i]
		if s == null or s.id != id or not s.plain():
			continue
		var take := mini(left, s.count)
		s.count -= take
		left -= take
		if s.count <= 0:
			slots[i] = null
		if left <= 0:
			break
	return true


## 取出第 i 格整叠（该格变空）。
func take_slot(i: int) -> ItemStack:
	var s := at(i)
	if s != null:
		slots[i] = null
	return s


## 整理：同 id 普通物品合并补满，按类别与数据顺序排列，空格移到最后。带内容或实例数据的叠保持整体。
func sort() -> void:
	var plain_counts := {}
	var whole: Array[ItemStack] = []
	for s: Variant in slots:
		if s == null:
			continue
		var st: ItemStack = s
		if st.plain() and st.contents == null:
			plain_counts[st.id] = int(plain_counts.get(st.id, 0)) + st.count
		else:
			whole.append(st)
	var out: Array[ItemStack] = []
	for id: String in plain_counts:
		var left: int = plain_counts[id]
		var max_n := catalog.stack_max(id)
		while left > 0:
			var put := mini(left, max_n)
			out.append(ItemStack.new(id, put))
			left -= put
	out.append_array(whole)
	out.sort_custom(func(a: ItemStack, b: ItemStack) -> bool:
		var ka := catalog.sort_key(a.id)
		var kb := catalog.sort_key(b.id)
		if ka != kb:
			return _key_less(ka, kb)
		return a.count > b.count)
	# 合并后叠数只会变少，一定放得下
	for i in slots.size():
		slots[i] = out[i] if i < out.size() else null


static func _key_less(a: Array, b: Array) -> bool:
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return a[i] < b[i]
	return a.size() < b.size()


func clone() -> ItemContainer:
	var c := ItemContainer.new(catalog, slots.size(), holds_containers, accept_slot)
	for i in slots.size():
		if slots[i] != null:
			c.slots[i] = (slots[i] as ItemStack).clone()
	return c


## 用 other 的内容替换自己的内容（InventoryTx 提交用；格数与规则不变）。
func assign_from(other: ItemContainer) -> void:
	slots = other.slots


## 各物品总数（含容器内的），守恒检查用。
func tally() -> Dictionary:
	var out := {}
	tally_into(out)
	return out


func tally_into(out: Dictionary) -> void:
	for s: Variant in slots:
		if s != null:
			(s as ItemStack).tally_into(out)


## 存档：只存非空格。{"slots": 格数, "stacks": [{"slot": i, "id", "count", "contents"?, "extra"?}]}
func to_dict() -> Dictionary:
	var stacks: Array = []
	for i in slots.size():
		if slots[i] != null:
			var d := (slots[i] as ItemStack).to_dict()
			d["slot"] = i
			stacks.append(d)
	return {"slots": slots.size(), "stacks": stacks}


## 从存档恢复。先全部读进临时数组，任一叠不合法就整体拒绝、自己不变。返回错误信息，空字符串表示成功。
## slots（存档时的格数）与 stacks 都必须在。格位号先按存档时的布局校验：在 [0, slots) 内且互不重复
## （审查 0010 F4，重复的旧格位不能当成两个来源）。存档格数大于当前格数时（布局改小），超出格子里的
## 合法物品按格位顺序挪进空格；挪不下才拒绝，绝不丢物品。
func apply_dict(d: Variant) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "储物格式错误"
	if not (d as Dictionary).has("slots") or not (d as Dictionary).has("stacks"):
		return "储物缺少 slots 或 stacks"
	var n_raw: Variant = d["slots"]
	if not (typeof(n_raw) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(n_raw)) \
			or float(n_raw) != floorf(float(n_raw)) or float(n_raw) < 0.0 or float(n_raw) > float(MAX_SAVED_SLOTS):
		return "储物格数 %s 不合法" % str(n_raw)
	var saved_slots := int(n_raw)
	var list: Variant = d["stacks"]
	if typeof(list) != TYPE_ARRAY:
		return "储物格式错误"
	if (list as Array).size() > saved_slots:
		return "物品叠数 %d 多于存档格数 %d" % [(list as Array).size(), saved_slots]
	var tmp: Array = []
	tmp.resize(slots.size())
	var seen := {}
	var overflow: Array = []   # [格位, ItemStack]
	for e: Variant in list:
		var err := PackedStringArray()
		var st := ItemStack.from_dict(e, catalog, err)
		if st == null:
			return err[0]
		var why := refuse_reason(st)
		if why != "":
			return "%s：%s" % [st.id, why]
		var i_raw: Variant = (e as Dictionary).get("slot")
		if not (typeof(i_raw) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(i_raw)) \
				or float(i_raw) != floorf(float(i_raw)) or float(i_raw) < 0.0 or float(i_raw) >= float(saved_slots):
			return "物品 %s 的格位 %s 不合法（存档格数 %d）" % [st.id, str(i_raw), saved_slots]
		var i := int(i_raw)
		if seen.has(i):
			return "第 %d 格出现两次" % i
		seen[i] = true
		if i >= tmp.size():
			overflow.append([i, st])
		else:
			tmp[i] = st
	overflow.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for o: Array in overflow:
		var j := tmp.find(null)
		if j < 0:
			return "储物格数变少，放不下原有的 %s" % (o[1] as ItemStack).id
		tmp[j] = o[1]
	slots = tmp
	return ""
