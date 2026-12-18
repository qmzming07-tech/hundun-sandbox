class_name BehaviorLog
extends RefCounted
## 行为历史：一点真的原料（设计总纲第 3 节；红线 7：一点真由玩家行为历史生成，不预设）。
##
## 从开局就记，存在角色档里，跟着角色走、跨世界保留（审查 0004 F13）。只记三样东西，体积有界：
## - counters：行为计数，键为行为 id（如 "dissolve.mundane"），值饱和在 COUNTER_MAX，不会无限增长；
## - milestones：去重的里程碑 id（如 "breakthrough.realm.tuifan.2"），最多 MAX_MILESTONES 个；
## - recent：最近 MAX_RECENT 条 {"t": 角色游玩秒数, "k": 行为 id} 摘要，旧的挤掉；连续相同的行为只记一条。
## 不写一点真的候选、阈值或进度：那些在突破时由规则从这份历史推出，界面也不显示（审查 0004 F13）。
## 旧档迁移来的角色从迁移那天起计，since 记下起点。

const VERSION := 1
const COUNTER_MAX := 1_000_000_000
const MAX_MILESTONES := 256
const MAX_RECENT := 32

var counters: Dictionary = {}
var milestones: PackedStringArray = []
var recent: Array[Dictionary] = []
## 角色累计游玩秒数（行为发生的时间轴，不随世界变）
var play_seconds := 0.0
## 记录起点："new"（新角色）或 "migrated"（旧档迁移，迁移前的历史没有）
var since := "new"


func advance(dt: float) -> void:
	if dt > 0.0:
		play_seconds += dt


## 记一次行为（n 次）。n <= 0 不记。
func record(key: String, n: int = 1) -> void:
	if key == "" or n <= 0:
		return
	counters[key] = mini(COUNTER_MAX, int(counters.get(key, 0)) + n)
	if not recent.is_empty() and str(recent[-1]["k"]) == key:
		return
	recent.append({"t": snappedf(play_seconds, 0.1), "k": key})
	if recent.size() > MAX_RECENT:
		recent = recent.slice(recent.size() - MAX_RECENT)


func count(key: String) -> int:
	return int(counters.get(key, 0))


## 记一个里程碑（重复的不记）。返回是否新记下。
func milestone(id: String) -> bool:
	if id == "" or milestones.has(id) or milestones.size() >= MAX_MILESTONES:
		return false
	milestones.append(id)
	return true


func to_dict() -> Dictionary:
	return {"version": VERSION, "since": since, "play_seconds": snappedf(play_seconds, 0.1),
		"counters": counters.duplicate(), "milestones": Array(milestones), "recent": recent.duplicate(true)}


## 从存档恢复。空字典表示没有历史（新角色或迁移来的角色）。返回错误信息，空字符串表示成功。
func apply_dict(d: Variant) -> String:
	counters = {}
	milestones = []
	recent = []
	play_seconds = 0.0
	since = "new"
	if typeof(d) != TYPE_DICTIONARY:
		return "行为历史格式错误"
	if (d as Dictionary).is_empty():
		return ""
	if int(d.get("version", 0)) > VERSION:
		return "行为历史版本 %s 比本游戏支持的 %d 新" % [str(d.get("version")), VERSION]
	since = str(d.get("since", "new"))
	play_seconds = maxf(0.0, float(d.get("play_seconds", 0.0)))
	var c: Variant = d.get("counters", {})
	if typeof(c) == TYPE_DICTIONARY:
		for k: Variant in c:
			var n := clampi(int(c[k]), 0, COUNTER_MAX)
			if n > 0:
				counters[str(k)] = n
	var m: Variant = d.get("milestones", [])
	if typeof(m) == TYPE_ARRAY:
		for x: Variant in m:
			milestone(str(x))
	var r: Variant = d.get("recent", [])
	if typeof(r) == TYPE_ARRAY:
		for e: Variant in r:
			if typeof(e) == TYPE_DICTIONARY:
				recent.append({"t": float(e.get("t", 0.0)), "k": str(e.get("k", ""))})
		if recent.size() > MAX_RECENT:
			recent = recent.slice(recent.size() - MAX_RECENT)
	return ""
