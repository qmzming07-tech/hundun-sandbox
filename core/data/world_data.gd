class_name WorldData
extends RefCounted
## 读取 world-data 子模块（设定仓库）中的数据。只读，不做规则计算。
##
## 完整的数据校验由 world-data/tools/validate.py 负责；这里只检查游戏运行所需的最低条件：
## 文件能读、schema_version 兼容、id 不重复。

## 本游戏代码能理解的数据结构版本。设定仓库把 schema_version 加一时，这里要跟着适配。
const SUPPORTED_SCHEMA_VERSION := 1
const DEFAULT_ROOT := "res://world-data"
## 游戏仓库内的设定草稿（阶段 3 起，见 ADR 0008）：形状与设定仓库一致，定稿后整表迁入设定仓库。
const DRAFT_ROOT := "res://draft-data"
const DEFAULT_LOCALE := "zh_CN"

var root: String = DEFAULT_ROOT
var data_version: String = ""
var schema_version: int = 0
## 加载过程中遇到的问题；为空表示加载成功。
var errors: PackedStringArray = []

var _tables: Dictionary = {}      # 表名 -> Array[Dictionary]
var _by_id: Dictionary = {}       # id -> Dictionary
var _locales: Dictionary = {}     # 语言 -> {name_key: 文本}
var _golden_paths: Dictionary = {}  # 规则名 -> 路径


## 从 root 读取 manifest 及其列出的所有表。返回 true 表示没有错误。
func load_from(p_root: String = DEFAULT_ROOT) -> bool:
	root = p_root.trim_suffix("/")
	errors.clear()
	_tables.clear()
	_by_id.clear()
	_locales.clear()
	_golden_paths.clear()

	var manifest: Variant = _read_json("data/manifest.json")
	if typeof(manifest) != TYPE_DICTIONARY:
		return false
	data_version = str(manifest.get("data_version", ""))
	schema_version = int(manifest.get("schema_version", 0))
	if schema_version != SUPPORTED_SCHEMA_VERSION:
		errors.append("数据 schema_version=%d，本游戏支持 %d" % [schema_version, SUPPORTED_SCHEMA_VERSION])
		return false

	var tables: Dictionary = manifest.get("tables", {})
	for table_name: String in tables:
		var doc: Variant = _read_json(tables[table_name])
		if typeof(doc) != TYPE_DICTIONARY:
			continue
		var entries: Array = doc.get("entries", [])
		_tables[table_name] = entries
		for e: Variant in entries:
			if typeof(e) != TYPE_DICTIONARY or not e.has("id"):
				errors.append("%s 中有条目缺少 id" % table_name)
				continue
			if _by_id.has(e["id"]):
				errors.append("id 重复：%s" % e["id"])
				continue
			_by_id[e["id"]] = e

	var locales: Dictionary = manifest.get("locales", {})
	for loc: String in locales:
		var doc: Variant = _read_json(locales[loc])
		if typeof(doc) == TYPE_DICTIONARY:
			_locales[loc] = doc.get("strings", {})

	_golden_paths = manifest.get("golden", {})
	return errors.is_empty()


func table(table_name: String) -> Array:
	return _tables.get(table_name, [])


func has_entry(id: String) -> bool:
	return _by_id.has(id)


func entry(id: String) -> Dictionary:
	return _by_id.get(id, {})


## 条目的位格；没有 rank 字段的条目返回非法值，调用方应检查 is_valid()。
func rank_of(id: String) -> RankValue:
	return RankValue.from_dict(entry(id).get("rank"))


## 本地化文本；找不到时返回 name_key 本身，方便在灰盒期一眼看出缺了哪条。
func text(name_key: String, locale: String = DEFAULT_LOCALE) -> String:
	return str(_locales.get(locale, {}).get(name_key, name_key))


## 叠加草稿数据（draft-data/manifest.json）：表与本地化并入已加载的数据。
## 草稿表不得与设定仓库的表同名、id 不得重复（迁移时整表搬走，不做合并）。返回 true 表示没有错误。
func load_overlay(p_root: String = DRAFT_ROOT) -> bool:
	var before := errors.size()
	var saved_root := root
	root = p_root.trim_suffix("/")
	var manifest: Variant = _read_json("manifest.json")
	if typeof(manifest) == TYPE_DICTIONARY:
		var tables: Dictionary = manifest.get("tables", {})
		for table_name: String in tables:
			if _tables.has(table_name):
				errors.append("草稿表 %s 与设定仓库的表重名" % table_name)
				continue
			var doc: Variant = _read_json(tables[table_name])
			if typeof(doc) != TYPE_DICTIONARY:
				continue
			var entries: Array = doc.get("entries", [])
			_tables[table_name] = entries
			for e: Variant in entries:
				if typeof(e) != TYPE_DICTIONARY or not e.has("id"):
					errors.append("草稿表 %s 中有条目缺少 id" % table_name)
					continue
				if _by_id.has(e["id"]):
					errors.append("id 重复：%s" % e["id"])
					continue
				_by_id[e["id"]] = e
		var locales: Dictionary = manifest.get("locales", {})
		for loc: String in locales:
			var doc: Variant = _read_json(locales[loc])
			if typeof(doc) != TYPE_DICTIONARY:
				continue
			var strings: Dictionary = _locales.get(loc, {})
			for k: String in doc.get("strings", {}):
				if strings.has(k):
					errors.append("本地化键重复：%s" % k)
				else:
					strings[k] = doc["strings"][k]
			_locales[loc] = strings
	root = saved_root
	return errors.size() == before


## 读取某条规则的黄金用例文件。
func golden(rule: String) -> Dictionary:
	if not _golden_paths.has(rule):
		errors.append("manifest 中没有规则 %s 的黄金用例" % rule)
		return {}
	var doc: Variant = _read_json(_golden_paths[rule])
	return doc if typeof(doc) == TYPE_DICTIONARY else {}


func _read_json(rel: String) -> Variant:
	var path := "%s/%s" % [root, rel]
	if not FileAccess.file_exists(path):
		errors.append("找不到文件：%s" % path)
		return null
	var text_content := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text_content) != OK:
		errors.append("%s 第 %d 行 JSON 错误：%s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data
