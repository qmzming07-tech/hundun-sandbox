class_name SaveSlot
extends RefCounted
## 存档槽：一个目录下的 world.json 与 character.json。
##
## 写入时先写 .tmp 再逐个替换，避免写到一半崩溃留下半个存档。

const WORLD_FILE := "world.json"
const CHARACTER_FILE := "character.json"
const DEFAULT_ROOT := "user://saves"

var dir_path: String


func _init(slot_name: String = "slot0", root: String = DEFAULT_ROOT) -> void:
	dir_path = root.path_join(slot_name)


func exists() -> bool:
	return FileAccess.file_exists(dir_path.path_join(WORLD_FILE)) and FileAccess.file_exists(dir_path.path_join(CHARACTER_FILE))


## 返回错误信息，空字符串表示成功。
func write(world_doc: Dictionary, character_doc: Dictionary) -> String:
	var err := DirAccess.make_dir_recursive_absolute(dir_path)
	if err != OK:
		return "无法创建存档目录 %s（%s）" % [dir_path, error_string(err)]
	var files := {WORLD_FILE: world_doc, CHARACTER_FILE: character_doc}
	for name: String in files:
		var tmp := dir_path.path_join(name + ".tmp")
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		if f == null:
			return "无法写入 %s（%s）" % [tmp, error_string(FileAccess.get_open_error())]
		f.store_string(JSON.stringify(files[name], "\t"))
		f.close()
	var dir := DirAccess.open(dir_path)
	for name: String in files:
		if dir.file_exists(name):
			dir.remove(name)
		err = dir.rename(name + ".tmp", name)
		if err != OK:
			return "无法替换 %s（%s）" % [name, error_string(err)]
	return ""


## 读出两份文档：{"world": Variant, "character": Variant, "error": String}
func read() -> Dictionary:
	var out := {"world": null, "character": null, "error": ""}
	for pair: Array in [["world", WORLD_FILE], ["character", CHARACTER_FILE]]:
		var path := dir_path.path_join(pair[1])
		if not FileAccess.file_exists(path):
			out["error"] = "存档不存在：%s" % path
			return out
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(path)) != OK:
			out["error"] = "%s 第 %d 行解析失败：%s" % [path, json.get_error_line(), json.get_error_message()]
			return out
		out[pair[0]] = json.data
	return out


## 删除本槽（测试清理用）。
func remove() -> void:
	for name: String in [WORLD_FILE, CHARACTER_FILE, WORLD_FILE + ".tmp", CHARACTER_FILE + ".tmp"]:
		var p := dir_path.path_join(name)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	DirAccess.remove_absolute(dir_path)
