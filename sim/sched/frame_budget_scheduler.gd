class_name FrameBudgetScheduler
extends RefCounted
## 帧预算调度器：所有分帧重活（chunk 生成、chunk 绘制，以后的破坏队列、光照重算、液体）
## 共用一个“每帧毫秒预算”的任务队列。
##
## 任务是一个 Callable，每调用一次做一小步，返回 true 表示已完成。
## 每帧按优先级（数字小的先做，同级先进先出）逐步执行，直到用完预算。
## 每帧至少执行一步，保证预算再紧也有进展；单步耗时应远小于预算。
## 未完成的任务在同一帧内会被继续调用，所以任务不能“空等”：每一步都要有实际进展。
## 任务可带 key：同 key 的任务只保留一个，可按 key 取消。
##
## 时钟可注入（测试用假时钟）；默认用 Time.get_ticks_usec()。

class Task extends RefCounted:
	var key: String
	var priority: int
	var order: int
	var step: Callable


## 本帧统计
class FrameStats extends RefCounted:
	var steps: int = 0
	var completed: int = 0
	var used_usec: int = 0
	var pending: int = 0
	## 本帧用时超过预算（只可能因为单步过长）
	var over_budget: bool = false


var budget_usec: int
var clock: Callable
var last_stats := FrameStats.new()
## 累计统计，供调试面板与性能报告使用
var total_steps: int = 0
var total_over_budget_frames: int = 0

var _tasks: Array[Task] = []
var _by_key: Dictionary = {}   # key -> Task
var _counter: int = 0


func _init(p_budget_usec: int = 3000, p_clock: Callable = Callable()) -> void:
	budget_usec = p_budget_usec
	clock = p_clock if p_clock.is_valid() else Callable(Time, "get_ticks_usec")


## 加入任务。key 非空且已存在时：保留原任务，只在新优先级更高（数字更小）时更新优先级，返回 false。
func add(step: Callable, priority: int = 0, key: String = "") -> bool:
	if key != "" and _by_key.has(key):
		var old: Task = _by_key[key]
		if priority < old.priority:
			old.priority = priority
			_sort()
		return false
	var t := Task.new()
	t.key = key
	t.priority = priority
	t.order = _counter
	_counter += 1
	t.step = step
	_tasks.append(t)
	if key != "":
		_by_key[key] = t
	_sort()
	return true


func has(key: String) -> bool:
	return _by_key.has(key)


func cancel(key: String) -> bool:
	var t: Task = _by_key.get(key)
	if t == null:
		return false
	_by_key.erase(key)
	_tasks.erase(t)
	return true


## 修改已有任务的优先级（例如玩家移动后按新距离重排）。
func reprioritize(key: String, priority: int) -> void:
	var t: Task = _by_key.get(key)
	if t != null and t.priority != priority:
		t.priority = priority
		_sort()


func pending() -> int:
	return _tasks.size()


func clear() -> void:
	_tasks.clear()
	_by_key.clear()


## 执行一帧。返回本帧统计（也存在 last_stats）。
func run_frame() -> FrameStats:
	return _run(budget_usec)


## 不限帧地执行到队列清空或超过 max_usec（加载画面、读档后的预热用）。
func run_until_idle(max_usec: int = 2_000_000) -> FrameStats:
	return _run(max_usec)


func _run(limit_usec: int) -> FrameStats:
	var st := FrameStats.new()
	var start: int = clock.call()
	while not _tasks.is_empty():
		if st.steps > 0 and int(clock.call()) - start >= limit_usec:
			break
		var t: Task = _tasks[0]
		var done: bool = t.step.call()
		st.steps += 1
		# 任务可能在执行中取消了自己或其他任务，按引用检查
		if done and _tasks.has(t):
			_tasks.erase(t)
			if t.key != "":
				_by_key.erase(t.key)
			st.completed += 1
	st.used_usec = int(clock.call()) - start
	st.over_budget = st.used_usec > limit_usec
	st.pending = _tasks.size()
	total_steps += st.steps
	if st.over_budget:
		total_over_budget_frames += 1
	last_stats = st
	return st


func _sort() -> void:
	_tasks.sort_custom(func(a: Task, b: Task) -> bool:
		return a.priority < b.priority or (a.priority == b.priority and a.order < b.order))
