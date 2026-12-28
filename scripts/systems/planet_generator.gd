class_name PlanetGenerator
extends RefCounted
## Детерминированная генерация планеты по seed.
## Один и тот же seed + данные из data/ => одинаковая планета (биомы, рельеф, ресурсы, столица).
## Вся случайность — через DetRng (никаких глобальных randf()/randi()).


static func generate(p_seed: int, data: GameData, settings: WorldGenSettings = null) -> Planet:
	var planet: Planet = Planet.new()
	planet.seed_value = p_seed
	# Размер глобальной карты: settings.sector_count (новая игра 14..64), иначе legacy 7 из конфига.
	var count: int = settings.sector_count if settings != null else data.sector_count()
	var cols: int = int(ceil(sqrt(float(count))))
	var rows: int = int(ceil(float(count) / float(cols)))
	# Этап D: для центрированного гексального числа 1+3r(r+1) (7 = центр + 6 соседей)
	# раскладываем сектора цельным большим гексом из маленьких гексов.
	var hex_coords: Array[Vector2i] = hex_coords_for_count(count)
	var offset_points: Array[Vector2i] = []
	var min_off: Vector2i = Vector2i(9999, 9999)
	var max_off: Vector2i = Vector2i(-9999, -9999)
	if not hex_coords.is_empty():
		for hc: Vector2i in hex_coords:
			var off: Vector2i = HexGrid.axial_to_offset(hc)
			offset_points.append(off)
			min_off = Vector2i(mini(min_off.x, off.x), mini(min_off.y, off.y))
			max_off = Vector2i(maxi(max_off.x, off.x), maxi(max_off.y, off.y))
		cols = max_off.x - min_off.x + 1
		rows = max_off.y - min_off.y + 1
	planet.columns = cols
	planet.rows = rows
	planet.width = data.sector_width()
	planet.height = data.sector_height()

	var rng: DetRng = DetRng.new(p_seed)
	var biome_ids: Array[String] = data.biome_ids()

	# 1) Секторы: биом, угроза, соседи.
	# Этап 4: сектора лежат на гексагональной сетке (аксиальные координаты q, r),
	# а упаковка в таблицу columns x rows остаётся только для номера сектора.
	for i: int in range(count):
		var s: Sector = Sector.new()
		s.id = i
		if not hex_coords.is_empty():
			s.hex_pos = hex_coords[i]
			s.grid_pos = offset_points[i] - min_off
		else:
			s.grid_pos = Vector2i(i % cols, i / cols)
			s.hex_pos = HexGrid.offset_to_axial(s.grid_pos.x, s.grid_pos.y)
		s.width = planet.width
		s.height = planet.height
		var weights: Array = []
		for b: String in biome_ids:
			weights.append(float(data.biome_entry(b).get("weight", 1.0)))
		s.biome = biome_ids[rng.pick_weighted(weights)]
		var base_threat: float = float(data.biome_entry(s.biome).get("threat", 0.1))
		# Угроза — базовое значение биома с разбросом ±40%.
		s.threat = clampf(base_threat * (0.6 + 0.8 * rng.randf()), 0.0, 1.0)
		planet.sectors.append(s)

	# Соседи — по шести направлениям гекса (этап 4). Соседство симметрично:
	# если t рядом с s, то s рядом с t (проверяется тестом).
	for s: Sector in planet.sectors:
		for dir: Vector2i in HexGrid.DIRECTIONS:
			var n: Sector = planet.sector_at_hex(s.hex_pos + dir)
			if n != null:
				s.neighbors.append(n.id)

	# 2) Столица — в стороне от центра (см. _pick_capital_sector).
	planet.capital_sector_id = _pick_capital_sector(planet, rng)
	var cap_sector: Sector = planet.capital_sector()
	if cap_sector != null:
		cap_sector.is_capital = true

	# 3) Клетки каждого сектора (свой поток ГПСЧ на сектор).
	for s: Sector in planet.sectors:
		_fill_sector(s, rng.fork(s.id + 1), data, settings)

	# 4) Точка столицы на карте столичного сектора.
	_place_capital(planet, rng.fork(9001))
	planet.start_cell = planet.capital_cell
	planet.start_sector_id = planet.capital_sector_id

	# 4b) Ягодные кусты и норы зайцев — отдельный «дикий» слой карты. Он использует
	# собственные потоки DetRng и не меняет последовательность генерации дерева/руды.
	for s: Sector in planet.sectors:
		var cap_cell: Vector2i = planet.capital_cell if s.is_capital else Vector2i(-1, -1)
		_generate_berries(s, DetRng.new(WorldState.fnv1a_32("%d|berries|%d" % [p_seed, s.id])), data, cap_cell)
	for s: Sector in planet.sectors:
		_generate_dens(planet, s, data)
	# 4c) Золотые жилы — отдельный слой (не меняет потоки остальных ресурсов/нор).
	for s: Sector in planet.sectors:
		_generate_gold_veins(s, DetRng.new(WorldState.fnv1a_32("%d|gold|%d" % [p_seed, s.id])), data, planet.capital_cell, settings)
	# 4d) Стартовая клетка: гарантируем wood, iron и berries в радиусе <= 2 от неё.
	_ensure_start_resources(planet, data)

	# 5) base_resources должны отражать фактическое содержимое клеток
	#    (столица могла очистить клетку с ресурсом), поэтому пересчитываем после шага 4.
	for s: Sector in planet.sectors:
		for res_id: String in data.resource_ids():
			s.base_resources[res_id] = s.total_resource(res_id)

	return planet


## Этап D: координаты цельного гекса из гексов радиуса r (count == 1 + 3r(r+1)).
## [] — число секторов не является центрированным гексальным, используется прежняя раскладка.
static func centered_hex_coords(count: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var radius: int = -1
	for r: int in range(0, 20):
		if 1 + 3 * r * (r + 1) == count:
			radius = r
			break
	if radius < 0:
		return out
	for dist: int in range(0, radius + 1):
		for q: int in range(-radius, radius + 1):
			for rr: int in range(-radius, radius + 1):
				var d: int = maxi(maxi(absi(q), absi(rr)), absi(q + rr))
				if d == dist:
					out.append(Vector2i(q, rr))
	return out


## Гекс-координаты для произвольного числа секторов: для центрированных чисел
## 1+3r(r+1) сохраняем прежний порядок centered_hex_coords; иначе — спираль от центра:
## кольца r=1,2,... подряд, поэтому первые count гексов всегда связны (без дыр).
static func hex_coords_for_count(count: int) -> Array[Vector2i]:
	var centered: Array[Vector2i] = centered_hex_coords(count)
	if not centered.is_empty():
		return centered
	var out: Array[Vector2i] = []
	if count <= 0:
		return out
	out.append(Vector2i.ZERO)
	var r: int = 1
	while out.size() < count:
		var cur: Vector2i = Vector2i(r, 0)
		# Обход кольца по часовой стрелке: шесть сторон по r шагов.
		for d: Vector2i in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(1, -1)]:
			for k: int in range(r):
				if out.size() >= count:
					break
				out.append(cur)
				cur += d
		r += 1
	return out


## Столица — периферийный сектор с наименьшей угрозой (не в центре сетки секторов).
## Этап 4: центр и расстояния — в гексагональной геометрии (пиксели для радиуса 1.0).
static func _pick_capital_sector(planet: Planet, rng: DetRng) -> int:
	var center: Vector2 = HexGrid.bounds(planet.hexes(), 1.0).get_center()
	var max_dist: float = maxf(center.length(), 0.001)
	var candidates: Array[Sector] = []
	for s: Sector in planet.sectors:
		if s.neighbors.size() >= 2:
			candidates.append(s)
	if candidates.is_empty():
		# Копируем вручную: duplicate() у типизированного массива может вернуть нетипизированный.
		for s: Sector in planet.sectors:
			candidates.append(s)
	# Секторы не ближе 55% радиуса от центра.
	var far: Array[Sector] = []
	for s: Sector in candidates:
		if HexGrid.to_pixel(s.hex_pos, 1.0).distance_to(center) / max_dist >= 0.55:
			far.append(s)
	if far.is_empty():
		var farthest: Sector = candidates[0]
		var farthest_dist: float = -1.0
		for s: Sector in candidates:
			var d: float = HexGrid.to_pixel(s.hex_pos, 1.0).distance_to(center)
			if d > farthest_dist:
				farthest_dist = d
				farthest = s
		return farthest.id
	var best_sector: Sector = far[0]
	var best_score: float = INF
	for s: Sector in far:
		var score: float = s.threat + rng.randf() * 0.05
		if score < best_score:
			best_score = score
			best_sector = s
	return best_sector.id


## Рельеф, высоты, проходимость, точки ресурсов сектора.
## Игровой остров сектора: гекс радиуса min(w,h)/2 вокруг центра offset((w-1)/2,(h-1)/2).
## Для 19x19 это ровно 271 клетка (1+3*9*10); клетки вне острова — вода/непроходимы.
static func in_island(sector: Sector, x: int, y: int) -> bool:
	if sector == null:
		return false
	var radius: int = mini(sector.width, sector.height) / 2
	var center: Vector2i = HexGrid.offset_to_axial((sector.width - 1) / 2, (sector.height - 1) / 2)
	return HexGrid.distance(HexGrid.offset_to_axial(x, y), center) <= radius


static func _fill_sector(sector: Sector, rng: DetRng, data: GameData, settings: WorldGenSettings = null) -> void:
	var gen: Dictionary = data.config.get("generation", {}) as Dictionary
	var water_level: float = float(gen.get("water_level", 0.26))
	var hill_level: float = float(gen.get("hill_level", 0.56))
	var mountain_level: float = float(gen.get("mountain_level", 0.74))
	var noise_scale: float = float(gen.get("noise_scale", 0.16))
	var forest_threshold: float = float(gen.get("forest_noise_threshold", 0.58))
	var forest_sampling: float = 1.7
	if settings != null:
		# Чаще леса — ниже порог; кучнее — крупнее пятна (реже шум).
		forest_threshold = clampf(forest_threshold - (settings.forest_frequency - 1.0) * 0.12, 0.18, 0.86)
		forest_sampling = lerpf(2.8, 0.8, settings.forest_cluster)

	# Шум рельефа и шум лесов — свои для каждого сектора.
	var elevation_noise: ValueNoise = ValueNoise.new(rng.next_u32())
	var forest_noise: ValueNoise = ValueNoise.new(rng.next_u32())
	var offset: Vector2 = Vector2(rng.randf() * 1000.0, rng.randf() * 1000.0)

	sector.cells.clear()
	for y: int in range(sector.height):
		for x: int in range(sector.width):
			var c: SectorCell = SectorCell.new()
			c.x = x
			c.y = y
			var e: float = elevation_noise.fbm(offset.x + float(x) * noise_scale, offset.y + float(y) * noise_scale, 3)
			if e < water_level:
				c.terrain = "water"
			elif e < water_level + 0.06:
				c.terrain = "lowland"
			elif e < hill_level:
				var f: float = forest_noise.fbm(offset.x + float(x) * noise_scale * forest_sampling, offset.y + float(y) * noise_scale * forest_sampling, 2)
				c.terrain = "forest" if f > forest_threshold else "land"
			elif e < mountain_level:
				c.terrain = "hills"
			else:
				c.terrain = "mountain"
			_apply_terrain(c, data)
			sector.cells.append(c)

	# Остров-гекс: в каждом секторе ровно 271 игровая клетка (радиус 9 от центра 19x19).
	# Клетки вне острова — вода/непроходимы: ресурсы, норы, ягоды, золото, столица и старт
	# размещаются только на острове; юниты не могут уйти за его пределы.
	for mask_c: SectorCell in sector.cells:
		if not in_island(sector, mask_c.x, mask_c.y):
			mask_c.terrain = "water"
			_apply_terrain(mask_c, data)
			mask_c.clear_resource()
			mask_c.weight = 1.0

	# Точки ресурсов: тип ресурса только на подходящем рельефе, плотность зависит от биома.
	var res_ids: Array[String] = data.resource_ids()
	var res_cfg: Dictionary = data.config.get("resources", {}) as Dictionary
	var weight_values: Array = res_cfg.get("weights", [1.0, 4.0]) as Array
	var weight_chances: Array = res_cfg.get("weight_chances", [0.85, 0.15]) as Array
	var stock_min: float = float(gen.get("start_stock_min", 0.5))
	var stock_max: float = float(gen.get("start_stock_max", 1.0))
	if settings != null:
		stock_min = settings.resource_amount_min
		stock_max = settings.resource_amount_max
	var placed_cells: int = 0
	var placed_types: Dictionary = {}

	for c: SectorCell in sector.cells:
		if not c.passable:
			continue
		for res_id: String in res_ids:
			# Ягоды — отдельный слой WildlifeSystem/_generate_berries, золото — _generate_gold_veins:
			# их плотность/лимит задаёт wildlife.json и config.generation, а не общий цикл.
			if res_id == "berries" or res_id == "gold":
				continue
			var entry: Dictionary = data.resource_entry(res_id)
			var allowed: Array = entry.get("terrain", []) as Array
			if not allowed.has(c.terrain):
				continue
			if settings != null:
				if placed_cells >= settings.resource_hexes_per_sector:
					break
				if not placed_types.has(res_id) and placed_types.size() >= settings.max_resource_types_per_sector:
					continue
				if sector.is_capital and res_id != "wood" and res_id != "iron":
					continue
			var density: float = float(entry.get("density", 0.0))
			var mult: float = data.biome_resource_multiplier(sector.biome, res_id)
			if rng.chance(density * mult):
				c.resource = res_id
				c.max_amount = float(entry.get("cell_max", 10.0))
				c.amount = c.max_amount * lerpf(stock_min, stock_max, rng.randf())
				c.weight = float(weight_values[rng.pick_weighted(weight_chances)])
				placed_cells += 1
				placed_types[res_id] = true
				break  # одна точка ресурса на клетку

	# В столичном секторе гарантируем стартовое дерево и железо.
	if sector.is_capital:
		_ensure_resource(sector, "wood", 6, rng, data)
		_ensure_resource(sector, "iron", 3, rng, data)

	# Базовые (стартовые) запасы сектора по типам ресурсов.
	for res_id: String in res_ids:
		sector.base_resources[res_id] = sector.total_resource(res_id)


## Ягодные кусты: вероятность по подходящему рельефу, лимит на сектор и гарантированный
## минимум (в столице — больше). Источник чисел — data/wildlife.json + resources.json.
static func _generate_berries(sector: Sector, rng: DetRng, data: GameData, cap_cell: Vector2i = Vector2i(-1, -1)) -> void:
	var cfg: Dictionary = data.wildlife.get("berries", {}) as Dictionary
	var entry: Dictionary = data.resource_entry("berries")
	if entry.is_empty():
		return
	var allowed: Array = cfg.get("terrain", entry.get("terrain", [])) as Array
	var chance: float = float(cfg.get("chance", 0.16))
	var max_count: int = int(cfg.get("max_per_sector", 9))
	var min_count: int = int(cfg.get("capital_min", 4)) if sector.is_capital else int(cfg.get("min_per_sector", 3))
	var lo_frac: float = float(cfg.get("initial_min_fraction", 0.7))
	var hi_frac: float = float(cfg.get("initial_max_fraction", 1.0))
	var cell_max: float = float(entry.get("cell_max", 12.0))
	var placed: int = 0
	# В столице один слот резервируем под гарантированный стартовый куст рядом с
	# колонией (_ensure_start_resources), иначе итоговое число могло стать max+1.
	var place_cap: int = maxi(min_count, max_count - (1 if sector.is_capital else 0))
	for c: SectorCell in sector.cells:
		if placed >= place_cap:
			break
		if c == null or not c.passable or c.resource != "" or not allowed.has(c.terrain):
			continue
		if cap_cell.x >= 0 and Vector2i(c.x, c.y) == cap_cell:
			continue
		if rng.chance(chance * data.biome_resource_multiplier(sector.biome, "berries")):
			c.resource = "berries"
			c.max_amount = cell_max
			c.amount = cell_max * lerpf(lo_frac, hi_frac, rng.randf())
			c.weight = 1.0
			placed += 1
	# Гарантированный минимум: только пустые подходящие клетки, без смены биома/рельефа.
	var guard: int = 0
	while placed < min_count and guard < 1000:
		guard += 1
		var pick: SectorCell = sector.cell_at(rng.randi_range(0, sector.width - 1), rng.randi_range(0, sector.height - 1))
		if pick == null or not pick.passable or pick.resource != "" or not allowed.has(pick.terrain):
			continue
		if cap_cell.x >= 0 and Vector2i(pick.x, pick.y) == cap_cell:
			continue
		pick.resource = "berries"
		pick.max_amount = cell_max
		pick.amount = cell_max * lerpf(lo_frac, hi_frac, rng.randf())
		pick.weight = 1.0
		placed += 1


## Золотые жилы: отдельный слой (свой DetRng), только на hills/mountain, конечный запас.
## В столице — ближайшие к центру подходящие клетки (не ближе 3 к столичной клетке,
## чтобы не менять выбор стартовой клетки колонии); в остальных секторах — до N случайных.
static func _generate_gold_veins(sector: Sector, rng: DetRng, data: GameData, cap_cell: Vector2i = Vector2i(-1, -1), settings: WorldGenSettings = null) -> void:
	var entry: Dictionary = data.resource_entry("gold")
	if entry.is_empty():
		return
	var gen: Dictionary = data.config.get("generation", {}) as Dictionary
	var want: int = maxi(0, int(gen.get("gold_veins_per_sector", 3)))
	if sector.is_capital:
		want = maxi(want, int(gen.get("gold_capital_veins", 2)))
	var cell_max: float = float(entry.get("cell_max", 28.0))
	var allowed: Array = entry.get("terrain", []) as Array
	var den_cells: Dictionary = {}
	for d: Dictionary in sector.dens:
		den_cells[d.get("cell", Vector2i(-1, -1))] = true
	var pool: Array[Vector2i] = []
	for c: SectorCell in sector.cells:
		if c == null or not c.passable or c.resource != "" or c.terrain == "water":
			continue
		if not allowed.has(c.terrain):
			continue
		var pos: Vector2i = Vector2i(c.x, c.y)
		if den_cells.has(pos) or pos == cap_cell:
			continue
		if sector.is_capital and maxi(absi(pos.x - cap_cell.x), absi(pos.y - cap_cell.y)) < 3:
			continue
		pool.append(pos)
	if pool.is_empty():
		return
	var picked: Array[Vector2i] = []
	if sector.is_capital:
		var remaining: Array[Vector2i] = pool.duplicate()
		for k: int in range(want):
			var best_i: int = -1
			var best_d: int = 999999
			for i: int in range(remaining.size()):
				var p: Vector2i = remaining[i]
				var d: int = maxi(absi(p.x - cap_cell.x), absi(p.y - cap_cell.y))
				if d < best_d:
					best_d = d
					best_i = i
			if best_i < 0:
				break
			picked.append(remaining[best_i])
			remaining.remove_at(best_i)
	else:
		for i: int in range(pool.size() - 1, 0, -1):
			var j: int = rng.randi_range(0, i)
			var tmp: Vector2i = pool[i]
			pool[i] = pool[j]
			pool[j] = tmp
		for i: int in range(mini(want, pool.size())):
			picked.append(pool[i])
	for pos2: Vector2i in picked:
		var c2: SectorCell = sector.cell_at_vec(pos2)
		if c2 == null:
			continue
		c2.resource = "gold"
		c2.max_amount = cell_max
		if settings != null:
			# Запас жилы — в пределах настроек генерации (как у остальных конечных ресурсов).
			c2.amount = cell_max * lerpf(settings.resource_amount_min, settings.resource_amount_max, rng.randf())
		else:
			c2.amount = cell_max * (0.7 + 0.3 * rng.randf())
		c2.weight = 1.0


## Норы зайцев: 2–4 на сектор (wildlife.json), на свободных проходимых клетках
## подходящего рельефа, не вплотную к столице/будущему центру колонии.
## Использует отдельный DetRng от seed мира и id сектора — детерминированно.
static func _generate_dens(planet: Planet, sector: Sector, data: GameData) -> void:
	sector.dens.clear()
	var cfg: Dictionary = data.wildlife.get("dens", {}) as Dictionary
	var lo: int = maxi(0, int(cfg.get("min_per_sector", 2)))
	var hi: int = maxi(lo, int(cfg.get("max_per_sector", 4)))
	var want: int = lo
	if hi > lo:
		want = lo + DetRng.new(WorldState.fnv1a_32("%d|den_count|%d" % [planet.seed_value, sector.id])).randi_range(0, hi - lo)
	if want <= 0:
		return
	var allowed: Array = cfg.get("allowed_terrain", ["land", "forest", "lowland"]) as Array
	var clearance: int = maxi(0, int(cfg.get("capital_clearance", 2)))
	var cap: Vector2i = planet.capital_cell
	var preferred: Array[Vector2i] = []
	var fallback: Array[Vector2i] = []
	for c: SectorCell in sector.cells:
		if c == null or not c.passable or c.terrain == "water" or c.resource != "":
			continue
		var pos: Vector2i = Vector2i(c.x, c.y)
		if sector.is_capital and maxi(absi(pos.x - cap.x), absi(pos.y - cap.y)) <= clearance:
			continue
		fallback.append(pos)
		if allowed.has(c.terrain):
			preferred.append(pos)
	# Детеминированный выбор без повторов: берём случайный индекс и удаляем выбранный.
	var rng: DetRng = DetRng.new(WorldState.fnv1a_32("%d|dens|%d" % [planet.seed_value, sector.id]))
	# Первую нору ставим недалеко от будущего центра колонии (в 3–6 клетках), чтобы
	# зайцы были заметны с первых минут и охота была доступна рядом с поселением.
	var focus: Vector2i = _colony_candidate_cell(sector, cap) if sector.is_capital else Vector2i((sector.width - 1) / 2, (sector.height - 1) / 2)
	var near_pool: Array[Vector2i] = []
	for pos2: Vector2i in preferred:
		var df: int = maxi(absi(pos2.x - focus.x), absi(pos2.y - focus.y))
		if df >= clearance + 1 and df <= clearance + 4:
			near_pool.append(pos2)
	var pool: Array[Vector2i] = preferred.duplicate()
	for i: int in range(want):
		var source: Array[Vector2i] = near_pool if (i == 0 and not near_pool.is_empty()) else pool
		if source.is_empty():
			source = fallback
		if source.is_empty():
			break
		var idx: int = rng.randi_range(0, source.size() - 1)
		var spot: Vector2i = source[idx]
		source.remove_at(idx)
		pool.erase(spot)
		near_pool.erase(spot)
		fallback.erase(spot)
		sector.dens.append({
			"id": sector.id * 1000 + i + 1,
			"sector_id": sector.id,
			"cell": spot,
			"spawn_timer": 0.0,
		})


## Будущая клетка стартовой колонии (как GameBootstrap._find_colony_cell): первая
## свободная проходимая клетка по кольцам вокруг столицы. Нужна только для смещения
## первой норы поближе к поселению; ничего в мире не меняет.
static func _colony_candidate_cell(sector: Sector, capital: Vector2i) -> Vector2i:
	for r: int in range(1, maxi(sector.width, sector.height)):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c: SectorCell = sector.cell_at(capital.x + dx, capital.y + dy)
				if c != null and c.passable and c.is_free():
					return Vector2i(c.x, c.y)
	return capital


## Проставить высоту и проходимость по типу рельефа из terrain.json.
static func _apply_terrain(c: SectorCell, data: GameData) -> void:
	var t: Dictionary = data.terrain_entry(c.terrain)
	c.height = int(t.get("height", 1))
	c.passable = bool(t.get("passable", true))


## Гарантировать в секторе минимум min_count клеток с ресурсом res_id.
## Если подходящего рельефа нет, клетка превращается в первый допустимый для ресурса тип рельефа
## (дерево — только в лесных клетках, поэтому лес «выращивается» явно и это видно на карте).
static func _ensure_resource(sector: Sector, res_id: String, min_count: int, rng: DetRng, data: GameData) -> void:
	var entry: Dictionary = data.resource_entry(res_id)
	var allowed: Array = entry.get("terrain", []) as Array
	if allowed.is_empty():
		return
	var count: int = 0
	for c: SectorCell in sector.cells:
		if c.resource == res_id:
			count += 1
	var guard: int = 0
	while count < min_count and guard < 2000:
		guard += 1
		var c: SectorCell = sector.cell_at(rng.randi_range(0, sector.width - 1), rng.randi_range(0, sector.height - 1))
		if c == null or not c.passable or c.resource != "" or c.terrain == "water":
			continue
		if not allowed.has(c.terrain):
			c.terrain = String(allowed[0])
			_apply_terrain(c, data)
		c.resource = res_id
		c.max_amount = float(entry.get("cell_max", 10.0))
		c.amount = c.max_amount
		c.weight = 1.0
		count += 1


## Столица: клетка не у края, проходимая, с проходимой площадкой 3x3 вокруг, без ресурса.
static func _place_capital(planet: Planet, rng: DetRng) -> void:
	var sector: Sector = planet.capital_sector()
	if sector == null:
		return
	sector.is_capital = true

	var candidates: Array[Vector2i] = []
	var fallback: Array[Vector2i] = []
	for y: int in range(sector.height):
		for x: int in range(sector.width):
			var c: SectorCell = sector.cell_at(x, y)
			if c == null or not c.passable:
				continue
			fallback.append(Vector2i(x, y))
			if x < 1 or y < 1 or x > sector.width - 2 or y > sector.height - 2:
				continue
			if _area_passable(sector, x, y):
				candidates.append(Vector2i(x, y))

	var best: Vector2i = Vector2i(-1, -1)
	if not candidates.is_empty():
		# Стартовая клетка — случайная (детерминированно от seed) среди проходимых клеток
		# с проходимой площадкой 3x3; предпочитаем сушу (land/lowland), а не воду/лес.
		var land_pool: Array[Vector2i] = []
		var other_pool: Array[Vector2i] = []
		for pos: Vector2i in candidates:
			var c: SectorCell = sector.cell_at_vec(pos)
			if c.terrain == "land" or c.terrain == "lowland":
				land_pool.append(pos)
			else:
				other_pool.append(pos)
		var pool: Array[Vector2i] = land_pool if not land_pool.is_empty() else other_pool
		for i: int in range(pool.size() - 1, 0, -1):
			var j: int = rng.randi_range(0, i)
			var tmp: Vector2i = pool[i]
			pool[i] = pool[j]
			pool[j] = tmp
		if not pool.is_empty():
			best = pool[0]
	elif not fallback.is_empty():
		best = fallback[rng.randi_range(0, fallback.size() - 1)]
	else:
		# Сектор целиком вода (крайне маловероятно): делаем центральную клетку сушей.
		best = Vector2i(sector.width / 2, sector.height / 2)
		var cc: SectorCell = sector.cell_at_vec(best)
		cc.terrain = "land"
		cc.passable = true
		cc.height = 1
		cc.clear_resource()

	if best.x >= 0:
		sector.cell_at_vec(best).clear_resource()
	planet.capital_cell = best
	planet.start_cell = best
	planet.start_sector_id = planet.capital_sector_id


## Гарантировать wood, iron и berries в радиусе <= 2 от стартовой клетки (на разных
## соседних клетках; сама стартовая клетка остаётся пустой сушей). Существующие
## подходящие ресурсы рядом учитываются; недостающие ставятся на свободные клетки,
## не занятые норами/золотом/другими ресурсами. Слои ягод/золота/нор не ломаются.
static func _ensure_start_resources(planet: Planet, data: GameData) -> void:
	var sector: Sector = planet.capital_sector()
	if sector == null:
		return
	var start: Vector2i = planet.start_cell
	var den_cells: Dictionary = {}
	for d: Dictionary in sector.dens:
		den_cells[d.get("cell", Vector2i(-1, -1))] = true
	for res_id: String in ["wood", "iron", "berries"]:
		_ensure_resource_near_start(sector, start, res_id, 2, data, den_cells)


static func _ensure_resource_near_start(sector: Sector, start: Vector2i, res_id: String, radius: int, data: GameData, den_cells: Dictionary) -> bool:
	var entry: Dictionary = data.resource_entry(res_id)
	if entry.is_empty():
		return false
	var allowed: Array = entry.get("terrain", []) as Array
	if allowed.is_empty():
		return false
	# Уже есть такой ресурс в радиусе — ничего не меняем.
	for c0: SectorCell in sector.cells:
		if c0.resource == res_id and c0.amount > 0.0:
			if maxi(absi(c0.x - start.x), absi(c0.y - start.y)) <= radius:
				return true
	# Ищем свободную проходимую клетку рядом: ближайшие, предпочтительно с подходящим рельефом.
	var best: SectorCell = null
	var best_score: int = 999999
	for dy: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var d: int = maxi(absi(dx), absi(dy))
			if d == 0 or d > radius:
				continue
			var c: SectorCell = sector.cell_at(start.x + dx, start.y + dy)
			if c == null or not c.passable or c.resource != "" or c.terrain == "water":
				continue
			if den_cells.has(Vector2i(c.x, c.y)):
				continue
			var score: int = d * 10 + (0 if allowed.has(c.terrain) else 1)
			if score < best_score:
				best_score = score
				best = c
	if best == null:
		return false
	if not allowed.has(best.terrain):
		best.terrain = String(allowed[0])
		_apply_terrain(best, data)
	best.resource = res_id
	best.max_amount = float(entry.get("cell_max", 10.0))
	best.amount = best.max_amount
	best.weight = 1.0
	return true


static func _area_passable(sector: Sector, cx: int, cy: int) -> bool:
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var n: SectorCell = sector.cell_at(cx + dx, cy + dy)
			if n == null or not n.passable:
				return false
	return true
