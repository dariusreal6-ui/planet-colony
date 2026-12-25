class_name Simulation
extends RefCounted
## Фиксированный тик симуляции: вызывает системы в строгом порядке.
## Порядок: ресурсы -> движение -> добыча -> бой -> строительство -> колонии.
## Добыча идёт до строительства (собранное попадает на склад в этом же тике),
## колонии — последними: плодородие учитывает давление добычи за весь тик.
## Не зависит от кадров отрисовки, поэтому детерминирован при одинаковом входе.

var world: WorldState = null
var data: GameData = null
var systems: Array[SimSystem] = []
var movement: MovementSystem = null
var gather: GatherSystem = null
var construction: ConstructionSystem = null
var colonies: ColonySystem = null

var _pending_ticks: float = 0.0


func _init(p_world: WorldState, p_data: GameData) -> void:
	world = p_world
	data = p_data
	var regen: ResourceRegenSystem = ResourceRegenSystem.new(p_data)
	movement = MovementSystem.new(p_data)
	gather = GatherSystem.new(p_data)
	construction = ConstructionSystem.new(p_data)
	colonies = ColonySystem.new(p_data)
	# Порядок систем фиксирован и важен.
	systems.append(regen)
	systems.append(movement)
	systems.append(gather)
	systems.append(CombatSystem.new())
	systems.append(construction)
	systems.append(colonies)


## Один логический тик. dt фиксирован (1.0 / tick_rate), но передаётся явно.
func step(dt: float) -> void:
	world.tick += 1
	for sys: SimSystem in systems:
		sys.tick(world, dt)


## Продвинуть симуляцию на накопленное время от кадров отрисовки (accumulator pattern).
## speed — множитель скорости игры (0 — пауза, 1 — обычная, 2 — ускорение).
## Возвращает число выполненных тиков.
func advance(real_delta: float, speed: float = 1.0, max_ticks_per_frame: int = 5) -> int:
	if speed <= 0.0:
		return 0
	var tick_dt: float = 1.0 / float(data.tick_rate())
	_pending_ticks += real_delta * speed
	var done: int = 0
	while _pending_ticks >= tick_dt and done < max_ticks_per_frame:
		step(tick_dt)
		_pending_ticks -= tick_dt
		done += 1
	# Ограничение «долга»: после лага симуляция не догоняет рывком.
	# Остаток намеренно НЕ обнуляется, а обрезается до капа, иначе уже накопленное время теряется.
	var cap: float = tick_dt * float(max_ticks_per_frame)
	if _pending_ticks > cap:
		_pending_ticks = cap
	return done


## Прогнать N тиков сразу (используется в тестах и headless-режиме).
func run_ticks(count: int) -> void:
	var tick_dt: float = 1.0 / float(data.tick_rate())
	for i: int in range(count):
		step(tick_dt)
