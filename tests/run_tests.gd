extends SceneTree
## 测试入口。用法（推荐通过 tools/run_tests.sh 调用）：
##   godot --headless --path . -s res://tests/run_tests.gd
##   godot --headless --path . -s res://tests/run_tests.gd -- --filter=rank
## 全部通过时退出码为 0，否则为 1。
##
## GDScript 没有异常机制：脚本运行时错误只会中断当前函数并打印错误。
## 为了不让这类错误被当成“通过”，这里注册一个 Logger 统计脚本错误，
## 用例执行期间出现任何脚本错误都判为失败；任何测试脚本编译失败也判为失败。

const TEST_ROOT := "res://tests"


class ErrorCounter extends Logger:
	var count := 0
	var last := ""
	var _mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		_mutex.lock()
		count += 1
		last = "%s (%s:%d %s)" % [rationale if rationale != "" else code, file, line, function]
		_mutex.unlock()


var _errors := ErrorCounter.new()
var _ran := false


func _initialize() -> void:
	OS.add_logger(_errors)


## 在第一帧里跑测试而不是在 _initialize 里：此时场景树的根节点已就绪，
## 测试把场景 add_child 到根节点后 _ready 会立即执行（表现层组装测试需要）。
func _process(_delta: float) -> bool:
	if not _ran:
		_ran = true
		_run_all()
	return false


func _run_all() -> void:
	var filter := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--filter="):
			filter = arg.trim_prefix("--filter=")

	var files := _find_tests(TEST_ROOT)
	files.sort()
	var total := 0
	var failed := 0
	var all_failures: PackedStringArray = []

	for path in files:
		var before_load := _errors.count
		var script: Script = load(path)
		if script == null or not script.can_instantiate() or _errors.count > before_load:
			all_failures.append("%s: 脚本无法加载（检查语法错误）" % path)
			failed += 1
			continue
		for m in script.get_script_method_list():
			var name: String = m["name"]
			if not name.begins_with("test_"):
				continue
			if filter != "" and not (filter in path or filter in name):
				continue
			var t: TestCase = script.new()
			t._current = "%s::%s" % [path.get_file(), name]
			var before := _errors.count
			t.before_each()
			t.call(name)
			total += 1
			if _errors.count > before:
				t._failures.append("%s: 运行时出现脚本错误：%s" % [t._current, _errors.last])
			if t._failures.is_empty():
				print("  ok    ", t._current)
			else:
				failed += 1
				print("  FAIL  ", t._current)
				all_failures.append_array(t._failures)

	print("")
	for f in all_failures:
		printerr("  - ", f)
	print("Godot 测试：%d 个用例，%d 个失败" % [total, failed])
	if total == 0:
		printerr("没有找到任何测试用例")
		quit(1)
		return
	quit(1 if failed > 0 else 0)


func _find_tests(dir_path: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for sub in dir.get_directories():
		out.append_array(_find_tests(dir_path.path_join(sub)))
	for f in dir.get_files():
		if f.begins_with("test_") and f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	return out
