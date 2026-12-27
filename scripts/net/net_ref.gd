class_name NetRef
extends RefCounted
## Доступ к автозагрузке `Net` БЕЗ глобального идентификатора.
## При обычном запуске (main scene) имя автозагрузки `Net` доступно компилятору, но
## в `--script res://tests/run_tests.gd` (кастомный MainLoop) Godot НЕ регистрирует
## autoload-имена как глобальные идентификаторы — при этом сам узел `/root/Net` уже
## существует. Поэтому весь код (симуляция, команды, UI, main, тесты) берёт менеджер
## через этот локатор: работает в обоих режимах.


static func get_net() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var tree: SceneTree = loop as SceneTree
		if tree.root != null:
			return tree.root.get_node_or_null("Net")
	return null


## Есть ли активная сетевая партия (безопасно при отсутствии Net).
static func network_game_active() -> bool:
	var n: Node = get_net()
	return n != null and bool(n.is_network_game())
