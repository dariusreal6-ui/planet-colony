class_name ResourceRegenSystem
extends SimSystem
## Восстановление ресурсов по формуле, раз в cycle_ticks тиков:
##   P_i = min(1, p_base * m_i * (1 - N_i / N_max))
## P_i — вероятность восстановления за цикл, p_base — из resources.json,
## m_i — множитель точки (weight клетки), N_i — текущий запас, N_max — максимум клетки.
## Дерево (renewable): растёт только там, где уже есть точка типа wood (лесные клетки).
## Железо/металлы (finite): жилы истощаются до нуля, новые появляются с малой вероятностью
## (spawn_chance * множитель биома) в подходящих пустых клетках.
## Ресурсы с requires_tech (металлы) не восстанавливаются и не появляются до открытия технологии.

var _data: GameData = null
var _cycle_ticks: int = 50
var _accum: int = 0
## Статистика для тестов/отладки.
var last_cycle_spawned: int = 0
var last_cycle_grown: int = 0


func _init(data: GameData) -> void:
	_data = data
	var cfg: Dictionary = data.config.get("resources", {}) as Dictionary
	_cycle_ticks = maxi(1, int(cfg.get("regen_cycle_ticks", 50)))


func system_name() -> String:
	return "resources"


func is_cycle_tick() -> bool:
	return _accum == 0


func tick(world: WorldState, _dt: float) -> void:
	_accum += 1
	if _accum < _cycle_ticks:
		return
	_accum = 0
	run_cycle(world)


## Один цикл восстановления по всей планете. Порядок обхода детерминирован.
func run_cycle(world: WorldState) -> void:
	last_cycle_spawned = 0
	last_cycle_grown = 0
	if world.planet == null:
		return
	# Свой DetRng системы (раздел 2.5): seed = FNV-1a(seed мира, "resources").
	var rng: DetRng = world.rng_for_system(system_name())
	var res_ids: Array[String] = _data.resource_ids()
	for sector: Sector in world.planet.sectors:
		for res_id: String in res_ids:
			if not world.is_resource_unlocked(res_id, _data, 1):
				continue
			var entry: Dictionary = _data.resource_entry(res_id)
			var p_base: float = float(entry.get("p_base", 0.0))
			var regen_amount: float = float(entry.get("regen_amount", 1.0))
			var cell_max: float = float(entry.get("cell_max", 10.0))
			var kind: String = String(entry.get("kind", "finite"))
			var spawn_chance: float = float(entry.get("spawn_chance", 0.0))
			var allowed_terrain: Array = entry.get("terrain", []) as Array
			var biome_mult: float = _data.biome_resource_multiplier(sector.biome, res_id)

			for cell: SectorCell in sector.cells:
				if not cell.passable:
					continue
				if cell.resource == res_id:
					# Точка уже существует: восстановление по формуле.
					if cell.amount >= cell.max_amount:
						continue
					var p: float = regen_probability(p_base, cell.weight, cell.amount, cell.max_amount)
					if rng.chance(p):
						cell.add_resource(regen_amount)
						last_cycle_grown += 1
				elif cell.resource == "" and kind == "finite" and allowed_terrain.has(cell.terrain):
					# Новая жила в пустой подходящей клетке (конечные ресурсы).
					if spawn_chance <= 0.0:
						continue
					if rng.chance(minf(1.0, spawn_chance * biome_mult)):
						cell.resource = res_id
						cell.max_amount = cell_max
						cell.amount = regen_amount
						cell.weight = 1.0
						last_cycle_spawned += 1


## P_i = min(1, p_base * m_i * (1 - N_i / N_max)).
static func regen_probability(p_base: float, weight: float, amount: float, max_amount: float) -> float:
	if max_amount <= 0.0:
		return 0.0
	var fill: float = clampf(1.0 - amount / max_amount, 0.0, 1.0)
	return clampf(p_base * weight * fill, 0.0, 1.0)
