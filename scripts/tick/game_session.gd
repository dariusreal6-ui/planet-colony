class_name GameSession
extends RefCounted
## Игровая сессия: связывает мир, симуляцию, часы и слой команд.
## Узел сцены (main.gd) только вызывает session.update(delta) и читает состояние.
##
## Этап 3: часы живут в WorldState (world.clock) — темп игры ОБЩИЙ для всех игроков.
## session.clock — это те же часы (ссылка), чтобы старый код и UI читали одно и то же.

var data: GameData = null
var world: WorldState = null
var sim: Simulation = null
var clock: GameClock = null
var commands: CommandProcessor = null


func _init(seed_value: int = -1, p_data: GameData = null) -> void:
	data = p_data if p_data != null else GameData.get_instance()
	world = GameBootstrap.create_world(seed_value, data)
	sim = GameBootstrap.create_simulation(world, data)
	clock = world.clock
	commands = CommandProcessor.new(world, data, sim)


## Кадр отрисовки: команды -> фиксированные тики по накопленному времени.
## Скорость берём из общих часов мира: её меняет команда TIME_CONTROL любого игрока.
func update(real_delta: float) -> int:
	commands.process_queue()
	var max_ticks: int = int((data.config.get("tick", {}) as Dictionary).get("max_ticks_per_frame", 5))
	return sim.advance(real_delta, world.clock.effective_speed(), max_ticks)


## Шаг без отрисовки (headless / тесты): N логических тиков.
func step_ticks(count: int) -> void:
	for i: int in range(count):
		commands.process_queue()
		sim.run_ticks(1)


# ---------------------------------------------------------------- Темп игры (команды)

## Поставить паузу или снять её — уходит в общий слой команд.
func command_toggle_pause(player_id: int = 1) -> void:
	commands.enqueue(Command.make_time_toggle_pause(player_id))


func command_set_speed(player_id: int, speed: float) -> void:
	commands.enqueue(Command.make_time_set_speed(player_id, speed))


func command_speed_up(player_id: int = 1) -> void:
	commands.enqueue(Command.make_time_speed_up(player_id))


func command_speed_down(player_id: int = 1) -> void:
	commands.enqueue(Command.make_time_speed_down(player_id))
