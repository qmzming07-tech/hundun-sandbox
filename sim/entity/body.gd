class_name Body
extends RefCounted
## 轴对齐矩形实体（灰盒主角也用它）。单位为格，position 是左上角，x 永远在 [0, 世界宽) 内。

var position := Vector2.ZERO
var size := Vector2(1.25, 2.75)
var velocity := Vector2.ZERO
var flying := false
## 最近一次物理步的接触状态
var on_floor := false
var on_ceiling := false
var on_wall := false


func center() -> Vector2:
	return position + size * 0.5


## 脚底中点
func feet() -> Vector2:
	return position + Vector2(size.x * 0.5, size.y)
