class_name Simulation
extends RefCounted

## Локатор автозагрузки Net (preload: работает и там, где autoload-имя/class_name не резолвятся).
const NetRefHelper = preload("res://scripts/net/net_ref.gd")
## Фиксированный тик симуляции: вызывает системы в строгом порядке (этап 5).
##
## ПОРЯДОК СИСТЕМ ТИКА (раздел 3 спецификации):
##   0. Обработка команд из CommandQueue на текущем тике (раздел 2.6, шаги «а» и «б»)
##   1. Ресурсы (регенерация)
##   2. Движение
##   3. Потребности (сытость, еда, потеря здоровья при S = 0)
##   3b. Расписание и приоритеты (этап B): сон/отдых/выбор автоматической работы
##   4. Добыча
##   5. Навыки (опыт, обучение, разовые задания)
##   6. Бой (с учётом m(S) и экипировки)
##   7. Стройка
##   8. Производство (рецепты, склады, брак)
##   9. Исследования
##  10. Колонии (плодородие, рост населения)
##  11. Хеш состояния по расписанию (tick % hash_interval == 0)
##
## Не зависит от кадров отрисовки, поэтому детерминирован при одинаковом входе.

const WildlifeSystemScript = preload("res://scripts/systems/wildlife_system.gd")
## v17: автосбор отряда (5 с стоянки). Preload — чтобы класс был доступен и без кэша class_name.
const SquadSystemScript = preload("res://scripts/systems/squad_system.gd")

var world: WorldState = null
var data: GameData = null
var systems: Array[SimSystem] = []
## Транспорт команд (раздел 2.4). В этой версии — LocalTransport поверх CommandQueue мира.
var transport: LocalTransport = null
## Процессор команд для шага 0. GameSession подменяет его на свой (общий объект).
var commands: CommandProcessor = null

var movement: MovementSystem = null
var gather: GatherSystem = null
var wildlife = null
var construction: ConstructionSystem = null
var colonies: ColonySystem = null
var needs: NeedsSystem = null
var schedule: ScheduleSystem = null
var skills: SkillsSystem = null
var combat: CombatSystem = null
var production: ProductionSystem = null
var research: ResearchSystem = null
## v17: система автосбора отряда (последняя в списке; см. scripts/systems/squad_system.gd).
var squad_system = null

var _pending_ticks: float = 0.0


func _init(p_world: WorldState, p_data: GameData) -> void:
	world = p_world
	data = p_data
	transport = LocalTransport.new(p_world.command_queue, p_data.input_delay())
	commands = CommandProcessor.new(p_world, p_data, self)
	commands.transport = transport
	commands.in_tick = true

	# --- Системы в порядке раздела 3 (шаги 1..10) ---
	var regen: ResourceRegenSystem = ResourceRegenSystem.new(p_data)
	movement = MovementSystem.new(p_data)
	needs = NeedsSystem.new(p_data, movement)
	schedule = ScheduleSystem.new(p_data, movement)
	gather = GatherSystem.new(p_data, movement)
	wildlife = WildlifeSystemScript.new(p_data, movement)
	skills = SkillsSystem.new(p_data)
	combat = CombatSystem.new(p_data)
	construction = ConstructionSystem.new(p_data)
	production = ProductionSystem.new(p_data)
	research = ResearchSystem.new(p_data)
	colonies = ColonySystem.new(p_data)
	squad_system = SquadSystemScript.new()
	systems.append(regen)
	systems.append(movement)
	systems.append(needs)
	systems.append(schedule)
	systems.append(wildlife)
	systems.append(gather)
	systems.append(skills)
	systems.append(combat)
	systems.append(construction)
	systems.append(production)
	systems.append(research)
	systems.append(colonies)
	# v17: автосбор отряда — после всех систем, чтобы видеть итоговые приказы/флаги тика.
	systems.append(squad_system)


## Один логический тик. dt фиксирован (1.0 / tick_rate), но передаётся явно.
## Сетевой режим (этап 7): тик может быть заблокирован барьером Net (клиент ждёт
## tick_done от хоста); перед инкрементом тика клиент импортирует принятые команды.
func step(dt: float) -> void:
	var net: Node = NetRefHelper.get_net()
	if net != null:
		if not bool(net.can_advance(world.tick)):
			return
		net.before_local_tick(world)
	world.tick += 1
	# Шаг 0: забрать команды с execute_tick == tick (и опоздавшие), выполнить через CommandProcessor.
	_process_commands(world.tick)
	# Шаги 1..10: системы в фиксированном порядке.
	for sys: SimSystem in systems:
		sys.tick(world, dt)
	# v17: шаг 10б — туман войны: пересчёт текущей видимости всех игроков после движения.
	# Детерминированно; visible_by/explored_by входят в state_hash и сейв.
	var vis_pids: Array[int] = []
	for pid: int in world.player_ids:
		if not vis_pids.has(pid):
			vis_pids.append(pid)
	for ckey: Variant in world.colonies.keys():
		var col: Colony = world.colonies[ckey] as Colony
		if col != null and not vis_pids.has(col.owner):
			vis_pids.append(col.owner)
	for ukey: Variant in world.units.keys():
		var vu: Unit = world.units[ukey] as Unit
		if vu != null and not vis_pids.has(vu.owner):
			vis_pids.append(vu.owner)
	vis_pids.sort()
	for pid2: int in vis_pids:
		world.update_visibility(pid2, data)
	# Шаг 11: хеш состояния по расписанию.
	_maybe_hash()
	if net != null:
		net.after_local_tick(world.tick)


## Шаг 0 тика: команды из CommandQueue, отсортированные по (player_id, seq).
## Опоздавшая команда (execute_tick < текущего тика) отклоняется с причиной "late_command"
## и не применяется задним числом (раздел 2.2).
func _process_commands(tick: int) -> void:
	if transport == null or commands == null:
		return
	var due: Array[Command] = transport.poll_commands(tick)
	var net: Node = NetRefHelper.get_net()
	for c: Command in due:
		if c == null:
			continue
		if c.execute_tick < tick:
			commands.record_result(c, {"ok": false, "reason": "late_command"})
			if net != null:
				net.notify_late_command(c, tick)
			continue
		commands.execute(c)
		if net != null:
			net.notify_command_executed(c, commands.last_result, tick)


## Шаг 11: если tick % hash_interval == 0 — сохранить state_hash и отправить его транспортом.
func _maybe_hash() -> void:
	var interval: int = data.hash_interval()
	if interval <= 0 or world.tick % interval != 0:
		return
	var h: int = world.state_hash()
	world.state_hashes[world.tick] = h
	if transport != null:
		transport.send_state_hash(world.tick, h)
	# Этап 7: хост рассылает {tick, state_hash} клиентам; клиент сверяет и шлёт отчёт.
	var net: Node = NetRefHelper.get_net()
	if net != null:
		net.notify_local_hash(world.tick, h)


## Продвинуть симуляцию на накопленное время от кадров отрисовки (accumulator pattern).
## speed — множитель скорости игры (0 — пауза, 1 — обычная, 2 — ускорение).
## max_ticks_per_frame — лимит тиков за кадр (config.json tick.max_ticks_per_frame).
## Возвращает число выполненных тиков.
func advance(real_delta: float, speed: float = 1.0, max_ticks_per_frame: int = 5) -> int:
	var tick_dt: float = 1.0 / float(data.tick_rate())
	if speed <= 0.0:
		# Пауза: тиков нет (мир стоит), но команды темпа (TIME_CONTROL) всё равно
		# доходят до часов — иначе снять паузу было бы нельзя: тик не растёт,
		# а команда ждёт своего execute_tick.
		_drain_time_commands()
		return 0
	_pending_ticks += real_delta * speed
	var done: int = 0
	while _pending_ticks >= tick_dt and done < max_ticks_per_frame:
		var tick_before: int = world.tick
		step(tick_dt)
		if world.tick == tick_before:
			# Сетевой барьер не пустил тик (клиент ждёт tick_done): не копим долг.
			_pending_ticks = 0.0
			break
		_pending_ticks -= tick_dt
		done += 1
		# Пауза (или возврат темпа), применённая на шаге 0 этого тика,
		# останавливает догон в том же кадре.
		if world.clock != null and world.clock.paused:
			break
	# Лимит кадра выбран полностью (или включилась пауза) — остаток отбрасывается:
	# после сворачивания окна симуляция не догоняет пропущенное рывком.
	if done >= max_ticks_per_frame or (world.clock != null and world.clock.paused):
		_pending_ticks = 0.0
	return done


## Сбросить накопленное время кадров (потеря фокуса окна: хвост не копится).
func discard_pending() -> void:
	_pending_ticks = 0.0


## Команды темпа на паузе: забираем из очереди ТОЛЬКО TIME_CONTROL (в детерминированном
## порядке execute_tick, player, seq) и применяем через CommandProcessor. Прочие команды
## остаются в очереди до своего тика — мир на паузе не меняется.
func _drain_time_commands() -> void:
	if transport == null or commands == null or transport.queue == null:
		return
	var due: Array[Command] = transport.queue.take_type(Command.TIME_CONTROL)
	var net: Node = NetRefHelper.get_net()
	for c: Command in due:
		if c == null:
			continue
		commands.execute(c)
		if net != null:
			net.notify_command_executed(c, commands.last_result, world.tick)


## Прогнать N тиков сразу (используется в тестах и headless-режиме).
func run_ticks(count: int) -> void:
	var tick_dt: float = 1.0 / float(data.tick_rate())
	for i: int in range(count):
		step(tick_dt)
