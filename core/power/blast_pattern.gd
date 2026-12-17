class_name BlastPattern
extends RefCounted
## 范围作用的几何：以某格为圆心的圆盘覆盖哪些格，按什么顺序、什么时刻生效。
## 纯几何，与世界坐标无关（只给相对偏移），所以接缝两侧完全一样。

## 偏移按到圆心的距离从近到远排序，同距离按角度排序，结果稳定。
var offsets: Array[Vector2i] = []
## 与 offsets 一一对应：从出手起第几秒生效。
var delays := PackedFloat32Array()


## radius 为 0 时只含圆心一格。edge_jitter > 0 时边缘按角度起伏（由 seed 决定，可复现）。
## wave_speed 为 0 时所有格同时生效。
static func disc(radius: float, wave_speed: float = 0.0, edge_jitter: float = 0.0, seed: int = 0) -> BlastPattern:
	var p := BlastPattern.new()
	var base := _sorted_square(ceili(radius * (1.0 + absf(edge_jitter))))
	var offs: Array = base[0]
	var dist: PackedFloat32Array = base[1]
	var ang: PackedFloat32Array = base[2]
	# 无起伏时半径与角度无关，按距离排好序的表可以提前截断
	for i in offs.size():
		var d := dist[i]
		if edge_jitter == 0.0:
			if d > radius + 0.001:
				break
		elif d > radius_at(radius, edge_jitter, seed, ang[i]) + 0.001:
			continue
		p.offsets.append(offs[i])
		p.delays.append(0.0 if wave_speed <= 0.0 else d / wave_speed)
	return p


## 边长 2r+1 的方阵内所有偏移，按（距离，角度）排序，结果缓存。返回 [偏移, 距离, 角度]。
static var _cache: Dictionary = {}


static func _sorted_square(r: int) -> Array:
	if _cache.has(r):
		return _cache[r]
	var items: Array = []
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			items.append([Vector2(dx, dy).length(), atan2(dy, dx), Vector2i(dx, dy)])
	items.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var offs: Array[Vector2i] = []
	var dist := PackedFloat32Array()
	var ang := PackedFloat32Array()
	for it: Array in items:
		offs.append(it[2])
		dist.append(it[0])
		ang.append(it[1])
	var out := [offs, dist, ang]
	_cache[r] = out
	return out


## 某个方向上的有效半径。用三组低频正弦叠加，相位由 seed 决定，首尾连续（不会在 ±π 处断开）。
static func radius_at(radius: float, edge_jitter: float, seed: int, angle: float) -> float:
	if edge_jitter == 0.0 or radius <= 0.0:
		return radius
	var h := seed * 2654435761
	var n := 0.0
	for k in [3, 5, 7]:
		h = (h * 1103515245 + 12345) & 0x7FFFFFFF
		var phase := float(h % 6283) / 1000.0
		n += sin(angle * k + phase) / 3.0
	return radius * (1.0 + edge_jitter * n)


func size() -> int:
	return offsets.size()


## 最后一格生效的时刻。
func duration() -> float:
	return 0.0 if delays.is_empty() else delays[delays.size() - 1]
