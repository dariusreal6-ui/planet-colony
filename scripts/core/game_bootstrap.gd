class_name GameBootstrap
extends RefCounted
## Сборка нового мира: данные -> генерация планеты -> стартовые поселения -> симуляция.
## Единая точка входа для main-сцены, тестов и будущего сетевого сервера.
##
## Этап 5 (раздел 2.10): начальное состояние строится из seed, списка слотов и фракций
## ОДИНАКОВО у всех игроков. Порядок слотов фиксирован по индексу: слот 0 -> player_id 1,
## слот 1 -> player_id 2 и т.д. Фракция слота хранится в world.slots[i].faction.


static func create_world(seed_value: int = -1, data: GameData = null, slots: Array[Dictionary] = [], gen_settings: WorldGenSettings = null) -> WorldState:
	var d: GameData = data if data != null else GameData.get_instance()
	var s: int = seed_value if seed_value >= 0 else d.default_seed()
	var world: WorldState = WorldState.new()
	world.planet = PlanetGenerator.generate(s, d, gen_settings)
	world.rng = DetRng.new(s ^ 0x5A5A5A5A)
	world.tick = 0
	apply_slots(world, slots, d)
	spawn_starting_settlements(world, d)
	return world


## Применить список слотов лобби: [{"index": i, "player_id": p, "faction": fid, "nickname": n}, ...].
## Пустой список -> один человеческий слот (одиночная игра).
static func apply_slots(world: WorldState, slots: Array[Dictionary], data: GameData) -> void:
	world.slots.clear()
	world.player_ids.clear()
	if slots.is_empty():
		world.slots.append({"index": 0, "player_id": 1, "faction": "human", "nickname": "Игрок 1"})
	else:
		var sorted: Array[Dictionary] = slots.duplicate()
		sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("index", 0)) < int(b.get("index", 0)))
		for i: int in range(sorted.size()):
			var raw: Dictionary = sorted[i]
			var fid: String = String(raw.get("faction", "human"))
			if data.faction_entry(fid).is_empty():
				fid = "human"
			world.slots.append({
				"index": i,
				"player_id": int(raw.get("player_id", i + 1)),
				"faction": fid,
				"nickname": String(raw.get("nickname", "Игрок %d" % (i + 1))),
			})
	for sl: Dictionary in world.slots:
		var pid: int = int(sl.get("player_id", 1))
		if not world.player_ids.has(pid):
			world.player_ids.append(pid)
	world.player_ids.sort()


## Стартовые поселения: у каждого слота своя колония со стартовым складом и колонистами.
## Центр колонии — клетка рядом со столицей (столичная клетка остаётся свободной).
## В одиночной игре (один слот) — только одна колония в столичном секторе.
static func spawn_starting_settlements(world: WorldState, data: GameData) -> void:
	if world.planet == null:
		return
	var cap_sector: Sector = world.planet.capital_sector()
	if cap_sector == null:
		return
	var start: Dictionary = data.start_cfg()
	var stock: Dictionary = start.get("stock", {}) as Dictionary
	var colonists_count: int = int(start.get("colonists", 3))
	var colony_cell: Vector2i = _find_colony_cell(cap_sector, world.planet.capital_cell)
	if colony_cell.x < 0:
		return
	var first: bool = true
	for sl: Dictionary in world.slots:
		var pid: int = int(sl.get("player_id", 1))
		var colony: Colony = world.create_colony(pid, cap_sector.id, colony_cell)
		colony.fertility = float((data.colony_cfg("fertility", {}) as Dictionary).get("f_start", 0.5))
		# Стартовый склад — только первому слоту? Нет: каждый игрок получает свой склад (2.9).
		for key: Variant in stock.keys():
			colony.add_stock(String(key), float(stock[key]))
		colony.population = 1
		# Этап 6: сектор стартового поселения принадлежит его владельцу (граница фракции на карте).
		cap_sector.owner = pid
		_spawn_colonists(world, colony, cap_sector, colonists_count, first)
		first = false


## Свободная проходимая клетка рядом со столицей (по кольцам радиуса, детерминированно).
static func _find_colony_cell(sector: Sector, capital: Vector2i) -> Vector2i:
	for r: int in range(1, maxi(sector.width, sector.height)):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c: SectorCell = sector.cell_at(capital.x + dx, capital.y + dy)
				if c != null and c.passable and c.is_free():
					return Vector2i(c.x, c.y)
	return Vector2i(-1, -1)


## Колонисты колонии: на свободных клетках вокруг центра (детерминированный обход).
static func _spawn_colonists(world: WorldState, colony: Colony, sector: Sector, count: int, first: bool) -> void:
	# Первая колония ставит колонистов чуть в стороне от центра, чтобы центр колонии
	# остался доступен для прихода к складу.
	var placed: int = 0
	for r: int in range(1, maxi(sector.width, sector.height)):
		if placed >= count:
			break
		for dy: int in range(-r, r + 1):
			if placed >= count:
				break
			for dx: int in range(-r, r + 1):
				if placed >= count:
					break
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var spot: Vector2i = Vector2i(colony.cell.x + dx, colony.cell.y + dy)
				var c: SectorCell = sector.cell_at_vec(spot)
				if c == null or not c.passable or not c.is_free():
					continue
				var u: Unit = world.spawn_colonist(colony.owner, colony.sector_id, spot, GameData.get_instance(), placed)
				if u == null:
					continue
				u.colony_id = colony.id
				placed += 1
	if placed == 0:
		var u2: Unit = world.spawn_colonist(colony.owner, colony.sector_id, colony.cell, GameData.get_instance(), 0)
		if u2 != null:
			u2.colony_id = colony.id


static func create_simulation(world: WorldState, data: GameData = null) -> Simulation:
	var d: GameData = data if data != null else GameData.get_instance()
	return Simulation.new(world, d)
