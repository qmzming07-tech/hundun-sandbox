class_name TerrainGenerator
extends ChunkGenerator
## 荒星分层地形生成器（灰盒版）。
##
## 自上而下：天空 → 地表（风化砂、赤褐页岩，偶有古遗迹残垣）→ 地壳（致密玄武岩，洞穴与低品灵石脉）
## → 地脉封层（蜕凡无法破坏的第一道位格锁）→ 深层（更多洞穴与灵石脉）→ 底部封岩。
##
## 环形无缝：所有噪声都在圆柱面上采样，x 映射为角度 θ = 2πx / 宽度，
## 因此第 0 列与最后一列在噪声空间中本就相邻，接缝处地形连续，不需要任何拼接修补。
##
## 生成参数暂写在本文件（PARAMS）。阶段 3 起迁入 world-data 的 maps.json，由设定仓库发布。

const ID := "huangxing.layers"
## 2：遗迹两侧外墙底部留 3 格门洞，步行可以穿过（2026-12-17 试玩反馈）
const VERSION := 2

const RUIN_DOOR_HEIGHT := 3

const TILE_SAND := "tile.weathered_sand"
const TILE_SHALE := "tile.red_shale"
const TILE_BRICK := "tile.ruin_brick"
const TILE_BASALT := "tile.dense_basalt"
const TILE_VEIN := "tile.lingshi_vein.low"
const TILE_SEAL := "tile.dimai_seal_rock"

## 地层与噪声参数。比例都相对世界高度，便于以后换不同尺寸的星球。
const PARAMS := {
	"surface_ratio": 0.30,       # 平均地表高度（自顶部算起）
	"surface_amp": 38.0,         # 大尺度起伏幅度（格）
	"ridge_amp": 14.0,           # 山脊幅度
	"detail_amp": 3.0,           # 地表细碎起伏
	"sand_depth": [2, 6],        # 风化砂厚度范围
	"shale_depth": [22, 36],     # 页岩层底部距地表的深度范围
	"seal_ratio": 0.66,          # 地脉封层顶部
	"seal_amp": 10.0,
	"seal_thickness": [8, 14],
	"bedrock_rows": 3,           # 底部封岩行数
	"cave_min_depth": 10,        # 地表以下多少格开始出现洞穴
	"worm_width": 0.055,         # 蠕虫洞阈值（越大越宽）
	"blob_threshold": 0.52,      # 空腔阈值（越小越多）
	"vein_threshold_crust": 0.74,
	"vein_threshold_deep": 0.66,
	"vein_min_depth": 40,
	"ruin_segment": 80,          # 每段至多一处遗迹
	"ruin_chance": 3,            # 每 n 段约有一处
}

var registry: TileRegistry
var errors: PackedStringArray = []

var _t_sand := 0
var _t_shale := 0
var _t_brick := 0
var _t_basalt := 0
var _t_vein := 0
var _t_seal := 0

var _radius := 1.0
var _cos := PackedFloat32Array()   # 每列的圆柱面坐标（已乘半径）
var _sin := PackedFloat32Array()
var _surface := PackedInt32Array()
var _sand := PackedInt32Array()
var _shale := PackedInt32Array()
var _seal_top := PackedInt32Array()
var _seal_bottom := PackedInt32Array()
var _ruin_top := PackedInt32Array()   # -1 表示该列没有遗迹
var _ruin_base := PackedInt32Array()
var _ruin_edge := PackedByteArray()

var _n_worm := FastNoiseLite.new()
var _n_blob := FastNoiseLite.new()
var _n_vein := FastNoiseLite.new()


func _init(p_seed: int, p_shape: WorldShape, p_registry: TileRegistry) -> void:
	super(p_seed, p_shape)
	registry = p_registry
	_t_sand = _tile(TILE_SAND)
	_t_shale = _tile(TILE_SHALE)
	_t_brick = _tile(TILE_BRICK)
	_t_basalt = _tile(TILE_BASALT)
	_t_vein = _tile(TILE_VEIN)
	_t_seal = _tile(TILE_SEAL)
	_build_columns()
	_setup_noise(_n_worm, 11, 0.022, FastNoiseLite.FRACTAL_NONE, 1)
	_setup_noise(_n_blob, 12, 0.012, FastNoiseLite.FRACTAL_FBM, 2)
	_setup_noise(_n_vein, 13, 0.09, FastNoiseLite.FRACTAL_NONE, 1)


func generator_id() -> String:
	return ID


func generator_version() -> int:
	return VERSION


## 某列地表第一格实心方块的 y（不含遗迹）。
func surface_y(x: int) -> int:
	return _surface[shape.wrap_x(x)]


func seal_band(x: int) -> Vector2i:
	var wx := shape.wrap_x(x)
	return Vector2i(_seal_top[wx], _seal_bottom[wx])


func fill_rows(chunk: Chunk, row_start: int, row_end: int) -> void:
	var x0 := chunk.coord.x * WorldShape.CHUNK_SIZE
	var y0 := chunk.coord.y * WorldShape.CHUNK_SIZE
	for ly in range(row_start, row_end):
		var y := y0 + ly
		var base := ly * WorldShape.CHUNK_SIZE
		for lx in WorldShape.CHUNK_SIZE:
			chunk.cells[base + lx] = cell_at(x0 + lx, y)


## 单格生成结果（纯函数）。x 会先取模。
func cell_at(x: int, y: int) -> int:
	var wx := shape.wrap_x(x)
	if y < 0:
		return 0
	if y >= shape.height_cells - int(PARAMS["bedrock_rows"]):
		return Cell.pack(_t_seal, _t_seal)
	var s := _surface[wx]

	var rt := _ruin_top[wx]
	if rt >= 0 and y >= rt and y < s:
		return _ruin_cell(wx, y)
	if y < s:
		return 0

	var depth := y - s
	var seal_top := _seal_top[wx]
	var seal_bottom := _seal_bottom[wx]
	if y >= seal_top and y < seal_bottom:
		return Cell.pack(_t_seal, _t_seal)

	var mat: int
	if depth < _sand[wx]:
		mat = _t_sand
	elif depth < _shale[wx]:
		mat = _t_shale
	else:
		mat = _t_basalt
	var wall := 0 if depth < 2 else (_t_shale if mat == _t_sand else mat)

	# 封层附近留 3 格实心，避免洞穴把位格锁挖穿
	var near_seal := y >= seal_top - 3 and y < seal_bottom + 3
	if depth >= int(PARAMS["cave_min_depth"]) and not near_seal:
		var cx := _cos[wx]
		var cz := _sin[wx]
		var fy := float(y)
		var worm := absf(_n_worm.get_noise_3d(cx, fy, cz))
		if worm < float(PARAMS["worm_width"]):
			return Cell.pack(0, wall)
		if _n_blob.get_noise_3d(cx, fy * 1.6, cz) > float(PARAMS["blob_threshold"]):
			return Cell.pack(0, wall)
	if mat == _t_basalt and depth >= int(PARAMS["vein_min_depth"]):
		var th := float(PARAMS["vein_threshold_deep"] if y >= seal_bottom else PARAMS["vein_threshold_crust"])
		if _n_vein.get_noise_3d(_cos[wx], float(y), _sin[wx]) > th:
			return Cell.pack(_t_vein, wall)
	return Cell.pack(mat, wall)


func _ruin_cell(wx: int, y: int) -> int:
	var top := _ruin_top[wx]
	var base := _ruin_base[wx]
	if y >= base:
		return Cell.pack(_t_brick, _t_brick)   # 地基：填到实际地表
	# 两侧外墙底部留门洞，步行可以穿过遗迹
	var doorway := _ruin_edge[wx] == 1 and y >= base - RUIN_DOOR_HEIGHT and y != top
	var outline := (_ruin_edge[wx] == 1 and not doorway) or y == top
	if outline:
		# 残垣：约七分之一的砖块已经风化掉
		if ChunkGenerator.mix32(world_seed ^ wx, y) % 7 == 0:
			return Cell.pack(0, _t_brick)
		return Cell.pack(_t_brick, _t_brick)
	return Cell.pack(0, _t_brick)


func _tile(id: String) -> int:
	var i := registry.index_of(id) if registry != null else -1
	if i < 0:
		errors.append("tiles 表中缺少地形生成需要的方块：%s" % id)
		return 0
	return i


func _setup_noise(n: FastNoiseLite, salt: int, freq: float, fractal: int, octaves: int) -> void:
	n.seed = ChunkGenerator.mix32(world_seed, salt) & 0x7FFFFFFF
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = fractal as FastNoiseLite.FractalType
	n.fractal_octaves = octaves


func _range_pick(r: Array, t: float) -> int:
	return int(lerpf(float(r[0]), float(r[1]) + 0.999, clampf(t, 0.0, 1.0)))


func _build_columns() -> void:
	var w := shape.width_cells
	var h := float(shape.height_cells)
	_radius = float(w) / TAU
	_cos.resize(w)
	_sin.resize(w)
	_surface.resize(w)
	_sand.resize(w)
	_shale.resize(w)
	_seal_top.resize(w)
	_seal_bottom.resize(w)
	_ruin_top.resize(w)
	_ruin_base.resize(w)
	_ruin_edge.resize(w)

	var n_big := FastNoiseLite.new()
	_setup_noise(n_big, 1, 0.0035, FastNoiseLite.FRACTAL_FBM, 3)
	var n_ridge := FastNoiseLite.new()
	_setup_noise(n_ridge, 2, 0.011, FastNoiseLite.FRACTAL_RIDGED, 3)
	var n_detail := FastNoiseLite.new()
	_setup_noise(n_detail, 3, 0.06, FastNoiseLite.FRACTAL_NONE, 1)
	var n_layer := FastNoiseLite.new()
	_setup_noise(n_layer, 4, 0.02, FastNoiseLite.FRACTAL_FBM, 2)
	var n_seal := FastNoiseLite.new()
	_setup_noise(n_seal, 5, 0.008, FastNoiseLite.FRACTAL_FBM, 2)

	for x in w:
		var a := TAU * float(x) / float(w)
		var c := cos(a) * _radius
		var s := sin(a) * _radius
		_cos[x] = c
		_sin[x] = s
		var height := h * float(PARAMS["surface_ratio"])
		height += n_big.get_noise_2d(c, s) * float(PARAMS["surface_amp"])
		height -= maxf(0.0, n_ridge.get_noise_2d(c, s)) * float(PARAMS["ridge_amp"])
		height += n_detail.get_noise_2d(c, s) * float(PARAMS["detail_amp"])
		_surface[x] = int(roundf(height))
		var t := n_layer.get_noise_2d(c, s) * 0.5 + 0.5
		_sand[x] = _range_pick(PARAMS["sand_depth"], t)
		_shale[x] = _range_pick(PARAMS["shale_depth"], 1.0 - t)
		var seal := h * float(PARAMS["seal_ratio"]) + n_seal.get_noise_2d(c, s) * float(PARAMS["seal_amp"])
		_seal_top[x] = int(roundf(seal))
		_seal_bottom[x] = _seal_top[x] + _range_pick(PARAMS["seal_thickness"], n_seal.get_noise_2d(s, c) * 0.5 + 0.5)
		_ruin_top[x] = -1
	_place_ruins()


func _place_ruins() -> void:
	var w := shape.width_cells
	var seg := int(PARAMS["ruin_segment"])
	var segments := w / seg
	for i in segments:
		var h := ChunkGenerator.mix32(world_seed, 1000 + i)
		if h % int(PARAMS["ruin_chance"]) != 0:
			continue
		var seg_start := i * seg
		var seg_end := w if i == segments - 1 else seg_start + seg
		var rw := 10 + int((h >> 4) % 9)
		var rh := 6 + int((h >> 8) % 5)
		var x0 := seg_start + 8 + int((h >> 12) % 30)
		if x0 + rw >= seg_end - 2:
			continue
		var base := shape.height_cells
		for x in range(x0, x0 + rw):
			base = mini(base, _surface[x])
		for x in range(x0, x0 + rw):
			_ruin_top[x] = base - rh
			_ruin_base[x] = base
			_ruin_edge[x] = 1 if (x == x0 or x == x0 + rw - 1) else 0
