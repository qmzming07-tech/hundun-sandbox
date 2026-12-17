class_name Cell
extends RefCounted
## 单格的位压缩编码：一个 int32 存前景、背景墙与标记位。
##
## | 位    | 含义                         |
## |-------|------------------------------|
## | 0–11  | 前景方块序号（TileRegistry） |
## | 12–23 | 背景墙方块序号               |
## | 24–31 | 标记位（见 FLAG_*）          |
##
## 序号与存档调色板一一对应，读档时只重映射前景与背景墙字段，标记位原样保留。

const INDEX_BITS := 12
const INDEX_MASK := (1 << INDEX_BITS) - 1
const WALL_SHIFT := INDEX_BITS
const FLAGS_SHIFT := INDEX_BITS * 2
const FLAGS_MASK := 0xFF

## 玩家放置的方块（与生成器产出的区分，阶段 3 起用于据点保护与传承遗留）。
const FLAG_PLACED := 1 << 0


static func pack(fg: int, wall: int = 0, flags: int = 0) -> int:
	var v := (fg & INDEX_MASK) | ((wall & INDEX_MASK) << WALL_SHIFT) | ((flags & FLAGS_MASK) << FLAGS_SHIFT)
	# 转成有符号 32 位，保证与 PackedInt32Array 存取后的值一致
	return v - (1 << 32) if v >= (1 << 31) else v


static func fg(v: int) -> int:
	return v & INDEX_MASK


static func wall(v: int) -> int:
	return (v >> WALL_SHIFT) & INDEX_MASK


static func flags(v: int) -> int:
	return (v >> FLAGS_SHIFT) & FLAGS_MASK


static func with_fg(v: int, p_fg: int) -> int:
	return pack(p_fg, wall(v), flags(v))


static func with_flags(v: int, p_flags: int) -> int:
	return pack(fg(v), wall(v), p_flags)
