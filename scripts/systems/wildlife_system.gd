extends SimSystem
## Дикая природа: зайцы, норы и охота (наполнение мира).
##
## - Норы генерируются вместе с картой (PlanetGenerator) в Sector.dens: 2–4 на сектор.
## - На первом тике из нор выпускаются стартовые зайцы; дальше каждая нора spawn_timer
##   (20–40 с) выпускает нового зайца, пока в секторе меньше max_per_sector (5).
## - Зайцы детерминированно скачут вокруг норы и убегают от охотника (DetRng системы).
## - Охотник (ORDER_HUNT) идёт к зайцу, бьёт с интервалом attack_interval, тратит HP;
##   после добычи несёт мясо в carry и шкуры «за спиной» (hunt_hides_pending) в ближайшую
##   охотничью хижину или на склад колонии (ORDER_HUNT_HAUL).
## Все числа — из data/wildlife.json, data/skills.json и data/combat.json.
## Состояние животных/нор входит в WorldState.state_hash; snapshot()/restore() дают
## полный обратимый снимок для сохранения/загрузки.

var _data: GameData = null
var _movement: MovementSystem = null


func _init(data: GameData, movement: MovementSystem = null) -> void:
	_data = data
	_movement = movement


func system_name() -> String:
	return "wildlife"


func tick(world: WorldState, dt: float) -> void:
	if world == null or world.planet == null or _data == null:
		return
	_ensure_initialized(world)
	var rng: DetRng = world.rng_for_system(system_name())
	_tick_dens(world, dt, rng)
	_tick_animals(world, dt, rng)
	_tick_hunters(world, dt, rng)


func _cfg(key: String) -> Dictionary:
	return (_data.wildlife.get(key, {}) as Dictionary) if _data != null else {}


# ---------------------------------------------------------------- Инициализация и норы

func _ensure_initialized(world: WorldState) -> void:
	if world.wildlife_initialized:
		return
	world.wildlife_initialized = true
	var rng: DetRng = world.rng_for_system(system_name())
	var hare_cfg: Dictionary = _cfg("hare")
	var initial: int = maxi(0, int(hare_cfg.get("initial_per_den", 1)))
	var max_h: int = maxi(1, int(hare_cfg.get("max_per_sector", 5)))
	for den: Dictionary in _all_dens_sorted(world):
		var sid: int = int(den.get("sector_id", 0))
		var den_id: int = int(den.get("id", 0))
		var have: int = _den_animal_count(world, den_id)
		for i: int in range(maxi(0, initial - have)):
			if _sector_animal_count(world, sid) >= max_h:
				break
			_spawn_hare(world, den, rng)
		den["spawn_timer"] = _spawn_delay(rng, hare_cfg)


func _tick_dens(world: WorldState, dt: float, rng: DetRng) -> void:
	var hare_cfg: Dictionary = _cfg("hare")
	var max_h: int = maxi(1, int(hare_cfg.get("max_per_sector", 5)))
	for den: Dictionary in _all_dens_sorted(world):
		var sid: int = int(den.get("sector_id", 0))
		if _sector_animal_count(world, sid) >= max_h:
			den["spawn_timer"] = 0.0
			continue
		var t: float = float(den.get("spawn_timer", 0.0)) - dt
		if t <= 0.0:
			if _spawn_hare(world, den, rng).is_empty():
				den["spawn_timer"] = 0.0  # нет свободной клетки — попробуем на следующем тике
			else:
				den["spawn_timer"] = _spawn_delay(rng, hare_cfg)
		else:
			den["spawn_timer"] = t


func _spawn_delay(rng: DetRng, hare_cfg: Dictionary) -> float:
	var lo: float = float(hare_cfg.get("spawn_interval_min", 20.0))
	var hi: float = maxf(lo, float(hare_cfg.get("spawn_interval_max", 40.0)))
	return lerpf(lo, hi, rng.randf())


func _hop_delay(rng: DetRng, hare_cfg: Dictionary) -> float:
	var lo: float = float(hare_cfg.get("hop_interval_min", 2.5))
	var hi: float = maxf(lo, float(hare_cfg.get("hop_interval_max", 6.0)))
	return lerpf(lo, hi, rng.randf())


## Выпустить зайца из норы. Возвращает созданную запись или {} при неудаче.
func _spawn_hare(world: WorldState, den: Dictionary, rng: DetRng) -> Dictionary:
	var hare_cfg: Dictionary = _cfg("hare")
	var sid: int = int(den.get("sector_id", 0))
	var sector: Sector = world.get_sector(sid)
	if sector == null:
		return {}
	var den_cell: Vector2i = den.get("cell", Vector2i(-1, -1)) as Vector2i
	var radius: int = maxi(0, int(hare_cfg.get("hop_radius", 2)))
	var free_cells: Array[Vector2i] = []
	var all_cells: Array[Vector2i] = []
	for dy: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var pos: Vector2i = Vector2i(den_cell.x + dx, den_cell.y + dy)
			var c: SectorCell = sector.cell_at_vec(pos)
			if c == null or not c.passable or c.entry_blocked or c.occupant_kind == "building":
				continue
			all_cells.append(pos)
			if world.animals_at(sid, pos).is_empty():
				free_cells.append(pos)
	if all_cells.is_empty():
		# Сама нора всегда проходима; запасной вариант — выпустить прямо из неё.
		if sector.cell_at_vec(den_cell) == null:
			return {}
		free_cells = [den_cell]
	var pool: Array[Vector2i] = free_cells if not free_cells.is_empty() else all_cells
	var cell: Vector2i = pool[rng.randi_range(0, pool.size() - 1)]
	var hp: float = maxf(0.1, float(hare_cfg.get("hp", 8.0)))
	var aid: int = world.next_animal_id
	world.next_animal_id += 1
	var animal: Dictionary = {
		"id": aid,
		"species": "hare",
		"sector_id": sid,
		"cell": cell,
		"den_id": int(den.get("id", 0)),
		"state": "idle",
		"hp": hp,
		"max_hp": hp,
		"timer": 0.0,
		"hop_timer": _hop_delay(rng, hare_cfg),
	}
	world.animals[aid] = animal
	return animal


# ---------------------------------------------------------------- Поведение зайцев

func _tick_animals(world: WorldState, dt: float, rng: DetRng) -> void:
	var hare_cfg: Dictionary = _cfg("hare")
	var ids: Array = world.animals.keys()
	ids.sort()
	for key: Variant in ids:
		if not world.animals.has(key):
			continue
		var animal: Dictionary = world.animals[key] as Dictionary
		var sid: int = int(animal.get("sector_id", -1))
		var sector: Sector = world.get_sector(sid)
		if sector == null:
			continue
		var den: Dictionary = world.get_den(int(animal.get("den_id", 0)))
		var den_cell: Vector2i = den.get("cell", animal.get("cell", Vector2i.ZERO)) as Vector2i
		var cell: Vector2i = animal.get("cell", den_cell) as Vector2i
		# Угроза: охотник, нацеленный на этого зайца (или раненый заяц рядом с охотником).
		var threat: Unit = _nearest_hunter(world, animal)
		animal["state"] = "flee" if threat != null else "idle"
		var hop: float = float(animal.get("hop_timer", 0.0)) - dt
		if hop > 0.0:
			animal["hop_timer"] = hop
			continue
		var dist: int = floori(float(den_cell.distance_to(Vector2(cell.x, cell.y))))
		var radius: int = maxi(1, int(hare_cfg.get("hop_radius", 2)))
		var choices: Array[Vector2i] = []
		for dy: int in range(-radius, radius + 1):
			for dx: int in range(-radius, radius + 1):
				if dx == 0 and dy == 0:
					continue
				var pos: Vector2i = Vector2i(den_cell.x + dx, den_cell.y + dy)
				if pos == cell:
					continue
				var c: SectorCell = sector.cell_at_vec(pos)
				if c == null or not c.passable or c.entry_blocked or c.occupant_kind == "building":
					continue
				if not _animals_at(world, sid, pos).is_empty():
					continue
				choices.append(pos)
		if choices.is_empty():
			animal["hop_timer"] = 1.0
			animal["timer"] = float(dist)
			continue
		var target: Vector2i = choices[0]
		if threat != null:
			# Убегаем: выбираем клетку подальше от охотника (при равенстве — детерминированно).
			var best_d: int = -1
			for pos2: Vector2i in choices:
				var d2: int = maxi(absi(pos2.x - threat.cell.x), absi(pos2.y - threat.cell.y))
				if d2 > best_d:
					best_d = d2
					target = pos2
		else:
			target = choices[rng.randi_range(0, choices.size() - 1)]
		animal["cell"] = target
		animal["hop_timer"] = _hop_delay(rng, hare_cfg)
		animal["timer"] = 0.0


func _nearest_hunter(world: WorldState, animal: Dictionary) -> Unit:
	var aid: int = int(animal.get("id", 0))
	var sid: int = int(animal.get("sector_id", -1))
	var ac: Vector2i = animal.get("cell", Vector2i.ZERO) as Vector2i
	var cfg: Dictionary = _cfg("hare")
	var flee_r: int = maxi(1, int(cfg.get("flee_radius", 2)))
	var best: Unit = null
	var best_d: int = 999999
	var uids: Array = world.units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = world.units[key] as Unit
		if u == null or u.sector_id != sid or u.is_dead():
			continue
		if u.order_kind != Unit.ORDER_HUNT or u.order_task_id != aid:
			continue
		var d: int = maxi(absi(u.cell.x - ac.x), absi(u.cell.y - ac.y))
		if d <= flee_r and d < best_d:
			best = u
			best_d = d
	return best


# ---------------------------------------------------------------- Охота

func _tick_hunters(world: WorldState, dt: float, rng: DetRng) -> void:
	var uids: Array = world.units.keys()
	uids.sort()
	for key: Variant in uids:
		if not world.units.has(key):
			continue
		var u: Unit = world.units[key] as Unit
		if u == null or not u.is_colonist() or u.is_dead():
			continue
		if u.order_kind == Unit.ORDER_HUNT:
			_tick_hunt(world, u, dt, rng)
		elif u.order_kind == Unit.ORDER_HUNT_HAUL:
			_tick_hunt_haul(world, u)


func _tick_hunt(world: WorldState, u: Unit, dt: float, rng: DetRng) -> void:
	u.hunt_cooldown = maxf(0.0, u.hunt_cooldown - dt)
	var hunt_cfg: Dictionary = _cfg("hunt")
	var animal: Dictionary = world.get_animal(u.order_task_id)
	if animal.is_empty() or int(animal.get("sector_id", -1)) != u.sector_id or float(animal.get("hp", 0.0)) <= 0.0:
		# Цель исчезла (убита/ушла): если есть груз — доносим, иначе приказ завершён.
		if u.carry_amount > 0 or u.hunt_hides_pending > 0:
			var was_auto0: bool = u.auto_order
			_begin_hunt_haul(world, u, was_auto0)
		else:
			u.clear_work_order()
		return
	var target_cell: Vector2i = animal.get("cell", Vector2i(-1, -1)) as Vector2i
	u.order_cell = target_cell
	var reach: int = maxi(1, int(hunt_cfg.get("range", 1)))
	var dist: int = maxi(absi(u.cell.x - target_cell.x), absi(u.cell.y - target_cell.y))
	if dist > reach:
		if not u.is_moving():
			if _movement != null and not _movement.issue_move(world, u, target_cell):
				u.clear_work_order()
		return
	# В пределах удара: останавливаемся, чтобы не пробежать мимо убегающего зайца.
	u.path.clear()
	u.move_progress = 0.0
	u.blocked_ticks = 0
	u.render_pos = Vector2(u.cell.x, u.cell.y)
	if u.hunt_cooldown > 0.0:
		return
	var animals_level: int = maxi(1, u.skill_level("animals"))
	var base: float = float(hunt_cfg.get("damage_base", 2.0))
	var per: float = float(hunt_cfg.get("damage_per_skill_level", 1.0))
	var dmg: float = (base + per * float(animals_level)) * maxf(0.1, float(u.stats(_data).get("m", 1.0)))
	var hp_before: float = float(animal.get("hp", 0.0))
	animal["hp"] = maxf(0.0, hp_before - dmg)
	u.hunt_cooldown = maxf(0.05, float(hunt_cfg.get("attack_interval", 1.0)))
	u.add_skill_xp("animals", float(hunt_cfg.get("xp_per_hit", 0.5)), _data)
	world.log_decision(u, "hunt", "ударил зайца №%d: %.1f -> %.1f HP" % [int(animal.get("id", 0)), hp_before, float(animal["hp"])])
	if float(animal["hp"]) > 0.0:
		return
	_finish_hunt(world, u, animal, rng)


## Заяц убит: мясо уходит в руки (carry), шкуры — в hunt_hides_pending; начинаем переноску.
func _finish_hunt(world: WorldState, u: Unit, animal: Dictionary, rng: DetRng) -> void:
	var hare_cfg: Dictionary = _cfg("hare")
	var hunt_cfg: Dictionary = _cfg("hunt")
	var aid: int = int(animal.get("id", 0))
	var meat_base: int = rng.randi_range(int(hare_cfg.get("meat_min", 1)), int(hare_cfg.get("meat_max", 2)))
	var hides_base: int = rng.randi_range(int(hare_cfg.get("hides_min", 1)), int(hare_cfg.get("hides_max", 1)))
	var mult: float = TechnologyEffects.hunt_yield_mult(world, u.owner, _data)
	var meat: int = maxi(1, int(ceil(float(meat_base) * mult)))
	var hides: int = maxi(1, int(ceil(float(hides_base) * mult)))
	var was_auto: bool = u.auto_order
	world.animals.erase(aid)
	u.add_skill_xp("animals", float(hunt_cfg.get("xp_per_kill", 10.0)), _data)
	u.hunt_hides_pending += hides
	var put: int = u.carry_add("meat", meat)
	if put < meat:
		# Руки меньше добычи (редкий случай при carry_capacity < 2): остаток — сразу на склад.
		var col0: Colony = world.get_colony(u.colony_id)
		if col0 != null:
			col0.add_stock("meat", float(meat - put))
	world.log_decision(u, "hunt", "заяц №%d добыт: %d мяса, %d шкур" % [aid, meat, hides])
	u.hunt_cooldown = 0.0
	_begin_hunt_haul(world, u, was_auto)


func _begin_hunt_haul(world: WorldState, u: Unit, was_auto: bool) -> void:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null:
		u.clear_work_order()
		return
	var drop: Dictionary = _nearest_dropoff(world, u, colony)
	var dest: Vector2i = drop.get("cell", colony.cell) as Vector2i
	u.clear_work_order()
	u.order_kind = Unit.ORDER_HUNT_HAUL
	u.order_cell = dest
	u.order_task_id = int(drop.get("building_id", 0))
	u.auto_order = was_auto
	u.patrol_points.clear()
	if _movement != null and maxi(absi(u.cell.x - dest.x), absi(u.cell.y - dest.y)) > 1:
		if not _movement.issue_move(world, u, dest):
			u.order_cell = colony.cell
			u.order_task_id = 0
			if maxi(absi(u.cell.x - colony.cell.x), absi(u.cell.y - colony.cell.y)) > 1:
				_movement.issue_move(world, u, colony.cell)
	if u.order_task_id != 0:
		world.log_decision(u, "haul", "несёт %d мяса и %d шкур в охотничью хижину №%d" % [u.carry_amount, u.hunt_hides_pending, u.order_task_id])
	else:
		world.log_decision(u, "haul", "несёт %d мяса и %d шкур на склад колонии" % [u.carry_amount, u.hunt_hides_pending])


## Ближайшая готовая охотничья хижина своей колонии, иначе склад колонии.
func _nearest_dropoff(world: WorldState, u: Unit, colony: Colony) -> Dictionary:
	var want: String = String(_cfg("hunt").get("dropoff_building", "hunter_hut"))
	var best: Building = null
	var best_d: int = 999999
	var ids: Array = world.buildings.keys()
	ids.sort()
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or b.type_id != want or not b.complete or b.sector_id != u.sector_id:
			continue
		var c: Colony = world.get_colony(b.colony_id)
		if c == null or c.owner != u.owner:
			continue
		if u.colony_id != 0 and c.id != u.colony_id:
			continue
		var d: int = maxi(absi(u.cell.x - b.cell.x), absi(u.cell.y - b.cell.y))
		if d < best_d or (d == best_d and (best == null or b.id < best.id)):
			best = b
			best_d = d
	if best != null:
		return {"cell": best.cell, "building_id": best.id}
	return {"cell": colony.cell, "building_id": 0}


func _tick_hunt_haul(world: WorldState, u: Unit) -> void:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony == null:
		return
	var dest: Vector2i = u.order_cell
	if dest.x < 0 or dest.y < 0:
		dest = colony.cell
		u.order_cell = dest
	if maxi(absi(u.cell.x - dest.x), absi(u.cell.y - dest.y)) > 1:
		if _movement != null and not u.is_moving():
			if not _movement.issue_move(world, u, dest):
				u.order_cell = colony.cell
				u.order_task_id = 0
				if maxi(absi(u.cell.x - colony.cell.x), absi(u.cell.y - colony.cell.y)) > 1:
					_movement.issue_move(world, u, colony.cell)
		return
	var meat: int = 0
	var taken: Dictionary = u.carry_take(999)
	if String(taken.get("type", "")) == "meat":
		meat = int(taken.get("amount", 0))
	elif int(taken.get("amount", 0)) > 0:
		# В руках не мясо (ручной приказ поверх другого груза): возвращаем как было.
		u.carry_add(String(taken.get("type", "")), int(taken.get("amount", 0)))
	var hides: int = u.hunt_hides_pending
	u.hunt_hides_pending = 0
	if meat > 0:
		colony.add_stock("meat", float(meat))
	if hides > 0:
		colony.add_stock("hides", float(hides))
	var b: Building = world.get_building(u.order_task_id)
	var used_hut: bool = b != null and b.complete and b.type_id == String(_cfg("hunt").get("dropoff_building", "hunter_hut")) and b.sector_id == u.sector_id
	if used_hut:
		if meat > 0:
			b.storage["meat"] = float(b.storage.get("meat", 0.0)) + float(meat)
		if hides > 0:
			b.storage["hides"] = float(b.storage.get("hides", 0.0)) + float(hides)
		world.log_decision(u, "haul", "выложил %d мяса и %d шкур в охотничьей хижине №%d (склад колонии пополнен)" % [meat, hides, b.id])
	else:
		world.log_decision(u, "haul", "выложил %d мяса и %d шкур на склад колонии" % [meat, hides])
	u.clear_orders()


# ---------------------------------------------------------------- Вспомогательные

func _all_dens_sorted(world: WorldState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if world == null or world.planet == null:
		return out
	var sectors: Array[Sector] = world.planet.sectors.duplicate()
	sectors.sort_custom(func(a: Sector, b: Sector) -> bool: return a.id < b.id)
	for s: Sector in sectors:
		for den: Dictionary in s.dens:
			out.append(den)
	return out


func _sector_animal_count(world: WorldState, sector_id: int) -> int:
	var n: int = 0
	for key: Variant in world.animals.keys():
		var a: Dictionary = world.animals[key] as Dictionary
		if int(a.get("sector_id", -1)) == sector_id:
			n += 1
	return n


func _den_animal_count(world: WorldState, den_id: int) -> int:
	var n: int = 0
	for key: Variant in world.animals.keys():
		var a: Dictionary = world.animals[key] as Dictionary
		if int(a.get("den_id", 0)) == den_id:
			n += 1
	return n


func _animals_at(world: WorldState, sid: int, cell: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key: Variant in world.animals.keys():
		var a: Dictionary = world.animals[key] as Dictionary
		if int(a.get("sector_id", -1)) == sid and a.get("cell", Vector2i(-1, -1)) == cell:
			out.append(a)
	return out


# ---------------------------------------------------------------- Снимок для сохранения

## Полный обратимый снимок дикой природы (норы + животные + счётчики). Клетки — [x, y],
## чтобы словарь был пригоден для JSON. state_hash после restore() совпадает с исходным.
static func snapshot(world: WorldState) -> Dictionary:
	var dens_out: Array = []
	var animals_out: Array = []
	var next_id: int = 1
	var ready: bool = false
	var rng_state: int = 0
	if world != null:
		next_id = world.next_animal_id
		ready = world.wildlife_initialized
		if world.system_rngs.has("wildlife"):
			rng_state = (world.system_rngs["wildlife"] as DetRng).get_state()
		if world.planet != null:
			var sectors: Array[Sector] = world.planet.sectors.duplicate()
			sectors.sort_custom(func(a: Sector, b: Sector) -> bool: return a.id < b.id)
			for s: Sector in sectors:
				for den: Dictionary in s.dens:
					var dc: Vector2i = den.get("cell", Vector2i(-1, -1)) as Vector2i
					dens_out.append({
						"id": int(den.get("id", 0)), "sector_id": int(den.get("sector_id", s.id)),
						"cell": [dc.x, dc.y], "spawn_timer": float(den.get("spawn_timer", 0.0)),
					})
		var ids: Array = world.animals.keys()
		ids.sort()
		for key: Variant in ids:
			var a: Dictionary = world.animals[key] as Dictionary
			var ac: Vector2i = a.get("cell", Vector2i(-1, -1)) as Vector2i
			animals_out.append({
				"id": int(a.get("id", 0)), "species": String(a.get("species", "hare")),
				"sector_id": int(a.get("sector_id", 0)), "cell": [ac.x, ac.y],
				"den_id": int(a.get("den_id", 0)), "state": String(a.get("state", "idle")),
				"hp": float(a.get("hp", 0.0)), "max_hp": float(a.get("max_hp", 0.0)),
				"timer": float(a.get("timer", 0.0)), "hop_timer": float(a.get("hop_timer", 0.0)),
			})
	return {"dens": dens_out, "animals": animals_out, "next_animal_id": next_id, "wildlife_initialized": ready, "rng_state": rng_state}


## Восстановить дикую природу из snapshot() поверх того же мира (секторы уже есть).
static func restore(world: WorldState, snap: Dictionary) -> void:
	if world == null:
		return
	world.animals.clear()
	world.next_animal_id = int(snap.get("next_animal_id", 1))
	world.wildlife_initialized = bool(snap.get("wildlife_initialized", false))
	# Поток DetRng «wildlife» тоже восстанавливаем: продолжение симуляции совпадёт.
	var rst: int = int(snap.get("rng_state", 0))
	if rst != 0:
		world.rng_for_system("wildlife").set_state(rst)
	if world.planet != null:
		for s: Sector in world.planet.sectors:
			s.dens.clear()
		for raw: Variant in (snap.get("dens", []) as Array):
			var d: Dictionary = raw as Dictionary
			var s2: Sector = world.get_sector(int(d.get("sector_id", 0)))
			if s2 == null:
				continue
			var cc: Array = d.get("cell", [0, 0]) as Array
			s2.dens.append({
				"id": int(d.get("id", 0)), "sector_id": s2.id,
				"cell": Vector2i(int(cc[0]), int(cc[1])) if cc.size() >= 2 else Vector2i.ZERO,
				"spawn_timer": float(d.get("spawn_timer", 0.0)),
			})
	for raw2: Variant in (snap.get("animals", []) as Array):
		var aa: Dictionary = raw2 as Dictionary
		var c: Array = aa.get("cell", [0, 0]) as Array
		var cell: Vector2i = Vector2i(int(c[0]), int(c[1])) if c.size() >= 2 else Vector2i.ZERO
		var animal: Dictionary = {
			"id": int(aa.get("id", 0)), "species": String(aa.get("species", "hare")),
			"sector_id": int(aa.get("sector_id", 0)), "cell": cell,
			"den_id": int(aa.get("den_id", 0)), "state": String(aa.get("state", "idle")),
			"hp": float(aa.get("hp", 0.0)), "max_hp": float(aa.get("max_hp", 0.0)),
			"timer": float(aa.get("timer", 0.0)), "hop_timer": float(aa.get("hop_timer", 0.0)),
		}
		world.animals[int(animal["id"])] = animal
