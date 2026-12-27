class_name GameSession
extends RefCounted
## Игровая сессия: связывает мир, симуляцию, часы, транспорт и слой команд.
## Узел сцены (main.gd) только вызывает session.update(delta) и читает состояние.
##
## Этап 3: часы живут в WorldState (world.clock) — темп игры ОБЩИЙ для всех игроков.
## Этап 5: все команды идут через транспорт (LocalTransport) -> CommandQueue мира,
## исполняются на своём execute_tick (issued_tick + input_delay) шагом 0 тика Simulation.

var data: GameData = null
var world: WorldState = null
var sim: Simulation = null
var clock: GameClock = null
var commands: CommandProcessor = null
## Транспорт команд (раздел 2.4). Тот же объект, что и у sim/commands.
var transport: LocalTransport = null
## Список слотов лобби (раздел 2.10): [{index, player_id, faction, nickname}].
var slots: Array[Dictionary] = []
## Сохранение/загрузка: имя сохранения, метаданные, настройки генерации и стартовый выбор.
var save_name: String = ""
var save_meta: Dictionary = {}
var gen_settings: WorldGenSettings = null
var start_setup: Dictionary = {}
var loaded_from_save: bool = false


## 5-й аргумент — start_setup (результат ColonistRoster.to_setup / мета сохранения),
## 6-й — служебный skip_world (используется только GameSession.from_world при загрузке).
func _init(seed_value: int = -1, p_data: GameData = null, p_slots: Array[Dictionary] = [], gen_settings: WorldGenSettings = null, start_setup_in: Variant = null, skip_world: bool = false) -> void:
	data = p_data if p_data != null else GameData.get_instance()
	slots = p_slots.duplicate(true)
	if start_setup_in is Dictionary:
		start_setup = (start_setup_in as Dictionary).duplicate(true)
	# Совместимость: seed/настройки/имя можно взять из start_setup, если не переданы явно.
	if seed_value < 0 and start_setup.has("seed"):
		seed_value = int(start_setup.get("seed", -1))
	if gen_settings == null and start_setup.get("settings") is Dictionary and not (start_setup.get("settings") as Dictionary).is_empty():
		gen_settings = WorldGenSettings.from_dict(start_setup.get("settings") as Dictionary)
	if save_name == "" and start_setup.has("save_name"):
		save_name = String(start_setup.get("save_name", ""))
	self.gen_settings = gen_settings
	if skip_world:
		return
	world = GameBootstrap.create_world(seed_value, data, slots, gen_settings, start_setup)
	sim = GameBootstrap.create_simulation(world, data)
	# Процессор команд сессии — тот же объект, что использует шаг 0 тика.
	commands = sim.commands
	transport = sim.transport
	clock = world.clock


## Восстановить сессию из загруженного WorldState (используется SaveSystem.load_game).
## sim_state — сохранённые аккумуляторы систем (см. SaveSystem._sim_state_to_dict).
static func from_world(p_world: WorldState, p_data: GameData = null, meta: Dictionary = {}, sim_state: Dictionary = {}) -> GameSession:
	var d: GameData = p_data if p_data != null else GameData.get_instance()
	var s: GameSession = GameSession.new(0, d, [], null, meta.get("start_setup", null), true)
	s.world = p_world
	s.sim = GameBootstrap.create_simulation(p_world, d)
	s.commands = s.sim.commands
	s.transport = s.sim.transport
	s.clock = p_world.clock
	s.slots.clear()
	for sl: Variant in p_world.slots:
		if sl is Dictionary:
			s.slots.append((sl as Dictionary).duplicate(true))
	s.save_name = String(meta.get("save_name", ""))
	s.save_meta = meta.duplicate(true)
	s.loaded_from_save = true
	if meta.get("gen_settings") is Dictionary and not (meta.get("gen_settings") as Dictionary).is_empty():
		s.gen_settings = WorldGenSettings.from_dict(meta.get("gen_settings") as Dictionary)
	if meta.get("start_setup") is Dictionary:
		s.start_setup = (meta.get("start_setup") as Dictionary).duplicate(true)
	s._apply_sim_state(sim_state)
	return s


## Аккумуляторы систем, влияющие на детерминизм продолжения (циклы фертильности/регена).
func _apply_sim_state(sim_state: Dictionary) -> void:
	if sim == null or sim_state.is_empty():
		return
	if sim.colonies != null:
		sim.colonies._fert_accum = int(sim_state.get("fertility_accum", sim.colonies._fert_accum))
		sim.colonies._growth_accum = int(sim_state.get("growth_accum", sim.colonies._growth_accum))
	for sys: SimSystem in sim.systems:
		if sys is ResourceRegenSystem:
			(sys as ResourceRegenSystem)._accum = int(sim_state.get("regen_accum", (sys as ResourceRegenSystem)._accum))


## Состояние аккумуляторов систем для SaveSystem (обратная к _apply_sim_state).
func sim_state_to_dict() -> Dictionary:
	var out: Dictionary = {}
	if sim == null:
		return out
	if sim.colonies != null:
		out["fertility_accum"] = sim.colonies._fert_accum
		out["growth_accum"] = sim.colonies._growth_accum
	for sys: SimSystem in sim.systems:
		if sys is ResourceRegenSystem:
			out["regen_accum"] = (sys as ResourceRegenSystem)._accum
	return out


## Кадр отрисовки: фиксированные тики по накопленному времени, затем интерполяция.
## Скорость берём из общих часов мира: её меняет команда TIME_CONTROL любого игрока.
## Команды исполняются внутри тика (шаг 0 Simulation), а не здесь.
func update(real_delta: float) -> int:
	return sim.advance(real_delta, world.clock.effective_speed(), data.max_ticks_per_frame())


## Потеря фокуса окна: накопленное время кадров отбрасывается, мир и темп не меняются.
## Нужно, чтобы после сворачивания окно не «догоняло» пропущенное рывком.
func discard_pending() -> void:
	if sim != null:
		sim.discard_pending()


## Шаг без отрисовки (headless / тесты): N логических тиков.
func step_ticks(count: int) -> void:
	for i: int in range(count):
		sim.run_ticks(1)


## Хеш состояния мира (раздел 2.7).
func state_hash() -> int:
	return world.state_hash()


## Хеши по расписанию: tick -> hash (заполняется шагом 11 тика).
func state_hashes() -> Dictionary:
	return world.state_hashes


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


# ---------------------------------------------------------------- Этап 5: команды новых механик

func command_start_research(player_id: int, tech_id: String) -> void:
	commands.enqueue(Command.make_start_research(player_id, tech_id))


func command_equip_item(player_id: int, unit_id: int, item_id: String) -> void:
	commands.enqueue(Command.make_equip_item(player_id, unit_id, item_id))


func command_unequip_item(player_id: int, unit_id: int, slot: String) -> void:
	commands.enqueue(Command.make_unequip_item(player_id, unit_id, slot))


func command_teach(player_id: int, teacher_id: int, student_id: int, skill: String = "") -> void:
	commands.enqueue(Command.make_teach(player_id, teacher_id, student_id, skill))


func command_set_recipe(player_id: int, building_id: int, recipe_id: String, units: Array = []) -> void:
	commands.enqueue(Command.make_set_recipe(player_id, building_id, recipe_id, units))


func command_odd_job(player_id: int, units: Array, job_id: String) -> void:
	commands.enqueue(Command.make_odd_job(player_id, units, job_id))


## Этап E: отправить выбранных колонистов автоматическим маршрутом в целевой сектор.
func command_travel(player_id: int, units: Array, target_sector: int) -> void:
	commands.enqueue(Command.make_travel(player_id, units, target_sector))
