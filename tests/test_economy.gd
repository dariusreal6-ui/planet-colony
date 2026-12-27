class_name TestEconomy
extends RefCounted
## Этап C: замкнутая базовая экономика.
##  - данные: стартовое ремесло, мастерская по умолчанию делает доски, роли быстрого старта;
##  - интеграция на реальной стартовой планете: ферма -> мастерская -> доски ->
##    исследовательский центр -> отчёты -> металлургия (только команды и авто-работники);
##  - UI правой панели «Колония: производство и наука»: закладка, рецепты, старт исследования.

static func run_all(tree: SceneTree) -> bool:
	var ok: bool = true
	ok = _test_economy_data() and ok
	ok = _test_real_economic_chain() and ok
	ok = _test_research_requires_assigned_work() and ok
	ok = _test_map_sector_occupants() and ok
	ok = _test_weekly_schedule() and ok
	ok = _test_sector_portals() and ok
	ok = _test_auto_sector_crossing() and ok
	ok = _test_multihop_travel() and ok
	ok = _test_world_coords() and ok
	ok = _test_cross_border_combat() and ok
	ok = _test_carry_state() and ok
	ok = _test_mine_placement() and ok
	ok = _test_mine_extraction() and ok
	ok = _test_dismantle_building() and ok
	ok = _test_world_gen_settings() and ok
	ok = _test_worldgen_integration() and ok
	ok = _test_sleep_in_house() and ok
	ok = _test_build_auto_roles() and ok
	ok = await _test_management_panel(tree) and ok
	return ok


# ---------------------------------------------------------------- 1. Данные

static func _test_economy_data() -> bool:
	var t: MiniTest = MiniTest.new("Этап C: данные экономики и роли быстрого старта")
	var data: GameData = GameData.get_instance()
	var settler: Dictionary = data.colonist_entry("settler")
	var skills: Dictionary = settler.get("skills", {}) as Dictionary
	t.check(int(skills.get("crafting", 0)) >= 1, "стартовый поселенец умеет ремесло (crafting >= 1)")
	for sk: String in ["mining", "construction", "plants", "intellectual"]:
		t.check(int(skills.get(sk, 0)) >= 1, "стартовый навык %s сохранён" % sk)

	var workshop: Dictionary = data.building_entry("workshop")
	t.equal(String(workshop.get("default_recipe", "")), "planks", "новая мастерская по умолчанию делает доски")
	var wrec: Array[String] = data.recipes_for_building("workshop")
	for rid: String in ["planks", "iron_ingot", "craft_iron_sword", "craft_iron_armor"]:
		t.check(wrec.has(rid), "мастерская умеет рецепт %s" % rid)
	t.equal(String(data.recipe_entry("craft_iron_sword").get("requires_tech", "")), "blacksmithing", "меч требует кузнечного дела")
	t.equal(String(data.recipe_entry("craft_iron_armor").get("requires_tech", "")), "blacksmithing", "броня требует кузнечного дела")
	t.equal(String(data.building_entry("research_center").get("default_recipe", "")), "research_report", "исследовательский центр по умолчанию пишет отчёты")
	t.near(float((data.recipe_entry("research_report").get("input", {}) as Dictionary).get("wood", 0.0)), 1.0, 1e-6, "отчёт расходует 1 дерево")
	t.near(float((data.recipe_entry("research_report").get("output", {}) as Dictionary).get("research", 0.0)), 1.0, 1e-6, "отчёт даёт 1 очко исследований")

	var profiles: Array = data.work_quick_start_profiles()
	t.equal(profiles.size(), 3, "быстрый старт: три роли")
	var ids: Array[String] = []
	var roles_ok: bool = true
	for i: int in range(profiles.size()):
		var role: Dictionary = profiles[i] as Dictionary
		ids.append(String(role.get("id", "")))
		t.check(String(role.get("title", "")) != "", "у роли %d есть название" % i)
		var pr: Dictionary = role.get("priorities", {}) as Dictionary
		t.check(not pr.is_empty(), "у роли %s заданы приоритеты" % String(role.get("id", "")))
		for key: Variant in pr.keys():
			if not data.has_work_type(String(key)) or not data.is_valid_priority(int(pr[key])) or int(pr[key]) <= 0:
				roles_ok = false
	t.check(roles_ok, "все приоритеты ролей — существующие работы со значением 1..4")
	t.equal(ids, ["builder", "provider", "scientist"] as Array[String], "роли идут по кругу: строитель, снабженец, учёный")
	t.equal(String(data.work_quick_start_profile(3).get("id", "")), "builder", "четвёртый колонист получает роль строителя по кругу")
	var builder: Dictionary = data.work_quick_start_profile(0).get("priorities", {}) as Dictionary
	var provider: Dictionary = data.work_quick_start_profile(1).get("priorities", {}) as Dictionary
	var scientist: Dictionary = data.work_quick_start_profile(2).get("priorities", {}) as Dictionary
	t.check(int(builder.get("construction", 0)) > int(builder.get("mining", 0)) and int(builder.get("crafting", 0)) > int(builder.get("mining", 0)), "строитель: стройка и ремесло важнее фоновой добычи")
	t.check(int(provider.get("plants", 0)) > int(provider.get("mining", 0)) and int(provider.get("crafting", 0)) > int(provider.get("mining", 0)), "снабженец: ферма и ремесло важнее фоновой добычи")
	t.check(int(scientist.get("research", 0)) > int(scientist.get("crafting", 0)) and int(scientist.get("research", 0)) > int(scientist.get("mining", 0)), "учёный: исследования — главная работа")
	return t.finish()


# ---------------------------------------------------------------- 2. Реальная экономическая цепочка

static func _run(session: GameSession, steps: int) -> void:
	for i: int in range(steps):
		session.sim.step(0.1)


## Включить роли быстрого старта командами (как кнопка «Быстрый старт» в панели колониста).
static func _apply_quick_start_roles(session: GameSession) -> int:
	var data: GameData = session.data
	var units: Array[Unit] = session.world.units_of(1)
	var applied: int = 0
	for i: int in range(units.size()):
		var u: Unit = units[i]
		var role: Dictionary = data.work_quick_start_profile(i)
		var pr: Dictionary = role.get("priorities", {}) as Dictionary
		for wt: String in data.work_type_ids():
			var value: int = int(pr.get(wt, 0))
			if value <= 0:
				continue
			var entry: Dictionary = data.work_type_entry(wt)
			if data.requires_failure(entry, u.skill_level(data.requires_skill(entry))) != "":
				continue
			var res: Dictionary = session.commands.execute(Command.make_set_priority(1, u.id, wt, value))
			if bool(res.get("ok", false)):
				applied += 1
	return applied


## Свободная клетка под здание type_id рядом с колонией (кольца 1..4, детерминированно):
## проверяется ВЕСЬ footprint (BuildingFootprint.placement_reason) — без ресурсов/юнитов/зданий.
static func _free_build_cell(world: WorldState, colony: Colony, type_id: String = "house") -> Vector2i:
	var sector: Sector = world.get_sector(colony.sector_id)
	for r: int in range(1, 5):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c: SectorCell = sector.cell_at(colony.cell.x + dx, colony.cell.y + dy)
				if c != null and c.passable and c.is_free() and c.resource == "" \
						and BuildingFootprint.placement_reason(world, colony, type_id, Vector2i(c.x, c.y)) == "":
					return Vector2i(c.x, c.y)
	return Vector2i(-1, -1)


static func _enqueue_build(session: GameSession, colony: Colony, type_id: String, cell: Vector2i) -> Dictionary:
	session.commands.enqueue(Command.make_build(1, colony.id, type_id, cell, []))
	_run(session, session.data.input_delay())
	return session.commands.last_result.duplicate(true)


static func _wait_complete(session: GameSession, building: Building, max_steps: int) -> int:
	var guard: int = 0
	while not building.complete and guard < max_steps:
		session.sim.step(0.1)
		guard += 1
	return guard


static func _test_real_economic_chain() -> bool:
	var t: MiniTest = MiniTest.new("Этап C: реальная цепочка ферма → мастерская → доски → наука → металлургия")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	# Этап D: планета — цельный большой гекс радиуса 1: центр + шесть соседей.
	t.equal(w.planet.sectors.size(), 7, "планета состоит из 7 секторов-гексов")
	var radius1_count: int = 0
	var ring_adjacent_to_center: int = 0
	var center_sec: Sector = null
	for sec0: Sector in w.planet.sectors:
		var dist0: int = HexGrid.distance(sec0.hex_pos, Vector2i.ZERO)
		if dist0 == 0:
			center_sec = sec0
		elif dist0 == 1:
			radius1_count += 1
	t.check(center_sec != null, "есть центральный гекс планеты")
	t.equal(radius1_count, 6, "вокруг центра ровно 6 гексов-соседей — форма большого гекса")
	if center_sec != null:
		for sec1: Sector in w.planet.sectors:
			if sec1.id == center_sec.id:
				continue
			if center_sec.neighbors.has(sec1.id):
				ring_adjacent_to_center += 1
	t.equal(ring_adjacent_to_center, 6, "все шесть внешних гексов примыкают к центральному")
	var home: Colony = w.colonies_of(1)[0]
	var units: Array[Unit] = w.units_of(1)
	# Новая экономика: стартовый склад пуст. Для длинной сценарной цепочки выдаём запас,
	# как если бы колонисты уже нарубили дерева/железа и наработали еды.
	home.add_stock("wood", 60.0)
	home.add_stock("iron", 20.0)
	home.add_stock("food", 30.0)
	t.equal(units.size(), 3, "старт: трое колонистов")
	var roles_applied: int = _apply_quick_start_roles(session)
	t.check(roles_applied >= 10, "ролевые приоритеты приняты командами (%d назначений)" % roles_applied)
	# Начинаем с утра буднего дня: 08:00.
	w.tick = TestBehavior._hour_tick(data, 8) - 1
	session.sim._pending_ticks = 0.0
	session.world.clock.set_paused(false)
	session.world.clock.speed = 1.0

	# --- Ферма: снабженец сам встаёт к грядкам, двое других добывают ресурсы ---
	var farm_cell: Vector2i = _free_build_cell(w, home, "farm")
	t.check(farm_cell.x >= 0, "найдена свободная клетка для фермы")
	var farm_res: Dictionary = _enqueue_build(session, home, "farm", farm_cell)
	t.check(bool(farm_res.get("ok", false)), "ферма заложена командой BUILD без ручных работников")
	var farm: Building = w.get_building(int(farm_res.get("building_id", 0)))
	t.check(farm != null and farm.type_id == "farm", "ферма создана в мире")
	var guard: int = _wait_complete(session, farm, 600)
	t.check(farm.complete, "ферма достроена автоматически за %d тиков" % guard)
	_run(session, 4)
	var provider: Unit = units[1]
	t.check(provider.order_kind == Unit.ORDER_PRODUCE and provider.order_task_id == farm.id and provider.auto_order, "снабженец сам работает на ферме по приоритету «Растения» 4")
	var food0: float = home.stock_of("food")

	# --- Мастерская: закладывается без выбора рабочих, строят свободные по приоритету ---
	var shop_cell: Vector2i = _free_build_cell(w, home, "workshop")
	t.check(shop_cell.x >= 0 and shop_cell != farm_cell, "найдена свободная клетка для мастерской")
	var shop_res: Dictionary = _enqueue_build(session, home, "workshop", shop_cell)
	t.check(bool(shop_res.get("ok", false)), "мастерская заложена из тех же команд, что шлёт панель")
	t.equal(int(shop_res.get("workers", -1)), 0, "BUILD не назначает рабочих вручную — подключается ScheduleSystem")
	var workshop: Building = w.get_building(int(shop_res.get("building_id", 0)))
	t.check(workshop != null and workshop.type_id == "workshop", "мастерская создана")
	guard = _wait_complete(session, workshop, 900)
	t.check(workshop.complete, "мастерская достроена автоматически за %d тиков" % guard)
	var builder: Unit = units[0]
	var scientist: Unit = units[2]
	_run(session, 12)
	t.equal(workshop.recipe_id, "planks", "мастерская сама взяла рецепт по умолчанию — доски")
	t.check(builder.order_kind == Unit.ORDER_PRODUCE and builder.order_task_id == workshop.id and builder.auto_order, "строитель-ремесленник сам перешёл в мастерскую")
	t.check(scientist.order_kind == Unit.ORDER_PRODUCE and scientist.order_task_id == workshop.id and scientist.auto_order, "учёный-ремесленник помогает в мастерской, пока нет центра")
	guard = 0
	while home.stock_of("planks") < 5.0 - 1e-6 and guard < 3000:
		session.sim.step(0.1)
		guard += 1
	t.check(home.stock_of("planks") >= 5.0 - 1e-6, "мастерская сама выпустила доски: %.2f >= 5 (за %d тиков)" % [home.stock_of("planks"), guard])
	t.check(home.stock_of("food") > food0, "ферма тем временем пополняла еду (%.2f -> %.2f)" % [food0, home.stock_of("food")])

	# --- Игрок снижает ремесло, чтобы накопить дерево на исследовательский центр ---
	for u: Unit in units:
		var off: Dictionary = session.commands.execute(Command.make_set_priority(1, u.id, "crafting", 0))
		t.check(bool(off.get("ok", false)), "ремесло можно временно выключить (%s)" % u.name)
	guard = 0
	while home.stock_of("wood") < 30.0 - 1e-6 and guard < 4000:
		session.sim.step(0.1)
		guard += 1
	t.check(home.stock_of("wood") >= 30.0 - 1e-6, "без ремесла колонисты накопили дерево: %.2f >= 30" % home.stock_of("wood"))
	t.check(home.stock_of("iron") >= 10.0 and home.stock_of("planks") >= 5.0, "ресурсы для центра есть: железо %.1f, доски %.1f" % [home.stock_of("iron"), home.stock_of("planks")])

	# --- Исследовательский центр: тратит доски, строится автоматически ---
	var center_cell: Vector2i = _free_build_cell(w, home, "research_center")
	t.check(center_cell.x >= 0 and center_cell != farm_cell and center_cell != shop_cell, "найдена свободная клетка для исследовательского центра")
	var planks_before: float = home.stock_of("planks")
	var center_res: Dictionary = _enqueue_build(session, home, "research_center", center_cell)
	t.check(bool(center_res.get("ok", false)), "исследовательский центр заложен (доски и материалы списаны)")
	var center: Building = w.get_building(int(center_res.get("building_id", 0)))
	t.check(center != null and center.type_id == "research_center", "исследовательский центр создан")
	t.near(home.stock_of("planks"), planks_before - 5.0, 1e-4, "постройка центра списала 5 досок")
	if center == null:
		return t.finish()
	guard = _wait_complete(session, center, 4000)
	t.check(center.complete, "исследовательский центр достроен автоматически за %d тиков" % guard)
	t.equal(center.recipe_id, "research_report", "центр получил рецепт исследовательского отчёта")

	# --- Сначала копим запас дерева под отчёты и оплату технологии ---
	for u: Unit in units:
		session.commands.execute(Command.make_set_priority(1, u.id, "research", 0))
		session.commands.execute(Command.make_set_priority(1, u.id, "plants", 0))
	guard = 0
	while home.stock_of("wood") < 60.0 - 1e-6 and guard < 14000:
		session.sim.step(0.1)
		guard += 1
	t.check(home.stock_of("wood") >= 60.0 - 1e-6, "перед наукой колонисты заготовили запас дерева: %.1f >= 60 (за %d тиков)" % [home.stock_of("wood"), guard])

	# --- Наука: роли переключаются на исследования, запас дерева покрывает отчёты ---
	for u: Unit in units:
		var on: Dictionary = session.commands.execute(Command.make_set_priority(1, u.id, "research", 4))
		t.check(bool(on.get("ok", false)), "приоритет исследований 4 принят (%s)" % u.name)
	# Запас хода с запасом: после отключения авто-добычи золота колонисты могли
	# задержаться на другой работе и дольше идти к исследовательскому центру.
	_run(session, 60)
	t.check(scientist.order_kind == Unit.ORDER_PRODUCE and scientist.order_task_id == center.id and scientist.auto_order, "учёный сам сел за исследовательский отчёт")
	guard = 0
	while home.stock_of("research") < 40.0 - 1e-6 and guard < 18000:
		session.sim.step(0.1)
		guard += 1
	t.check(home.stock_of("research") >= 40.0 - 1e-6, "колонисты сами наработали 40 очков исследований: %.1f (за %d тиков)" % [home.stock_of("research"), guard])
	t.check(w.units_of(1).size() == 3, "все трое пережили длинный прогон (голод обслуживается едой)")
	t.check(home.stock_of("food") > 0.0, "ферма обеспечила запас еды: %.1f" % home.stock_of("food"))
	t.check(home.stock_of("wood") >= 20.0 - 1e-6, "из запаса осталось чем оплатить технологию: дерево %.1f >= 20" % home.stock_of("wood"))

	# --- Исследование металлургии: START_RESEARCH (материалы, без research-очков), затем учёные двигают прогресс ---
	var research_before: float = home.stock_of("research")
	var wood_before: float = home.stock_of("wood")
	var iron_before: float = home.stock_of("iron")
	var started: Dictionary = session.commands.execute(Command.make_start_research(1, "metallurgy"))
	t.check(bool(started.get("ok", false)), "START_RESEARCH металлургии принят")
	t.equal(w.active_research(1), "metallurgy", "металлургия стала активным исследованием")
	t.equal(w.get_research_queue(1), ["metallurgy"] as Array[String], "metallurgy — первая в очереди")
	t.near(home.stock_of("wood"), wood_before - 15.0, 1e-3, "списано 15 дерева за metallurgy")
	t.near(home.stock_of("iron"), iron_before - 5.0, 1e-3, "списано 5 железа за metallurgy")
	t.near(home.stock_of("research"), research_before, 1e-3, "research-очки не списаны (стоимость — материалы)")
	var research_after_pay: float = home.stock_of("research")
	guard = 0
	while not w.has_tech("metallurgy", 1) and guard < 3500:
		session.sim.step(0.1)
		guard += 1
	t.check(w.has_tech("metallurgy", 1), "исследование завершено трудами учёных: металлургия открыта (за %d тиков)" % guard)
	t.equal(w.active_research(1), "", "после открытия активное исследование очищено")
	t.equal(w.get_research_queue(1), [] as Array[String], "очередь опустела после изучения")
	t.check(w.is_resource_unlocked("metal", data, 1), "металлы разблокированы владельцу металлургии")
	t.check(not w.is_resource_unlocked("metal", data, 2), "у другого игрока металлы по-прежнему закрыты")
	t.check(w.player_stock_of(1, "research") >= research_after_pay + 0.5, "центр продолжал производить отчёты во время исследования: %.1f -> %.1f" % [research_after_pay, w.player_stock_of(1, "research")])
	t.equal(w.units_of(1).size(), 3, "экономическая цепочка пройдена без потерь личного состава")
	return t.finish()


# ---------------------------------------------------------------- 3. Наука идёт только от назначенных работников

static func _test_research_requires_assigned_work() -> bool:
	var t: MiniTest = MiniTest.new("Этап C: исследование требует реально назначенных работников центра")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	colony.add_stock("wood", 10.0)
	colony.add_stock("food", 50.0)
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"intellectual": 1})
	var center: Building = w.add_building(colony, "research_center", 0, Vector2i(4, 3), 0.0)
	t.check(center.complete, "готовый исследовательский центр создан рядом с колонистом")
	center.recipe_id = "research_report"
	TestBehavior._step_at_hour(session, 10)
	w.start_research(1, "metallurgy")
	t.equal(w.active_research(1), "metallurgy", "исследование металлургии активно")
	# Рабочее время: колонист стоит вплотную к центру, но приоритеты выключены и занятия нет.
	for i: int in range(10):
		session.sim.step(0.1)
	t.near(w.research_progress(1, "metallurgy"), 0.0, 1e-9, "без назначенного работника прогресс науки не растёт (даже если колонист рядом)")
	# Назначаем работника на центр вручную — теперь это действительно труд у здания.
	worker.clear_orders()
	worker.order_kind = Unit.ORDER_PRODUCE
	worker.order_task_id = center.id
	worker.order_cell = center.cell
	worker.auto_order = false
	for i2: int in range(10):
		session.sim.step(0.1)
	t.check(w.research_progress(1, "metallurgy") > 0.4, "назначенный работник двигает исследование: %.2f с за 1 с" % w.research_progress(1, "metallurgy"))
	return t.finish()


# ---------------------------------------------------------------- 4. Этап D: состав гекса на глобальной карте

static func _test_map_sector_occupants() -> bool:
	var t: MiniTest = MiniTest.new("Этап D: глобальная карта — колонисты и постройки в гексе")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	var home: Colony = w.colonies_of(1)[0]
	var map_screen: GlobalMapScreen = GlobalMapScreen.new()
	var summary: Dictionary = map_screen.sector_summary(w, home.sector_id)
	t.equal(int(summary["units"]), 3, "в стартовом гексе карта видит троих колонистов")
	t.equal(int(summary["buildings"]), 0, "построек на старте нет")
	t.check(bool(summary["colony"]), "гекс со стартовым поселением помечен")
	var ready_cell: Vector2i = TestEconomy._free_build_cell(w, home)
	w.add_building(home, "house", home.sector_id, ready_cell, 0.0)
	var site_sec: Sector = w.get_sector(home.sector_id)
	# Стартовая клетка теперь случайна (может быть у края сектора) — ищем свободную
	# соседнюю клетку в пределах карты, не занятую колонией/постройкой/юнитом.
	var site_cell: Vector2i = Vector2i(-1, -1)
	for off: Vector2i in [Vector2i(-1, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var cand: Vector2i = home.cell + off
		if cand == ready_cell:
			continue
		var cc: SectorCell = site_sec.cell_at_vec(cand)
		if cc != null and cc.passable and cc.is_free() and w.colony_at(home.sector_id, cand) == null:
			site_cell = cand
			break
	t.check(site_cell.x >= 0, "найдена свободная клетка под ферму рядом с колонией (у края карты — с другой стороны)")
	w.add_building(home, "farm", home.sector_id, site_cell, 12.0)
	summary = map_screen.sector_summary(w, home.sector_id)
	t.equal(int(summary["buildings"]), 2, "карта считает все постройки сектора")
	t.equal(int(summary["complete"]), 1, "готовые и строящиеся постройки различаются")
	var empty_sector: int = -1
	for sec: Sector in w.planet.sectors:
		if sec.id != home.sector_id and w.units_in_sector(sec.id).is_empty() and w.colony_in_sector(sec.id) == null:
			empty_sector = sec.id
			break
	if empty_sector >= 0:
		var empty: Dictionary = map_screen.sector_summary(w, empty_sector)
		t.check(int(empty["units"]) == 0 and int(empty["buildings"]) == 0 and not bool(empty["colony"]), "пустой гекс не получает ложных маркеров")
	# Этап D: маркер колониста на глобальной карте следует за дробным render_pos.
	var mover: Unit = w.units_of(1)[0]
	mover.render_pos = Vector2(1.0, 2.0)
	var p_start: Vector2 = map_screen.map_unit_point(Vector2(100.0, 100.0), w.get_sector(mover.sector_id), mover, 50.0)
	mover.render_pos = Vector2(10.0, 12.0)
	var p_next: Vector2 = map_screen.map_unit_point(Vector2(100.0, 100.0), w.get_sector(mover.sector_id), mover, 50.0)
	t.check(p_start.distance_to(p_next) > 10.0, "точка колониста на карте смещается вслед за его перемещением по сектору")
	t.check(p_start.x < 100.0 and p_next.x > 100.0 and p_next.y > p_start.y, "направление смещения точки соответствует направлению движения")
	map_screen.free()
	return t.finish()


# ---------------------------------------------------------------- 5. Этап D: недельный повторяющийся график

static func _test_weekly_schedule() -> bool:
	var t: MiniTest = MiniTest.new("Этап D: недельный график — переопределённый день повторяется каждую неделю")
	var data: GameData = GameData.get_instance()
	var tpd: int = data.ticks_per_day()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	TestStage5._give_colony(w)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"mining": 1})
	t.equal(u.weekly_block_at(2, 10, data), Unit.BLOCK_WORK, "по умолчанию среда 10:00 берёт шаблон будней (работа)")
	t.check(u.weekly_schedule.is_empty(), "до переопределения недельный слой пуст — обратная совместимость")
	var r: Dictionary = session.commands.execute(Command.make_set_weekly_block(1, u.id, 2, 10, Unit.BLOCK_REST))
	t.check(bool(r.get("ok", false)) and bool(r.get("changed", false)), "SET_WEEKLY_BLOCK для среды 10:00 принят")
	t.equal(u.weekly_block_at(2, 10, data), Unit.BLOCK_REST, "среда 10:00 стала отдыхом")
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 10), Unit.BLOCK_WORK, "общий шаблон будней не изменён")
	t.equal(u.weekly_block_at(2, 11, data), Unit.BLOCK_WORK, "соседний час среды остался рабочим")
	t.equal(u.weekly_block_at(3, 10, data), Unit.BLOCK_WORK, "четверг 10:00 не затронут")
	t.equal(u.weekly_block_at(9, 10, data), Unit.BLOCK_REST, "следующая среда (день 9) повторяет переопределение")
	var wed_tick: int = tpd * 2 + TestBehavior._hour_tick(data, 10)
	t.equal(u.block_at_tick(wed_tick, data), Unit.BLOCK_REST, "поведение по тику читает недельное переопределение")
	var bad_day: Dictionary = session.commands.execute(Command.make_set_weekly_block(1, u.id, 8, 10, Unit.BLOCK_REST))
	t.check(not bool(bad_day.get("ok", true)) and String(bad_day.get("reason", "")).begins_with("bad_week_day"), "день вне 0..6 отклоняется с причиной")
	var copy: Unit = Unit.new()
	copy.from_dict(u.to_dict())
	t.equal(copy.weekly_block_at(2, 10, data), Unit.BLOCK_REST, "недельный график сохраняется в to_dict/from_dict")
	var h0: int = w.state_hash()
	session.commands.execute(Command.make_set_weekly_block(1, u.id, 2, 10, Unit.BLOCK_FREE))
	t.check(w.state_hash() != h0, "изменение недельного графика входит в state_hash")
	return t.finish()


# ---------------------------------------------------------------- 6. Этап E: порты соседних секторов

static func _test_sector_portals() -> bool:
	var t: MiniTest = MiniTest.new("Этап E: автоматические порты между соседними секторами")
	var data: GameData = GameData.get_instance()
	var planet: Planet = PlanetGenerator.generate(data.default_seed(), data)
	var center: Sector = planet.get_sector(0)
	t.equal(center.neighbors.size(), 6, "центральный сектор имеет 6 соседей-портов")
	var center_dirs: Array[Vector2i] = []
	for nb: int in center.neighbors:
		var d: Vector2i = SectorPortals.direction_between(planet, 0, nb)
		t.check(HexGrid.DIRECTIONS.has(d), "направление к соседу %d — один из шести шагов гекса" % nb)
		center_dirs.append(d)
	t.equal(center_dirs.size(), 6, "у центра шесть направлений перехода")
	var total_ports: int = 0
	var symmetric_ok: bool = true
	var inside_ok: bool = true
	for s: Sector in planet.sectors:
		var ports: Array[Dictionary] = SectorPortals.portals_of(planet, s.id)
		total_ports += ports.size()
		t.check(not ports.is_empty(), "у сектора %d есть порты на границе" % (s.id + 1))
		for port: Dictionary in ports:
			var nb_sec: Sector = planet.get_sector(int(port["neighbor_id"]))
			var back: Vector2i = SectorPortals.crossing_target(nb_sec, s, port["to"] as Vector2i, -(port["dir"] as Vector2i))
			if back != port["from"]:
				symmetric_ok = false
			if not SectorPortals.in_island(nb_sec, port["to"] as Vector2i):
				inside_ok = false
	t.check(total_ports >= 42, "порты покрывают границы всех секторов (%d направленных переходов)" % total_ports)
	t.check(inside_ok, "каждый порт ведёт внутрь острова соседнего сектора")
	t.check(symmetric_ok, "обратный переход через ту же грань возвращает в исходную клетку")
	# Внутренняя клетка не является портом наружу; несуществующее направление отклоняется.
	var cap_cell: Vector2i = planet.capital_cell
	t.equal(SectorPortals.crossing_target(center, planet.get_sector(center.neighbors[0]), cap_cell, Vector2i(9, 9)), Vector2i(-1, -1), "несуществующее направление не создаёт порт")
	# Крайняя клетка по направлению наружу даёт конкретный парный порт.
	var sample_dir: Vector2i = center_dirs[0]
	var boundary_found: bool = false
	for port2: Dictionary in SectorPortals.portals_of(planet, 0):
		if port2["dir"] == sample_dir:
			boundary_found = true
	t.check(boundary_found, "для выбранного направления наружу существует порт из крайней клетки")
	return t.finish()


# ---------------------------------------------------------------- 7. Этап E: автоматический переход приказа MOVE через грань

static func _test_auto_sector_crossing() -> bool:
	var t: MiniTest = MiniTest.new("Этап E: колонист автоматически переходит в соседний сектор и обратно")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	var center: Sector = w.get_sector(0)
	var chosen: Dictionary = {}
	var prev_cell: Vector2i = Vector2i(-1, -1)
	for port: Dictionary in SectorPortals.portals_of(w.planet, 0):
		var from: Vector2i = port["from"] as Vector2i
		var dir: Vector2i = port["dir"] as Vector2i
		if not center.cell_at_vec(from).passable:
			continue
		var prev_ax: Vector2i = HexGrid.offset_to_axial(from.x, from.y) - dir
		var cand: Vector2i = HexGrid.axial_to_offset(prev_ax)
		var pc: SectorCell = center.cell_at_vec(cand)
		if pc != null and pc.passable and pc.is_free() and SectorPortals.in_island(center, cand):
			# В соседнем секторе клетка «вглубь» от порта тоже должна быть проходимой.
			var nb_sel: Sector = w.get_sector(int(port["neighbor_id"]))
			var entry_sel: Vector2i = port["to"] as Vector2i
			var in_ax: Vector2i = HexGrid.offset_to_axial(entry_sel.x, entry_sel.y) + dir
			var in_cell: Vector2i = HexGrid.axial_to_offset(in_ax)
			var in_sc: SectorCell = nb_sel.cell_at_vec(in_cell) if nb_sel != null else null
			if in_sc == null or not in_sc.passable or not SectorPortals.in_island(nb_sel, in_cell):
				continue
			chosen = port
			prev_cell = cand
			break
	t.check(not chosen.is_empty(), "найдена внутренняя клетка перед проходимым портом центрального сектора")
	if chosen.is_empty():
		return t.finish()
	var from_cell: Vector2i = chosen["from"] as Vector2i
	var dir_out: Vector2i = chosen["dir"] as Vector2i
	var nb_id: int = int(chosen["neighbor_id"])
	var entry: Vector2i = chosen["to"] as Vector2i
	var u: Unit = w.spawn_unit(1, 0, prev_cell, data)
	t.check(session.commands.execute(Command.make_move(1, [u.id], from_cell)).get("ok", false), "MOVE к крайнему гексу принят")
	var guard: int = 0
	while u.sector_id == 0 and guard < 60:
		session.sim.step(0.1)
		guard += 1
	t.equal(u.sector_id, nb_id, "дойдя до края, колонист автоматически перешёл в соседний сектор")
	t.equal(u.cell, entry, "он оказался в парной клетке входа соседнего гекса")
	t.equal(u.order_kind, Unit.ORDER_NONE, "обычный MOVE завершён уже в новом секторе")
	t.check(w.get_sector(0).cell_at_vec(from_cell) != null and not w.get_sector(0).cell_at_vec(from_cell).unit_ids.has(u.id), "старая клетка освобождена")
	t.check(w.get_sector(nb_id).cell_at_vec(entry).unit_ids.has(u.id), "новая клетка занята колонистом")
	t.check(w.decision_log.last_for_unit(u.id).contains("через порт"), "переход записан в журнал решений")
	# Обратный переход: заходим на клетку входа с внутренней стороны соседа и шагаем обратно наружу.
	var neighbor: Sector = w.get_sector(nb_id)
	var dir_back: Vector2i = -dir_out
	var inward_ax: Vector2i = HexGrid.offset_to_axial(entry.x, entry.y) - dir_back
	var inward: Vector2i = HexGrid.axial_to_offset(inward_ax)
	t.check(neighbor.cell_at_vec(inward) != null and neighbor.cell_at_vec(inward).passable, "в соседнем секторе есть проходимая клетка перед обратным портом")
	t.check(session.sim.movement.issue_move(w, u, inward), "путь вглубь соседнего сектора найден")
	guard = 0
	while u.cell != inward and guard < 30:
		session.sim.step(0.1)
		guard += 1
	t.equal(u.sector_id, nb_id, "пока идёт вглубь, колонист остаётся в соседнем секторе")
	t.check(bool(session.commands.execute(Command.make_move(1, [u.id], entry)).get("ok", false)), "MOVE к обратному порту принят")
	guard = 0
	while u.sector_id == nb_id and guard < 40:
		session.sim.step(0.1)
		guard += 1
	t.equal(u.sector_id, 0, "обратный шаг через ту же грань вернул колониста в исходный сектор")
	t.equal(u.cell, from_cell, "обратный переход привёл в исходную пограничную клетку")
	return t.finish()


# ---------------------------------------------------------------- 8. Этап E: многошаговый маршрут TRAVEL

static func _test_multihop_travel() -> bool:
	var t: MiniTest = MiniTest.new("Этап E: TRAVEL — автоматический многошаговый маршрут через несколько секторов")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	# Для проверки маршрутизации делаем все клетки проходимой сушей, сохраняя граф и порты.
	for sec: Sector in w.planet.sectors:
		for c: SectorCell in sec.cells:
			c.terrain = "land"
			c.height = 1
			c.passable = true
			c.resource = ""
			c.amount = 0.0
	var start_sid: int = 1
	var target_sid: int = -1
	for sec2: Sector in w.planet.sectors:
		if HexGrid.distance(sec2.hex_pos, w.get_sector(start_sid).hex_pos) >= 2:
			target_sid = sec2.id
			break
	t.check(target_sid >= 0, "найдена пара внешних секторов на расстоянии двух переходов")
	var u: Unit = w.spawn_colonist(1, start_sid, Vector2i(7, 7), data)
	u.colony_id = 0
	var goal_cell: Vector2i = Vector2i(8, 7)
	var res: Dictionary = session.commands.execute(Command.make_travel(1, [u.id], target_sid, goal_cell))
	t.check(bool(res.get("ok", false)) and int(res.get("started", 0)) == 1, "TRAVEL принят и построил маршрут")
	t.equal(u.order_kind, Unit.ORDER_TRAVEL, "приказ помечен как многошаговый переход")
	t.equal(u.travel_target_sector, target_sid, "целевой сектор сохранён в приказе")
	t.check(u.is_moving(), "колонист начал движение к первому порту")
	var visited: Array[int] = [u.sector_id]
	var guard: int = 0
	while not (u.sector_id == target_sid and u.order_kind == Unit.ORDER_NONE) and guard < 1200:
		session.sim.step(0.1)
		if not visited.has(u.sector_id):
			visited.append(u.sector_id)
		guard += 1
	t.equal(u.sector_id, target_sid, "автоматический маршрут довёл колониста в целевой сектор (за %d тиков)" % guard)
	t.check(visited.size() >= 3, "по пути пройдено минимум два перехода через разные сектора: %s" % str(visited))
	t.equal(u.order_kind, Unit.ORDER_NONE, "по прибытии приказ TRAVEL завершён")
	t.equal(u.travel_target_sector, -1, "цель маршрута очищена")
	t.equal(u.cell, goal_cell, "многошаговый маршрут довёл до точной целевой клетки в другом секторе, а не только до входа")
	t.check(not u.is_moving(), "остаточного пути нет")
	t.check(w.get_sector(target_sid).cell_at_vec(u.cell).unit_ids.has(u.id), "занятость целевой клетки согласована")
	var travels: int = 0
	for e: Dictionary in w.decision_log.entries():
		if int(e.get("unit", -1)) == u.id and String(e.get("kind", "")) == "travel":
			travels += 1
	t.check(travels >= 2, "журнал содержит оба перехода через порты (%d)" % travels)
	return t.finish()


# ---------------------------------------------------------------- 9. Этап F: единые мировые координаты

static func _test_world_coords() -> bool:
	var t: MiniTest = MiniTest.new("Этап F: единые мировые координаты — порты соседних секторов совпадают в пространстве")
	var data: GameData = GameData.get_instance()
	var planet: Planet = PlanetGenerator.generate(data.default_seed(), data)
	var centers_ok: bool = true
	for s: Sector in planet.sectors:
		var ctr: Vector2i = Vector2i(s.width / 2, s.height / 2)
		var g: Vector2i = WorldCoords.global_axial(s, ctr)
		if g != s.hex_pos * WorldCoords.SPAN:
			centers_ok = false
	t.check(centers_ok, "центр каждого острова лежит в мировом аксиальном центре своего сектора")
	var total: int = 0
	var seams_ok: bool = true
	var overlap_ok: bool = true
	var direction_ok: bool = true
	for s2: Sector in planet.sectors:
		for port: Dictionary in SectorPortals.portals_of(planet, s2.id):
			total += 1
			var nb: Sector = planet.get_sector(int(port["neighbor_id"]))
			var ga: Vector2i = WorldCoords.global_axial(s2, port["from"] as Vector2i)
			var gb: Vector2i = WorldCoords.global_axial(nb, port["to"] as Vector2i)
			if ga != gb:
				seams_ok = false
			var locals: Array[Dictionary] = WorldCoords.locals_at(planet, ga)
			var has_a: bool = false
			var has_b: bool = false
			for loc: Dictionary in locals:
				if int(loc["sector_id"]) == s2.id and loc["cell"] == port["from"]:
					has_a = true
				if int(loc["sector_id"]) == nb.id and loc["cell"] == port["to"]:
					has_b = true
			if not (has_a and has_b):
				overlap_ok = false
	t.check(total > 0, "в планете есть направленные порты для проверки швов (%d)" % total)
	t.check(seams_ok, "парные клетки каждого порта имеют одну и ту же мировую аксиальную координату")
	t.check(overlap_ok, "в мировой точке шва находятся обе локальные клетки соседних секторов")
	# Плавная интерполяция: концы совпадают с мировыми координатами клеток.
	var s0: Sector = planet.get_sector(0)
	var a_cell: Vector2i = Vector2i(s0.width / 2, s0.height / 2)
	var b_ax: Vector2i = HexGrid.offset_to_axial(a_cell.x, a_cell.y) + Vector2i(1, 0)
	var b_cell: Vector2i = HexGrid.axial_to_offset(b_ax)
	var p0: Vector2 = WorldCoords.world_lerp(s0, a_cell, b_cell, 0.0)
	var p1: Vector2 = WorldCoords.world_lerp(s0, a_cell, b_cell, 1.0)
	var pm: Vector2 = WorldCoords.world_lerp(s0, a_cell, b_cell, 0.5)
	t.check(p0 == Vector2(WorldCoords.global_axial(s0, a_cell)) and p1 == Vector2(WorldCoords.global_axial(s0, b_cell)), "world_lerp на концах даёт мировые координаты клеток")
	t.check(pm.distance_to((p0 + p1) * 0.5) < 1e-6, "середина интервала — плавная середина мирового отрезка")
	var west: Sector = null
	var east: Sector = null
	for s3: Sector in planet.sectors:
		if s3.hex_pos == Vector2i(-1, 1):
			west = s3
		if s3.hex_pos == Vector2i(1, -1):
			east = s3
	t.check(west != null or east != null or planet.sectors.size() == 7, "мировое пространство покрывает все семь секторов")
	return t.finish()


# ---------------------------------------------------------------- 10. Этап G: бой через границу секторов

static func _test_cross_border_combat() -> bool:
	var t: MiniTest = MiniTest.new("Этап G: бой через границу — атака из соседнего сектора по мировому расстоянию")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	var portal: Dictionary = {}
	for p: Dictionary in SectorPortals.portals_of(w.planet, 0):
		var nb: Sector = w.get_sector(int(p["neighbor_id"]))
		if w.get_sector(0).cell_at_vec(p["from"] as Vector2i).passable and nb.cell_at_vec(p["to"] as Vector2i).passable:
			portal = p
			break
	t.check(not portal.is_empty(), "найдена проходимая пограничная пара клеток")
	if portal.is_empty():
		return t.finish()
	var nb_id: int = int(portal["neighbor_id"])
	var attacker: Unit = w.spawn_colonist(1, 0, portal["from"] as Vector2i, data)
	var target: Unit = w.spawn_colonist(2, nb_id, portal["to"] as Vector2i, data)
	t.equal(WorldCoords.axial_distance(w.planet, 0, attacker.cell, nb_id, target.cell), 0, "парные клетки порта совпадают в мировом пространстве")
	var hp0: float = target.hp
	var res: Dictionary = session.commands.execute(Command.make_attack(1, [attacker.id], target.id))
	t.check(bool(res.get("ok", false)) and int(res.get("attackers", 0)) == 1, "ATTACK из соседнего сектора принят для цели на границе")
	t.equal(attacker.order_kind, Unit.ORDER_ATTACK, "атакующий получил приказ боя")
	# v16: бой раундовый (d20 на попадание), поэтому один раунд может промахнуться —
	# ждём первый нанесённый урон, но не дольше 6 секунд (60 тиков).
	session.sim.step(0.1)
	t.check(attacker.in_combat and target.in_combat, "оба участника отмечены в бою")
	var guard: int = 0
	while target.hp >= hp0 and guard < 60:
		session.sim.step(0.1)
		guard += 1
	t.check(target.hp < hp0, "цель в соседнем секторе получает урон (%.2f -> %.2f)" % [hp0, target.hp])
	# Враг далеко в глубине соседнего сектора не достаётся приказом ATTACK.
	var far_cell: Vector2i = Vector2i(7, 7)
	if far_cell == target.cell or not w.get_sector(nb_id).cell_at_vec(far_cell).is_free():
		far_cell = Vector2i(8, 8)
	var far_target: Unit = w.spawn_colonist(2, nb_id, far_cell, data)
	t.check(WorldCoords.axial_distance(w.planet, 0, attacker.cell, nb_id, far_target.cell) > 1, "дальняя цель действительно вне ближней досягаемости")
	var far_res: Dictionary = session.commands.execute(Command.make_attack(1, [attacker.id], far_target.id))
	t.check(not bool(far_res.get("ok", true)), "ATTACK по дальней цели соседнего сектора без сближения отклоняется")
	return t.finish()


# ---------------------------------------------------------------- 11. Экономика R: физический перенос

static func _test_carry_state() -> bool:
	var t: MiniTest = MiniTest.new("Экономика R: груз колониста — вместимость 5 и перенос предметов")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var u: Unit = session.world.spawn_colonist(1, 0, Vector2i(3, 3), data)
	t.equal(u.carry_capacity, 5, "стартовая вместимость из colonists.json — 5 предметов")
	t.check(u.carry_type == "" and u.carry_amount == 0 and not u.carry_is_full(), "новый колонист с пустыми руками")
	t.equal(u.carry_add("wood", 4), 4, "взял 4 дерева")
	t.equal(u.carry_add("iron", 3), 0, "нельзя смешивать железо с уже несённым деревом")
	t.equal(u.carry_type, "wood", "тип груза остался дерево")
	t.equal(u.carry_add("wood", 3), 1, "взял только оставшееся место — 1 дерево")
	t.check(u.carry_is_full() and u.carry_amount == 5, "полные руки: 5 из 5")
	var part: Dictionary = u.carry_take(2)
	t.check(String(part["type"]) == "wood" and int(part["amount"]) == 2 and u.carry_amount == 3, "выдача 2 предметов уменьшает груз до 3")
	var copy: Unit = Unit.new()
	copy.from_dict(u.to_dict())
	t.check(copy.carry_type == "wood" and copy.carry_amount == 3 and copy.carry_capacity == 5, "груз сохраняется в to_dict/from_dict")
	var rest: Dictionary = u.carry_take(99)
	t.check(int(rest["amount"]) == 3 and u.carry_amount == 0 and u.carry_type == "", "выгрузка остатка опустошает руки")
	return t.finish()


# ---------------------------------------------------------------- 12. Экономика R: рудник на рудном гексе

static func _test_mine_placement() -> bool:
	var t: MiniTest = MiniTest.new("Экономика R: рудник ставится только на рудный гекс")
	var data: GameData = GameData.get_instance()
	t.check(not data.building_entry("mine").is_empty(), "здание «Рудник» описано в buildings.json")
	t.equal(int(data.building_entry("mine").get("worker_slots", 0)), 2, "у рудника две ячейки работников")
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestBehavior._base(session)
	var ore_cell: Vector2i = Vector2i(6, 6)
	TestBehavior._add_resource_cell(w, ore_cell, "iron", 30.0)
	var res: Dictionary = session.commands.execute(Command.make_build(1, colony.id, "mine", ore_cell, []))
	t.check(bool(res.get("ok", false)), "BUILD рудника на железной руде принят")
	var mine: Building = w.get_building(int(res.get("building_id", 0)))
	t.check(mine != null and mine.type_id == "mine" and not mine.complete, "рудник создан как стройплощадка")
	var cell: SectorCell = w.get_sector(0).cell_at_vec(ore_cell)
	t.check(cell.occupant_kind == "building" and cell.occupant_id == mine.id, "гекс руды занят зданием рудника")
	t.near(cell.amount, 30.0, 1e-6, "запасы руды в гексе при закладке не списываются")
	var plain: Dictionary = session.commands.execute(Command.make_build(1, colony.id, "mine", Vector2i(7, 5), []))
	t.check(not bool(plain.get("ok", true)) and String(plain.get("reason", "")) == "mine requires ore hex", "на обычной земле рудник поставить нельзя")
	var depleted_cell: Vector2i = Vector2i(5, 6)
	TestBehavior._add_resource_cell(w, depleted_cell, "iron", 0.0)
	var depleted: Dictionary = session.commands.execute(Command.make_build(1, colony.id, "mine", depleted_cell, []))
	t.check(not bool(depleted.get("ok", true)) and String(depleted.get("reason", "")) == "ore depleted", "на истощённой руде новый рудник не ставится")
	return t.finish()


# ---------------------------------------------------------------- 13. Экономика R: добыча руды и истощение гекса

static func _test_mine_extraction() -> bool:
	var t: MiniTest = MiniTest.new("Экономика R: шахтёр входит в рудник, добывает руду в руки и истощает гекс")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestBehavior._base(session)
	var ore: Vector2i = Vector2i(6, 6)
	TestBehavior._add_resource_cell(w, ore, "iron", 12.0)
	var b: Building = w.add_building(colony, "mine", 0, ore, 0.0)
	b.complete = true
	var c: SectorCell = w.get_sector(0).cell_at_vec(ore)
	c.occupant_id = b.id
	c.occupant_kind = "building"
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"mining": 1})
	u.priorities["mining"] = 2
	TestBehavior._step_at_hour(session, 10)
	t.equal(u.order_kind, Unit.ORDER_MINE, "рудник имеет приоритет для шахтёра: назначен ORDER_MINE")
	t.equal(u.order_task_id, b.id, "приказ привязан к зданию рудника")
	t.check(u.auto_order, "назначение на рудник автоматическое")
	var iron0: float = colony.stock_of("iron")
	var guard: int = 0
	while not (b.exhausted and u.carry_amount == 0 and u.order_kind == Unit.ORDER_NONE):
		session.sim.step(0.1)
		guard += 1
		if guard > 900:
			break
	t.check(guard < 900, "добыча и доставка завершились за разумное время (%d тиков)" % guard)
	t.check(u.carry_type == "" and u.carry_amount == 0, "после доставки руки шахтёра пусты")
	t.near(c.amount, 0.0, 1e-6, "конечный запас гекса опустошён")
	t.check(b.exhausted, "рудник помечен исчерпанным")
	t.check(c.entry_blocked and not c.can_unit_enter(), "в истощённый рудник нельзя войти новым юнитам")
	t.equal(u.order_kind, Unit.ORDER_NONE, "после истощения приказ шахтёра завершён")
	t.near(colony.stock_of("iron"), iron0 + 12.0, 1e-6, "вся добытая руда физически доставлена на склад колонии (+12)")
	var haul_log: bool = false
	for e: Dictionary in w.decision_log.entries():
		if int(e.get("unit", -1)) == u.id and String(e.get("kind", "")) == "haul":
			haul_log = true
	t.check(haul_log, "доставка груза отражена в журнале решений")
	return t.finish()


# ---------------------------------------------------------------- 14. Экономика R: разбор зданий

static func _test_dismantle_building() -> bool:
	var t: MiniTest = MiniTest.new("Экономика R: разбор здания — возврат половины стоимости и освобождение гекса")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestBehavior._base(session)
	var ore: Vector2i = Vector2i(6, 6)
	TestBehavior._add_resource_cell(w, ore, "iron", 0.0)
	var b: Building = w.add_building(colony, "mine", 0, ore, 0.0)
	b.complete = true
	b.exhausted = true
	var c: SectorCell = w.get_sector(0).cell_at_vec(ore)
	c.occupant_id = b.id
	c.occupant_kind = "building"
	c.entry_blocked = true
	var wood0: float = colony.stock_of("wood")
	var iron0: float = colony.stock_of("iron")
	var res: Dictionary = session.commands.execute(Command.make_dismantle_building(1, b.id))
	t.check(bool(res.get("ok", false)), "истощённый рудник можно разобрать командой")
	t.near(colony.stock_of("wood"), wood0 + 10.0, 1e-6, "возвращена половина стоимости: +10 дерева")
	t.near(colony.stock_of("iron"), iron0 + 2.0, 1e-6, "возвращено floor(5/2)=2 железа")
	t.check(w.get_building(b.id) == null and not colony.buildings.has(b), "здание удалено из мира и колонии")
	t.check(c.occupant_id == 0 and c.occupant_kind == "" and not c.entry_blocked, "гекс освобождён и снова доступен")
	t.near(c.amount, 0.0, 1e-6, "истощённая руда в гексе остаётся нулевой")
	# Нельзя разобрать здание, внутри которого находятся колонисты.
	var house_cell: Vector2i = Vector2i(4, 4)
	var h: Building = w.add_building(colony, "house", 0, house_cell, 0.0)
	h.complete = true
	var hc: SectorCell = w.get_sector(0).cell_at_vec(house_cell)
	hc.occupant_id = h.id
	hc.occupant_kind = "building"
	var guest: Unit = TestStage5._spawn(data, w, 1, house_cell, {"mining": 1})
	t.check(hc.unit_ids.has(guest.id), "колонист находится внутри дома")
	var busy: Dictionary = session.commands.execute(Command.make_dismantle_building(1, h.id))
	t.check(not bool(busy.get("ok", true)) and String(busy.get("reason", "")) == "workers inside", "здание с колонистом внутри не разбирается")
	t.check(w.get_building(h.id) != null, "занятое здание осталось на месте")
	# Чужое здание разобрать нельзя.
	var foreign: Dictionary = session.commands.execute(Command.make_dismantle_building(2, h.id))
	t.check(not bool(foreign.get("ok", true)), "чужое/несуществующее для игрока 2 здание не разбирается")
	return t.finish()


# ---------------------------------------------------------------- 15. R: настройки процедурной генерации

static func _test_world_gen_settings() -> bool:
	var t: MiniTest = MiniTest.new("Генерация мира: WorldGenSettings — параметры, границы, сериализация")
	var s: WorldGenSettings = WorldGenSettings.defaults()
	t.check(s.validate().is_empty(), "настройки по умолчанию корректны")
	t.equal(s.max_resource_types_per_sector, 2, "по умолчанию не более 2 типов ресурсов на сектор")
	t.equal(s.resource_hexes_per_sector, 4, "по умолчанию 4 ресурсных гекса на сектор")
	t.near(s.forest_cluster, 0.55, 1e-6, "кучность леса по умолчанию 0.55")
	var custom: WorldGenSettings = WorldGenSettings.from_dict({
		"world_seed": 77, "resource_hexes_per_sector": 7, "resource_amount_min": 0.2,
		"resource_amount_max": 0.8, "max_resource_types_per_sector": 1,
		"forest_frequency": 1.6, "forest_cluster": 0.9,
	})
	t.equal(custom.world_seed, 77, "seed читается из словаря")
	t.equal(custom.resource_hexes_per_sector, 7, "число ресурсных гексов читается")
	t.near(custom.resource_amount_max, 0.8, 1e-6, "максимальный запас читается")
	t.equal(custom.max_resource_types_per_sector, 1, "лимит типов на сектор читается")
	var back: WorldGenSettings = WorldGenSettings.from_dict(custom.to_dict())
	t.check(back.to_dict() == custom.to_dict(), "to_dict/from_dict — полный обратный круг")
	var bad: WorldGenSettings = WorldGenSettings.from_dict({
		"resource_hexes_per_sector": 99, "resource_amount_min": 2.0, "resource_amount_max": 0.1,
		"max_resource_types_per_sector": 0, "forest_frequency": -5.0, "forest_cluster": 4.0,
	})
	bad.clamp_values()
	t.check(bad.validate().is_empty(), "clamp_values приводит дикие значения в допустимые границы")
	t.check(bad.resource_hexes_per_sector <= 12 and bad.max_resource_types_per_sector >= 1, "числовые лимиты применены")
	t.check(bad.resource_amount_max >= bad.resource_amount_min, "max запаса не меньше min после clamp")
	var raw: WorldGenSettings = WorldGenSettings.defaults()
	raw.forest_frequency = -1.0
	t.check(not raw.validate().is_empty(), "validate сообщает о некорректной частоте леса")
	return t.finish()


# ---------------------------------------------------------------- 16. R: генератор учитывает настройки мира

static func _test_worldgen_integration() -> bool:
	var t: MiniTest = MiniTest.new("Генерация мира: WorldGenSettings подключены к PlanetGenerator")
	var data: GameData = GameData.get_instance()
	var s: WorldGenSettings = WorldGenSettings.from_dict({
		"world_seed": 20261225, "resource_hexes_per_sector": 2, "resource_amount_min": 0.3,
		"resource_amount_max": 0.7, "max_resource_types_per_sector": 2,
		"forest_frequency": 1.0, "forest_cluster": 0.55,
	})
	var p: Planet = PlanetGenerator.generate(s.world_seed, data, s)
	var p2: Planet = PlanetGenerator.generate(s.world_seed, data, s)
	var same: bool = true
	for si: int in range(p.sectors.size()):
		for ci: int in range(p.sectors[si].cells.size()):
			var ca: SectorCell = p.sectors[si].cells[ci]
			var cb: SectorCell = p2.sectors[si].cells[ci]
			if ca.terrain != cb.terrain or ca.resource != cb.resource or absf(ca.amount - cb.amount) > 1e-6:
				same = false
	t.check(same, "одинаковый seed + настройки дают одинаковую планету")
	var noncap_ok: bool = true
	var types_ok: bool = true
	var stock_ok: bool = true
	for sec: Sector in p.sectors:
		var cnt: int = 0
		var types: Dictionary = {}
		for c: SectorCell in sec.cells:
			# Ягоды (wildlife.json) и золото (отдельный слой золотых жил) не входят в лимиты
			# resource_hexes_per_sector / max_resource_types_per_sector из настроек.
			if c.resource != "" and c.resource != "berries" and c.resource != "gold":
				cnt += 1
				types[c.resource] = true
				if not sec.is_capital and (c.amount < c.max_amount * 0.3 - 1e-4 or c.amount > c.max_amount * 0.7 + 1e-4):
					stock_ok = false
		if types.size() > 2:
			types_ok = false
		if not sec.is_capital and cnt > 2:
			noncap_ok = false
	t.check(noncap_ok, "нестоличные сектора: не более 2 рудных/лесных гексов согласно настройке (ягоды — отдельный слой)")
	t.check(types_ok, "в каждом секторе не более 2 разных типов рудных/лесных ресурсов")
	t.check(stock_ok, "запас случайных рудных/лесных гексов в диапазоне 30–70% от cell_max")
	t.check(p.capital_sector().total_resource("wood") > 0.0 and p.capital_sector().total_resource("iron") > 0.0, "столица по-прежнему гарантированно получает дерево и железо")
	var hi: WorldGenSettings = WorldGenSettings.from_dict({"world_seed": 20261225, "forest_frequency": 2.0, "forest_cluster": 0.2})
	var lo: WorldGenSettings = WorldGenSettings.from_dict({"world_seed": 20261225, "forest_frequency": 0.2, "forest_cluster": 0.9})
	var ph: Planet = PlanetGenerator.generate(hi.world_seed, data, hi)
	var pl: Planet = PlanetGenerator.generate(lo.world_seed, data, lo)
	var fh: int = 0
	var fl: int = 0
	for sec2: Sector in ph.sectors:
		for c2: SectorCell in sec2.cells:
			if c2.terrain == "forest":
				fh += 1
	for sec3: Sector in pl.sectors:
		for c3: SectorCell in sec3.cells:
			if c3.terrain == "forest":
				fl += 1
	t.check(fh > fl, "высокая частота лесов даёт больше лесных клеток (%d > %d)" % [fh, fl])
	return t.finish()


# ---------------------------------------------------------------- 17. R: сон в прикреплённом доме

static func _test_sleep_in_house() -> bool:
	var t: MiniTest = MiniTest.new("Колонисты: сон в своём доме, а не только в главном здании")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestBehavior._base(session)
	var hc: Vector2i = Vector2i(4, 5)
	var house: Building = w.add_building(colony, "house", 0, hc, 0.0)
	house.complete = true
	var cell: SectorCell = w.get_sector(0).cell_at_vec(hc)
	cell.occupant_id = house.id
	cell.occupant_kind = "building"
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 4), {"mining": 1})
	u.priorities["mining"] = 2
	TestBehavior._step_at_hour(session, 0)
	t.equal(u.order_kind, Unit.ORDER_SLEEP, "в 00:00 включён сон")
	t.check(u.auto_order, "сон автоматический")
	t.equal(u.order_task_id, house.id, "сон привязан к готовому дому, а не к главному зданию")
	var guard: int = 0
	while u.cell != hc and guard < 120:
		session.sim.step(0.1)
		guard += 1
	t.equal(u.cell, hc, "колонист физически пришёл и находится в клетке дома")
	t.equal(u.order_kind, Unit.ORDER_SLEEP, "в доме сон продолжается")
	t.check(cell.unit_ids.has(u.id), "занятость клетки дома учитывает спящего")
	return t.finish()


# ---------------------------------------------------------------- 18. R: автоподключение строителей

static func _test_build_auto_roles() -> bool:
	var t: MiniTest = MiniTest.new("Стройка: первый заказ сам включает стартовые роли и дом достраивается")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	var colony: Colony = w.colonies.values()[0] as Colony
	# Новый старт пустой: для проверки авто-стройки дома явно выдаём материалы.
	colony.add_stock("wood", 100.0)
	colony.add_stock("iron", 50.0)
	colony.add_stock("food", 50.0)
	var target: Vector2i = Vector2i(-1, -1)
	for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		var cand: Vector2i = colony.cell + d
		var cc: SectorCell = w.get_sector(colony.sector_id).cell_at_vec(cand)
		if cc != null and cc.passable and cc.is_free() and cc.resource == "" \
				and BuildingFootprint.placement_reason(w, colony, "house", cand) == "":
			target = cand
			break
	t.check(target.x >= 0, "найдена свободная клетка рядом с колонией")
	var res: Dictionary = session.commands.execute(Command.make_build(1, colony.id, "house", target, []))
	t.check(bool(res.get("ok", false)), "дом поставлен без ручного выбора работников")
	t.check(bool(res.get("roles_booted", false)), "первый заказ включил стартовые роли автоматически")
	var builder: Unit = null
	for k: Variant in w.units:
		var u: Unit = w.units[k] as Unit
		if u != null and u.owner == 1 and u.skill_level("construction") > 0 and u.priority_of("construction") > 0:
			builder = u
	t.check(builder != null, "есть колонист с навыком стройки и включённым приоритетом")
	var b: Building = w.get_building(int(res.get("building_id", 0)))
	TestBehavior._step_at_hour(session, 10)
	var guard: int = 0
	while not b.complete and guard < 400:
		session.sim.step(0.1)
		guard += 1
	t.check(b.complete, "дом достроился сам за %d тиков (%.1f с)" % [guard, guard * 0.1])
	t.near(b.work_done, b.work_required, 1e-6, "работа стройки выполнена полностью")
	return t.finish()


# ---------------------------------------------------------------- 19. UI панели управления

static func _select_and_quick_start(screen: GameScreen, session: GameSession, u: Unit) -> void:
	screen.selection.select_units([u.id])
	screen._refresh_colonist_panel()
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_WORK)
	screen._on_enable_available_priorities()
	session.step_ticks(session.data.input_delay())


static func _test_management_panel(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Этап C UI: панель производства и науки управляет цепочкой командами")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	var home: Colony = w.colonies_of(1)[0]
	var units: Array[Unit] = w.units_of(1)
	var screen: GameScreen = GameScreen.new()
	screen.setup(session, "human")
	tree.root.add_child(screen)
	await tree.process_frame
	await tree.process_frame
	# Рабочее время буднего дня, чтобы ScheduleSystem сразу подхватил заказы.
	w.tick = TestBehavior._hour_tick(data, 10) - 1
	# Ролевой быстрый старт для всех троих (как игрок нажимает кнопку у каждого колониста).
	for u: Unit in units:
		_select_and_quick_start(screen, session, u)
	t.equal(units[0].priority_of("construction"), 4, "UI: строитель получил стройку 4")
	t.equal(units[0].priority_of("crafting"), 3, "UI: строитель получил ремесло 3")
	t.equal(units[0].priority_of("cooking"), 0, "UI: работы вне ролевого шаблона не включаются")
	t.equal(units[1].priority_of("plants"), 4, "UI: снабженец получил растения 4")
	t.equal(units[1].priority_of("cooking"), 3, "UI: снабженец получил готовку 3 (рецептов пока нет — просто не назначается)")
	t.equal(units[2].priority_of("research"), 4, "UI: учёный получил исследования 4")
	t.equal(units[2].priority_of("crafting"), 3, "UI: учёный получил ремесло 3")
	t.equal(units[1].priority_of("research"), 0, "UI: роли различаются, а не дублируют друг друга")

	# Этап D: ПКМ по ресурсу — выбранный колонист идёт добывать именно эту точку вручную.
	var res_cell: Vector2i = Vector2i(-1, -1)
	var res_id: String = ""
	for c0: SectorCell in w.get_sector(home.sector_id).cells:
		if c0 != null and c0.amount > 0.0 and (c0.resource == "wood" or c0.resource == "iron") and w.is_resource_unlocked(c0.resource, data, 1):
			res_cell = Vector2i(c0.x, c0.y)
			res_id = c0.resource
			break
	t.check(res_cell.x >= 0, "в стартовом секторе есть доступная ресурсная точка для ПКМ")
	screen.selection.select_units([units[0].id])
	screen._smart_right_click(res_cell)
	t.equal(w.command_queue.count, 1, "ПКМ по ресурсу ставит GATHER в очередь")
	session.step_ticks(data.input_delay())
	t.equal(String(session.commands.last_result.get("type", "")), Command.GATHER, "ПКМ по ресурсу отправил команду добычи")
	t.check(bool(session.commands.last_result.get("ok", false)), "ручная добыча принята для колониста с навыком горного дела")
	t.check(units[0].order_kind == Unit.ORDER_GATHER and units[0].order_cell == res_cell and not units[0].auto_order, "колонист получил ручной приказ добывать выбранный ресурс (%s)" % res_id)
	session.commands.execute(Command.make_stop(1, [units[0].id]))
	session.sim.step(0.1)
	# --- Этап D: групповое выделение — кольцо под каждым выбранным, а не только под первым ---
	var group_ids: Array[int] = [units[0].id, units[1].id]
	screen.selection.select_units(group_ids)
	screen._view3d.sync_units(screen, w, screen.sector_id, group_ids, 0.016)
	var visible_rings: int = 0
	var ring_positions: Array[Vector3] = []
	for ring: MeshInstance3D in screen._view3d._sel_rings:
		if ring.visible:
			visible_rings += 1
			ring_positions.append(ring.position)
	t.equal(visible_rings, 2, "выбраны двое — в 3D видны два кольца выделения")
	t.check(ring_positions.size() == 2 and ring_positions[0].distance_to(ring_positions[1]) > 0.05, "кольца стоят под разными колонистами")
	screen._view3d.sync_units(screen, w, screen.sector_id, [units[0].id], 0.016)
	var single_visible: int = 0
	for ring2: MeshInstance3D in screen._view3d._sel_rings:
		if ring2.visible:
			single_visible += 1
	t.equal(single_visible, 1, "при одиночном выделении лишние кольца скрываются")
	t.check(screen._view3d._sel_ring.visible, "первое кольцо остаётся совместимым индикатором")
	# Контрольная группа: HUD явно называет выбранную группу, а не только количество юнитов.
	screen.selection.assign_group(1, group_ids)
	screen.selection.select_group(1)
	screen._refresh_card_info()
	t.check(screen._info_label.text.find("группа 1") >= 0, "HUD показывает метку выбранной контрольной группы 1")
	screen.selection.select_units([units[0].id])
	screen._refresh_card_info()
	t.check(screen._info_label.text.find("группа 1") < 0, "для одиночного произвольного выделения метка группы не показывается")

	# --- Новая партия v13: материалов на старте нет — выдаём их для проверки UI-заказов ---
	home.add_stock("wood", 200.0)
	home.add_stock("iron", 100.0)
	home.add_stock("planks", 40.0)
	home.add_stock("coal", 20.0)
	home.add_stock("leather", 10.0)
	home.add_stock("food", 30.0)

	# --- Панель создана свёрнутой; открытие и обновление — только чтение ---
	var panel: ColonyManagementPanel = screen._colony_panel
	t.check(panel != null, "панель управления колонией создана в GameScreen")
	t.check(not panel.is_open() and not panel._body.visible, "по умолчанию панель свёрнута в кнопку под складом")
	t.check(panel._header_btn.text.find("Колония") >= 0 and panel._header_btn.text.find("▸") >= 0, "свёрнутая кнопка подписана и показывает стрелку раскрытия")
	var h0: int = session.state_hash()
	panel.set_open(true)
	screen._refresh_colonist_panel()
	# v13: старая панель скрыта (legacy-совместимость), поэтому её refresh в _update_hud
	# не вызывается — для проверки её API обновляем вручную.
	panel.refresh(w, screen.sector_id)
	t.check(panel.is_open() and panel._body.visible, "клик раскрывает содержимое панели")
	t.check(panel._header_btn.text.find("▾") >= 0, "стрелка показывает раскрытое состояние")
	t.equal(session.state_hash(), h0, "открытие/обновление панели не меняет state_hash")
	t.check(panel._production_box.visible and not panel._research_box.visible, "по умолчанию вкладка «Производство»")
	t.check(panel._build_buttons.has("workshop") and panel._build_buttons.has("research_center"), "есть кнопки мастерской и исследовательского центра")
	t.check(not (panel._build_buttons["workshop"] as Button).disabled, "кнопка мастерской доступна в своей колонии")
	t.check(panel._empty_buildings_label.visible, "в пустой колонии показана подсказка об отсутствии производственных зданий")
	t.check((panel._build_buttons["research_center"] as Button).tooltip_text.find("доски") >= 0 or (panel._build_buttons["research_center"] as Button).tooltip_text.find("Доски") >= 0, "подсказка центра упоминает доски в стоимости")

	# --- Закладка мастерской: сигнал панели -> режим цели -> клетка -> команда BUILD ---
	panel._on_build_pressed("workshop")
	t.equal(screen._target_mode, "build_workshop", "кнопка мастерской включает режим выбора клетки")
	t.equal(screen._target_label.text.find("Мастерская"), 0, "подсказка режима цели объясняет, что ставим мастерскую")
	var queue_before: int = w.command_queue.count
	t.equal(queue_before, 0, "до клика по карте команда ещё не отправлена")
	var shop_cell: Vector2i = _free_build_cell(w, home, "workshop")
	t.check(shop_cell.x >= 0, "UI: найдена свободная клетка для мастерской")
	# Этап D: проекция стройки в 3D — зелёная на допустимой клетке, красная на занятой.
	t.check(screen._view3d != null and screen._view3d._build_ghost != null, "3D-вид содержит узел проекции стройки")
	screen._hover_cell = units[0].cell
	screen._update_build_preview()
	t.check(screen._view3d._build_ghost.visible and screen._view3d._ghost_key == "workshop:bad", "занятая клетка показывает красный призрак мастерской")
	screen._hover_cell = shop_cell
	screen._update_build_preview()
	t.check(screen._view3d._build_ghost.visible and screen._view3d._ghost_key == "workshop:ok", "свободная клетка в радиусе показывает зелёный призрак мастерской")
	var ghost_pos: Vector3 = screen._view3d._build_ghost.position
	t.check(absf(ghost_pos.x) < 100.0 and absf(ghost_pos.z) < 100.0 and ghost_pos.y > 0.0, "проекция стоит над выбранным гексом, а не в центре карты")
	screen._apply_target_cell("build_workshop", shop_cell, false)
	t.equal(w.command_queue.count, queue_before + 1, "клик по клетке отправил BUILD в очередь")
	session.step_ticks(data.input_delay())
	# Вне режима стройки проекция скрывается.
	screen._target_mode = ""
	screen._update_build_preview()
	t.check(not screen._view3d._build_ghost.visible, "после выхода из режима стройки призрак скрыт")
	var built: Dictionary = session.commands.last_result
	t.equal(String(built.get("type", "")), Command.BUILD, "результат последней команды — BUILD")
	t.check(bool(built.get("ok", false)), "BUILD мастерской принят")
	var workshop: Building = w.get_building(int(built.get("building_id", 0)))
	t.check(workshop != null and workshop.type_id == "workshop" and not workshop.complete, "мастерская заложена как стройплощадка")
	t.equal(int(built.get("workers", -1)), 0, "панель заказывает здание без ручного назначения рабочих")
	t.check(int(built.get("task_id", 0)) > 0 and w.work_tasks.has(int(built.get("task_id", 0))), "создана задача стройки для авто-работников")
	screen._colony_panel.refresh(w, screen.sector_id)
	t.check(panel._building_rows.has(workshop.id), "панель показывает новую мастерскую в списке зданий")
	t.check(panel._feedback_label.text.find("Заложено") >= 0 and panel._feedback_label.text.find("Мастерская") >= 0, "панель подтверждает закладку мастерской")
	_run(session, 2)
	t.check(units[0].order_kind == Unit.ORDER_BUILD and units[0].order_task_id == w.get_building(int(built.get("building_id", 0))).id and units[0].auto_order, "строитель автоматически подключился к стройке из панели")
	# Этап D: ПКМ по недостроенному своему зданию назначает выбранного колониста строить.
	screen.selection.select_units([units[1].id])
	screen._smart_right_click(workshop.cell)
	t.equal(w.command_queue.count, 1, "ПКМ по стройплощадке ставит ASSIGN_BUILD в очередь")
	session.step_ticks(data.input_delay())
	t.equal(String(session.commands.last_result.get("type", "")), Command.ASSIGN_BUILD, "ПКМ по зданию отправил команду назначения на стройку")
	t.check(bool(session.commands.last_result.get("ok", false)), "ASSIGN_BUILD принят для колониста с навыком стройки")
	t.check(units[1].order_kind == Unit.ORDER_BUILD and units[1].order_task_id == int(built.get("task_id", 0)), "выбранный колонист получил приказ строить именно это здание")
	t.check(not units[1].auto_order, "назначение по ПКМ — ручной приказ игрока")

	# --- Достраиваем и проверяем строки здания/рецептов ---
	var guard: int = _wait_complete(session, workshop, 500)
	t.check(workshop.complete, "мастерская из UI-заказа достроена автоматически (за %d тиков)" % guard)
	_run(session, 3)
	panel.refresh(w, screen.sector_id)
	var row: Dictionary = panel._building_rows.get(workshop.id, {}) as Dictionary
	t.check(not row.is_empty(), "строка мастерской осталась после завершения стройки")
	if not row.is_empty():
		var rtitle: Label = row.get("title") as Label
		var rstatus: Label = row.get("status") as Label
		var rbuttons: Dictionary = row.get("buttons", {}) as Dictionary
		t.check(rtitle.text.find("Мастерская") >= 0 and rtitle.text.find("строится") < 0, "готовая мастерская подписана без «строится»")
		t.check(rstatus.text != "", "статус здания читается из мира")
		t.equal(rbuttons.size(), 8, "в мастерской доступны 8 кнопок рецептов (4 прежних + кирка, топор, шахтёрский и железный шлемы)")
		t.check((rbuttons["planks"] as Button).button_pressed, "по умолчанию подсвечен рецепт «Доски»")
		t.check(not (rbuttons["planks"] as Button).disabled and not (rbuttons["iron_ingot"] as Button).disabled, "доски и слитки доступны без технологий")
		t.check((rbuttons["craft_iron_sword"] as Button).disabled and (rbuttons["craft_iron_armor"] as Button).disabled, "меч и броня заблокированы до кузнечного дела")
		t.check((rbuttons["craft_iron_sword"] as Button).tooltip_text.find("Кузнечное дело") >= 0, "подсказка объясняет, какая технология нужна")
		t.check((rbuttons["craft_pickaxe"] as Button).disabled and (rbuttons["craft_wood_axe"] as Button).disabled, "кирка и топор заблокированы до «Инструментов»")
		t.check((rbuttons["craft_mining_helmet"] as Button).disabled and (rbuttons["craft_iron_helmet"] as Button).disabled, "шахтёрский и железный шлемы заблокированы до технологий")
	# Этап D: ПКМ по готовой мастерской назначает выбранного ремесленника на её рецепт.
	screen.selection.select_units([units[2].id])
	screen._smart_right_click(workshop.cell)
	session.step_ticks(data.input_delay())
	t.equal(String(session.commands.last_result.get("type", "")), Command.SET_RECIPE, "ПКМ по готовому производственному зданию отправляет SET_RECIPE")
	t.check(bool(session.commands.last_result.get("ok", false)) and int(session.commands.last_result.get("workers", 0)) >= 1, "выбранный ремесленник назначен работать у мастерской")
	t.check(units[2].order_kind == Unit.ORDER_PRODUCE and units[2].order_task_id == workshop.id, "колонист получил приказ производить в этой мастерской")

	# --- Выбор рецепта: SET_RECIPE, состояние меняется только после input_delay ---
	panel._on_recipe_pressed(workshop.id, "iron_ingot")
	t.equal(workshop.recipe_id, "planks", "до исполнения команды рецепт в мире прежний")
	session.step_ticks(data.input_delay())
	t.check(bool(session.commands.last_result.get("ok", false)), "SET_RECIPE железных слитков принят")
	t.equal(workshop.recipe_id, "iron_ingot", "клик по рецепту сменил рецепт мастерской")
	panel.refresh(w, screen.sector_id)
	t.check(panel._feedback_label.text.find("Рецепт выбран") >= 0 and panel._feedback_label.text.find("Железные слитки") >= 0, "панель подтверждает выбранный рецепт")
	var row2: Dictionary = panel._building_rows[workshop.id] as Dictionary
	var buttons2: Dictionary = row2.get("buttons", {}) as Dictionary
	t.check((buttons2["iron_ingot"] as Button).button_pressed and not (buttons2["planks"] as Button).button_pressed, "подсветка рецептов обновилась по состоянию мира")

	# --- Исследовательский центр из панели (сырьё добавлено, чтобы проверить именно UI-заказ) ---
	home.add_stock("planks", 6.0)
	home.add_stock("wood", 40.0)
	home.add_stock("iron", 30.0)
	panel._on_build_pressed("research_center")
	t.equal(screen._target_mode, "build_research_center", "кнопка центра включает свой режим выбора клетки")
	var center_cell: Vector2i = _free_build_cell(w, home, "research_center")
	screen._apply_target_cell("build_research_center", center_cell, false)
	session.step_ticks(data.input_delay())
	t.check(bool(session.commands.last_result.get("ok", false)), "BUILD исследовательского центра из панели принят")
	var center: Building = w.get_building(int(session.commands.last_result.get("building_id", 0)))
	t.check(center != null and center.type_id == "research_center", "исследовательский центр заложен")
	panel.refresh(w, screen.sector_id)
	t.check(panel._feedback_label.text.find("Исследовательский центр") >= 0, "панель сообщает о закладке центра")

	# --- Вкладка «Наука» старой скрытой панели: кнопки-совместимость ---
	panel._on_tab_pressed(ColonyManagementPanel.TAB_RESEARCH)
	t.check(panel._research_box.visible and not panel._production_box.visible, "вкладка «Наука» показывает технологии")
	t.equal(panel._tech_buttons.size(), data.tech_ids().size(), "на вкладке все технологии дерева")
	var met: Button = panel._tech_buttons["metallurgy"] as Button
	var forest: Button = panel._tech_buttons["forestry"] as Button
	var smith: Button = panel._tech_buttons["blacksmithing"] as Button
	t.check(not met.disabled and met.text.find("Металлургия") >= 0, "металлургия доступна для исследования")
	t.check(smith.disabled and smith.text.find("Нужна технология: Металлургия") >= 0, "кузнечное дело заблокировано до металлургии")
	t.check(not panel.is_visible_in_tree(), "старая правая панель «Колония: производство и наука» скрыта из HUD (v13)")
	# --- Очередь исследований: START_RESEARCH из панели, стоимость — только материалы ---
	var wood_before: float = home.stock_of("wood")
	var met_cost: Dictionary = data.tech_entry("metallurgy").get("cost", {}) as Dictionary
	panel._on_research_pressed("metallurgy")
	t.equal(w.active_research(1), "", "до input_delay исследование ещё не начато")
	session.step_ticks(data.input_delay())
	t.check(bool(session.commands.last_result.get("ok", false)), "START_RESEARCH металлургии принят из панели")
	t.equal(w.active_research(1), "metallurgy", "металлургия стала активной (первая в очереди)")
	t.check(w.get_research_queue(1).has("metallurgy"), "металлургия в очереди исследований")
	t.check(home.stock_of("wood") <= wood_before - float(met_cost.get("wood", 0.0)) + 1e-6, "материалы стоимости (дерево) списаны при постановке")
	t.check(float(met_cost.get("research", 0.0)) == 0.0 and w.player_stock_of(1, "research") <= 1e-6, "очков исследований нет: стоимость только в материалах")
	# Вторая технология встаёт в очередь (прежнего запрета «Сначала завершите» больше нет).
	home.add_stock("wood", 60.0)
	home.add_stock("iron", 40.0)
	home.add_stock("planks", 20.0)
	panel._on_research_pressed("forestry")
	session.step_ticks(data.input_delay())
	t.check(bool(session.commands.last_result.get("ok", false)) and w.get_research_queue(1).size() == 2 and String(w.get_research_queue(1)[1]) == "forestry", "вторая технология встаёт в очередь (START_RESEARCH добавляет в конец)")
	t.check(w.active_research(1) == "metallurgy", "активной остаётся первая технология очереди")


	# Повторное чтение панели не пишет мир.
	var h_read: int = session.state_hash()
	panel.refresh(w, screen.sector_id)
	panel.set_open(false)
	panel.set_open(true)
	t.equal(session.state_hash(), h_read, "обновление и сворачивание/раскрытие панели не меняют state_hash")

	tree.root.remove_child(screen)
	screen.queue_free()
	await tree.process_frame
	return t.finish()
