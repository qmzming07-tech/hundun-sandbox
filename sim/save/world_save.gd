class_name WorldSave
extends RefCounted
## 世界档：世界种子 + 生成器版本 + 每个改动过的 chunk 的差分。
##
## 角色档与世界档分离（见 character_save.gd），为阶段 4 的传承模式做准备：角色死亡后世界档继续使用。
##
## 文档结构（version 9）：
## {
##   "kind": "world", "version": 9,
##   "id": "w_…", "name": str,        # 稳定 ID 与显示名（v2）
##   "spawn_x": float | null,        # 世界的全局出生点 x（v2；null 表示按默认位置）
##   "world_time": float,            # 世界时间（秒，v2）
##   "seed": int, "generator": {"id": str, "version": int},
##   "shape": {"width_chunks": int, "height_chunks": int, "chunk_size": 32},
##   "data_version": str,            # 保存时的 world-data 版本，仅供排查
##   "palette": [str, ...],          # 保存时的方块序号 -> id，序号 0 为空气 ""
##   "chunks": [ {"x": int, "y": int, "enc": "sparse", "idx": b64(int32[]), "val": b64(int32[])}
##             | {"x": int, "y": int, "enc": "full", "cells": b64(int32[1024])} ],
##   "containers": [ {"id": "wc_…", "cell": [x, y], "size": [w, h], "kind": 物品 id, "items": ItemContainer} ],
##                                    # 留在世界的容器（v3，A2；size 占地格数为 v9 必填，cell 是左上角）
##   "drops": [ {"id": "wd_…", "cell": [x, y], "category": 类别, "items": {物品 id: 数量}} ],   # 世界掉落（v4，B1）
##   "zones": [ {"id": "pz_…", "owner": 角色 id, "x", "y", "w", "h"} ],                   # 自伤保护区（v5，B2b）
##   "facilities": [ {"id": "wf_…", "kind": 物品 id, "cell": [x, y], "owner": 角色 id} ],  # 设施（v6，B2c1；占地按物品表）
##   "sources": [ {"id": "ws_…", "kind": 产地种类 id, "cell": [x, y], "stock": int, "progress": 秒} ],  # 材料产地（v7，B2c2）
##   "sources_seeded": bool             # 是否已按地形生成过产地（v7；v6 迁移为 false，进世界时补生成）
## }
## v2 → v3：补空的 containers。v3 → v4：补空的 drops（旧世界里还没有任何掉落）。v4 → v5：补空的 zones。
## v5 → v6：补空的 facilities（旧世界里引灵灯、归息台还不能放置）。
## v6 → v7：补空的 sources，sources_seeded = false（旧世界进来时按地形补生成一次产地）。
## v8 → v9：给每个世界容器补 size = [1, 1]（岩匣改成 2×1 之前放下的，保持原来的一格，不挤占邻格）。
## 差分以“当前生成器在同一种子下的输出”为基准：sparse 只存与基准不同的格子（存最终值，不存增量），
## 改动超过 SPARSE_LIMIT 格时整块存储。

const KIND := "world"
const FORMAT_VERSION := 9
const DEFAULT_NAME := "荒星"
const SPARSE_LIMIT := 384


class LoadResult extends RefCounted:
	var ok: bool = false
	var grid: WorldGrid
	var error: String = ""
	var warnings: PackedStringArray = []
	var id := ""
	var name := DEFAULT_NAME
	## null 表示按默认位置
	var spawn_x: Variant = null
	var world_time := 0.0
	## 留在世界的容器；deserialize 传了 catalog 才构建，否则为 null
	var containers: WorldContainers
	## 世界掉落；deserialize 传了 catalog 才构建，否则为 null
	var drops: WorldDrops
	## 自伤保护区（v5，B2b）
	var zones: ProtectZones
	## 设施（v6，B2c1）；deserialize 传了 catalog 才构建，否则为 null
	var facilities: WorldFacilities
	## 材料产地（v7，B2c2）；deserialize 传了 source_kinds 才构建，否则为 null
	var sources: WorldSources


## 当前版本的迁移器。以后改格式时在这里 register。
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
	return m


## v1（阶段 1–3a 的 slot0）没有 ID、出生点与世界时间：ID 由旧档导入时补上。
static func _v1_to_v2(doc: Dictionary) -> Dictionary:
	doc["version"] = 2
	doc["id"] = ""
	doc["name"] = DEFAULT_NAME
	doc["spawn_x"] = null
	doc["world_time"] = 0.0
	return doc


## v2（1c–A1）没有世界容器。
static func _v2_to_v3(doc: Dictionary) -> Dictionary:
	doc["version"] = 3
	doc["containers"] = []
	return doc


## v3（A2）没有世界掉落。
static func _v3_to_v4(doc: Dictionary) -> Dictionary:
	doc["version"] = 4
	doc["drops"] = []
	return doc


## meta：{"id", "name", "spawn_x", "world_time"}（都可省略）。containers、drops 为 null 时写空表。
static func serialize(grid: WorldGrid, data_version: String = "", meta: Dictionary = {}, containers: WorldContainers = null,
		drops: WorldDrops = null, zones: ProtectZones = null, facilities: WorldFacilities = null,
		sources: WorldSources = null) -> Dictionary:
	var chunks: Array = []
	var modified := grid.modified_chunks()
	modified.sort_custom(func(a: Chunk, b: Chunk) -> bool:
		return a.coord.y < b.coord.y or (a.coord.y == b.coord.y and a.coord.x < b.coord.x))
	for c in modified:
		var base := grid.generator.generate(c.coord)
		var idx := PackedInt32Array()
		var val := PackedInt32Array()
		for i in WorldShape.CHUNK_CELLS:
			if c.cells[i] != base.cells[i]:
				idx.append(i)
				val.append(c.cells[i])
		if idx.is_empty():
			continue   # 改了又改回去：与生成结果一致，不必存
		var entry := {"x": c.coord.x, "y": c.coord.y}
		if idx.size() > SPARSE_LIMIT:
			entry["enc"] = "full"
			entry["cells"] = _b64(c.cells)
		else:
			entry["enc"] = "sparse"
			entry["idx"] = _b64(idx)
			entry["val"] = _b64(val)
		chunks.append(entry)
	return {
		"kind": KIND,
		"version": FORMAT_VERSION,
		"id": str(meta.get("id", "")),
		"name": str(meta.get("name", DEFAULT_NAME)),
		"spawn_x": meta.get("spawn_x"),
		"world_time": float(meta.get("world_time", 0.0)),
		"seed": grid.world_seed,
		"generator": {"id": grid.generator.generator_id(), "version": grid.generator.generator_version()},
		"shape": {"width_chunks": grid.shape.width_chunks, "height_chunks": grid.shape.height_chunks,
			"chunk_size": WorldShape.CHUNK_SIZE},
		"data_version": data_version,
		"palette": Array(grid.registry.palette()),
		"chunks": chunks,
		"containers": containers.to_array() if containers != null else [],
		"drops": drops.to_array() if drops != null else [],
		"zones": zones.to_array() if zones != null else [],
		"facilities": facilities.to_array() if facilities != null else [],
		"sources": sources.to_array() if sources != null else [],
		"sources_seeded": sources.seeded if sources != null else false,
	}


## v4（B1–B2a）没有自伤保护区。
static func _v4_to_v5(doc: Dictionary) -> Dictionary:
	doc["version"] = 5
	doc["zones"] = []
	return doc


## 由文档重建世界。make_generator: func(seed: int, shape: WorldShape) -> ChunkGenerator。
## 文档会先经过迁移器升级到当前版本。传了 catalog 时同时重建世界容器（任一容器不合法即读档失败）。
## v5（B2b）没有设施。
static func _v5_to_v6(doc: Dictionary) -> Dictionary:
	doc["version"] = 6
	doc["facilities"] = []
	return doc


## v6（B2c1）没有材料产地。
static func _v6_to_v7(doc: Dictionary) -> Dictionary:
	doc["version"] = 7
	doc["sources"] = []
	doc["sources_seeded"] = false
	return doc


## v8 新增绑定角色和世界的死亡堆，旧掉落无需改写。
static func _v7_to_v8(doc: Dictionary) -> Dictionary:
	doc["version"] = 8
	return doc


## v9 世界容器带占地 size。此前的岩匣都只占一格，迁移后仍是一格；条目本身的格式错误留给 WorldContainers 报。
static func _v8_to_v9(doc: Dictionary) -> Dictionary:
	doc["version"] = 9
	if doc.get("containers") is Array:
		for row: Variant in doc["containers"]:
			if row is Dictionary:
				row["size"] = [1, 1]
	return doc


static func deserialize(doc: Variant, registry: TileRegistry, make_generator: Callable, catalog: ItemCatalog = null,
		source_kinds: Variant = null) -> LoadResult:
	var r := LoadResult.new()
	var mig := migrator().migrate(doc)
	if not mig.ok:
		r.error = mig.error
		return r
	# 用原始版本和原始列表检查，避免 v3 补空 drops 掩盖越版字段。
	if int(doc.version) < 8 and doc.get("drops") is Array:
		for row: Variant in doc.drops:
			if row is Dictionary and (row.get("category") == WorldDrops.DEATH or row.has("owner") or row.has("world")):
				r.error = "旧世界档包含 v8 专用掉落字段"
				return r
	# 同理：迁移会把 size 写成一格，越版带来的 size 必须先拒绝，不能悄悄改掉。
	if int(doc.version) < 9 and doc.get("containers") is Array:
		for row: Variant in doc.containers:
			if row is Dictionary and row.has("size"):
				r.error = "旧世界档包含 v9 专用的容器占地字段"
				return r
	var d := mig.doc
	# v3 起 containers 是必需结构：缺失或类型错不当成“没有箱子”（审查 0010 F3；v2 迁移时补的是明确的空表）
	if typeof(d.get("containers")) != TYPE_ARRAY:
		r.error = "世界档缺少 containers（或格式错误）"
		return r
	# v4 起 drops 同样是必需结构（v3 迁移时补的是明确的空表）
	if typeof(d.get("drops")) != TYPE_ARRAY:
		r.error = "世界档缺少 drops（或格式错误）"
		return r
	# v5 起 zones 同样是必需结构（v4 迁移时补的是明确的空表）
	if typeof(d.get("zones")) != TYPE_ARRAY:
		r.error = "世界档缺少 zones（或格式错误）"
		return r
	# v6 起 facilities 同样是必需结构（v5 迁移时补的是明确的空表）
	if typeof(d.get("facilities")) != TYPE_ARRAY:
		r.error = "世界档缺少 facilities（或格式错误）"
		return r
	# v7 起 sources 与 sources_seeded 同样是必需结构（v6 迁移时补的是明确的空表与 false）
	if typeof(d.get("sources")) != TYPE_ARRAY or typeof(d.get("sources_seeded")) != TYPE_BOOL:
		r.error = "世界档缺少 sources / sources_seeded（或格式错误）"
		return r
	r.id = str(d.get("id", ""))
	r.name = str(d.get("name", DEFAULT_NAME))
	var sx: Variant = d.get("spawn_x")
	if typeof(sx) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(sx)):
		r.spawn_x = float(sx)
	r.world_time = maxf(0.0, float(d.get("world_time", 0.0)))
	var shape_d: Dictionary = d.get("shape", {})
	if int(shape_d.get("chunk_size", 0)) != WorldShape.CHUNK_SIZE:
		r.error = "chunk 尺寸不符：%s" % str(shape_d.get("chunk_size"))
		return r
	var wc := int(shape_d.get("width_chunks", 0))
	var hc := int(shape_d.get("height_chunks", 0))
	if wc < 3 or hc < 1:
		r.error = "世界尺寸不合法：%d×%d" % [wc, hc]
		return r
	var shape := WorldShape.new(wc, hc)
	var gen: ChunkGenerator = make_generator.call(int(d.get("seed", 0)), shape)
	var gen_d: Dictionary = d.get("generator", {})
	if str(gen_d.get("id", "")) != gen.generator_id():
		r.error = "地形生成器不符：存档为 %s，当前为 %s" % [str(gen_d.get("id", "")), gen.generator_id()]
		return r
	if int(gen_d.get("version", 0)) != gen.generator_version():
		r.warnings.append("地形生成器版本由 %d 变为 %d：改动过的格子保持原样，其余区域按新版本生成" % [
			int(gen_d.get("version", 0)), gen.generator_version()])

	# 存档调色板 -> 当前序号
	var palette: Array = d.get("palette", [])
	var remap := PackedInt32Array()
	remap.resize(palette.size())
	for i in palette.size():
		var id := str(palette[i])
		var now := registry.index_of(id)
		if now < 0:
			r.warnings.append("存档中的方块 %s 在当前数据中不存在，已替换为空气" % id)
			now = TileRegistry.AIR
		remap[i] = now

	var grid := WorldGrid.new(gen, registry)
	for e: Variant in d.get("chunks", []):
		if typeof(e) != TYPE_DICTIONARY:
			r.error = "chunk 条目格式错误"
			return r
		var coord := Vector2i(int(e.get("x", -1)), int(e.get("y", -1)))
		if coord.x < 0 or coord.x >= wc or coord.y < 0 or coord.y >= hc:
			r.error = "chunk 坐标越界：%s" % str(coord)
			return r
		var c := gen.generate(coord)
		match str(e.get("enc", "")):
			"full":
				var cells: Variant = _unb64(str(e.get("cells", "")))
				if cells == null or cells.size() != WorldShape.CHUNK_CELLS:
					r.error = "chunk %s 数据长度错误" % str(coord)
					return r
				for i in WorldShape.CHUNK_CELLS:
					c.cells[i] = _remap_cell(cells[i], remap)
			"sparse":
				var idx: Variant = _unb64(str(e.get("idx", "")))
				var val: Variant = _unb64(str(e.get("val", "")))
				if idx == null or val == null or idx.size() != val.size():
					r.error = "chunk %s 差分长度不一致" % str(coord)
					return r
				for k in idx.size():
					if idx[k] < 0 or idx[k] >= WorldShape.CHUNK_CELLS:
						r.error = "chunk %s 差分下标越界" % str(coord)
						return r
					c.cells[idx[k]] = _remap_cell(val[k], remap)
			_:
				r.error = "chunk %s 编码未知：%s" % [str(coord), str(e.get("enc", ""))]
				return r
		c.modified = true
		grid.add_chunk(c)
	if catalog != null:
		r.containers = WorldContainers.new(catalog, shape)
		var cerr := r.containers.apply_array(d["containers"])
		if cerr != "":
			r.error = cerr
			return r
		# 岩匣占地里不能有方块（地形差分已恢复，与写档前同一条检查，审查 0043 F1）
		var cwerr := r.containers.world_error(grid)
		if cwerr != "":
			r.error = cwerr
			return r
		r.drops = WorldDrops.new(catalog, shape)
		var derr := r.drops.apply_array(d["drops"], r.id)
		if derr != "":
			r.error = derr
			return r
		r.facilities = WorldFacilities.new(catalog, shape)
		var ferr := r.facilities.apply_array(d["facilities"])
		if ferr != "":
			r.error = ferr
			return r
		# 设施占地不能有世界容器或方块（地形差分已恢复，与写档前同一条检查，审查 0021 F2、F3）
		var werr := r.facilities.world_error(grid, r.containers)
		if werr != "":
			r.error = werr
			return r
	if typeof(source_kinds) == TYPE_DICTIONARY:
		r.sources = WorldSources.new(source_kinds, shape)
		var serr := r.sources.apply_array(d["sources"], bool(d["sources_seeded"]))
		if serr != "":
			r.error = serr
			return r
	r.zones = ProtectZones.new(shape)
	var zerr := r.zones.apply_array(d["zones"])
	if zerr != "":
		r.error = zerr
		return r
	r.grid = grid
	r.ok = true
	return r


static func _remap_cell(v: int, remap: PackedInt32Array) -> int:
	var fg := Cell.fg(v)
	var wall := Cell.wall(v)
	fg = remap[fg] if fg < remap.size() else TileRegistry.AIR
	wall = remap[wall] if wall < remap.size() else TileRegistry.AIR
	return Cell.pack(fg, wall, Cell.flags(v))


static func _b64(a: PackedInt32Array) -> String:
	return Marshalls.raw_to_base64(a.to_byte_array())


## 解码失败（长度不是 4 的倍数）时返回 null。
static func _unb64(s: String) -> Variant:
	if s == "":
		return PackedInt32Array()
	var raw := Marshalls.base64_to_raw(s)
	if raw.size() % 4 != 0:
		return null
	return raw.to_int32_array()
