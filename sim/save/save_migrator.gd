class_name SaveMigrator
extends RefCounted
## 存档格式迁移：把旧版本的存档文档逐版升级到当前版本。
##
## 每种存档文档（世界档、角色档）各有一个迁移器。改存档格式时：
##   1. 把对应的 FORMAT_VERSION 加一；
##   2. 注册一个 from_version = 旧版本 的迁移函数：输入旧文档（深拷贝），返回新文档且 version = 旧版本 + 1；
##   3. 在 tests/sim/ 中加一份旧格式的样例文档，测试它能迁移并读出。
## 迁移函数只做数据变换，不读写文件、不碰世界网格。

class Result extends RefCounted:
	var ok: bool = false
	var doc: Dictionary = {}
	var error: String = ""
	## 依次应用过的迁移的起始版本
	var applied: PackedInt32Array = []


var kind: String
var current_version: int
var _steps: Dictionary = {}   # int -> Callable(Dictionary) -> Dictionary


func _init(p_kind: String, p_current_version: int) -> void:
	kind = p_kind
	current_version = p_current_version


func register(from_version: int, fn: Callable) -> void:
	assert(from_version >= 1 and from_version < current_version, "迁移版本超出范围")
	_steps[from_version] = fn


func migrate(doc: Variant) -> Result:
	var r := Result.new()
	if typeof(doc) != TYPE_DICTIONARY:
		r.error = "存档不是 JSON 对象"
		return r
	if str(doc.get("kind", "")) != kind:
		r.error = "存档类型应为 %s，实际为 %s" % [kind, str(doc.get("kind", ""))]
		return r
	var v_raw: Variant = doc.get("version")
	if not (typeof(v_raw) in [TYPE_INT, TYPE_FLOAT]) or float(v_raw) != floorf(float(v_raw)):
		r.error = "存档缺少整数版本号"
		return r
	var v := int(v_raw)
	if v > current_version:
		r.error = "存档版本 %d 比本游戏支持的 %d 新，请更新游戏" % [v, current_version]
		return r
	if v < 1:
		r.error = "存档版本 %d 不合法" % v
		return r
	var cur: Dictionary = doc.duplicate(true)
	cur["version"] = v
	while v < current_version:
		if not _steps.has(v):
			r.error = "缺少从版本 %d 升级的迁移函数" % v
			return r
		var next: Variant = (_steps[v] as Callable).call(cur.duplicate(true))
		if typeof(next) != TYPE_DICTIONARY or int(next.get("version", -1)) != v + 1:
			r.error = "从版本 %d 迁移的结果版本号不对" % v
			return r
		r.applied.append(v)
		cur = next
		v += 1
	r.ok = true
	r.doc = cur
	return r
