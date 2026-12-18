class_name LegacyImport
extends RefCounted
## 把旧的 slot0 存档（世界档 v1 + 角色档 v1/v2，放在同一个目录）导入存档库，成为一个角色、一个世界、一份关联档。
## （审查 0004 F6：备份后幂等迁移，验证成功再切换。ADR 0011。）
##
## - 先把旧文件原样复制到 <库根>/legacy/<槽名>/（已有备份就不再复制），旧文件本身不动；
## - ID 由旧文件内容的哈希决定：中断后重试得到同样的 ID，不会导入出两个角色；
## - 先完整解析、迁移、校验（世界能重建、角色能读出）再提交；任何一步失败，存档库保持原样；
## - 提交时在清单的 imports 里记下来源，之后不再导入。

const SOURCE_PREFIX := "slot:"


## 需要导入吗（旧槽存在且尚未导入）。
static func pending(store: SaveStore, slot: SaveSlot) -> bool:
	return slot.exists() and not (store.manifest.get("imports", {}) as Dictionary).has(_source(slot))


## 导入。返回 {"error": String, "character": id, "world": id, "skipped": bool}。
static func run(store: SaveStore, slot: SaveSlot, registry: TileRegistry, make_generator: Callable,
		cultivation_template: Cultivation) -> Dictionary:
	var out := {"error": "", "character": "", "world": "", "skipped": false}
	if not pending(store, slot):
		out["skipped"] = true
		return out
	var wpath := slot.dir_path.path_join(SaveSlot.WORLD_FILE)
	var cpath := slot.dir_path.path_join(SaveSlot.CHARACTER_FILE)
	var wtext := FileAccess.get_file_as_string(wpath)
	var ctext := FileAccess.get_file_as_string(cpath)
	var err := _backup(store, slot, {SaveSlot.WORLD_FILE: wtext, SaveSlot.CHARACTER_FILE: ctext})
	if err != "":
		out["error"] = err
		return out
	var wdoc: Variant = JSON.parse_string(wtext)
	var cdoc: Variant = JSON.parse_string(ctext)
	if wdoc == null or cdoc == null:
		out["error"] = "旧存档无法解析"
		return out
	var wid := "w_" + wtext.sha256_text().substr(0, 16)
	var cid := "c_" + ctext.sha256_text().substr(0, 16)

	# 世界：迁移到当前版本并确认能重建
	var wr := WorldSave.deserialize(wdoc, registry, make_generator)
	if not wr.ok:
		out["error"] = "旧世界档无法读取：" + wr.error
		return out
	var wmig := WorldSave.migrator().migrate(wdoc)
	var world: Dictionary = wmig.doc
	world["id"] = wid

	# 角色：迁移到当前版本并确认能读出；位置转成关联档
	var probe := cultivation_template
	var behavior := BehaviorLog.new()
	var cr := CharacterSave.apply(cdoc, probe, behavior)
	if cr.error != "":
		out["error"] = "旧角色档无法读取：" + cr.error
		return out
	var character := CharacterSave.serialize(cid, cr.name, probe, behavior, cr.difficulty)
	var body := Body.new()
	if not cr.legacy_motion.is_empty():
		err = LinkSave.apply_motion(cr.legacy_motion, body, wr.grid.shape)
		if err != "":
			out["error"] = "旧角色档的位置无法读取：" + err
			return out
	var link := LinkSave.serialize(cid, wid, body)

	err = store.commit({
		"characters": {cid: {"doc": character, "name": cr.name}},
		"worlds": {wid: {"doc": world, "name": "%s（种子 %d）" % [wr.name, wr.grid.world_seed]}},
		"links": {SaveStore.link_key(cid, wid): link},
		"last": {"character": cid, "world": wid},
		"imports": {_source(slot): true},
	})
	if err != "":
		out["error"] = err
		return out
	out["character"] = cid
	out["world"] = wid
	return out


static func _source(slot: SaveSlot) -> String:
	return SOURCE_PREFIX + slot.dir_path.get_file()


static func _backup(store: SaveStore, slot: SaveSlot, files: Dictionary) -> String:
	var dir := store.root.path_join("legacy").path_join(slot.dir_path.get_file())
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return "无法创建旧档备份目录 %s" % dir
	for name: String in files:
		var p := dir.path_join(name)
		if FileAccess.file_exists(p) and FileAccess.get_file_as_string(p) == files[name]:
			continue
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f == null:
			return "无法写入旧档备份 %s" % p
		f.store_string(files[name])
		f.close()
	return ""
