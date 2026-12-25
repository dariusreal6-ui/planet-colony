class_name ColonySystem
extends SimSystem
## Колонии (этап 2): плодородие земли и рост населения.
## Плодородие по формуле из README (раз в fertility.cycle_ticks тиков):
##   F_{t+1} = F_t + g * (1 - F_t / F_max) - d * H_t
## где g — рост из colony.json + прибавка от завершённых ферм, d — давление добычи,
## H_t — суммарная добыча колонии за цикл (harvest_pressure), затем сбрасывается.
## Рост населения (раз в growth.cycle_ticks тиков): с вероятностью
##   growth.rate * (F / F_max), если есть жильё, приходит новый колонист.
## Здание house добавляет жильё (provides.housing в buildings.json).

var _data: GameData = null
var _fert_accum: int = 0
var _growth_accum: int = 0

## Статистика для тестов/отладки.
var born_last_cycle: int = 0


func _init(data: GameData) -> void:
	_data = data


func system_name() -> String:
	return "colonies"


func tick(world: WorldState, _dt: float) -> void:
	if world.colonies.is_empty():
		return
	var fert_cfg: Dictionary = _data.colony_cfg("fertility", {}) as Dictionary
	var growth_cfg: Dictionary = _data.colony_cfg("growth", {}) as Dictionary
	var fert_cycle: int = maxi(1, int(fert_cfg.get("cycle_ticks", 50)))
	var growth_cycle: int = maxi(1, int(growth_cfg.get("cycle_ticks", 50)))

	_fert_accum += 1
	if _fert_accum >= fert_cycle:
		_fert_accum = 0
		run_fertility_cycle(world)

	_growth_accum += 1
	if _growth_accum >= growth_cycle:
		_growth_accum = 0
		run_growth_cycle(world)


## Один цикл плодородия по всем колониям (порядок — по возрастанию id).
func run_fertility_cycle(world: WorldState) -> void:
	var fert_cfg: Dictionary = _data.colony_cfg("fertility", {}) as Dictionary
	var g_base: float = float(fert_cfg.get("g", 0.02))
	var d: float = float(fert_cfg.get("d", 0.03))
	var f_max: float = maxf(float(fert_cfg.get("f_max", 1.0)), 0.001)

	var ids: Array = world.colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var colony: Colony = world.colonies[key]
		var g: float = g_base + colony.fertility_bonus(_data)
		colony.fertility = fertility_step(colony.fertility, g, d, colony.harvest_pressure, f_max)
		colony.harvest_pressure = 0.0


## F_{t+1} = F_t + g * (1 - F_t / F_max) - d * H_t, обрезано до [0, F_max].
static func fertility_step(f: float, g: float, d: float, h: float, f_max: float) -> float:
	var next: float = f + g * (1.0 - f / f_max) - d * maxf(h, 0.0)
	return clampf(next, 0.0, f_max)


## Один цикл роста населения.
func run_growth_cycle(world: WorldState) -> void:
	born_last_cycle = 0
	var growth_cfg: Dictionary = _data.colony_cfg("growth", {}) as Dictionary
	var rate: float = float(growth_cfg.get("rate", 0.1))
	var min_fert: float = float(growth_cfg.get("min_fertility", 0.15))
	var fert_cfg: Dictionary = _data.colony_cfg("fertility", {}) as Dictionary
	var f_max: float = maxf(float(fert_cfg.get("f_max", 1.0)), 0.001)

	var ids: Array = world.colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var colony: Colony = world.colonies[key]
		if colony.fertility < min_fert:
			continue
		if colony.population >= colony.housing(_data):
			continue
		# Рост только если запас еды покрывает население на food_days_required дней (раздел 4.1).
		var days: float = float(_data.needs_cfg("growth").get("food_days_required", 3.0))
		var need_food: float = _data.food_for_days(colony.population, days)
		if colony.stock_of("food") + 1e-6 < need_food:
			continue
		var chance: float = rate * (colony.fertility / f_max)
		if world.rng_for_system(system_name()).chance(chance):
			if _spawn_colonist(world, colony):
				colony.population += 1
				born_last_cycle += 1


## Новый колонист появляется на свободной проходимой клетке рядом с центром колонии.
func _spawn_colonist(world: WorldState, colony: Colony) -> bool:
	var sector: Sector = world.get_sector(colony.sector_id)
	if sector == null:
		return false
	var spot: Vector2i = _find_spawn_cell(sector, colony.cell)
	if spot.x < 0:
		return false
	var u: Unit = world.spawn_colonist(colony.owner, colony.sector_id, spot, _data)
	if u == null:
		return false
	u.colony_id = colony.id
	return true


## Ближайшая свободная проходимая клетка вокруг центра (по кольцам радиуса).
func _find_spawn_cell(sector: Sector, center: Vector2i) -> Vector2i:
	for r: int in range(1, maxi(sector.width, sector.height)):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var x: int = center.x + dx
				var y: int = center.y + dy
				var c: SectorCell = sector.cell_at(x, y)
				if c != null and c.passable and c.is_free():
					return Vector2i(x, y)
	return Vector2i(-1, -1)
