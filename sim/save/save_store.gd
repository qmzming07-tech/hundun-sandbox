class_name SaveStore
extends RefCounted
## 存档库：角色、世界、角色×世界关联三类文档，以稳定 ID 关联，经带校验的双份提交清单原子发布。
## （设计总纲第 9 节；审查 0004 F6 的 blocker。ADR 0011。）
##
## 目录：
##   <root>/store/<类>-<ID>-<代>.json   不可变的版本文件：写一次、不覆盖，文件名带代号
##   <root>/manifest.a.json、manifest.b.json   提交清单，奇偶代交替写
##   <root>/legacy/                    旧 slot0 存档的备份（LegacyImport）
## 清单与版本文件的第一行都是其余内容的 SHA-256，读时校验。
##
## 一次提交（commit）：
##   1. 把这次改动的文档写成新一代的版本文件（先写 .tmp 再改名），读回校验；
##   2. 复制当前清单，换上新文件的引用（其他角色与世界的最新引用原样保留），代号加一；
##   3. 写进“较旧”的那份清单槽，读回校验。此刻才算发布；之前任何一步中断，较新的那份清单仍完好；
##   4. 清理既不被新清单、也不被上一代清单引用的版本文件（保留上一代用于回退）。
## 读取（reload）：两份清单都校验（自身校验和 + 引用的每个文件存在且校验和相符），取代号最高的完整一份；
## 都不完整时退回另一份；都没有时是空库。

const DEFAULT_ROOT := "user://saves"
const MANIFEST_KIND := "manifest"
const MANIFEST_VERSION := 1
const SLOTS: Array[String] = ["manifest.a.json", "manifest.b.json"]
const STORE_DIR := "store"
const TABLES: Array[String] = ["characters", "worlds", "links"]
const PREFIX := {"characters": "char", "worlds": "world", "links": "link"}

var root: String
## 当前生效的清单
var manifest: Dictionary = {}
## 上一次 reload 发现的问题（某份清单损坏、退回上一代等），给界面提示用
var warnings: PackedStringArray = []
## 测试用：第 fail_at 次写盘操作（写临时文件、改名、删除）时模拟中断，返回错误、不再继续。0 表示不模拟
var fail_at := 0
var _ops := 0


func _init(p_root: String = DEFAULT_ROOT) -> void:
	root = p_root
	reload()


static func new_id(prefix: String) -> String:
	return prefix + "_" + Crypto.new().generate_random_bytes(8).hex_encode()


static func link_key(character_id: String, world_id: String) -> String:
	return character_id + "__" + world_id


static func empty_manifest() -> Dictionary:
	return {"kind": MANIFEST_KIND, "version": MANIFEST_VERSION, "generation": 0,
		"characters": {}, "worlds": {}, "links": {}, "last": {}, "imports": {}}


func generation() -> int:
	return int(manifest.get("generation", 0))


# ---- 读 ----

func reload() -> void:
	warnings = []
	var best: Dictionary = {}
	for slot in SLOTS:
		var path := root.path_join(slot)
		if not FileAccess.file_exists(path):
			continue
		var m: Variant = _read_manifest(path)
		if m == null:
			warnings.append("提交清单 %s 不完整，已忽略" % slot)
			continue
		if best.is_empty() or int(m["generation"]) > int(best["generation"]):
			best = m
	manifest = best if not best.is_empty() else empty_manifest()


func _read_manifest(path: String) -> Variant:
	var body: Variant = _read_checked(path)
	if body == null:
		return null
	var m: Variant = JSON.parse_string(body)
	if typeof(m) != TYPE_DICTIONARY or str(m.get("kind", "")) != MANIFEST_KIND:
		return null
	if int(m.get("version", 0)) != MANIFEST_VERSION:
		return null
	for t in TABLES:
		if typeof(m.get(t)) != TYPE_DICTIONARY:
			return null
		for id: String in m[t]:
			var ref: Variant = m[t][id]
			if typeof(ref) != TYPE_DICTIONARY:
				return null
			var fp := root.path_join(STORE_DIR).path_join(str(ref.get("file", "")))
			if not FileAccess.file_exists(fp):
				return null
			if _sha(FileAccess.get_file_as_string(fp)) != str(ref.get("sha256", "")):
				return null
	m["generation"] = int(m.get("generation", 0))
	for k: String in ["last", "imports"]:
		if typeof(m.get(k)) != TYPE_DICTIONARY:
			m[k] = {}
	return m


## 读出带校验和的文件，返回去掉第一行后的正文；文件缺失或校验不符返回 null。
func _read_checked(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text := FileAccess.get_file_as_string(path)
	var nl := text.find("\n")
	if nl < 0:
		return null
	var body := text.substr(nl + 1)
	if text.substr(0, nl) != _sha(body):
		return null
	return body


## 列出某类条目：[{"id", "name", ...}]，按名称排序。
func list(table: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var t: Dictionary = manifest.get(table, {})
	for id: String in t:
		var e: Dictionary = (t[id] as Dictionary).duplicate()
		e["id"] = id
		out.append(e)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.get("name", "")) < str(b.get("name", "")))
	return out


func has(table: String, id: String) -> bool:
	return (manifest.get(table, {}) as Dictionary).has(id)


## 读一份文档（已校验）。不存在或损坏返回 null。
func read(table: String, id: String) -> Variant:
	var ref: Variant = (manifest.get(table, {}) as Dictionary).get(id)
	if ref == null:
		return null
	var fp := root.path_join(STORE_DIR).path_join(str(ref.get("file", "")))
	var text := FileAccess.get_file_as_string(fp) if FileAccess.file_exists(fp) else ""
	if text == "" or _sha(text) != str(ref.get("sha256", "")):
		return null
	var body: Variant = _read_checked(fp)
	return JSON.parse_string(body) if body != null else null


func read_link(character_id: String, world_id: String) -> Variant:
	return read("links", link_key(character_id, world_id))


# ---- 写 ----

## 一次原子提交。changes：
##   "characters" / "worlds"：{id: {"doc": Dictionary, "name": String}}
##   "links"：{link_key: Dictionary}
##   "delete_characters" / "delete_worlds"：[id]（连带删除相关的关联档，另一方不受影响）
##   "last"：{"character": id, "world": id}（“继续游戏”用）
##   "imports"：{来源: true}（旧档导入的标记，保证导入幂等）
## 返回错误信息，空字符串表示已发布。失败时当前清单不变。
func commit(changes: Dictionary) -> String:
	_ops = 0
	var err := _ensure_dirs()
	if err != "":
		return err
	var gen := generation() + 1
	var m: Dictionary = manifest.duplicate(true)
	m["generation"] = gen
	for t: String in ["characters", "worlds"]:
		var entries: Dictionary = changes.get(t, {})
		for id: String in entries:
			var e: Dictionary = entries[id]
			var ref := _write_doc(t, id, gen, e["doc"])
			if ref.has("error"):
				return str(ref["error"])
			ref["name"] = str(e.get("name", id))
			m[t][id] = ref
	var links: Dictionary = changes.get("links", {})
	for key: String in links:
		var ref := _write_doc("links", key, gen, links[key])
		if ref.has("error"):
			return str(ref["error"])
		m["links"][key] = ref
	for id: String in changes.get("delete_characters", []):
		(m["characters"] as Dictionary).erase(id)
		_erase_links(m, id, true)
	for id: String in changes.get("delete_worlds", []):
		(m["worlds"] as Dictionary).erase(id)
		_erase_links(m, id, false)
	if changes.has("last"):
		m["last"] = changes["last"]
	for k: String in changes.get("imports", {}):
		m["imports"][k] = changes["imports"][k]
	var last: Dictionary = m["last"]
	if not (m["characters"] as Dictionary).has(str(last.get("character", ""))) \
			or not (m["worlds"] as Dictionary).has(str(last.get("world", ""))):
		m["last"] = {}
	var body := JSON.stringify(m, "\t", true)
	err = _write_file(SLOTS[gen % 2], _sha(body) + "\n" + body, true)
	if err != "":
		return err
	if _read_manifest(root.path_join(SLOTS[gen % 2])) == null:
		return "提交清单写入后校验失败"
	var prev := manifest
	manifest = m
	_collect_garbage(prev, m)
	return ""


func _erase_links(m: Dictionary, id: String, is_character: bool) -> void:
	var links: Dictionary = m["links"]
	for key: String in links.keys():
		var parts := key.split("__")
		if parts.size() == 2 and parts[0 if is_character else 1] == id:
			links.erase(key)


func _write_doc(table: String, id: String, gen: int, doc: Dictionary) -> Dictionary:
	var name := "%s-%s-%06d.json" % [PREFIX[table], id, gen]
	var body := JSON.stringify(doc, "\t", true)
	var text := _sha(body) + "\n" + body
	# 文件名带新代号，不可能被任何已发布的清单引用；同名文件只会是上次中断留下的半成品，可以替换
	var err := _write_file(STORE_DIR.path_join(name), text, true)
	if err != "":
		return {"error": err}
	return {"file": name, "sha256": _sha(text)}


## 写 rel（相对 root）：先写 .tmp 再改名，读回校验。replace 为 false 时拒绝替换已有文件。
func _write_file(rel: String, text: String, replace: bool) -> String:
	var path := root.path_join(rel)
	var tmp := path + ".tmp"
	if _tick():
		return "模拟中断：写 %s 之前" % rel
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return "无法写入 %s（%s）" % [tmp, error_string(FileAccess.get_open_error())]
	f.store_string(text)
	f.close()
	if FileAccess.file_exists(path):
		if not replace:
			return "版本文件已存在，拒绝覆盖：%s" % rel
		if _tick():
			return "模拟中断：替换 %s 之前" % rel
		# 被替换的只会是较旧的清单槽或未发布的半成品：已发布的最新清单与它引用的文件此刻仍完好
		var rm := DirAccess.remove_absolute(path)
		if rm != OK:
			return "无法替换 %s（%s）" % [rel, error_string(rm)]
	if _tick():
		return "模拟中断：改名 %s 之前" % rel
	var e := DirAccess.rename_absolute(tmp, path)
	if e != OK:
		return "无法改名 %s（%s）" % [rel, error_string(e)]
	if FileAccess.get_file_as_string(path) != text:
		return "写入后读回不一致：%s" % rel
	return ""


func _tick() -> bool:
	_ops += 1
	return fail_at > 0 and _ops >= fail_at


func _ensure_dirs() -> String:
	var e := DirAccess.make_dir_recursive_absolute(root.path_join(STORE_DIR))
	return "" if e == OK else "无法创建存档目录 %s（%s）" % [root, error_string(e)]


func _collect_garbage(prev: Dictionary, cur: Dictionary) -> void:
	var keep := {}
	for m: Dictionary in [prev, cur]:
		for t in TABLES:
			for id: String in m.get(t, {}):
				keep[str(m[t][id].get("file", ""))] = true
	var dir_path := root.path_join(STORE_DIR)
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for f in d.get_files():
		if not keep.has(f):
			DirAccess.remove_absolute(dir_path.path_join(f))


static func _sha(text: String) -> String:
	return text.sha256_text()


## 删除整个存档库（测试清理用）。
func remove_all() -> void:
	_remove_tree(root)
	manifest = empty_manifest()


static func _remove_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub in d.get_directories():
		_remove_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)
