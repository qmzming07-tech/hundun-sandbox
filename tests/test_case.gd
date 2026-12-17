class_name TestCase
extends RefCounted
## 极简测试基类。测试文件命名为 tests/**/test_*.gd，继承本类，
## 以 test_ 开头的方法即为测试用例。before_each() 在每个用例前调用。
##
## 断言失败不会中断用例，所有失败都会被记录并在最后汇总。

var _failures: PackedStringArray = []
var _current: String = ""


func before_each() -> void:
	pass


func assert_true(cond: bool, msg: String = "") -> void:
	if not cond:
		_fail("期望为真" + _suffix(msg))


func assert_false(cond: bool, msg: String = "") -> void:
	if cond:
		_fail("期望为假" + _suffix(msg))


func assert_eq(actual: Variant, expected: Variant, msg: String = "") -> void:
	if not _equal(actual, expected):
		_fail("期望 %s，实际 %s%s" % [var_to_str(expected), var_to_str(actual), _suffix(msg)])


func assert_ne(actual: Variant, unexpected: Variant, msg: String = "") -> void:
	if _equal(actual, unexpected):
		_fail("不应等于 %s%s" % [var_to_str(unexpected), _suffix(msg)])


func fail(msg: String) -> void:
	_fail(msg)


## 整数值的 float（JSON 解析结果）与 int 视为相等，字典与数组递归比较。
static func _equal(a: Variant, b: Variant) -> bool:
	var ta := typeof(a)
	var tb := typeof(b)
	var numeric := [TYPE_INT, TYPE_FLOAT]
	if ta in numeric and tb in numeric:
		return float(a) == float(b)
	if ta != tb:
		return false
	if ta == TYPE_DICTIONARY:
		if a.size() != b.size():
			return false
		for k: Variant in a:
			if not b.has(k) or not _equal(a[k], b[k]):
				return false
		return true
	if ta == TYPE_ARRAY:
		if a.size() != b.size():
			return false
		for i in a.size():
			if not _equal(a[i], b[i]):
				return false
		return true
	return a == b


func _fail(msg: String) -> void:
	_failures.append("%s: %s" % [_current, msg])


static func _suffix(msg: String) -> String:
	return "" if msg == "" else "（%s）" % msg
