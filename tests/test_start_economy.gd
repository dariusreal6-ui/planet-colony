class_name TestStartEconomy
extends RefCounted
## Новый старт и экономика склада/ратуши/золота/обмена/носильщиков:
##  - старт: 3 колониста, пустой склад, без ратуши; бесплатный warehouse;
##  - UPGRADE_BUILDING: warehouse -> town_hall на той же клетке (id сохраняется);
##  - золото: конечные жилы на hills/mountain, добыча киркой/рудником, обмен на gold;
##  - exchange: рецепты sell_* / buy_* ( wood -> gold -> iron ), цены без арбитража;
##  - носильщики (work_priority haul): склад -> Building.storage -> производство.

static func run_all() -> bool:
	var ok: bool = true
	ok = _test_new_start_and_free_warehouse() and ok
	ok = _test_warehouse_upgrade_to_town_hall() and ok
	ok = _test_gold_hexes_and_mining() and ok
	ok = _test_exchange_sell_buy() and ok
	ok = _test_carriers_to_building_storage() and ok
	return ok


# ---------------------------------------------------------------- 1. Новый старт и бесплатный склад

static func _test_new_start_and_free_warehouse() -> bool:
	var t: MiniTest = MiniTest.new("Новый старт: 3 колониста, пустой склад, без ратуши, бесплатный Склад")
	var data: GameData = GameData.get_instance()
	var start: Dictionary = data.start_cfg()
	t.equal(int(start.get("colonists", 0)), 3, "config.start.colonists == 3")
	t.check((start.get("stock", {}) as Dictionary).is_empty(), "config.start.stock пуст (никаких стартовых материалов)")
	t.check(not start.has("research"), "config.start.research удалён")
	var wh_entry: Dictionary = data.building_entry("warehouse")
	t.check(not wh_entry.is_empty() and String(wh_entry.get("title", "")) == "Склад", "warehouse «Склад» описан в buildings.json")
	t.check((wh_entry.get("cost", {}) as Dictionary).is_empty(), "склад бесплатный (cost {})")
	t.check(float(wh_entry.get("work", 0.0)) >= 8.0 and float(wh_entry.get("work", 0.0)) <= 12.0, "стройка склада 8–12 с")
	t.equal(int(wh_entry.get("radius", 0)), 4, "радиус склада 4")
	t.check(int(wh_entry.get("worker_slots", 0)) >= 3, "у склада есть слоты носильщиков (>=3)")
	t.equal(String(wh_entry.get("upgrade_to", "")), "town_hall", "склад улучшается в town_hall")
	t.check(not data.building_entry("town_hall").is_empty(), "town_hall «Ратуша» описан")
	t.equal(bool(wh_entry.get("buildable", true)), true, "склад доступен для прямой постройки")
	t.equal(bool(data.building_entry("town_hall").get("buildable", true)), false, "ратуша НЕ строится напрямую (только апгрейд)")

	# Реальная новая партия: пустой склад, пустые buildings, 3 колониста, без ратуши.
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	var home: Colony = w.colonies_of(1)[0]
	var units: Array[Unit] = w.units_of(1)
	t.equal(units.size(), 3, "новая партия: ровно 3 колониста")
	t.check(home.buildings.is_empty(), "новая партия: в колонии нет ни одного здания (ратуши нет)")
	t.check(home.warehouse() == null and home.town_hall() == null and home.city_center() == null, "на старте нет ни склада, ни ратуши")
	for rid: String in ["wood", "iron", "food", "research", "gold"]:
		t.near(home.stock_of(rid), 0.0, 1e-9, "стартовый запас %s == 0" % rid)
	t.check(home.stock.is_empty(), "колония стартует с пустым colony.stock")
	var sec: Sector = w.get_sector(home.sector_id)
	var gold_cells: int = 0
	var nearest_gold: int = 999999
	var wood_cells: int = 0
	for c: SectorCell in sec.cells:
		if c.resource == "wood" and c.amount > 0.0:
			wood_cells += 1
		if c.resource == "gold" and c.amount > 0.0:
			gold_cells += 1
			nearest_gold = mini(nearest_gold, maxi(absi(c.x - home.cell.x), absi(c.y - home.cell.y)))
	t.check(wood_cells >= 6, "столица гарантирует лес для старта (%d гексов)" % wood_cells)
	t.check(gold_cells >= 1, "в столичном секторе есть золотые жилы (%d)" % gold_cells)
	t.check(nearest_gold < 999999, "в столичном секторе есть достижимая золотая жила (дистанция %d от колонии)" % nearest_gold)
	var has_iron: bool = false
	for c2: SectorCell in sec.cells:
		if c2.resource == "iron" and c2.amount > 0.0:
			has_iron = true
	t.check(has_iron, "в столичном секторе есть железо для старта")

	# Игрок строит бесплатный склад: 0 ресурсов, 0 стоимости, работники подключаются сами.
	w.tick = TestBehavior._hour_tick(data, 10) - 1
	session.sim._pending_ticks = 0.0
	session.world.clock.set_paused(false)
	session.world.clock.speed = 1.0
	var build_cell: Vector2i = TestEconomy._free_build_cell(w, home, "warehouse")
	t.check(build_cell.x >= 0, "есть свободная клетка под склад")
	var res: Dictionary = session.commands.execute(Command.make_build(1, home.id, "warehouse", build_cell, []))
	t.check(bool(res.get("ok", false)), "BUILD warehouse принят при пустом складе (%s)" % String(res.get("reason", "")))
	t.check(bool(res.get("roles_booted", false)), "первый заказ включил стартовые роли колонистов")
	var wh: Building = w.get_building(int(res.get("building_id", 0)))
	t.check(wh != null and wh.type_id == "warehouse", "склад создан как стройплощадка")
	t.check(home.stock.is_empty(), "постройка склада ничего не списала (склад всё ещё пуст)")
	if wh == null:
		return t.finish()
	var guard: int = 0
	while not wh.complete and guard < 900:
		session.sim.step(0.1)
		guard += 1
	t.check(wh.complete, "бесплатный склад достроен автоматически за %d тиков" % guard)
	t.check(home.warehouse() == wh, "Colony.warehouse() находит готовый склад")
	t.equal(home.carrier_slots_total(), int(wh_entry.get("worker_slots", 0)), "carrier_slots_total() == worker_slots склада")
	t.check(home.town_hall() == null and not home.has_town_hall(), "ратуши пока нет")
	# Апгрейд без ресурсов — отказ, мир не меняется.
	var poor: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh.id))
	t.check(not bool(poor.get("ok", true)), "апгрейд без ресурсов отклонён")
	t.equal(String(poor.get("reason", "")), "not enough resources", "причина отказа — not enough resources")
	t.equal(wh.type_id, "warehouse", "после отказа здание осталось складом")
	return t.finish()


# ---------------------------------------------------------------- 2. Апгрейд склада в ратушу

static func _test_warehouse_upgrade_to_town_hall() -> bool:
	var t: MiniTest = MiniTest.new("UPGRADE_BUILDING: склад -> ратуша на той же клетке, id сохраняется")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	# Вне будущего footprint ратуши (склад (4,3) + 5 соседей), чтобы апгрейд мог зарезервировать клетки.
	var builder: Unit = TestStage5._spawn(data, w, 1, Vector2i(2, 4), {"construction": 4, "mining": 1})
	builder.priorities["construction"] = 4
	var cell: Vector2i = Vector2i(4, 3)
	var wh: Building = w.add_building(colony, "warehouse", 0, cell, 0.0)
	wh.complete = true
	var c: SectorCell = w.get_sector(0).cell_at_vec(cell)
	c.occupant_id = wh.id
	c.occupant_kind = "building"
	var wh_id: int = wh.id
	t.equal(colony.warehouse(), wh, "готовая складская постройка — это warehouse()")
	# Прямая постройка ратуши запрещена.
	var direct: Dictionary = session.commands.execute(Command.make_build(1, colony.id, "town_hall", Vector2i(5, 4), []))
	t.check(not bool(direct.get("ok", true)), "town_hall нельзя построить напрямую")
	t.equal(String(direct.get("reason", "")), "not buildable", "причина — not buildable")

	# Без денег — отказ, без изменений.
	var no_money: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh_id))
	t.equal(String(no_money.get("reason", "")), "not enough resources", "без ресурсов UPGRADE_BUILDING отклонён")
	t.equal(w.work_tasks.size(), 0, "при отказе задача апгрейда не создана")

	# Даём ресурсы; проверяем списание, id и превращение.
	colony.add_stock("wood", 50.0)
	colony.add_stock("planks", 20.0)
	colony.add_stock("iron", 10.0)
	colony.add_stock("food", 50.0)
	var cost: Dictionary = data.building_entry("town_hall").get("cost", {}) as Dictionary
	var up: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh_id))
	t.check(bool(up.get("ok", false)), "UPGRADE_BUILDING склада принят (%s)" % String(up.get("reason", "")))
	t.equal(String(up.get("to", "")), "town_hall", "цель апгрейда — town_hall")
	t.near(colony.stock_of("wood"), 50.0 - float(cost.get("wood", 0.0)), 1e-6, "стоимость ратуши списана (дерево)")
	t.near(colony.stock_of("planks"), 20.0 - float(cost.get("planks", 0.0)), 1e-6, "стоимость ратуши списана (доски)")
	t.near(colony.stock_of("iron"), 10.0 - float(cost.get("iron", 0.0)), 1e-6, "стоимость ратуши списана (железо)")
	var task: WorkTask = w.get_task(int(up.get("task_id", 0)))
	t.check(task != null and task.kind == WorkTask.UPGRADE_BUILDING and task.building == wh, "создана задача upgrade_building для склада")
	t.equal(wh.type_id, "warehouse", "пока идёт работа, здание ещё склад")
	var again: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh_id))
	t.equal(String(again.get("reason", "")), "upgrade in progress", "повторный апгрейд во время работы отклонён")
	TestBehavior._step_at_hour(session, 10)
	var guard: int = 0
	while not wh.complete and guard < 1500:
		session.sim.step(0.1)
		guard += 1
	if wh.type_id == "warehouse":
		for i: int in range(400):
			session.sim.step(0.1)
	t.check(wh.complete, "ратуша достроена (за %d тиков)" % guard)
	t.equal(wh.type_id, "town_hall", "после работы склад превратился в town_hall")
	t.equal(wh.id, wh_id, "id здания сохранён")
	t.equal(wh.cell, cell, "клетка здания сохранена")
	t.equal(colony.town_hall(), wh, "Colony.town_hall() находит ратушу")
	t.check(colony.has_town_hall() and colony.warehouse() == null, "has_town_hall() true, warehouse() больше не находит старый склад")
	t.equal(c.occupant_id, wh.id, "occupancy клетки указывает на то же здание")
	t.equal(colony.carrier_slots_total(), int(data.building_entry("town_hall").get("worker_slots", 0)), "слоты носильщиков от ратуши")
	var again2: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh_id))
	t.equal(String(again2.get("reason", "")), "no upgrade", "ратушу больше нельзя улучшить")

	# Вторая ратуша в колонии невозможна.
	var wh2: Building = w.add_building(colony, "warehouse", 0, Vector2i(6, 6), 0.0)
	wh2.complete = true
	var second: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh2.id))
	t.equal(String(second.get("reason", "")), "town_hall exists", "вторая ратуша в колонии отклонена")
	# Чужой игрок не может улучшить наш склад.
	var foreign: Dictionary = session.commands.execute(Command.make_upgrade_building(2, wh2.id))
	t.check(not bool(foreign.get("ok", true)), "чужой игрок не может улучшить склад")
	return t.finish()


# ---------------------------------------------------------------- 3. Золото: жилы, добыча, рудник

static func _test_gold_hexes_and_mining() -> bool:
	var t: MiniTest = MiniTest.new("Золото: конечные жилы, добыча с гекса и рудником, учёт на складе")
	var data: GameData = GameData.get_instance()
	var g: Dictionary = data.resource_entry("gold")
	t.check(not g.is_empty() and String(g.get("title", "")) == "Золото", "ресурс gold «Золото» описан в resources.json")
	t.equal(String(g.get("kind", "")), "finite", "золото — конечный ресурс (жилы)")
	t.near(float(g.get("p_base", 1.0)), 0.0, 1e-9, "золотые жилы не восстанавливаются (p_base 0)")
	t.check(int(g.get("cell_max", 0)) > 0 and (g.get("terrain", []) as Array).has("hills"), "жилы на hills/mountain с конечным запасом")

	# 3a. Обычный gather золота (навык mining 1).
	var s1: GameSession = TestStage5._flat_session()
	var w1: WorldState = s1.world
	var col1: Colony = TestStage5._give_colony(w1)
	col1.add_stock("food", 50.0)
	var gold_pos: Vector2i = Vector2i(6, 6)
	var gold_cell: SectorCell = w1.get_sector(0).cell_at_vec(gold_pos)
	gold_cell.resource = "gold"
	gold_cell.amount = 12.0
	gold_cell.max_amount = 12.0
	gold_cell.terrain = "hills"
	var u: Unit = TestStage5._spawn(data, w1, 1, Vector2i(4, 4), {"mining": 1})
	u.priorities["mining"] = 2
	TestBehavior._step_at_hour(s1, 10)
	# Золото — валюта: авто-назначение его не добывает (иначе игрок получает золото
	# без приказа); добыча только явным ПКМ-приказом или рудником.
	t.check(not (u.order_kind == Unit.ORDER_GATHER and u.order_cell == gold_pos), "авто-добыча не берёт золотую жилу без приказа")
	var manual: Dictionary = s1.commands.execute(Command.make_gather(1, [u.id], gold_pos))
	t.check(bool(manual.get("ok", false)), "ручной приказ на золотую жилу принят (%s)" % String(manual.get("reason", "")))
	var guard: int = 0
	while col1.stock_of("gold") < 1.0 - 1e-6 and guard < 300:
		s1.sim.step(0.1)
		guard += 1
	t.check(col1.stock_of("gold") > 0.0, "золото добыто обычным gather и зачислено в colony.stock (%.2f)" % col1.stock_of("gold"))
	t.check(gold_cell.amount < 12.0, "запас золотой жилы уменьшается (%.2f)" % gold_cell.amount)

	# 3b. Рудник принимает gold и на гексе с золотом, и в добыче.
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	var col2: Colony = TestStage5._give_colony(w2)
	col2.add_stock("wood", 100.0)
	col2.add_stock("iron", 50.0)
	col2.add_stock("food", 50.0)
	var ore_pos: Vector2i = Vector2i(6, 6)
	TestBehavior._add_resource_cell(w2, ore_pos, "gold", 12.0)
	var place: Dictionary = s2.commands.execute(Command.make_build(1, col2.id, "mine", ore_pos, []))
	t.check(bool(place.get("ok", false)), "рудник можно заложить на золотой жиле (%s)" % String(place.get("reason", "")))
	var mine_b: Building = w2.get_building(int(place.get("building_id", 0)))
	t.check(mine_b != null and mine_b.type_id == "mine", "рудник на золоте создан")
	# Для проверки добычи — готовая шахта (как в тесте рудника): шахтёр входит в клетку.
	mine_b.complete = true
	mine_b.work_required = 0.0
	var oc: SectorCell = w2.get_sector(0).cell_at_vec(ore_pos)
	oc.occupant_id = mine_b.id
	oc.occupant_kind = "building"
	var miner: Unit = TestStage5._spawn(data, w2, 1, Vector2i(4, 4), {"mining": 1})
	miner.priorities["mining"] = 2
	TestBehavior._step_at_hour(s2, 10)
	t.check(miner.order_kind == Unit.ORDER_MINE and miner.order_task_id == mine_b.id, "шахтёр назначен в рудник на золотой жиле (ORDER_MINE)")
	guard = 0
	while not (mine_b.exhausted and miner.carry_amount == 0 and miner.order_kind == Unit.ORDER_NONE) and guard < 900:
		s2.sim.step(0.1)
		guard += 1
	t.check(mine_b.exhausted, "золотая жила выработана рудником (exhausted)")
	t.near(oc.amount, 0.0, 1e-6, "запас золотой жилы в клетке — 0")
	t.near(col2.stock_of("gold"), 12.0, 1e-6, "всё золото (12) физически доставлено на склад колонии")
	t.check(miner.carry_amount == 0, "руки шахтёра пусты после доставки")
	return t.finish()


# ---------------------------------------------------------------- 4. Обменный пункт: продажа/покупка

static func _test_exchange_sell_buy() -> bool:
	var t: MiniTest = MiniTest.new("Обменный пункт: sell_* / buy_* через рецепты, wood -> gold -> iron")
	var data: GameData = GameData.get_instance()
	var ex_entry: Dictionary = data.building_entry("exchange")
	t.check(not ex_entry.is_empty() and String(ex_entry.get("title", "")) == "Обменный пункт", "exchange «Обменный пункт» описан")
	t.equal((ex_entry.get("default_recipe", "")), "sell_wood", "по умолчанию обменник продаёт дерево")
	t.equal(int(ex_entry.get("worker_slots", 0)), 1, "у обменника 1 рабочее место")
	for rid: String in ["sell_wood", "sell_food", "sell_planks", "sell_leather", "sell_ingot", "buy_wood", "buy_food", "buy_iron", "buy_planks", "buy_coal"]:
		var r: Dictionary = data.recipe_entry(rid)
		t.check(not r.is_empty() and String(r.get("building", "")) == "exchange", "рецепт %s привязан к exchange" % rid)
		t.check(not (r.get("input", {}) as Dictionary).is_empty() and not (r.get("output", {}) as Dictionary).is_empty(), "%s: есть вход и выход" % rid)
	# Цены без эксплуатации: покупка входа не окупается продажей результата.
	var sell_w: Dictionary = data.recipe_entry("sell_wood")
	var buy_w: Dictionary = data.recipe_entry("buy_wood")
	var sell_p: Dictionary = data.recipe_entry("sell_planks")
	var buy_p: Dictionary = data.recipe_entry("buy_planks")
	var sell_ing: Dictionary = data.recipe_entry("sell_ingot")
	var buy_i: Dictionary = data.recipe_entry("buy_iron")
	var buy_c: Dictionary = data.recipe_entry("buy_coal")
	var smelt: Dictionary = data.recipe_entry("smelt_iron")
	var gold_per_bought_wood: float = float((buy_w.get("input", {}) as Dictionary).get("gold", 0.0)) / float((buy_w.get("output", {}) as Dictionary).get("wood", 1.0))
	var gold_from_sold_wood: float = float((sell_w.get("output", {}) as Dictionary).get("gold", 0.0)) / float((sell_w.get("input", {}) as Dictionary).get("wood", 1.0))
	t.check(gold_from_sold_wood < gold_per_bought_wood, "продажа дерева дешевле его покупки (%.2f < %.2f золота/дерево)" % [gold_from_sold_wood, gold_per_bought_wood])
	var planks_buy_cost: float = 2.0 * float((buy_w.get("input", {}) as Dictionary).get("gold", 0.0)) / float((buy_w.get("output", {}) as Dictionary).get("wood", 1.0))
	var planks_sell_gold: float = float((sell_p.get("output", {}) as Dictionary).get("gold", 0.0)) * (2.0 / float((sell_p.get("input", {}) as Dictionary).get("planks", 1.0)))
	t.check(planks_sell_gold <= planks_buy_cost + 1e-6, "цикл купить дерево -> лесопилка 2->2 -> продать доски не прибылен (%.2f <= %.2f)" % [planks_sell_gold, planks_buy_cost])
	var smelt_input_gold: float = 2.0 * float((buy_i.get("input", {}) as Dictionary).get("gold", 0.0)) / float((buy_i.get("output", {}) as Dictionary).get("iron", 1.0)) + float((buy_c.get("input", {}) as Dictionary).get("gold", 0.0)) / float((buy_c.get("output", {}) as Dictionary).get("coal", 1.0))
	var smelt_out_gold: float = float((sell_ing.get("output", {}) as Dictionary).get("gold", 0.0)) * float((smelt.get("output", {}) as Dictionary).get("iron_ingot", 1.0))
	t.check(smelt_out_gold <= smelt_input_gold + 1e-6, "цикл купить руду+уголь -> плавильня -> продать слитки не прибылен (%.2f <= %.2f)" % [smelt_out_gold, smelt_input_gold])
	t.check(2.0 * float((buy_i.get("input", {}) as Dictionary).get("gold", 0.0)) / float((buy_i.get("output", {}) as Dictionary).get("iron", 1.0)) >= float((sell_ing.get("output", {}) as Dictionary).get("gold", 0.0)), "мастерская (2 железа -> 1 слиток) не окупает покупку железа")

	# Живой цикл: 15 дерева -> 3 продажи -> 6 золота -> купить 2 железа за 5.
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 15.0)
	col.add_stock("food", 50.0)
	var ex: Building = w.add_building(col, "exchange", 0, Vector2i(4, 3), 0.0)
	ex.recipe_id = "sell_wood"
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"crafting": 1})
	worker.priorities["crafting"] = 4
	TestBehavior._step_at_hour(session, 10)
	t.check(worker.order_kind == Unit.ORDER_PRODUCE and worker.order_task_id == ex.id and worker.auto_order, "ремесленник сам встаёт к обменному пункту")
	var guard: int = 0
	while col.stock_of("gold") < 6.0 - 1e-6 and guard < 900:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("gold") >= 6.0 - 1e-6, "продажа дерева дала золото: %.2f (за %d тиков)" % [col.stock_of("gold"), guard])
	t.near(col.stock_of("wood"), 0.0, 1e-6, "15 дерева проданы за 3 цикла (2 золота каждый)")
	var setr: Dictionary = session.commands.execute(Command.make_set_recipe(1, ex.id, "buy_iron", []))
	t.check(bool(setr.get("ok", false)), "рецепт buy_iron выбран на обменном пункте")
	guard = 0
	while col.stock_of("iron") < 2.0 - 1e-6 and guard < 600:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("iron") >= 2.0 - 1e-6, "на золото куплено железо: %.1f" % col.stock_of("iron"))
	t.near(col.stock_of("gold"), 1.0, 1e-6, "покупка 2 железа списала 5 золота (6 -> 1)")
	return t.finish()


# ---------------------------------------------------------------- 5. Носильщики: склад -> storage здания -> производство

static func _test_carriers_to_building_storage() -> bool:
	var t: MiniTest = MiniTest.new("Носильщики (haul): склад -> Building.storage -> производство; лимит слотов")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 20.0)
	col.add_stock("food", 50.0)
	# Склад и мастерская готовы заранее; мастерская — получатель дерева.
	var wh: Building = w.add_building(col, "warehouse", 0, Vector2i(3, 2), 0.0)
	var shop: Building = w.add_building(col, "workshop", 0, Vector2i(5, 2), 0.0)
	shop.recipe_id = "planks"
	t.check(wh.complete and shop.complete, "склад и мастерская готовы")
	var producer: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 2), {"crafting": 1})
	producer.priorities["crafting"] = 4
	var carrier: Unit = TestStage5._spawn(data, w, 1, Vector2i(2, 3), {"construction": 1, "mining": 1})
	carrier.priorities["haul"] = 4
	var wood0: float = col.stock_of("wood")
	TestBehavior._step_at_hour(session, 10)
	t.check(producer.order_kind == Unit.ORDER_PRODUCE and producer.order_task_id == shop.id, "ремесленник работает в мастерской")
	t.check(carrier.order_kind == Unit.ORDER_CARRY and carrier.auto_order, "колонист с приоритетом «Перенос» стал носильщиком (ORDER_CARRY)")
	t.equal(carrier.order_task_id, 0, "носильщик не занимает id/слот здания-получателя")
	t.equal(carrier.order_job, "wood", "цель носильщика — вход рецепта мастерской (wood)")
	t.equal(carrier.order_cell, shop.cell, "order_cell — клетка здания-получателя")
	var saw_take: bool = false
	var saw_in_transit: bool = false
	var saw_storage_wood: bool = false
	var storage_peak: float = 0.0
	var guard: int = 0
	while col.stock_of("planks") < 1.0 - 1e-6 and guard < 800:
		session.sim.step(0.1)
		guard += 1
		if carrier.order_kind == Unit.ORDER_CARRY and carrier.carry_amount > 0:
			saw_in_transit = true
		if carrier.order_kind == Unit.ORDER_CARRY and col.stock_of("wood") < wood0 - 1e-6:
			saw_take = true
		var stored: float = float(shop.storage.get("wood", 0.0))
		if stored > 0.0:
			saw_storage_wood = true
			storage_peak = maxf(storage_peak, stored)
	t.check(col.stock_of("planks") >= 1.0 - 1e-6, "мастерская выпустила доски из принесённого носильщиком дерева (%.1f, %d тиков)" % [col.stock_of("planks"), guard])
	t.check(saw_take, "носильщик взял груз со склада колонии (stock wood уменьшился)")
	t.check(saw_in_transit, "носильщик физически нёс дерево в руках (ORDER_CARRY, carry_amount > 0)")
	t.check(saw_storage_wood, "дерево лежало в Building.storage мастерской (пик %.0f)" % storage_peak)
	t.check(col.stock_of("wood") < wood0 - 1e-6, "дерево списано со склада колонии носильщиком (%.1f -> %.1f)" % [wood0, col.stock_of("wood")])
	t.check(producer.order_kind == Unit.ORDER_PRODUCE and producer.order_task_id == shop.id, "производство продолжает работать; носильщик не занял слот работника мастерской")

	# Лимит слотов склада: всего worker_slots (3) носильщиков; лишний получает обычное задание.
	col.add_stock("wood", 30.0)
	var extra: Array[Unit] = []
	for pos: Vector2i in [Vector2i(2, 4), Vector2i(3, 4), Vector2i(4, 4)]:
		var e: Unit = TestStage5._spawn(data, w, 1, pos, {"construction": 1, "mining": 1})
		e.priorities["haul"] = 4
		extra.append(e)
	session.sim.step(0.1)
	session.sim.step(0.1)
	var carriers: int = 0
	var odd_jobs: int = 0
	for u: Unit in w.units_of(1):
		if u.order_kind == Unit.ORDER_CARRY:
			carriers += 1
		elif u.order_kind == Unit.ORDER_ODD_JOB:
			odd_jobs += 1
	t.equal(col.carrier_slots_total(), 3, "суммарно у склада 3 слота носильщиков")
	t.check(carriers <= 3, "носильщиков не больше слотов склада (%d <= 3)" % carriers)
	t.check(carriers >= 1, "носильщики реально назначены (%d)" % carriers)
	t.check(odd_jobs >= 1, "лишний колонист с приоритетом «Перенос» получил обычное задание, а не сверх лимита (%d)" % odd_jobs)
	return t.finish()
