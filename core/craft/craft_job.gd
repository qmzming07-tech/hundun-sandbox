class_name CraftJob
extends RefCounted
## 一件正在进行的制作（B2，ADR 0014）：只记配方与进度，不预扣任何材料。
##
## 材料在完成那一刻由 CraftRule.commit 整批扣除、成品同时入包；所以中途取消、重伤、读档或换世界丢弃这件作业
## 都不会多扣或少扣。作业不进存档（存档时进行到一半的制作视同未开始，材料本来就还在包里）。

var recipe_id: String
var seconds: float
var elapsed := 0.0


func _init(p_recipe_id: String, p_seconds: float) -> void:
	recipe_id = p_recipe_id
	seconds = maxf(0.0, p_seconds)


## 进度 0–1。
func progress() -> float:
	return 1.0 if seconds <= 0.0 else clampf(elapsed / seconds, 0.0, 1.0)


## 推进 dt 秒，返回是否到时（到时后由调用方提交）。
func advance(dt: float) -> bool:
	if dt > 0.0:
		elapsed += dt
	return elapsed + 1e-9 >= seconds
