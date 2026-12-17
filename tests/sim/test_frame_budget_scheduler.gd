extends TestCase
## 帧预算调度器：用假时钟验证预算、优先级、去重与取消。

var now := 0
var sched: FrameBudgetScheduler
var log: Array = []


func before_each() -> void:
	now = 0
	log = []
	sched = FrameBudgetScheduler.new(1000, func() -> int: return now)


## 一个每步耗时 cost 微秒、共 steps 步的任务
func _task(name: String, steps: int, cost: int) -> Callable:
	var state := {"left": steps}
	return func() -> bool:
		now += cost
		log.append(name)
		state["left"] = int(state["left"]) - 1
		return int(state["left"]) <= 0


func test_stops_when_budget_used() -> void:
	sched.add(_task("a", 100, 300))
	var st := sched.run_frame()
	assert_eq(st.steps, 4, "300µs × 4 步才达到 1000µs 预算")
	assert_eq(st.used_usec, 1200)
	assert_eq(st.pending, 1)
	assert_true(st.over_budget)


func test_finishes_small_tasks_in_one_frame() -> void:
	sched.add(_task("a", 2, 100))
	sched.add(_task("b", 3, 100))
	var st := sched.run_frame()
	assert_eq(st.completed, 2)
	assert_eq(st.pending, 0)
	assert_false(st.over_budget)
	assert_eq(log, ["a", "a", "b", "b", "b"])


func test_priority_then_fifo() -> void:
	sched.add(_task("late", 1, 1), 5)
	sched.add(_task("first", 1, 1), 0)
	sched.add(_task("second", 1, 1), 0)
	sched.run_frame()
	assert_eq(log, ["first", "second", "late"])


func test_always_makes_progress() -> void:
	sched.budget_usec = 0
	sched.add(_task("slow", 3, 5000))
	assert_eq(sched.run_frame().steps, 1)
	assert_eq(sched.run_frame().steps, 1)
	assert_eq(sched.run_frame().completed, 1)
	assert_eq(sched.total_over_budget_frames, 3)


func test_keys_dedupe_and_raise_priority() -> void:
	assert_true(sched.add(_task("x", 1, 1), 9, "k"))
	assert_false(sched.add(_task("x2", 1, 1), 1, "k"), "同 key 只保留一个")
	sched.add(_task("y", 1, 1), 5)
	sched.run_frame()
	assert_eq(log, ["x", "y"], "重复加入时取更高的优先级")
	assert_false(sched.has("k"), "完成后 key 释放")


func test_cancel_and_reprioritize() -> void:
	sched.add(_task("a", 1, 1), 1, "a")
	sched.add(_task("b", 1, 1), 2, "b")
	sched.add(_task("c", 1, 1), 3, "c")
	assert_true(sched.cancel("b"))
	assert_false(sched.cancel("b"))
	sched.reprioritize("c", 0)
	sched.run_frame()
	assert_eq(log, ["c", "a"])


func test_task_cancelling_itself() -> void:
	sched.add(func() -> bool:
		log.append("self")
		sched.cancel("me")
		return false, 0, "me")
	sched.add(_task("next", 1, 1), 1)
	sched.run_frame()
	assert_eq(log, ["self", "next"])
	assert_eq(sched.pending(), 0)


func test_run_until_idle_ignores_frame_budget() -> void:
	sched.add(_task("a", 50, 300))
	var st := sched.run_until_idle()
	assert_eq(st.completed, 1)
	assert_eq(st.steps, 50)


func test_default_clock_is_real_time() -> void:
	var s := FrameBudgetScheduler.new(2000)
	var steps := {"n": 0}
	s.add(func() -> bool:
		steps["n"] += 1
		# 按时钟忙等，不用 OS.delay_usec：Windows 的休眠粒度约 1–2 ms，睡 0.5 ms 实际会睡约 2 ms
		var until := Time.get_ticks_usec() + 500
		while Time.get_ticks_usec() < until:
			pass
		return false)
	var st := s.run_frame()
	assert_true(st.steps >= 3 and st.steps <= 6, "真实时钟下 2ms 预算应执行约 4 步，实际 %d" % st.steps)
