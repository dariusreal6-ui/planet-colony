extends RefCounted
## Тесты наполнения мира: ягоды/собирательство/еда, зайцы/норы/охота, переработка,
## визуальные и UI-данные, state_hash и обратимый снимок WildlifeSystem.

const WildlifeScript = preload("res://scripts/systems/wildlife_system.gd")
const BuildMenuScript = preload("res://scripts/ui/build_menu.gd")
const ManagementPanelScript = preload("res://scripts/ui/colony_management_panel.gd")


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_data_and_ui() and ok
	ok = _test_generation() and ok
	ok = _test_spawn_limits_and_determinism() and ok
	ok = _test_foraging() and ok
	ok = _test_berries_and_meat_feed() and ok
	ok = _test_hunting_and_processing() and ok
	ok = _test_snapshot_and_hash() and ok
	return ok


static func _hour_tick(data: GameData, hour: int) -> int:
	# v18: с учётом утреннего старта (tick0 = 08:00).
	return posmod((hour - data.calendar_start_hour()) * data.ticks_per_day() / 24, data.ticks_per_day())


static func _reset_priorities(data: GameData, units: Array[Unit]) -> void:
	for u: Unit in units:
		for wt: String in data.work_type_ids():
			u.priorities[wt] = 0
		u.satiety = 1.0


static func _all_bushes(world: WorldState) -> int:
	var n: int = 0
	for s: Sector in world.planet.sectors:
		for c: SectorCell in s.cells:
			if c.resource == "berries":
				n += 1
	return n


# ---------------------------------------------------------------- 1. Данные и UI

static func _test_data_and_ui() -> bool:
	var t: MiniTest = MiniTest.new("Дикая природа: данные ресурсов, зданий, технологий и UI")
	var data: GameData = GameData.get_instance()

	for rid: String in ["berries", "meat", "hides", "leather"]:
		var e: Dictionary = data.resource_entry(rid)
		t.check(not e.is_empty(), "ресурс %s описан в resources.json" % rid)
		t.check(String(e.get("title", "")) != "", "у %s есть русское название" % rid)
		t.check(String(e.get("color", "")) != "", "у %s есть цвет для UI" % rid)
	t.near(float(data.resource_entry("berries").get("food_value", 0.0)), 0.7, 1e-9, "ягоды: food_value 0.7")
	t.near(float(data.resource_entry("meat").get("food_value", 0.0)), 1.0, 1e-9, "мясо: food_value 1.0")
	t.check(float(data.resource_entry("berries").get("p_base", 0.0)) > 0.0, "ягодные кусты медленно отрастают (p_base > 0)")
	t.check(String(data.resource_entry("berries").get("kind", "")) == "renewable", "ягоды — возобновляемый ресурс")
	t.check(data.recipe_entry("smoke_meat").get("input", {}).get("meat", 0.0) == 2.0, "smoke_meat: 2 мяса на входе")
	t.check(data.recipe_entry("smoke_meat").get("output", {}).get("food", 0.0) == 3.0, "smoke_meat: 3 еды на выходе")
	t.equal(String(data.recipe_entry("smoke_meat").get("building", "")), "hunter_hut", "smoke_meat готовится в охотничьей хижине")
	t.check(data.recipe_entry("tan_hides").get("input", {}).get("hides", 0.0) == 2.0, "tan_hides: 2 шкуры на входе")
	t.check(data.recipe_entry("tan_hides").get("output", {}).get("leather", 0.0) == 1.0, "tan_hides: 1 кожа на выходе")
	t.equal(String(data.recipe_entry("tan_hides").get("requires_tech", "")), "hunting", "tan_hides требует технологию «Охота»")

	var hut: Dictionary = data.building_entry("hunter_hut")
	t.check(not hut.is_empty(), "hunter_hut описан в buildings.json")
	t.equal(String(hut.get("requires_tech", "")), "hunting", "охотничья хижина открывается технологией hunting")
	t.equal(String(hut.get("default_recipe", "")), "smoke_meat", "по умолчанию хижина коптит мясо")
	t.check(int(hut.get("worker_slots", 0)) >= 1, "у хижины есть рабочие места")

	var techs: Array[String] = data.tech_ids()
	t.check(techs.has("foraging") and techs.has("hunting"), "технологии foraging и hunting добавлены")
	for legacy: String in ["forestry", "metallurgy", "agriculture", "scholarship", "irrigation", "blacksmithing", "tools", "engineering"]:
		t.check(techs.has(legacy), "старая технология %s сохранена" % legacy)
	t.check((data.tech_entry("hunting").get("unlocks", []) as Array).has("building:hunter_hut"), "hunting открывает hunter_hut")
	t.check((data.tech_entry("foraging").get("effects", {}) as Dictionary).has("forage_yield_mult"), "foraging даёт forage_yield_mult")

	var works: Array[String] = data.work_type_ids()
	t.check(works.has("foraging") and works.has("hunting"), "виды работ foraging/hunting добавлены")
	t.equal(data.requires_skill(data.work_type_entry("foraging")), "plants", "сбор ягод требует plants")
	t.equal(data.requires_skill(data.work_type_entry("hunting")), "animals", "охота требует animals")
	t.equal(String(data.work_type_entry("hunting").get("requires_tech", "")), "hunting", "hunting — технологический вид работы")
	t.equal(data.work_quick_start_profiles().size(), 3, "три роли быстрого старта сохранены")
	t.check(int(data.colonist_entry("settler").get("skills", {}).get("animals", 0)) >= 1, "стартовый поселенец умеет animals (охота доступна после технологии)")

	# UI: окно строительства, панель колонии и иконка знают новое здание.
	t.check((BuildMenuScript.ORDER as Array).has("hunter_hut"), "hunter_hut есть в build_menu.ORDER")
	t.check((BuildMenuScript.TIPS as Dictionary).has("hunter_hut"), "hunter_hut есть в подсказках build_menu.TIPS")
	t.check((ManagementPanelScript.BUILDABLE as Array).has("hunter_hut"), "hunter_hut есть в ColonyManagementPanel.BUILDABLE")
	t.check((ManagementPanelScript.SHORT_BUILDINGS as Dictionary).has("hunter_hut"), "hunter_hut есть в SHORT_BUILDINGS")
	t.check((BuildMenuScript.ORDER as Array).size() == 13, "в окне строительства 13 карточек (11 прежних + склад, обменный пункт; ратуша — только апгрейд)")

	# Эффекты технологий.
	var w: WorldState = WorldState.new()
	t.near(TechnologyEffects.forage_yield_mult(w, 1, data), 1.0, 1e-9, "без foraging бонус сбора = 1.0")
	t.near(TechnologyEffects.hunt_yield_mult(w, 1, data), 1.0, 1e-9, "без hunting бонус добычи = 1.0")
	w.unlock_tech("foraging", 1)
	w.unlock_tech("hunting", 1)
	t.near(TechnologyEffects.forage_yield_mult(w, 1, data), 1.3, 1e-9, "foraging: сбор ягод ×1.30")
	t.near(TechnologyEffects.gather_mult(w, 1, "berries", data), 1.3, 1e-9, "GatherSystem: gather_mult(berries) = 1.30")
	t.near(TechnologyEffects.hunt_yield_mult(w, 1, data), 1.25, 1e-9, "hunting: добыча с зайцев ×1.25")
	return t.finish()


# ---------------------------------------------------------------- 2. Детерминированная генерация

static func _test_generation() -> bool:
	var t: MiniTest = MiniTest.new("Дикая природа: детерминированная генерация кустов и нор")
	var data: GameData = GameData.get_instance()
	var p1: Planet = PlanetGenerator.generate(data.default_seed(), data)
	var p2: Planet = PlanetGenerator.generate(data.default_seed(), data)

	var den_fp_1: Array = []
	var den_fp_2: Array = []
	var total_dens: int = 0
	var limits_ok: bool = true
	var cells_ok: bool = true
	var ids_ok: bool = true
	var capital_ok: bool = true
	var den_ids: Dictionary = {}
	var total_bushes: int = 0
	var bush_limits_ok: bool = true
	var bush_cells_ok: bool = true
	for i: int in range(p1.sectors.size()):
		var s1: Sector = p1.sectors[i]
		var s2: Sector = p2.sectors[i]
		var c1: Array = []
		var c2: Array = []
		for d: Dictionary in s1.dens:
			var cell: Vector2i = d.get("cell", Vector2i(-1, -1)) as Vector2i
			c1.append([int(d.get("id", 0)), cell.x, cell.y])
		for d2: Dictionary in s2.dens:
			var cell2: Vector2i = d2.get("cell", Vector2i(-1, -1)) as Vector2i
			c2.append([int(d2.get("id", 0)), cell2.x, cell2.y])
		den_fp_1.append(c1)
		den_fp_2.append(c2)
		total_dens += s1.dens.size()
		if s1.dens.size() < 2 or s1.dens.size() > 4:
			limits_ok = false
		if s1.dens.size() != s2.dens.size():
			limits_ok = false
		var used_cells: Dictionary = {}
		for d3: Dictionary in s1.dens:
			var dc: Vector2i = d3.get("cell", Vector2i(-1, -1)) as Vector2i
			var cell_obj: SectorCell = s1.cell_at_vec(dc)
			if cell_obj == null or not cell_obj.passable or cell_obj.resource != "" or not ["land", "forest", "lowland"].has(cell_obj.terrain):
				cells_ok = false
			if used_cells.has(dc):
				cells_ok = false
			used_cells[dc] = true
			if den_ids.has(int(d3.get("id", 0))):
				ids_ok = false
			den_ids[int(d3.get("id", 0))] = true
			if s1.is_capital and maxi(absi(dc.x - p1.capital_cell.x), absi(dc.y - p1.capital_cell.y)) <= 2:
				capital_ok = false
		# Ягоды: лимит/рельеф/запас.
		var bcount: int = 0
		for c: SectorCell in s1.cells:
			if c.resource != "berries":
				continue
			bcount += 1
			total_bushes += 1
			if not ["land", "forest", "lowland"].has(c.terrain):
				bush_cells_ok = false
			if c.amount <= 0.0 or c.amount > c.max_amount + 1e-6 or c.max_amount < 10.0 or c.max_amount > 16.0:
				bush_cells_ok = false
		if bcount > 9 or bcount < 3:
			bush_limits_ok = false
		if s1.is_capital and bcount < 4:
			bush_limits_ok = false

	t.check(total_dens > 0, "норы сгенерированы (всего %d)" % total_dens)
	t.check(limits_ok, "нор 2–4 на сектор, одинаково при одном seed")
	t.check(cells_ok, "норы на уникальных свободных проходимых клетках подходящего рельефа")
	t.check(ids_ok, "id нор уникальны")
	t.check(capital_ok, "норы не вплотную к столице")
	t.equal(den_fp_1, den_fp_2, "один seed => одинаковые норы (id, клетки)")
	t.check(total_bushes >= 21, "ягодные кусты сгенерированы во всех секторах (всего %d)" % total_bushes)
	t.check(bush_limits_ok, "кустов 3–9 на сектор, в столице минимум 4")
	t.check(bush_cells_ok, "кусты только на land/forest/lowland, cell_max 10–16, запас в (0, max]")
	t.check(p1.capital_sector().total_resource("wood") > 0.0 and p1.capital_sector().total_resource("iron") > 0.0, "старые гарантии столицы (дерево/железо) сохранены")
	t.check(p1.capital_sector().total_resource("berries") > 0.0, "в столичном секторе есть ягоды")
	return t.finish()


# ---------------------------------------------------------------- 3. Зайцы: лимит, кулдаун, детерминизм

static func _test_spawn_limits_and_determinism() -> bool:
	var t: MiniTest = MiniTest.new("Дикая природа: зайцы — кулдаун появления, лимит, детерминизм")
	var data: GameData = GameData.get_instance()
	var s: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = s.world
	s.sim.step(0.1)
	t.check(w.wildlife_initialized, "первый тик инициализирует дикую природу")
	t.check(w.animals.size() > 0, "после первого тика зайцы выпущены из нор (%d)" % w.animals.size())
	var hare_cfg: Dictionary = data.wildlife.get("hare", {}) as Dictionary
	var max_h: int = int(hare_cfg.get("max_per_sector", 5))
	var min_interval: float = float(hare_cfg.get("spawn_interval_min", 20.0))
	t.check(max_h == 5, "лимит зайцев на сектор = 5 (wildlife.json)")
	var any_ok: bool = true
	for a: Dictionary in w.animals.values():
		if String(a.get("species", "")) != "hare" or float(a.get("max_hp", 0.0)) <= 0.0 or float(a.get("hp", 0.0)) != float(a.get("max_hp", 0.0)):
			any_ok = false
		if int(a.get("den_id", 0)) == 0 or w.get_den(int(a.get("den_id", 0))).is_empty():
			any_ok = false
	t.check(any_ok, "у всех зайцев корректные id/den_id/HP")
	var local_counts: Dictionary = {}
	var limits_ok: bool = true
	for sid: int in range(w.planet.sectors.size()):
		var n: int = w.animals_in_sector(sid).size()
		local_counts[sid] = n
		if n > max_h:
			limits_ok = false
	t.check(limits_ok, "ни в одном секторе не больше 5 зайцев")

	# Выбираем сектор, где есть место для пополнения.
	var target_sid: int = -1
	for sid2: int in range(w.planet.sectors.size()):
		if int(local_counts[sid2]) < max_h and not w.dens_in_sector(sid2).is_empty():
			target_sid = sid2
			break
	t.check(target_sid >= 0, "есть сектор с норами и свободным лимитом")
	if target_sid < 0:
		return t.finish()
	var count0: int = w.animals_in_sector(target_sid).size()
	var elapsed: float = 0.0
	# Первые 10 секунд пополнения быть не должно: минимальный кулдаун 20 с.
	for i: int in range(100):
		s.sim.step(0.1)
		elapsed += 0.1
	t.equal(w.animals_in_sector(target_sid).size(), count0, "раньше 20 с новые зайцы не появляются")
	var first_spawn_at: float = -1.0
	var guard: int = 0
	while first_spawn_at < 0.0 and guard < 600:
		s.sim.step(0.1)
		elapsed += 0.1
		guard += 1
		if w.animals_in_sector(target_sid).size() > count0:
			first_spawn_at = elapsed
	t.check(first_spawn_at >= min_interval - 0.11, "первое пополнение не раньше 20 с (%.1f с)" % first_spawn_at)
	t.check(first_spawn_at > 0.0 and first_spawn_at <= 45.0, "нора выпускает зайца в пределах ~20–40 с (%.1f с)" % first_spawn_at)
	# Догоняем до лимита и убеждаемся, что он не превышается.
	guard = 0
	var exceeded: bool = false
	while w.animals_in_sector(target_sid).size() < max_h and guard < 2400:
		s.sim.step(0.1)
		guard += 1
		if w.animals_in_sector(target_sid).size() > max_h:
			exceeded = true
	t.equal(w.animals_in_sector(target_sid).size(), max_h, "сектор заполняется до лимита 5")
	t.check(not exceeded, "лимит 5 не превышается при пополнении")
	var at_limit: int = w.animals_in_sector(target_sid).size()
	for i: int in range(450):
		s.sim.step(0.1)
	t.equal(w.animals_in_sector(target_sid).size(), at_limit, "на лимите новых зайцев нет даже через 45 с")

	# Детерминизм двух одинаковых партий.
	var a: GameSession = GameSession.new(data.default_seed(), data, [])
	var b: GameSession = GameSession.new(data.default_seed(), data, [])
	a.step_ticks(80)
	b.step_ticks(80)
	t.equal(a.state_hash(), b.state_hash(), "одинаковый seed и 80 тиков => одинаковый state_hash (с зайцами/норами)")
	t.equal(WorldState.canonical(WildlifeScript.snapshot(a.world)), WorldState.canonical(WildlifeScript.snapshot(b.world)), "снимок дикой природы детерминирован")
	return t.finish()


# ---------------------------------------------------------------- 4. Сбор ягод

static func _test_foraging() -> bool:
	var t: MiniTest = MiniTest.new("Дикая природа: сбор ягод — авто по приоритету, carry до 5, склад и куст")
	var data: GameData = GameData.get_instance()
	var s: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = s.world
	s.sim.step(0.1)
	var home: Colony = w.colonies_of(1)[0]
	var sector: Sector = w.get_sector(home.sector_id)
	var units: Array[Unit] = w.units_of(1)
	_reset_priorities(data, units)
	var forager: Unit = units[0]
	forager.skills["plants"] = 1
	forager.priorities["foraging"] = 3
	w.tick = _hour_tick(data, 10) - 1
	s.sim._pending_ticks = 0.0
	w.clock.set_paused(false)
	s.sim.step(0.1)
	t.equal(forager.order_kind, Unit.ORDER_GATHER, "приоритет «Сбор ягод» назначает ORDER_GATHER")
	t.check(forager.auto_order, "сбор ягод поставлен автоматически")
	var target: SectorCell = sector.cell_at_vec(forager.order_cell)
	t.check(target != null and target.resource == "berries", "цель — ягодный куст")
	t.check(forager.order_kind != Unit.ORDER_MINE, "сбор ягод не путается с рудником")

	var total_before: float = sector.total_resource("berries")
	var saw_carry: bool = false
	var saw_haul: bool = false
	var saw_plants_xp: bool = false
	var guard: int = 0
	while home.stock_of("berries") < 5.0 - 1e-6 and guard < 2000:
		s.sim.step(0.1)
		guard += 1
		if forager.carry_type == "berries" and forager.carry_amount > 0 and forager.carry_amount <= 5:
			saw_carry = true
		if forager.order_kind == Unit.ORDER_FORAGE_HAUL:
			saw_haul = true
		if forager.skill_xp_of("plants") > 0.0 or forager.skill_level("plants") > 1:
			saw_plants_xp = true
	t.check(home.stock_of("berries") >= 5.0 - 1e-6, "ягоды физически доставлены на склад (%.1f за %d тиков)" % [home.stock_of("berries"), guard])
	t.check(saw_carry, "сбор идёт в руки: carry_type = berries, не больше 5")
	t.check(saw_haul, "после заполнения рук — ORDER_FORAGE_HAUL")
	t.check(saw_plants_xp, "сбор ягод даёт опыт навыка plants")
	t.check(sector.total_resource("berries") < total_before - 1e-6, "запас кустов уменьшился (%.1f -> %.1f)" % [total_before, sector.total_resource("berries")])
	t.equal(forager.carry_amount <= forager.carry_capacity, true, "перенос не превышает carry_capacity")

	# Ручной сбор: команда GATHER по кусту работает без приоритета.
	for wt: String in data.work_type_ids():
		forager.priorities[wt] = 0
	forager.clear_orders()
	var manual_u: Unit = units[1]
	var manual_cell: Vector2i = Vector2i(-1, -1)
	for c: SectorCell in sector.cells:
		if c.resource == "berries" and c.amount > 0.0:
			manual_cell = Vector2i(c.x, c.y)
			break
	var cres: Dictionary = s.commands.execute(Command.make_gather(1, [manual_u.id], manual_cell))
	t.check(bool(cres.get("ok", false)), "ручная команда GATHER по кусту принята")
	t.equal(manual_u.order_kind, Unit.ORDER_GATHER, "ручной сбор — ORDER_GATHER")
	t.check(not manual_u.auto_order, "ручной приказ остаётся ручным")
	t.equal(manual_u.order_cell, manual_cell, "цель ручного сбора — выбранный куст")

	# Куст истощается до 0 и остаётся на карте (для отрастания), а не исчезает.
	if target != null:
		target.amount = 0.75
		target.max_amount = 12.0
		target.resource = "berries"
		forager.carry_type = ""
		forager.carry_amount = 0
		forager.chop_progress = 0.0
		forager.clear_orders()
		var tcell: Vector2i = Vector2i(target.x, target.y)
		var deplete_cmd: Dictionary = s.commands.execute(Command.make_gather(1, [forager.id], tcell))
		t.check(bool(deplete_cmd.get("ok", false)), "ручной сбор нацелен на куст с остатком 0.75")
		guard = 0
		while target.amount > 0.0 and guard < 800:
			s.sim.step(0.1)
			guard += 1
		t.near(target.amount, 0.0, 1e-6, "куст с остатком 0.75 истощается ровно в 0")
		t.equal(target.resource, "berries", "истощённый куст остаётся на карте (потом отрастает)")
	return t.finish()


# ---------------------------------------------------------------- 5. Ягоды и мясо как еда

static func _test_berries_and_meat_feed() -> bool:
	var t: MiniTest = MiniTest.new("Дикая природа: ягоды и мясо реально снижают голод")
	var data: GameData = GameData.get_instance()
	var s: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = s.world
	s.sim.step(0.1)
	var home: Colony = w.colonies_of(1)[0]
	var units: Array[Unit] = w.units_of(1)
	_reset_priorities(data, units)
	var u: Unit = units[0]
	home.stock["food"] = 0.0
	home.stock["meat"] = 0.0
	home.stock["berries"] = 1.0
	u.satiety = 0.55
	var guard: int = 0
	var sat_before: float = u.satiety
	while u.satiety <= sat_before + 0.05 and guard < 300:
		s.sim.step(0.1)
		guard += 1
	t.check(u.satiety > sat_before + 0.05, "голодный колонист поел ягод: сытость %.2f -> %.2f" % [sat_before, u.satiety])
	t.check(home.stock_of("berries") < 1.0 - 1e-6, "запас ягод на складе уменьшился (%.3f)" % home.stock_of("berries"))
	t.near(home.stock_of("food"), 0.0, 1e-6, "готовая еда не тратилась, пока были ягоды")
	t.check(u.order_kind != Unit.ORDER_EAT, "после еды приказ EAT завершён")

	# Мясо — полноценная еда (food_value 1.0).
	home.stock["berries"] = 0.0
	home.stock["meat"] = 1.0
	home.stock["food"] = 0.0
	u.clear_orders()
	u.satiety = 0.55
	sat_before = u.satiety
	guard = 0
	while u.satiety <= sat_before + 0.05 and guard < 300:
		s.sim.step(0.1)
		guard += 1
	t.check(u.satiety > sat_before + 0.05, "голодный колонист поел мяса: сытость %.2f -> %.2f" % [sat_before, u.satiety])
	t.check(home.stock_of("meat") < 1.0 - 1e-6, "запас мяса уменьшился (%.3f)" % home.stock_of("meat"))
	t.near(home.stock_of("food"), 0.0, 1e-6, "готовая еда не тратилась, пока было мясо")
	return t.finish()


# ---------------------------------------------------------------- 6. Охота и переработка

static func _find_hut_cell(world: WorldState, sector: Sector, home: Colony) -> Vector2i:
	for r: int in range(1, 6):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c: SectorCell = sector.cell_at(home.cell.x + dx, home.cell.y + dy)
				if c == null or not c.passable or not c.is_free() or c.resource != "":
					continue
				if not world.den_at(home.sector_id, Vector2i(c.x, c.y)).is_empty():
					continue
				return Vector2i(c.x, c.y)
	return Vector2i(-1, -1)


static func _test_hunting_and_processing() -> bool:
	var t: MiniTest = MiniTest.new("Дикая природа: охота, перенос мяса/шкур, хижина и переработка")
	var data: GameData = GameData.get_instance()
	var s: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = s.world
	s.sim.step(0.1)
	var home: Colony = w.colonies_of(1)[0]
	var sector: Sector = w.get_sector(home.sector_id)
	var units: Array[Unit] = w.units_of(1)
	_reset_priorities(data, units)
	var hunter: Unit = units[0]
	hunter.skills["animals"] = 1
	hunter.priorities["hunting"] = 4
	w.tick = _hour_tick(data, 10) - 1
	s.sim._pending_ticks = 0.0
	w.clock.set_paused(false)
	s.sim.step(0.1)
	t.check(hunter.order_kind != Unit.ORDER_HUNT and hunter.order_kind != Unit.ORDER_HUNT_HAUL, "без технологии «Охота» приоритет охоты не назначает охотника")
	t.check(not hunter.auto_order, "без технологии авто-приказ не выставлен")

	var hut_cell: Vector2i = _find_hut_cell(w, sector, home)
	t.check(hut_cell.x >= 0, "найдена клетка под охотничью хижину")
	var hut: Building = w.add_building(home, "hunter_hut", home.sector_id, hut_cell, 0.0)
	hut.complete = true
	hut.recipe_id = "smoke_meat"
	w.unlock_tech("hunting", 1)
	s.sim.step(0.1)
	t.check(hunter.order_kind == Unit.ORDER_HUNT or hunter.order_kind == Unit.ORDER_HUNT_HAUL, "после технологии hunting охотник берёт зайца")
	t.check(hunter.auto_order, "охота назначена автоматически")

	var animals_before: int = w.animals.size()
	var saw_hunt: bool = false
	var saw_hunt_haul: bool = false
	var saw_meat_carry: bool = false
	var saw_hides_pending: bool = false
	var carry_ok: bool = true
	var guard: int = 0
	while (home.stock_of("meat") < 1.0 or home.stock_of("hides") < 1.0) and guard < 4000:
		s.sim.step(0.1)
		guard += 1
		if hunter.order_kind == Unit.ORDER_HUNT:
			saw_hunt = true
		if hunter.order_kind == Unit.ORDER_HUNT_HAUL:
			saw_hunt_haul = true
		if hunter.carry_type == "meat" and hunter.carry_amount > 0:
			saw_meat_carry = true
			if hunter.carry_amount > hunter.carry_capacity:
				carry_ok = false
		if hunter.hunt_hides_pending > 0:
			saw_hides_pending = true
	t.check(home.stock_of("meat") >= 1.0 - 1e-6, "мясо доставлено на склад (%.1f за %d тиков)" % [home.stock_of("meat"), guard])
	t.check(home.stock_of("hides") >= 1.0 - 1e-6, "шкуры доставлены на склад (%.1f)" % home.stock_of("hides"))
	t.check(saw_hunt, "охотник реально шёл на зайца (ORDER_HUNT)")
	t.check(saw_hunt_haul, "после добычи — ORDER_HUNT_HAUL")
	t.check(saw_meat_carry and carry_ok, "мясо переносилось в руках в пределах carry_capacity")
	t.check(saw_hides_pending, "шкуры переносились вместе с добычей (hunt_hides_pending)")
	t.check(float(hut.storage.get("meat", 0.0)) >= 1.0, "мясо учтено в storage охотничьей хижины (%.1f)" % float(hut.storage.get("meat", 0.0)))
	t.check(float(hut.storage.get("hides", 0.0)) >= 1.0, "шкуры учтены в storage охотничьей хижины (%.1f)" % float(hut.storage.get("hides", 0.0)))
	t.check(w.animals.size() < animals_before, "как минимум один заяц убит (животных %d -> %d)" % [animals_before, w.animals.size()])

	# Останавливаем охоту, чтобы она не мешала переработке.
	forager_off(hunter)

	# smoke_meat: 2 мяса -> 3 еды (повар у хижины).
	var cook: Unit = units[1]
	var tanner: Unit = units[2]
	_reset_priorities(data, units)
	cook.skills["cooking"] = 1
	hut.recipe_id = "smoke_meat"
	home.stock["meat"] = 2.0
	home.stock["food"] = 0.0
	var meat_before: float = home.stock_of("meat") + float(hut.storage.get("meat", 0.0))
	cook.priorities["cooking"] = 4
	w.tick = _hour_tick(data, 10) - 1
	s.sim._pending_ticks = 0.0
	s.sim.step(0.1)
	guard = 0
	while home.stock_of("food") < 3.0 - 1e-6 and guard < 1600:
		s.sim.step(0.1)
		guard += 1
	t.check(home.stock_of("food") >= 3.0 - 1e-6, "smoke_meat: 2 мяса -> 3 еды (food %.2f, %d тиков)" % [home.stock_of("food"), guard])
	# Часть мяса охотники уже положили в storage хижины; ProductionSystem сначала
	# расходует storage, затем склад колонии. Проверяем сумму.
	t.near(home.stock_of("meat") + float(hut.storage.get("meat", 0.0)), meat_before - 2.0, 1e-6, "smoke_meat списал ровно 2 мяса (склад + storage)")
	t.check(cook.order_kind == Unit.ORDER_PRODUCE and cook.order_task_id == hut.id, "повар работает в охотничьей хижине")

	# tan_hides: 2 шкуры -> 1 кожа (ремесленник, смена рецепта).
	cook.priorities["cooking"] = 0
	tanner.skills["crafting"] = 1
	tanner.priorities["crafting"] = 4
	home.stock["hides"] = 2.0
	home.stock["leather"] = 0.0
	var hides_before: float = home.stock_of("hides") + float(hut.storage.get("hides", 0.0))
	var setr: Dictionary = s.commands.execute(Command.make_set_recipe(1, hut.id, "tan_hides", []))
	t.check(bool(setr.get("ok", false)), "SET_RECIPE tan_hides принят")
	w.tick = _hour_tick(data, 10) - 1
	s.sim._pending_ticks = 0.0
	guard = 0
	while home.stock_of("leather") < 1.0 - 1e-6 and guard < 1600:
		s.sim.step(0.1)
		guard += 1
	t.check(home.stock_of("leather") >= 1.0 - 1e-6, "tan_hides: 2 шкуры -> 1 кожа (leather %.0f, %d тиков)" % [home.stock_of("leather"), guard])
	t.near(home.stock_of("hides") + float(hut.storage.get("hides", 0.0)), hides_before - 2.0, 1e-6, "tan_hides списал ровно 2 шкуры (склад + storage)")
	t.equal(hut.recipe_id, "tan_hides", "рецепт хижины сменён на tan_hides")
	t.check(tanner.order_kind == Unit.ORDER_PRODUCE and tanner.order_task_id == hut.id, "ремесленник работает в охотничьей хижине")

	# Ручной приказ HUNT (ПКМ по зайцу) и отказ без технологии.
	var s2: GameSession = GameSession.new(data.default_seed(), data, [])
	s2.sim.step(0.1)
	var w2: WorldState = s2.world
	var home2: Colony = w2.colonies_of(1)[0]
	var units2: Array[Unit] = w2.units_of(1)
	_reset_priorities(data, units2)
	var hare2: Dictionary = {}
	for a: Dictionary in w2.animals_in_sector(home2.sector_id):
		hare2 = a
		break
	t.check(not hare2.is_empty(), "в столичном секторе есть заяц для ручного приказа")
	if not hare2.is_empty():
		var hcell: Vector2i = hare2.get("cell", Vector2i(-1, -1)) as Vector2i
		var no_tech: Dictionary = s2.commands.execute(Command.make_hunt(1, [units2[0].id], hcell))
		t.equal(String(no_tech.get("reason", "")), "tech required", "ручная охота без технологии отклонена")
		w2.unlock_tech("hunting", 1)
		var manual: Dictionary = s2.commands.execute(Command.make_hunt(1, [units2[0].id], hcell))
		t.check(bool(manual.get("ok", false)), "ручная команда HUNT принята после технологии")
		t.equal(units2[0].order_kind, Unit.ORDER_HUNT, "ручной приказ — ORDER_HUNT")
		t.equal(units2[0].order_task_id, int(hare2.get("id", 0)), "цель ручной охоты — выбранный заяц")
		t.check(not units2[0].auto_order, "ручной приказ охоты остаётся ручным")
	return t.finish()


## Выключить охоту у юнита (после проверки), не трогая остальных.
static func forager_off(u: Unit) -> void:
	u.priorities["hunting"] = 0
	u.clear_orders()
	u.carry_type = ""
	u.carry_amount = 0
	u.hunt_hides_pending = 0


# ---------------------------------------------------------------- 7. Снимок и state_hash

static func _test_snapshot_and_hash() -> bool:
	var t: MiniTest = MiniTest.new("Дикая природа: state_hash и обратимый снимок сохранения")
	var data: GameData = GameData.get_instance()
	var s: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = s.world
	s.sim.step(0.1)
	t.check(w.animals.size() > 0 and w.dens_in_sector(w.colonies_of(1)[0].sector_id).size() > 0, "в состоянии есть зайцы и норы")
	var snap: Dictionary = WildlifeScript.snapshot(w)
	var before: String = WorldState.canonical(snap)
	var hash0: int = w.state_hash()
	# Меняем только дикую природу: сдвигаем зайца, уменьшаем HP и таймер норы.
	var ids: Array = w.animals.keys()
	ids.sort()
	var aid: int = int(ids[0])
	var a: Dictionary = w.animals[aid] as Dictionary
	a["hp"] = float(a.get("hp", 0.0)) - 2.0
	a["cell"] = (a.get("cell", Vector2i.ZERO) as Vector2i) + Vector2i(1, 0)
	var sid: int = int(a.get("sector_id", 0))
	var den: Dictionary = w.dens_in_sector(sid)[0] as Dictionary
	den["spawn_timer"] = float(den.get("spawn_timer", 0.0)) + 7.0
	var hash1: int = w.state_hash()
	t.check(hash1 != hash0, "изменение зайца/норы меняет state_hash")
	WildlifeScript.restore(w, snap)
	t.equal(w.state_hash(), hash0, "restore(snapshot) возвращает state_hash к исходному")
	t.equal(WorldState.canonical(WildlifeScript.snapshot(w)), before, "snapshot -> restore -> snapshot канонически совпадает")
	t.equal(w.animals.size(), ids.size(), "после restore все зайцы на месте")

	# Проверка, что в снимок входят и шкуры/cooldown юнита (сериализация Unit).
	var u: Unit = w.units_of(1)[0]
	u.hunt_cooldown = 0.35
	u.hunt_hides_pending = 3
	var copy: Unit = Unit.new()
	copy.from_dict(u.to_dict())
	t.near(copy.hunt_cooldown, 0.35, 1e-9, "Unit.to_dict/from_dict сохраняет hunt_cooldown")
	t.equal(copy.hunt_hides_pending, 3, "Unit.to_dict/from_dict сохраняет hunt_hides_pending")
	t.equal(WorldState.canonical(copy.to_dict()), WorldState.canonical(u.to_dict()), "Unit round-trip с полями охоты канонически совпадает")
	return t.finish()
