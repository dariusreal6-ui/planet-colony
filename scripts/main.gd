extends Node
## Корневая сцена этапа 1. Графики нет: узел создаёт сессию, тикает её и печатает отчёт.
## Запуск headless: godot --headless --path . --quit-after 30

var session: GameSession = null
var _elapsed: float = 0.0


func _ready() -> void:
	var seed_arg: int = _read_seed_arg()
	session = GameSession.new(seed_arg)
	print(session.world.describe_planet())
	print("Столица: сектор %d, клетка %s" % [session.world.planet.capital_sector_id, str(session.world.planet.capital_cell)])
	print("Тиков в секунду: %d" % session.data.tick_rate())


func _process(delta: float) -> void:
	if session == null:
		return
	session.update(delta)
	_elapsed += delta
	if _elapsed >= 5.0:
		_elapsed = 0.0
		_print_status()


func _print_status() -> void:
	var w: WorldState = session.world
	var wood: float = w.planet.total_resource("wood")
	var iron: float = w.planet.total_resource("iron")
	var metal: float = w.planet.total_resource("metal")
	print("tick=%d скорость=%.1f дерево=%.1f железо=%.1f металлы=%.1f" % [
		w.tick, session.clock.effective_speed(), wood, iron, metal])


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key: InputEventKey = event as InputEventKey
		if key.keycode == KEY_SPACE:
			session.clock.toggle_pause()
		elif key.keycode == KEY_EQUAL:
			session.clock.cycle_speed()
		elif key.keycode == KEY_ESCAPE:
			get_tree().quit()


## Поддержка аргумента вида `-- --seed=12345`.
func _read_seed_arg() -> int:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			return int(arg.trim_prefix("--seed="))
	return -1
