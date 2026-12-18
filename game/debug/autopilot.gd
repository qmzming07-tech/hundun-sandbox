class_name Autopilot
extends RefCounted
## 自动绕星一圈：贴着地表上空加速飞行一整圈，同时统计帧耗时与画面空洞，用来验证
## “绕星一圈无缝”和“满帧”。可在游戏里按 F10 启动，也可命令行运行：
##   godot --path . -- --autopilot            # 有窗口，测真实帧率（核显机器请用这个）
##   godot --headless --path . --fixed-fps 60 -- --autopilot --quit   # 无窗口，只测 CPU 耗时
## 结束时打印一行以 "AUTOPILOT" 开头的报告。

const CLEARANCE := 18      # 离前方最高地表的高度（格）
const LOOKAHEAD := 48
## 超过这么多物理步还没飞完一圈就判为卡住（加速飞行一圈约 1500 步）
const MAX_STEPS := 6000

var active := false
var travelled := 0.0
var frames := 0
var frame_ms: PackedFloat32Array = []
var work_ms: PackedFloat32Array = []
var unpainted_frames := 0
var max_jump := 0.0
var max_pending := 0
var steps := 0
var stuck := false
var start_time_usec := 0
var _prev_x := 0.0
var _start_over_budget := 0


func start(body: Body, scheduler: FrameBudgetScheduler) -> void:
	active = true
	travelled = 0.0
	frames = 0
	frame_ms = PackedFloat32Array()
	work_ms = PackedFloat32Array()
	unpainted_frames = 0
	max_jump = 0.0
	max_pending = 0
	steps = 0
	stuck = false
	_prev_x = body.position.x
	_start_over_budget = scheduler.total_over_budget_frames
	start_time_usec = Time.get_ticks_usec()
	body.flying = true


## 物理步之前调用：填写意图。
func drive(body: Body, grid: WorldGrid, intent: PlayerMotor.Intent) -> void:
	intent.move.x = 1.0
	intent.boost = true
	var target_y := float(grid.shape.height_cells)
	var gen := grid.generator as TerrainGenerator
	for dx in LOOKAHEAD:
		var x := floori(body.position.x) + dx
		var s := gen.surface_y(x) if gen != null else 0
		target_y = minf(target_y, float(s))
	target_y -= CLEARANCE + body.size.y
	intent.move.y = clampf((target_y - body.position.y) * 0.2, -1.0, 1.0)


## 物理步之后调用：累计里程。返回 true 表示结束（飞完一圈，或卡住，此时 stuck 为 true）。
func after_step(body: Body, grid: WorldGrid) -> bool:
	steps += 1
	if steps > MAX_STEPS:
		stuck = true
		active = false
		return true
	var d := grid.shape.delta_x(_prev_x, body.position.x)
	max_jump = maxf(max_jump, absf(d))
	travelled += d
	_prev_x = body.position.x
	if travelled >= grid.shape.width_cells:
		active = false
		return true
	return false


## interval_ms：帧间隔（有窗口时即真实帧耗时）；script_ms：本帧脚本工作耗时。
func record_frame(interval_ms: float, script_ms: float, unpainted: int, pending: int) -> void:
	frames += 1
	frame_ms.append(interval_ms)
	work_ms.append(script_ms)
	if unpainted > 0:
		unpainted_frames += 1
	max_pending = maxi(max_pending, pending)


## 显示器刷新间隔（毫秒）。无窗口或取不到时按 60 Hz。
static func refresh_interval_ms() -> float:
	var hz := DisplayServer.screen_get_refresh_rate()
	return 1000.0 / (hz if hz > 1.0 else 60.0)


## 掉帧阈值：1.5 倍刷新间隔。垂直同步下正常帧间隔就在刷新间隔上下抖动，不能用刷新间隔本身判断。
static func hitch_threshold_ms() -> float:
	return refresh_interval_ms() * 1.5


static func _summary(values: PackedFloat32Array) -> Dictionary:
	var sorted := values.duplicate()
	sorted.sort()
	var n := sorted.size()
	var sum := 0.0
	var over := 0
	var limit := hitch_threshold_ms()
	for v in sorted:
		sum += v
		if v > limit:
			over += 1
	return {
		"avg": sum / maxi(n, 1),
		"p99": sorted[mini(n - 1, int(n * 0.99))] if n > 0 else 0.0,
		"max": sorted[n - 1] if n > 0 else 0.0,
		"over": over,
	}


func report(scheduler: FrameBudgetScheduler) -> Dictionary:
	var f := _summary(frame_ms)
	var w := _summary(work_ms)
	return {
		"seconds": (Time.get_ticks_usec() - start_time_usec) / 1e6,
		"frames": frames,
		"avg_ms": f["avg"],
		"p99_ms": f["p99"],
		"max_ms": f["max"],
		"refresh_ms": refresh_interval_ms(),
		"hitch_threshold_ms": hitch_threshold_ms(),
		"hitch_frames": f["over"],
		"work_avg_ms": w["avg"],
		"work_p99_ms": w["p99"],
		"work_max_ms": w["max"],
		"work_hitch_frames": w["over"],
		"unpainted_frames": unpainted_frames,
		"max_step_cells": max_jump,
		"lap_completed": not stuck,
		"scheduler_over_budget_frames": scheduler.total_over_budget_frames - _start_over_budget,
		"max_pending_tasks": max_pending,
	}
