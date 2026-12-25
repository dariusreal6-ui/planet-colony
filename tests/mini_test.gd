class_name MiniTest
extends RefCounted
## Мини-фреймворк тестов без внешних зависимостей.
## Использование: var t := MiniTest.new("имя"); t.check(cond, "сообщение"); t.equal(a, b, "..."); t.finish()

var suite_name: String = ""
var passed: int = 0
var failed: int = 0
var messages: PackedStringArray = PackedStringArray()


func _init(name: String = "") -> void:
	suite_name = name


func check(condition: bool, message: String) -> bool:
	if condition:
		passed += 1
	else:
		failed += 1
		messages.append("  FAIL: " + message)
	return condition


func equal(actual: Variant, expected: Variant, message: String) -> bool:
	var ok: bool = actual == expected
	if not ok:
		message = message + " (ожидалось " + str(expected) + ", получено " + str(actual) + ")"
	return check(ok, message)


func near(actual: float, expected: float, eps: float, message: String) -> bool:
	var ok: bool = absf(actual - expected) <= eps
	if not ok:
		message = message + " (ожидалось ~" + str(expected) + ", получено " + str(actual) + ")"
	return check(ok, message)


func finish() -> bool:
	var status: String = "OK" if failed == 0 else "FAIL"
	print("[%s] %s: пройдено %d, провалено %d" % [status, suite_name, passed, failed])
	for m: String in messages:
		print(m)
	return failed == 0
