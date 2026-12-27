class_name TestCore
extends RefCounted
## Тесты ядра этапа 1: ГПСЧ, генерация планеты, регенерация ресурсов, поиск пути,
## тик-цикл, команды и движение.
## Запуск: godot --headless --path . --script res://tests/run_tests.gd

const SEED_A: int = 20261225
const SEED_B: int = 777


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_rng() and ok
	ok = _test_planet_generation() and ok
	ok = _test_resource_regen() and ok
	ok = _test_pathfinding() and ok
	ok = _test_tick_loop() and ok
	ok = _test_commands_and_movement() and ok
	ok = _test_occupancy() and ok
	return ok


# ---------------------------------------------------------------- RNG

static func _test_rng() -> bool:
	var t: MiniTest = MiniTest.new("ГПСЧ (детерминизм)")
	var a: DetRng = DetRng.new(SEED_A)
	var b: DetRng = DetRng.new(SEED_A)
	var same_seq: bool = true
	for i: int in range(100):
		if a.next_u32() != b.next_u32():
			same_seq = false
	t.check(same_seq, "одинаковый seed даёт одинаковую последовательность")

	var c: DetRng = DetRng.new(SEED_A + 1)
	t.check(c.next_u32() != DetRng.new(SEED_A).next_u32(), "разные seed дают разные значения")

	var r: DetRng = DetRng.new(42)
	var in_range: bool = true
	for i: int in range(5000):
		var v: float = r.randf()
		if v < 0.0 or v >= 1.0:
			in_range = false
	t.check(in_range, "randf() в [0, 1)")

	var r2: DetRng = DetRng.new(42)
	var bounds_ok: bool = true
	for i: int in range(2000):
		var v: int = r2.randi_range(-3, 5)
		if v < -3 or v > 5:
			bounds_ok = false
	t.check(bounds_ok, "randi_range(-3, 5) в границах")

	var r3: DetRng = DetRng.new(99)
	var st: int = r3.get_state()
	var first: int = r3.next_u32()
	r3.set_state(st)
	t.equal(r3.next_u32(), first, "восстановление состояния продолжает последовательность")

	var r4: DetRng = DetRng.new(7)
	t.check(r4.pick_weighted([0.0, 0.0, 3.0]) == 2, "pick_weighted выбирает единственный ненулевой вес")

	# chance() и pick_weighted() обязаны брать случайность из своего потока, а не из глобального RNG.
	var w_a: DetRng = DetRng.new(SEED_A)
	var w_b: DetRng = DetRng.new(SEED_A)
	var same_chance: bool = true
	var same_pick: bool = true
	for i: int in range(200):
		if w_a.chance(0.5) != w_b.chance(0.5):
			same_chance = false
		if w_a.pick_weighted([1.0, 2.0, 3.0, 4.0]) != w_b.pick_weighted([1.0, 2.0, 3.0, 4.0]):
			same_pick = false
	t.check(same_chance, "chance() детерминирован при одинаковом seed")
	t.check(same_pick, "pick_weighted() детерминирован при одинаковом seed")
	var s_before: int = w_a.get_state()
	w_a.chance(0.5)
	t.check(w_a.get_state() != s_before, "chance() расходует собственный поток ГПСЧ")
	return t.finish()


# ---------------------------------------------------------------- Планета

static func _planet_fingerprint(p: Planet) -> int:
	# Хеш по всем значимым полям планеты (для проверки детерминизма).
	var h: int = 17
	h = h * 31 + p.seed_value
	h = h * 31 + p.columns * 100 + p.rows
	h = h * 31 + p.capital_sector_id
	h = h * 31 + p.capital_cell.x * 1000 + p.capital_cell.y
	for s: Sector in p.sectors:
		h = h * 31 + s.biome.hash()
		h = h * 31 + int(s.threat * 1000.0)
		for c: SectorCell in s.cells:
			h = h * 31 + c.terrain.hash()
			h = h * 31 + c.height
			h = h * 31 + int(c.passable)
			h = h * 31 + c.resource.hash()
			h = h * 31 + int(c.amount * 100.0)
			h = h * 31 + int(c.weight * 10.0)
	return h


static func _test_planet_generation() -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Генерация планеты")

	var p1: Planet = PlanetGenerator.generate(SEED_A, data)
	var p2: Planet = PlanetGenerator.generate(SEED_A, data)
	var p3: Planet = PlanetGenerator.generate(SEED_B, data)
	t.equal(_planet_fingerprint(p1), _planet_fingerprint(p2), "один seed => идентичная планета")
	t.check(_planet_fingerprint(p1) != _planet_fingerprint(p3), "разные seed => разные планеты")

	t.equal(p1.sectors.size(), data.sector_count(), "число секторов из конфига")
	t.equal(p1.width, data.sector_width(), "ширина сектора из конфига")
	t.equal(p1.height, data.sector_height(), "высота сектора из конфига")

	var biomes_ok: bool = true
	var cell_count_ok: bool = true
	var res_terrain_ok: bool = true
	var water_somewhere: bool = false
	var symmetric_neighbors: bool = true
	for s: Sector in p1.sectors:
		if data.biome_entry(s.biome).is_empty():
			biomes_ok = false
		if s.cells.size() != p1.width * p1.height:
			cell_count_ok = false
		for nb: int in s.neighbors:
			if not p1.get_sector(nb).neighbors.has(s.id):
				symmetric_neighbors = false
		for c: SectorCell in s.cells:
			if c.terrain == "water":
				water_somewhere = true
			if c.resource != "":
				var allowed: Array = data.resource_entry(c.resource).get("terrain", []) as Array
				if not allowed.has(c.terrain):
					res_terrain_ok = false
				if c.amount <= 0.0 or c.amount > c.max_amount:
					res_terrain_ok = false
	t.check(biomes_ok, "биом каждого сектора есть в biomes.json")
	t.check(cell_count_ok, "в каждом секторе width*height клеток")
	t.check(symmetric_neighbors, "соседство секторов симметрично")
	t.check(res_terrain_ok, "ресурсы только на допустимом рельефе, запас в (0, max]")
	t.check(water_somewhere, "на планете есть вода (непроходимая)")

	# Столица — в стороне от центра.
	var center: Vector2 = Vector2(float(p1.columns - 1) * 0.5, float(p1.rows - 1) * 0.5)
	var cap: Sector = p1.capital_sector()
	t.check(cap != null and cap.is_capital, "столичный сектор отмечен")
	if p1.columns * p1.rows > 1:
		t.check(Vector2(cap.grid_pos).distance_to(center) > 0.4, "столица не в центре сетки секторов")
	var cap_cell: SectorCell = cap.cell_at_vec(p1.capital_cell)
	t.check(cap_cell != null and cap_cell.passable and cap_cell.resource == "", "клетка столицы проходима и без ресурса")
	var cap_area_ok: bool = true
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var n: SectorCell = cap.cell_at(p1.capital_cell.x + dx, p1.capital_cell.y + dy)
			if n == null or not n.passable:
				cap_area_ok = false
	t.check(cap_area_ok, "вокруг столицы проходимая площадка 3x3")
	t.check(cap.total_resource("wood") > 0.0, "в столичном секторе есть дерево")
	t.check(cap.total_resource("iron") > 0.0, "в столичном секторе есть железо")

	# Базовые запасы согласованы с содержимым клеток.
	var base_ok: bool = true
	for s: Sector in p1.sectors:
		for res_id: String in data.resource_ids():
			if absf(float(s.base_resources.get(res_id, 0.0)) - s.total_resource(res_id)) > 0.001:
				base_ok = false
	t.check(base_ok, "base_resources совпадают с суммой по клеткам")
	return t.finish()


# ---------------------------------------------------------------- Регенерация

static func _make_flat_sector(w: int, h: int) -> Sector:
	var s: Sector = Sector.new()
	s.width = w
	s.height = h
	s.biome = "plains"
	for y: int in range(h):
		for x: int in range(w):
			var c: SectorCell = SectorCell.new()
			c.x = x
			c.y = y
			c.terrain = "land"
			c.height = 1
			c.passable = true
			s.cells.append(c)
	return s


static func _make_world_with(sector: Sector) -> WorldState:
	var p: Planet = Planet.new()
	p.columns = 1
	p.rows = 1
	p.width = sector.width
	p.height = sector.height
	p.sectors.append(sector)
	p.capital_sector_id = 0
	var w: WorldState = WorldState.new()
	w.planet = p
	w.rng = DetRng.new(SEED_A)
	return w


static func _test_resource_regen() -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Восстановление ресурсов")

	# Формула P = min(1, p_base * m * (1 - N/N_max)).
	t.near(ResourceRegenSystem.regen_probability(0.05, 1.0, 0.0, 20.0), 0.05, 1e-6, "пустая клетка: P = p_base * m")
	t.near(ResourceRegenSystem.regen_probability(0.05, 4.0, 0.0, 20.0), 0.2, 1e-6, "богатая жила: m=4 умножает P")
	t.near(ResourceRegenSystem.regen_probability(0.05, 1.0, 10.0, 20.0), 0.025, 1e-6, "половина запаса => половина P")
	t.near(ResourceRegenSystem.regen_probability(0.05, 1.0, 20.0, 20.0), 0.0, 1e-6, "полный запас => P = 0")
	t.near(ResourceRegenSystem.regen_probability(5.0, 4.0, 0.0, 20.0), 1.0, 1e-6, "P ограничена единицей")
	t.near(ResourceRegenSystem.regen_probability(0.05, 1.0, 25.0, 20.0), 0.0, 1e-6, "переполнение не даёт отрицательной P")

	# Лесной цикл: дерево — КОНЕЧНЫЙ ресурс (finite): опустошённая роща не восстанавливается
	# и заново не появляется, полная клетка не переполняется.
	var wood_entry: Dictionary = data.resource_entry("wood")
	t.equal(String(wood_entry.get("kind", "")), "finite", "wood в resources.json — конечный ресурс (kind finite)")
	t.near(float(wood_entry.get("p_base", 1.0)), 0.0, 1e-9, "wood: p_base = 0 (роща не восстанавливается)")
	t.near(float(wood_entry.get("regen_amount", 1.0)), 0.0, 1e-9, "wood: regen_amount = 0")
	t.near(float(wood_entry.get("spawn_chance", 1.0)), 0.0, 1e-9, "wood: spawn_chance = 0 (новые рощи не спавнятся)")
	var sector: Sector = _make_flat_sector(8, 8)
	var wood_cell: SectorCell = sector.cell_at(1, 1)
	wood_cell.resource = "wood"
	wood_cell.max_amount = 4.0
	wood_cell.amount = 0.0
	wood_cell.weight = 4.0
	wood_cell.terrain = "forest"
	var full_cell: SectorCell = sector.cell_at(2, 2)
	full_cell.resource = "wood"
	full_cell.max_amount = 3.0
	full_cell.amount = 3.0
	var world: WorldState = _make_world_with(sector)
	var regen: ResourceRegenSystem = ResourceRegenSystem.new(data)
	for i: int in range(400):
		regen.run_cycle(world)
	var wcell: SectorCell = sector.cell_at(1, 1)
	t.near(wcell.amount, 0.0, 1e-6, "опустошённая роща дерева НЕ восстанавливается — лес конечен")
	t.check(not wcell.has_resource(), "истощённая роща остаётся пустой точкой (amount == 0)")
	t.check(wcell.amount <= wcell.max_amount, "запас дерева не превышает максимум")
	t.near(sector.cell_at(2, 2).amount, 3.0, 1e-6, "полная клетка не переполняется")
	var empty_wood: int = 0
	for c: SectorCell in sector.cells:
		if c.resource == "wood" and c != wcell and c != sector.cell_at(2, 2):
			empty_wood += 1
	t.equal(empty_wood, 0, "дерево не появляется заново на других клетках")

	# Железо: конечный ресурс, не уходит в минус, жилы могут появиться заново.
	var sector2: Sector = _make_flat_sector(10, 10)
	var iron_cell: SectorCell = sector2.cell_at(0, 0)
	iron_cell.resource = "iron"
	iron_cell.max_amount = 40.0
	iron_cell.amount = 1.0
	iron_cell.weight = 4.0
	iron_cell.terrain = "land"
	var world2: WorldState = _make_world_with(sector2)
	var regen2: ResourceRegenSystem = ResourceRegenSystem.new(data)
	var negative: bool = false
	var appeared_iron: bool = false
	var never_exceeds: bool = true
	for i: int in range(1200):
		regen2.run_cycle(world2)
		for c: SectorCell in sector2.cells:
			if c.amount < 0.0:
				negative = true
			if c.amount > c.max_amount:
				never_exceeds = false
			if c.resource == "iron" and c != sector2.cell_at(0, 0):
				appeared_iron = true
		# Медленная выработка: 1 единица за 200 циклов (0.005/цикл) — меньше скорости восстановления
		# при m=4 (до 0.016/цикл при пустой клетке), поэтому жила должна держать запас.
		if i % 200 == 0:
			sector2.cell_at(0, 0).take_resource(1.0)
	t.check(not negative, "запас конечных ресурсов никогда не отрицателен")
	t.check(never_exceeds, "запас не превышает максимум клетки")
	t.check(appeared_iron, "новые жилы железа появляются с малой вероятностью")
	t.check(regen2.last_cycle_spawned >= 0, "счётчик появлений корректен")

	# Металлы заблокированы до открытия технологии.
	var sector3: Sector = _make_flat_sector(8, 8)
	var metal_cell: SectorCell = sector3.cell_at(3, 3)
	metal_cell.terrain = "hills"
	metal_cell.resource = "metal"
	metal_cell.max_amount = 24.0
	metal_cell.amount = 1.0
	metal_cell.weight = 4.0
	var world3: WorldState = _make_world_with(sector3)
	var regen3: ResourceRegenSystem = ResourceRegenSystem.new(data)
	for i: int in range(400):
		regen3.run_cycle(world3)
	metal_cell = sector3.cell_at(3, 3)
	t.near(metal_cell.amount, 1.0, 1e-6, "металлы не восстанавливаются без технологии")
	t.check(not world3.is_resource_unlocked("metal", data), "металлы закрыты технологией по умолчанию")
	world3.unlock_tech("metallurgy")
	var before: float = metal_cell.amount
	for i: int in range(1200):
		regen3.run_cycle(world3)
	t.check(sector3.cell_at(3, 3).amount > before, "после технологии металлы восстанавливаются")

	# take_resource не уходит в минус.
	var cell: SectorCell = SectorCell.new()
	cell.amount = 2.0
	cell.max_amount = 5.0
	var taken: float = cell.take_resource(10.0)
	t.near(taken, 2.0, 1e-6, "take_resource возвращает фактически взятое")
	t.near(cell.amount, 0.0, 1e-6, "запас после выработки равен нулю, не отрицателен")

	# Детерминизм регенерации на полной планете: два мира с одним seed => одинаковые запасы.
	var w_a: WorldState = GameBootstrap.create_world(SEED_A, data)
	var w_b: WorldState = GameBootstrap.create_world(SEED_A, data)
	ResourceRegenSystem.new(data).run_cycle(w_a)
	ResourceRegenSystem.new(data).run_cycle(w_b)
	t.check(
		absf(w_a.planet.total_resource("wood") - w_b.planet.total_resource("wood")) < 1e-6
		and absf(w_a.planet.total_resource("iron") - w_b.planet.total_resource("iron")) < 1e-6,
		"регенерация детерминирована при одинаковом seed")
	return t.finish()


# ---------------------------------------------------------------- Поиск пути

static func _sector_with_walls(w: int, h: int) -> Sector:
	var s: Sector = _make_flat_sector(w, h)
	return s


static func _set_blocked(s: Sector, x: int, y: int) -> void:
	var c: SectorCell = s.cell_at(x, y)
	c.passable = false
	c.terrain = "water"
	c.height = 0


static func _check_path_valid(s: Sector, start: Vector2i, goal: Vector2i, path: Array[Vector2i], diagonal: bool = true) -> bool:
	if path.is_empty():
		return start == goal
	if path[path.size() - 1] != goal:
		return false
	var prev: Vector2i = start
	for p: Vector2i in path:
		var c: SectorCell = s.cell_at_vec(p)
		if c == null or not c.passable:
			return false
		var dx: int = absi(p.x - prev.x)
		var dy: int = absi(p.y - prev.y)
		if dx > 1 or dy > 1 or (dx == 0 and dy == 0):
			return false
		if not diagonal and dx + dy != 1:
			return false
		prev = p
	return true


static func _test_pathfinding() -> bool:
	var t: MiniTest = MiniTest.new("Поиск пути (A*)")
	var opts: Dictionary = {"max_climb": 99, "climb_cost_penalty": 0.0, "diagonal": true}

	# 1) Прямой путь по пустой сетке.
	var s: Sector = _sector_with_walls(10, 10)
	var path: Array[Vector2i] = Pathfinder.find_path(s, Vector2i(0, 0), Vector2i(5, 0), opts)
	t.equal(path.size(), 5, "путь по прямой длиной 5")
	t.check(_check_path_valid(s, Vector2i(0, 0), Vector2i(5, 0), path), "путь валиден")

	# 2) Стена с проходом: путь обходит стену.
	var s2: Sector = _sector_with_walls(10, 10)
	for y: int in range(0, 9):
		_set_blocked(s2, 5, y)
	# проход только в (5, 9)
	var p2: Array[Vector2i] = Pathfinder.find_path(s2, Vector2i(2, 2), Vector2i(8, 2), opts)
	t.check(not p2.is_empty(), "путь вокруг стены с проходом найден")
	t.check(_check_path_valid(s2, Vector2i(2, 2), Vector2i(8, 2), p2), "путь вокруг стены валиден")
	t.check(p2.has(Vector2i(5, 9)), "путь проходит через единственный проход")
	var blocked_hits: int = 0
	for p: Vector2i in p2:
		if not s2.cell_at_vec(p).passable:
			blocked_hits += 1
	t.equal(blocked_hits, 0, "путь не проходит через препятствия")

	# 3) Полностью отрезанная область.
	var s3: Sector = _sector_with_walls(10, 10)
	for x: int in range(0, 10):
		_set_blocked(s3, x, 5)
	var res3: Dictionary = Pathfinder.find_path_result(s3, Vector2i(2, 2), Vector2i(2, 8), opts)
	t.equal(bool(res3.get("found", true)), false, "недостижимая цель: found = false")
	t.equal((res3.get("path", [1]) as Array).size(), 0, "недостижимая цель: пустой путь")

	# 4) Цель — препятствие или занятая клетка.
	var s4: Sector = _sector_with_walls(6, 6)
	_set_blocked(s4, 3, 3)
	t.check(Pathfinder.find_path(s4, Vector2i(0, 0), Vector2i(3, 3), opts).is_empty(), "цель-препятствие недостижима")
	s4.cell_at(4, 4).occupant_id = 7
	s4.cell_at(4, 4).occupant_kind = "unit"
	t.check(Pathfinder.find_path(s4, Vector2i(0, 0), Vector2i(4, 4), opts).is_empty(), "занятая цель без разрешения недостижима")
	var occ_opts: Dictionary = opts.duplicate()
	occ_opts["allow_occupied_goal"] = true
	t.check(not Pathfinder.find_path(s4, Vector2i(0, 0), Vector2i(4, 4), occ_opts).is_empty(), "занятая цель с allow_occupied_goal достижима")

	# 5) Не срезать углы препятствий по диагонали.
	var s5: Sector = _sector_with_walls(6, 6)
	_set_blocked(s5, 1, 0)
	_set_blocked(s5, 0, 1)
	var p5: Array[Vector2i] = Pathfinder.find_path(s5, Vector2i(0, 0), Vector2i(1, 1), {"max_climb": 99, "diagonal": true})
	t.check(p5.is_empty(), "диагональ между двумя препятствиями запрещена (угол не срезается)")

	# 6) Перепад высот: обрыв непроходим при max_climb = 1.
	var s6: Sector = _sector_with_walls(8, 8)
	for x: int in range(0, 8):
		for y: int in range(4, 8):
			# Плато высотой 3, всё остальное — 1: обрыв 1 -> 3 (перепад 2).
			s6.cell_at(x, y).height = 3
	var climb_path: Array[Vector2i] = Pathfinder.find_path(s6, Vector2i(1, 1), Vector2i(1, 6), {"max_climb": 1, "diagonal": true})
	t.check(climb_path.is_empty(), "перепад высот 2 при max_climb=1 непроходим")
	var climb_path2: Array[Vector2i] = Pathfinder.find_path(s6, Vector2i(1, 1), Vector2i(1, 6), {"max_climb": 2, "diagonal": true})
	t.check(not climb_path2.is_empty(), "перепад высот 2 при max_climb=2 проходим")
	t.check(_check_path_valid(s6, Vector2i(1, 1), Vector2i(1, 6), climb_path2), "путь с подъёмом валиден")

	# 7) Плавный склон: ступеньки по 1 клетке проходимы при max_climb = 1.
	var s7: Sector = _sector_with_walls(8, 8)
	for x: int in range(0, 8):
		for y: int in range(2, 4):
			s7.cell_at(x, y).height = 2
		for y: int in range(4, 6):
			s7.cell_at(x, y).height = 3
		for y: int in range(6, 8):
			s7.cell_at(x, y).height = 4
	var slope_path: Array[Vector2i] = Pathfinder.find_path(s7, Vector2i(0, 0), Vector2i(0, 7), {"max_climb": 1, "diagonal": true})
	t.check(not slope_path.is_empty(), "плавный склон (ступени по 1) проходим при max_climb=1")

	# 8) Старт == цель.
	var s8: Sector = _sector_with_walls(4, 4)
	var res8: Dictionary = Pathfinder.find_path_result(s8, Vector2i(2, 2), Vector2i(2, 2), opts)
	t.check(bool(res8.get("found", false)) and (res8.get("path", [1]) as Array).is_empty(), "старт == цель: найден пустой путь")

	# 9) Выход за границы и старт на препятствии.
	t.check(Pathfinder.find_path(s8, Vector2i(-1, 0), Vector2i(2, 2), opts).is_empty(), "старт вне сетки => нет пути")
	t.check(Pathfinder.find_path(s8, Vector2i(0, 0), Vector2i(9, 9), opts).is_empty(), "цель вне сетки => нет пути")
	_set_blocked(s8, 0, 0)
	t.check(Pathfinder.find_path(s8, Vector2i(0, 0), Vector2i(2, 2), opts).is_empty(), "старт на препятствии => нет пути")

	# 10) Ортогональный режим (без диагоналей).
	var s10: Sector = _sector_with_walls(8, 8)
	var p10: Array[Vector2i] = Pathfinder.find_path(s10, Vector2i(0, 0), Vector2i(3, 3), {"max_climb": 99, "diagonal": false})
	t.check(_check_path_valid(s10, Vector2i(0, 0), Vector2i(3, 3), p10, false), "ортогональный путь валиден")
	t.equal(p10.size(), 6, "ортогональный путь (0,0)->(3,3) длиной 6")

	# 11) Лабиринт на реальной планете: путь корректен и не пуст (если цель достижима).
	var data: GameData = GameData.get_instance()
	var world: WorldState = GameBootstrap.create_world(SEED_A, data)
	var cap_sector: Sector = world.planet.capital_sector()
	var start: Vector2i = world.planet.capital_cell
	var reachable: int = 0
	var valid: bool = true
	for y: int in range(0, cap_sector.height, 3):
		for x: int in range(0, cap_sector.width, 3):
			var goal: Vector2i = Vector2i(x, y)
			var gc: SectorCell = cap_sector.cell_at_vec(goal)
			if not gc.passable:
				continue
			var p: Array[Vector2i] = Pathfinder.find_path(cap_sector, start, goal, {"max_climb": 1, "diagonal": true})
			if not p.is_empty():
				reachable += 1
				if not _check_path_valid(cap_sector, start, goal, p):
					valid = false
				for i: int in range(1, p.size()):
					var a: SectorCell = cap_sector.cell_at_vec(p[i - 1])
					var b: SectorCell = cap_sector.cell_at_vec(p[i])
					if absi(a.height - b.height) > 1:
						valid = false
	t.check(reachable > 10, "на реальной планете из столицы достижимо много клеток")
	t.check(valid, "все пути на реальной планете валидны по проходимости и высоте")

	# 12) Стоимость подъёма: при равных вариантах путь идёт по низу, а не по хребту.
	var s12: Sector = _sector_with_walls(5, 3)
	for x: int in range(0, 5):
		s12.cell_at(x, 0).height = 2
		s12.cell_at(x, 2).height = 2
	var p12: Array[Vector2i] = Pathfinder.find_path(s12, Vector2i(0, 1), Vector2i(4, 1), {"max_climb": 1, "climb_cost_penalty": 0.5, "diagonal": true})
	t.equal(p12.size(), 4, "прямой путь по низу длиной 4")
	return t.finish()


# ---------------------------------------------------------------- Тик-цикл

class OrderProbeSystem:
	extends SimSystem
	var log: Array[String] = []
	var name_tag: String = ""


	func _init(tag: String, p_log: Array[String]) -> void:
		name_tag = tag
		log = p_log


	func system_name() -> String:
		return name_tag


	func tick(world: WorldState, _dt: float) -> void:
		log.append("%s@%d" % [name_tag, world.tick])


static func _test_tick_loop() -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Тик-цикл")

	var world: WorldState = GameBootstrap.create_world(SEED_A, data)
	var sim: Simulation = GameBootstrap.create_simulation(world, data)
	var names: Array[String] = []
	for sys: SimSystem in sim.systems:
		names.append(sys.system_name())
	# Наполнение мира: WildlifeSystem идёт после расписания (успевает обработать свежий
	# приказ охоты) и до добычи (ягоды/переноска — в GatherSystem).
	# v17: последней идёт squad (автосбор отряда через 5 с стоянки) — видит итоговые приказы тика.
	var expected_names: Array[String] = ["resources", "movement", "needs", "schedule", "wildlife", "gather", "skills", "combat", "construction", "production", "research", "colonies", "squad"]
	t.equal(names, expected_names, "порядок систем: ресурсы, движение, потребности, расписание, дикая природа, добыча, навыки, бой, стройка, производство, исследования, колонии, автосбор отряда")

	# Вызов систем в фиксированном порядке внутри одного тика.
	var probe_world: WorldState = WorldState.new()
	var probe_sim: Simulation = Simulation.new(probe_world, data)
	var log: Array[String] = []
	probe_sim.systems.clear()
	probe_sim.systems.append(OrderProbeSystem.new("a", log))
	probe_sim.systems.append(OrderProbeSystem.new("b", log))
	probe_sim.systems.append(OrderProbeSystem.new("c", log))
	probe_sim.step(0.1)
	probe_sim.step(0.1)
	var expected_log: Array[String] = ["a@1", "b@1", "c@1", "a@2", "b@2", "c@2"]
	t.equal(log, expected_log, "системы вызываются в порядке регистрации каждый тик")

	# Счётчик тиков и аккумулятор времени (каждая проверка — на свежей симуляции).
	var w2: WorldState = GameBootstrap.create_world(SEED_A, data)
	var s2: Simulation = GameBootstrap.create_simulation(w2, data)
	t.equal(s2.advance(0.06, 1.0), 0, "меньше тика не запускает тик")
	t.equal(s2.advance(0.06, 1.0), 1, "накопление 0.12 c даёт ровно 1 тик")
	t.equal(w2.tick, 1, "счётчик тиков увеличился")
	t.equal(s2.advance(1.0, 1.0), 5, "за кадр выполняется не более max_ticks_per_frame тиков")

	var w2c: WorldState = GameBootstrap.create_world(SEED_A, data)
	var s2c: Simulation = GameBootstrap.create_simulation(w2c, data)
	t.equal(s2c.advance(0.0, 1.0), 0, "нулевой кадр не даёт тиков")

	var w2b: WorldState = GameBootstrap.create_world(SEED_A, data)
	var s2b: Simulation = GameBootstrap.create_simulation(w2b, data)
	t.equal(s2b.advance(1.0, 0.0), 0, "на паузе (speed=0) тиков нет")
	t.equal(s2b.advance(0.2, 2.0), 4, "speed=2 удваивает число тиков (0.2 c -> 4 тика)")
	t.equal(s2b.advance(0.2, 0.5), 1, "speed=0.5 уменьшает число тиков вдвое (0.1 c -> 1 тик)")

	# Цикл ресурсов привязан к тикам.
	var w3: WorldState = GameBootstrap.create_world(SEED_A, data)
	var s3: Simulation = GameBootstrap.create_simulation(w3, data)
	var tick_dt: float = 1.0 / float(data.tick_rate())
	for i: int in range(int((data.config.get("resources", {}) as Dictionary).get("regen_cycle_ticks", 50))):
		s3.step(tick_dt)
	t.equal(w3.tick, int((data.config.get("resources", {}) as Dictionary).get("regen_cycle_ticks", 50)), "тиков ровно столько, сколько задано")

	# Часы: пауза и скорость.
	var clock: GameClock = GameClock.new()
	t.near(clock.effective_speed(), 1.0, 1e-6, "стартовая скорость 1.0")
	clock.toggle_pause()
	t.near(clock.effective_speed(), 0.0, 1e-6, "пауза даёт скорость 0")
	clock.toggle_pause()
	t.near(clock.cycle_speed(), 2.0, 1e-6, "cycle_speed переключает скорость")
	return t.finish()


# ---------------------------------------------------------------- Команды и движение

static func _test_commands_and_movement() -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Команды и движение")

	var world: WorldState = GameBootstrap.create_world(SEED_A, data)
	var sim: Simulation = GameBootstrap.create_simulation(world, data)
	# Процессор сессии — тот же, что использует шаг 0 тика (команды идут через транспорт).
	var cmds: CommandProcessor = sim.commands
	var tick_dt0: float = 1.0 / float(data.tick_rate())
	var sector: Sector = world.planet.capital_sector()
	var start: Vector2i = world.planet.capital_cell

	# Найдём рядом со столицей свободную проходимую клетку-цель.
	var goal: Vector2i = Vector2i(-1, -1)
	for y: int in range(sector.height):
		for x: int in range(sector.width):
			var c: SectorCell = sector.cell_at(x, y)
			if x == start.x and y == start.y:
				continue
			if c.passable and c.is_free() and c.height == sector.cell_at_vec(start).height:
				var test_res: Dictionary = Pathfinder.find_path_result(sector, start, Vector2i(x, y), {"max_climb": 1, "allow_occupied_goal": true})
				if bool(test_res.get("found", false)) and (test_res.get("path", []) as Array).size() >= 3:
					goal = Vector2i(x, y)
		if goal.x >= 0:
			break
	if goal.x < 0:
		# Запасной вариант: плоская искусственная карта.
		sector = _make_flat_sector(10, 10)
		world.planet.sectors[0] = sector
		world.planet.capital_sector_id = 0
		start = Vector2i(1, 1)
		goal = Vector2i(8, 8)

	var unit: Unit = world.spawn_unit(1, sector.id, start)
	t.equal(sector.cell_at_vec(start).occupant_id, unit.id, "юнит занимает клетку при спавне")

	# Команда движения через слой команд: enqueue -> транспорт -> CommandQueue мира ->
	# исполнение на execute_tick = issued_tick + input_delay (шаг 0 тика, раздел 2.2).
	var move_cmd: Command = Command.make_move(1, [unit.id], goal)
	cmds.enqueue(move_cmd)
	t.check(not unit.is_moving(), "команда не исполняется в момент нажатия")
	t.equal(move_cmd.execute_tick, move_cmd.issued_tick + int(data.input_delay()), "execute_tick = issued_tick + input_delay")
	for i: int in range(int(data.input_delay())):
		sim.step(tick_dt0)
	t.check(unit.is_moving(), "после execute_tick юнит имеет путь")
	t.check(bool(cmds.last_result.get("ok", false)), "команда движения принята")

	# Нельзя командовать чужими юнитами.
	var bad: Dictionary = cmds.execute(Command.make_move(99, [unit.id], goal))
	t.check(not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "not_owner", "чужие юниты: отказ 'not_owner'")

	# Команды будущих этапов возвращают явный отказ, а не падают.
	var attack_res: Dictionary = cmds.execute(Command.make_attack(1, [unit.id], 0))
	t.check(not bool(attack_res.get("ok", true)), "ATTACK на этапе 1 отклоняется")

	# Движение до цели.
	var tick_dt: float = 1.0 / float(data.tick_rate())
	var ticks_used: int = 0
	var left_start: bool = false
	var occupied_ok: bool = true
	while unit.is_moving() and ticks_used < 2000:
		sim.step(tick_dt)
		ticks_used += 1
		if unit.cell != start:
			left_start = true
			if sector.cell_at_vec(start).unit_ids.has(unit.id):
				occupied_ok = false
		var cur: SectorCell = sector.cell_at_vec(unit.cell)
		if not cur.unit_ids.has(unit.id):
			occupied_ok = false
	t.equal(unit.cell, goal, "юнит дошёл до цели")
	t.check(left_start, "юнит покинул стартовую клетку")
	t.check(occupied_ok, "занятость клеток согласована с позицией юнита на каждом тике")
	t.check(ticks_used < 2000, "движение завершилось за разумное время")

	# Стоп-команда.
	var before_stop: int = unit.cell.x * 100 + unit.cell.y
	cmds.execute(Command.make_move(1, [unit.id], start))
	t.check(unit.is_moving(), "повторный приказ движения принят")
	var stop_res: Dictionary = cmds.execute(Command.make_stop(1, [unit.id]))
	t.check(bool(stop_res.get("ok", false)) and not unit.is_moving(), "STOP снимает приказ")
	sim.step(tick_dt)
	t.equal(unit.cell.x * 100 + unit.cell.y, before_stop, "после STOP юнит не двигается")

	# Блокировка клеток: юнит не входит в занятую клетку и ждёт.
	var s2: Sector = _make_flat_sector(6, 6)
	var w2: WorldState = WorldState.new()
	w2.planet = Planet.new()
	w2.planet.width = 6
	w2.planet.height = 6
	w2.planet.columns = 1
	w2.planet.rows = 1
	w2.planet.sectors.append(s2)
	w2.planet.capital_sector_id = 0
	w2.planet.capital_cell = Vector2i(0, 0)
	var sim2: Simulation = Simulation.new(w2, data)
	var a: Unit = w2.spawn_unit(1, 0, Vector2i(0, 0))
	var b: Unit = w2.spawn_unit(1, 0, Vector2i(2, 0))
	t.check(sim2.movement.issue_move(w2, a, Vector2i(2, 0)), "путь в занятую цель разрешён (allow_occupied_goal)")
	t.check(sim2.movement.issue_move(w2, b, Vector2i(4, 0)), "второй юнит получает путь")
	var collision_ok: bool = true
	for i: int in range(400):
		sim2.step(tick_dt)
		if a.cell == b.cell:
			collision_ok = false
	t.check(collision_ok, "юниты никогда не стоят в одной клетке")
	t.check(a.cell != Vector2i(2, 0) or b.cell != Vector2i(2, 0), "клетки юнитов различаются")

	# Приказ по недостижимой цели: отказ, юнит не теряет путь.
	var s3: Sector = _sector_with_walls(6, 6)
	var w3: WorldState = WorldState.new()
	w3.planet = Planet.new()
	w3.planet.width = 6
	w3.planet.height = 6
	w3.planet.columns = 1
	w3.planet.rows = 1
	w3.planet.sectors.append(s3)
	w3.planet.capital_sector_id = 0
	var sim3: Simulation = Simulation.new(w3, data)
	var cmds3: CommandProcessor = sim3.commands
	var u3: Unit = w3.spawn_unit(1, 0, Vector2i(0, 0))
	for x: int in range(0, 6):
		_set_blocked(s3, x, 3)
	var res3: Dictionary = cmds3.execute(Command.make_move(1, [u3.id], Vector2i(5, 5)))
	t.check(not bool(res3.get("ok", true)) and String(res3.get("reason", "")) == "unreachable", "недостижимая цель: отказ 'unreachable'")
	t.check(not u3.is_moving(), "после отказа юнит стоит на месте")

	# Сериализация команды.
	var c: Command = Command.make_move(1, [5, 6], Vector2i(3, 4))
	var c2: Command = Command.from_dict(c.to_dict())
	t.equal(c2.type, Command.MOVE, "round-trip команды: тип")
	t.equal(c2.target_cell, Vector2i(3, 4), "round-trip команды: клетка")
	var expected_ids: Array[int] = [5, 6]
	t.equal(c2.unit_ids, expected_ids, "round-trip команды: отряд")

	# Удаление юнита освобождает его клетку; повторное удаление безопасно.
	w3.remove_unit(u3)
	t.check(s3.cell_at_vec(Vector2i(0, 0)).is_free(), "после удаления клетка юнита свободна")
	w3.remove_unit(u3)
	t.check(not w3.units.has(u3.id), "юнит удалён из мира")
	return t.finish()


# ---------------------------------------------------------------- Занятость клеток (этап 3)

## Этап 3: в клетке стоит не больше одного юнита. Ожидание занятой клетки (blocked_ticks),
## обход через pathfinding.blocked_ticks тиков, остановка рядом с занятой целью,
## коридор без обхода (причина в журнале решений) и перенос основателя FOUND_SETTLEMENT.
static func _test_occupancy() -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Занятость клеток: ожидание, обход, основатель")
	var tick_dt: float = 1.0 / float(data.tick_rate())

	t.equal(data.blocked_ticks(), 3, "config.json -> pathfinding.blocked_ticks == 3")

	# 1. Занятая цель: юнит ждёт, потом останавливается в соседней клетке, не входя в занятую.
	var s1: Sector = _make_flat_sector(6, 6)
	var w1: WorldState = _make_world_with(s1)
	var sim1: Simulation = Simulation.new(w1, data)
	var a: Unit = w1.spawn_unit(1, 0, Vector2i(0, 0))
	var b: Unit = w1.spawn_unit(1, 0, Vector2i(2, 0))
	t.check(sim1.movement.issue_move(w1, a, Vector2i(2, 0)), "путь в занятую цель разрешён")
	var waited_seen: bool = false
	var into_occupied: bool = false
	var share_bad: bool = false
	for i: int in range(120):
		sim1.step(tick_dt)
		if a.blocked_ticks > 0:
			waited_seen = true
		if a.cell == Vector2i(2, 0) or s1.cell_at_vec(Vector2i(2, 0)).occupant_id != b.id:
			into_occupied = true
		if a.cell == b.cell:
			share_bad = true
	t.check(not waited_seen, "при вместимости 10 второй юнит не ждёт у занятой клетки")
	t.check(into_occupied, "юнит входит в клетку с другим колонистом и не вытесняет владельца")
	t.check(share_bad, "два юнита могут стоять в одном гексе")
	t.check(a.cell == Vector2i(2, 0), "юнит дошёл до общей клетки")
	t.check(not a.is_moving(), "после прибытия путь пуст")
	t.check(not w1.decision_log.last_for_unit(a.id).contains("остаюсь рядом"), "сообщения об ожидании у цели нет")
	var shared: SectorCell = s1.cell_at_vec(a.cell)
	t.check(shared.unit_ids.has(a.id) and shared.unit_ids.has(b.id) and shared.unit_ids.size() == 2, "оба юнита учтены в клетке")
	t.equal(shared.occupant_id, b.id, "первый пришедший остаётся главным occupant_id")
	# v16: заполняем клетку до 10: 11-й не входит, пока место не освободится.
	var cap_cell: SectorCell = _make_flat_sector(2, 2).cell_at(0, 0)
	t.equal(data.max_units_per_cell(), 10, "config.json: max_units_per_cell == 10")
	t.equal(SectorCell.MAX_UNITS_PER_CELL, 10, "SectorCell.MAX_UNITS_PER_CELL == 10")
	for k: int in range(1, 11):
		cap_cell.add_unit(k)
	t.check(not cap_cell.can_unit_enter() and not cap_cell.add_unit(11), "11-й юнит не входит в заполненный гекс (10)")
	cap_cell.remove_unit(1)
	t.check(cap_cell.can_unit_enter() and cap_cell.add_unit(11), "после ухода одного место для 11-го освобождается")
	# Здание и юниты сосуществуют: в здание можно войти, оно не вытесняется.
	var bld: SectorCell = _make_flat_sector(2, 2).cell_at(0, 0)
	bld.occupant_id = 77
	bld.occupant_kind = "building"
	t.check(bld.add_unit(5) and bld.occupant_kind == "building" and bld.occupant_id == 77, "юнит входит в клетку со зданием, здание остаётся occupant")
	bld.remove_unit(5)
	t.check(bld.occupant_id == 77 and bld.occupant_kind == "building", "после выхода из здания юнитов нет, здание на месте")

	# 2. Коридор без обхода: юнит ждёт перед занятой клеткой и пишет причину в журнал.
	var s2: Sector = _make_flat_sector(5, 3)
	for x: int in range(0, 5):
		_set_blocked(s2, x, 0)
		_set_blocked(s2, x, 2)
	var w2: WorldState = _make_world_with(s2)
	var sim2: Simulation = Simulation.new(w2, data)
	var c1: Unit = w2.spawn_unit(1, 0, Vector2i(0, 1))
	t.check(sim2.movement.issue_move(w2, c1, Vector2i(4, 1)), "коридор: путь найден")
	# Второй юнит встаёт в коридор уже после выдачи приказа — обхода нет.
	# v16: заполняем клетку до лимита 10 (c2 + 9 = 10), чтобы она стала непроходимой.
	var c2: Unit = w2.spawn_unit(1, 0, Vector2i(2, 1))
	for extra: int in range(9):
		w2.spawn_unit(1, 0, Vector2i(2, 1))
	# Сначала юнит доходит до клетки (1;1) перед занятой, затем ждёт и не входит в неё.
	var reach: int = 0
	while c1.cell != Vector2i(1, 1) and reach < 60:
		sim2.step(tick_dt)
		reach += 1
	t.check(c1.cell == Vector2i(1, 1), "коридор: юнит дошёл до клетки перед занятой")
	var max_blocked: int = 0
	var stayed: bool = true
	for i: int in range(60):
		sim2.step(tick_dt)
		max_blocked = maxi(max_blocked, c1.blocked_ticks)
		if c1.cell != Vector2i(1, 1):
			stayed = false
	t.check(stayed, "коридор: юнит ждёт прибытия в клетку (1;1), не входя в занятую")
	t.check(max_blocked >= 1 and max_blocked <= data.blocked_ticks(), "коридор: счётчик ожидания ограничен blocked_ticks")
	t.check(w2.decision_log.last_for_unit(c1.id).contains("обхода нет"), "коридор: в журнале — «обхода нет»")
	t.equal(s2.cell_at_vec(Vector2i(1, 1)).occupant_id, c1.id, "коридор: клетка ожидания занята юнитом")
	t.equal(s2.cell_at_vec(Vector2i(2, 1)).occupant_id, c2.id, "коридор: владелец занятой клетки не изменился")

	# 3. FOUND_SETTLEMENT переносит основателя: старая клетка свободна, новая занята им.
	var session: GameSession = GameSession.new(SEED_A, data, [])
	var w3: WorldState = session.world
	# Новый старт: склад пуст, поэтому для проверки механики FOUND_SETTLEMENT
	# явно выдаём ресурсы (сама механика не менялась).
	for c_start: Colony in w3.colonies_of(1):
		c_start.add_stock("wood", 100.0)
		c_start.add_stock("iron", 50.0)
	var far: int = -1
	for sec: Sector in w3.planet.sectors:
		if w3.colony_in_sector(sec.id) != null or sec.owner != 0:
			continue
		if w3.settlement_distance(1, sec.id) >= 2:
			far = sec.id
			break
	t.check(far >= 0, "на планете есть свободный сектор на расстоянии >= 2")
	if far >= 0:
		var founder: Unit = null
		for u: Unit in w3.units_in_sector(w3.planet.capital_sector_id, 1):
			if u.is_colonist():
				founder = u
				break
		t.check(founder != null, "в столичном секторе есть колонист-основатель")
		if founder != null:
			var old_sector: Sector = w3.get_sector(founder.sector_id)
			var old_cell: Vector2i = founder.cell
			var res: Dictionary = session.commands.execute(Command.make_found_settlement(1, far, [founder.id]))
			t.check(bool(res.get("ok", false)), "FOUND_SETTLEMENT с основателем: успех")
			var new_sector: Sector = w3.get_sector(far)
			t.equal(founder.sector_id, far, "основатель перешёл в новый сектор")
			t.equal(new_sector.cell_at_vec(founder.cell).occupant_id, founder.id, "новая клетка занята основателем")
			t.equal(old_sector.cell_at_vec(old_cell).occupant_id, 0, "старая клетка основателя освобождена")
			var colony: Colony = w3.colony_in_sector(far)
			t.check(colony != null and founder.colony_id == colony.id, "основатель приписан к новой колонии")
			var occupied: int = 0
			for s_all: Sector in w3.planet.sectors:
				for cl: SectorCell in s_all.cells:
					if cl.occupant_id == founder.id:
						occupied += 1
			t.equal(occupied, 1, "основатель занимает ровно одну клетку")

	# 4. Детерминизм: одинаковые миры после 40 тиков дают одинаковый state_hash.
	var wa: WorldState = GameBootstrap.create_world(SEED_B, data)
	var wb: WorldState = GameBootstrap.create_world(SEED_B, data)
	var sa: Simulation = GameBootstrap.create_simulation(wa, data)
	var sb: Simulation = GameBootstrap.create_simulation(wb, data)
	for i: int in range(40):
		sa.step(tick_dt)
		sb.step(tick_dt)
	t.equal(wa.state_hash(), wb.state_hash(), "этап 3: state_hash детерминирован")
	return t.finish()
