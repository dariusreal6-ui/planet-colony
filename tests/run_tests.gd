extends SceneTree
## Точка запуска тестов ядра (headless):
##   godot --headless --path . --script res://tests/run_tests.gd
## Код возврата 0 — все тесты прошли, 1 — есть провалы (удобно для CI).


func _initialize() -> void:
	print("=== Planet Colony: тесты ядра (этап 1) ===")
	var ok: bool = TestCore.run_all()
	print("=== Итог: %s ===" % ("ВСЕ ТЕСТЫ ПРОЙДЕНЫ" if ok else "ЕСТЬ ПРОВАЛЫ"))
	quit(0 if ok else 1)
