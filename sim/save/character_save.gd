class_name CharacterSave
extends RefCounted
## 角色档：跟着角色走、与世界无关的一切（设计总纲第 9 节）。
##
## 文档结构（version 10）：
## {"kind": "character", "version": 10, "id": "c_…", "name": str, "difficulty": "default",
##  "start_rewards_granted": bool,                 # 开局奖励只在创建角色时发一次，换世界不重发
##  "inventory": Inventory.to_dict(),              # 随身包、装备位、储物袋及其内容、待领取 pending（v5，ADR 0012）
##  "cultivation": {"realm", "conversion_bp", "lingji",           # 转化率为整数基点（v5，规格书 K3）
##                  "guard", "vitality",                          # 护体、体魄当前值
##                  "guard_slow_left", "body_slow_left",          # 受损降速还剩几秒，0 = 常态
##                  "rebuild_left",                               # 护体重构剩余秒数，-1 = 不在重构
##                  "gather_quota"},                              # 瞬时额度当前值（v6，B1）：读档原样恢复，不刷新
##  (计时都是有界的有限数；类型错或非有限数拒绝读档，越界截到合法范围。缺 guard 按满护体。)
##  "behavior": {...},                             # BehaviorLog，一点真的原料
##  "blueprints": [Blueprint.to_dict(), ...],     # 自己的蓝图（v7，B2b）：只存结构，不存物品与容器
##  "look": {"outfit", "hair", "skin", "cloth"}}   # 外观 id（v10，ADR 0023），只影响画面
## 位置、速度、重生点属于“角色 × 世界”，在关联档（LinkSave）里。
##
## 旧版本：v1（阶段 1–2）只有位置与运动；v2（阶段 3a）加了 cultivation。二者都把位置存在角色档里，
## 迁移到 v3 时位置移到 legacy_motion 字段，由旧档导入（LegacyImport）转成关联档。
## v3（A1 前后）的 cultivation 可能带 guard、不带计时；迁移到 v4 时补两项降速计时为 0（常态），
## 不补 rebuild_left：读档时护体为 0 就重新开始重构（Cultivation.apply_dict）。缺 guard 读档时按满护体。
## v4 → v5（A2）：cultivation.conversion（小数）改为 conversion_bp = 截断(conversion × 10000)；
## cultivation.items（id → 数量）移到 inventory.legacy_counts，读档时按堆叠放进随身包，放不下或物品不存在时
## 读档失败、原档不动（存档库只追加新版本，不覆盖旧文件）。
## v5 → v6（B1）：cultivation 加 gather_quota。迁移不补值，读档时按满额。校验按源版本（审查 0014 F1）：
## v5 档仍必须带齐它当时就有的八项修行字段与 inventory，只有 gather_quota 允许缺；v6 缺任何一项拒绝；
## v1–v4 维持原有的宽松迁移规则（required_cultivation_keys）。pending 格式不变：B1 起新产出不再进 pending（改为世界掉落），
## 旧档里已有的 pending 照旧自动收回。
## v6 → v7（B2b）：加 blueprints，迁移补明确的空表；v7 起缺失或格式错拒绝读档，任何一张蓝图不合法也拒绝（原档不动）。
## v8 → v9（突破成长，ADR 0022）：字段不变，只升版本号。转化率上限从 90% 提到 99%，旧程序读新档会把它截回 90%，
## 升版本让旧程序直接拒绝。灵机上限曲线变了：读档时超出新上限的灵机收到上限（Cultivation.load_clipped 记下收掉多少，
## 界面提示），护体、体魄按档里的数值恢复，不补满。
## v9 → v10（外观，ADR 0023）：加顶层 look，旧角色补默认外观（红绫、墨黑、暖玉、月白色）。v10 起缺失或格式错拒绝读档；
## 不认识的 id 原样保留，由画面按默认显示（Look.error_of）。

const KIND := "character"
const FORMAT_VERSION := 10
const DEFAULT_NAME := "无名散修"
const DEFAULT_DIFFICULTY := "default"


## apply() 的结果。
class Result extends RefCounted:
	var error := ""
	var id := ""
	var name := ""
	var difficulty := DEFAULT_DIFFICULTY
	var start_rewards_granted := true
	var look: Dictionary = Look.DEFAULT.duplicate()
	## 只有从 v1/v2 迁移来的文档才有：{"position": [x, y], "velocity": [x, y], "flying": bool}
	var legacy_motion: Dictionary = {}


## 各源版本的角色档 cultivation 必须带齐的字段（审查 0014 F1、0018 F1）。每个严格版本（STRICT_STRUCTURE_SINCE 起）
## 都在 _KEYS_BY_VERSION 里**固定**一份当时的字段表，不引用会随版本变化的 Cultivation.SAVE_KEYS；
## 升版本时为新版本加一行。没登记的严格版本不会降为宽松解析，apply() 直接拒绝。
## v4 及更早没有严格字段表（审查 0011 前写的档），缺字段由迁移与 apply_dict 补默认值。
const _V5_CULTIVATION_KEYS: Array[String] = ["realm", "conversion_bp", "lingji", "guard", "vitality",
	"guard_slow_left", "body_slow_left", "rebuild_left"]
const _V6_CULTIVATION_KEYS: Array[String] = ["realm", "conversion_bp", "lingji", "guard", "vitality",
	"guard_slow_left", "body_slow_left", "rebuild_left", "gather_quota"]
## v7（B2b）只加了顶层 blueprints，修行字段与 v6 相同
const _V7_CULTIVATION_KEYS: Array[String] = ["realm", "conversion_bp", "lingji", "guard", "vitality",
	"guard_slow_left", "body_slow_left", "rebuild_left", "gather_quota"]
const _V8_CULTIVATION_KEYS: Array[String] = ["realm", "conversion_bp", "lingji", "guard", "vitality",
	"guard_slow_left", "body_slow_left", "rebuild_left", "gather_quota", "origin_v1", "refine_stones"]
## v9（突破成长）字段与 v8 相同
const _V9_CULTIVATION_KEYS: Array[String] = ["realm", "conversion_bp", "lingji", "guard", "vitality",
	"guard_slow_left", "body_slow_left", "rebuild_left", "gather_quota", "origin_v1", "refine_stones"]
## v10（外观）只加了顶层 look，修行字段与 v9 相同
const _V10_CULTIVATION_KEYS: Array[String] = ["realm", "conversion_bp", "lingji", "guard", "vitality",
	"guard_slow_left", "body_slow_left", "rebuild_left", "gather_quota", "origin_v1", "refine_stones"]
const _KEYS_BY_VERSION := {5: _V5_CULTIVATION_KEYS, 6: _V6_CULTIVATION_KEYS, 7: _V7_CULTIVATION_KEYS, 8: _V8_CULTIVATION_KEYS,
	9: _V9_CULTIVATION_KEYS, 10: _V10_CULTIVATION_KEYS}


## 各源版本写档时转化率可能的范围（整数基点，含两端）。超出的只能是坏档，明确拒绝，不截成合法修为（审查 0048 F4）。
## 与字段表一样固定当时的值，不引用会变的 stage_cap；升版本时加一行，没登记的版本拒绝读档。
## v2–v4 的小数转化率上限同为 90%，迁移成基点后按 v5 的范围查。
const _BP_RANGE_BY_VERSION := {5: [5000, 9000], 6: [5000, 9000], 7: [5000, 9000], 8: [5000, 9000], 9: [5000, 9900],
	10: [5000, 9900]}


## 核对修为基点在源版本的合法范围内。返回错误信息，空字符串表示合法。
## 缺字段或不是整数的留给 Cultivation.apply_dict 报错。
static func conversion_range_error(source_version: int, cd: Variant) -> String:
	if not cd is Dictionary:
		return ""
	var bp: Variant = (cd as Dictionary).get("conversion_bp")
	if not (typeof(bp) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(bp)):
		return ""
	var lim: Variant = _BP_RANGE_BY_VERSION.get(maxi(source_version, STRICT_STRUCTURE_SINCE))
	if lim == null:
		return "角色档 v%d 没有登记修为范围" % source_version
	if float(bp) < float(lim[0]) or float(bp) > float(lim[1]):
		return "修为超出角色档 v%d 的合法范围（%d–%d 基点），存档可能已损坏" % [source_version, lim[0], lim[1]]
	return ""


## 源版本的必填字段表。严格版本没登记时返回 null（调用方拒绝读档，不降为宽松）。
static func required_cultivation_keys(source_version: int) -> Variant:
	if source_version >= STRICT_STRUCTURE_SINCE:
		return _KEYS_BY_VERSION.get(source_version)
	var none: Array[String] = []
	return none


## 从哪个版本起角色档必须带 cultivation 与 inventory 两个顶层结构（A2 起，审查 0011）
const STRICT_STRUCTURE_SINCE := 5


static func migrator() -> SaveMigrator:
	var m := SaveMigrator.new(KIND, FORMAT_VERSION)
	m.register(1, _v1_to_v2)
	m.register(2, _v2_to_v3)
	m.register(3, _v3_to_v4)
	m.register(4, _v4_to_v5)
	m.register(5, _v5_to_v6)
	m.register(6, _v6_to_v7)
	m.register(7, _v7_to_v8)
	m.register(8, _v8_to_v9)
	m.register(9, _v9_to_v10)
	return m


static func _v1_to_v2(doc: Dictionary) -> Dictionary:
	doc["version"] = 2
	doc["cultivation"] = {}
	return doc


static func _v2_to_v3(doc: Dictionary) -> Dictionary:
	var out := {
		"kind": KIND, "version": 3, "id": "", "name": DEFAULT_NAME, "difficulty": DEFAULT_DIFFICULTY,
		# 旧角色当初已经领过开局状态
		"start_rewards_granted": true,
		"cultivation": doc.get("cultivation", {}),
		"behavior": {"version": BehaviorLog.VERSION, "since": "migrated"},
		"legacy_motion": {
			"position": doc.get("position"), "velocity": doc.get("velocity", [0, 0]), "flying": doc.get("flying", false)},
	}
	return out


static func _v3_to_v4(doc: Dictionary) -> Dictionary:
	doc["version"] = 4
	var cd: Variant = doc.get("cultivation", {})
	if typeof(cd) == TYPE_DICTIONARY and not (cd as Dictionary).is_empty():
		var c: Dictionary = cd
		if not c.has("guard_slow_left"):
			c["guard_slow_left"] = 0.0
		if not c.has("body_slow_left"):
			c["body_slow_left"] = 0.0
		doc["cultivation"] = c
	return doc


static func _v4_to_v5(doc: Dictionary) -> Dictionary:
	doc["version"] = 5
	var legacy := {}
	var cd: Variant = doc.get("cultivation", {})
	if typeof(cd) == TYPE_DICTIONARY and not (cd as Dictionary).is_empty():
		var c: Dictionary = cd
		var conv: Variant = c.get("conversion")
		if typeof(conv) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(conv)):
			c["conversion_bp"] = Cultivation.bp_from_fraction(float(conv))
			c.erase("conversion")
		# 非有限或类型错的 conversion 原样留着，读档时 Cultivation.apply_dict 报“旧格式”拒绝
		var it: Variant = c.get("items", {})
		if typeof(it) == TYPE_DICTIONARY:
			legacy = it
		else:
			legacy = {"?": it}   # 类型错：交给 Inventory.apply_dict 报错
		c.erase("items")
		doc["cultivation"] = c
	doc["inventory"] = {"legacy_counts": legacy}
	return doc


## v5（A2）没有瞬时额度：只升版本号，读档时按满额（规格书：不能靠切换存档刷新额度——
## 这只发生一次，之后额度随档保存）。
static func _v5_to_v6(doc: Dictionary) -> Dictionary:
	doc["version"] = 6
	return doc


## v7 角色沿用默认散修与保留灵石的采集策略。
static func _v7_to_v8(doc: Dictionary) -> Dictionary:
	doc["version"] = 8
	# 不补造缺失的修行数据，保留旧档的严格校验及 v1 空档语义。
	var cd: Variant = doc.get("cultivation")
	if cd is Dictionary and not cd.is_empty():
		cd["origin_v1"] = ["plain", "unknown"]
		cd["refine_stones"] = false
	return doc


static func _v8_to_v9(doc: Dictionary) -> Dictionary:
	doc["version"] = 9
	return doc


## 旧角色都是红绫默认外观。
static func _v9_to_v10(doc: Dictionary) -> Dictionary:
	doc["version"] = 10
	doc["look"] = Look.DEFAULT.duplicate()
	return doc


static func _v6_to_v7(doc: Dictionary) -> Dictionary:
	doc["version"] = 7
	doc["blueprints"] = []
	return doc


## quota_refund：队列里已扣额度、尚未执行的格数（PowerController.save_quota_refund），按退还后写进档，
## 读档时这些作业不存在，额度不能因此丢失或凭空多出（审查 0014 F2）。
static func serialize(id: String, name: String, cultivation: Cultivation, behavior: BehaviorLog,
		difficulty: String = DEFAULT_DIFFICULTY, quota_refund: float = 0.0, blueprints: BlueprintBook = null,
		look: Dictionary = Look.DEFAULT) -> Dictionary:
	var cd := cultivation.to_dict()
	if quota_refund > 0.0:
		cd["gather_quota"] = minf(cultivation.quota.max_value, float(cd["gather_quota"]) + quota_refund)
	return {
		"kind": KIND,
		"version": FORMAT_VERSION,
		"id": id,
		"name": name,
		"difficulty": difficulty,
		"start_rewards_granted": true,
		"inventory": cultivation.inventory.to_dict(),
		"cultivation": cd,
		"behavior": behavior.to_dict() if behavior != null else {},
		"blueprints": blueprints.to_array() if blueprints != null else [],
		"look": look.duplicate(),
	}


## 把文档写进 cultivation（含其随身储物）与 behavior（都可为 null）。只有从 v1 迁移来的空 cultivation
## 字典表示开局修行状态；v2–v5 的空或缺失 cultivation 一律拒绝，当前版本缺字段也拒绝（审查 0011 F2、0012 F1）。储物与行为日志先读进临时对象，
## 修行状态先校验后提交，所以出错时传入的对象保持原样，也不发信号（审查 0010 F3、0011 F3）。
## 当前版本（v6）的文档必须带 cultivation 与 inventory；只有从 v4 及更早迁移来的文档才接受旧的物品计数。
## blueprints 不为 null 时同时读入蓝图（known_tile(id) -> bool 判断方块是否存在；先校验，任何错误都不改动传入对象）。
static func apply(doc: Variant, cultivation: Cultivation = null, behavior: BehaviorLog = null,
		blueprints: BlueprintBook = null, known_tile: Callable = Callable()) -> Result:
	var r := Result.new()
	var mig := migrator().migrate(doc)
	if not mig.ok:
		r.error = mig.error
		return r
	var d := mig.doc
	var migrated_from_v4 := mig.applied.has(4)
	# 源版本：没经过迁移就是当前版本，否则是迁移链的第一步（审查 0014 F1：按源版本校验）
	var source_version: int = FORMAT_VERSION if mig.applied.is_empty() else int(mig.applied[0])
	if source_version >= STRICT_STRUCTURE_SINCE:
		for k: String in ["cultivation", "inventory"]:
			if not d.has(k):
				r.error = "角色档 v%d 缺少 %s" % [source_version, k]
				return r
	# 空或缺失的 cultivation 只有从 v1（还没有修行）迁移来时才表示开局状态。v2–v4 的文档当初写盘时
	# 必定带着修行数据，空或缺失说明旧档残缺，不能按默认值补成有效角色（审查 0012 F1）。
	# 合法的非空旧档仍走宽松解析，缺的字段由迁移与 apply_dict 补默认值。
	var fresh_start := false
	if cultivation != null:
		var cd0: Variant = d.get("cultivation")
		var empty := cd0 == null or (typeof(cd0) == TYPE_DICTIONARY and (cd0 as Dictionary).is_empty())
		if empty:
			if not mig.applied.has(1):
				if source_version >= STRICT_STRUCTURE_SINCE:
					r.error = "角色档 v%d 的修行数据为空" % source_version
				else:
					r.error = "角色档 v%d 缺少修行数据（残缺旧档）" % mig.applied[0]
				return r
			fresh_start = true
	r.id = str(d.get("id", ""))
	r.name = str(d.get("name", DEFAULT_NAME))
	r.difficulty = str(d.get("difficulty", DEFAULT_DIFFICULTY))
	r.start_rewards_granted = bool(d.get("start_rewards_granted", true))
	var lm: Variant = d.get("legacy_motion", {})
	if typeof(lm) == TYPE_DICTIONARY:
		r.legacy_motion = lm
	# v10 起 look 是必需结构（v9 迁移时补的是明确的默认外观）
	r.error = Look.error_of(d.get("look"))
	if r.error != "":
		return r
	r.look = (d["look"] as Dictionary).duplicate()
	# v7 起 blueprints 是必需结构（v6 迁移时补的是明确的空表）
	if typeof(d.get("blueprints")) != TYPE_ARRAY:
		r.error = "角色档缺少 blueprints（或格式错误）"
		return r
	var tmp_bp := BlueprintBook.new()
	if blueprints != null:
		r.error = tmp_bp.apply_array(d["blueprints"], known_tile if known_tile.is_valid() else func(_t: String) -> bool: return true)
		if r.error != "":
			r.error = "蓝图：" + r.error
			return r
	var tmp_inv: Inventory = null
	if cultivation != null:
		if not d.has("inventory"):
			r.error = "随身储物：缺少 inventory"
			return r
		tmp_inv = Inventory.from_layout(cultivation.inventory.catalog, cultivation.inventory.layout_id)
		r.error = tmp_inv.apply_dict(d["inventory"], migrated_from_v4)
		if r.error != "":
			r.error = "随身储物：" + r.error
			return r
	if behavior != null:
		var probe := BehaviorLog.new()
		r.error = probe.apply_dict(d.get("behavior", {}))
		if r.error != "":
			return r
	if cultivation != null:
		var cd: Variant = d.get("cultivation", {})
		if fresh_start:
			# 只有 v1（阶段 1–2，还没有修行）迁移来的空字典表示开局修行状态（审查 0011 F2、0012 F1）
			cultivation.reset()
		else:
			# 按源版本要求带齐字段（审查 0014 F1）；失败时 cultivation 不变（apply_dict 先校验后提交，审查 0011 F3）
			var keys: Variant = required_cultivation_keys(source_version)
			if keys == null:
				r.error = "角色档 v%d 没有登记必填字段表（不按宽松规则读）" % source_version
				return r
			r.error = conversion_range_error(source_version, cd)
			if r.error != "":
				return r
			r.error = cultivation.apply_dict(cd, keys, tmp_inv)
			if r.error != "":
				return r
		cultivation.inventory.assign_from(tmp_inv)
	if behavior != null:
		behavior.apply_dict(d.get("behavior", {}))
	if blueprints != null:
		blueprints.items = tmp_bp.items
	return r
