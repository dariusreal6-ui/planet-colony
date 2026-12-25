class_name GameSession
extends RefCounted
## Игровая сессия: связывает мир, симуляцию, часы и слой команд.
## Узел сцены (main.gd) только вызывает session.update(delta) и читает состояние.

var data: GameData = null
var world: WorldState = null
var sim: Simulation = null
var clock: GameClock = null
var commands: CommandProcessor = null


func _init(seed_value: int = -1, p_data: GameData = null) -> void:
	data = p_data if p_data != null else GameData.get_instance()
	world = GameBootstrap.create_world(seed_value, data)
	sim = GameBootstrap.create_simulation(world, data)
	clock = GameClock.new()
	commands = CommandProcessor.new(world, data, sim)


## Кадр отрисовки: команды -> фиксированные тики по накопленному времени.
func update(real_delta: float) -> int:
	commands.process_queue()
	var max_ticks: int = int((data.config.get("tick", {}) as Dictionary).get("max_ticks_per_frame", 5))
	return sim.advance(real_delta, clock.effective_speed(), max_ticks)


## Шаг без отрисовки (headless / тесты): N логических тиков.
func step_ticks(count: int) -> void:
	for i: int in range(count):
		commands.process_queue()
		sim.run_ticks(1)
