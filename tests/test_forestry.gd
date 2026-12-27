class_name TestForestry
extends RefCounted
## Лесной цикл (следующий вертикальный срез после рудника):
##  - конечный лес: wood -> finite, p_base 0, regen_amount 0, spawn_chance 0, клетка не оживает;
##  - лесопилка sawmill и рецепт saw_planks (2 дерева -> 2 доски, требует forestry);
##  - физическая рубка: ORDER_GATHER по дереву рубит в u.carry (до 5), ORDER_HAUL несёт
##    на ближайшую готовую лесопилку или в центр колонии, выкладывает и возвращается к роще;
##  - ручной ORDER_GATHER дерева тоже физический; при истощении рощи приказ снимается;
##  - UI-доступ: панель колонии (BUILDABLE) и окно строительства (build_menu.ORDER);
##  - интеграция на реальной новой партии: технология -> лесопилка -> рубка -> доски.

static func run_all() -> bool:
	var ok: bool = true
	ok = _test_forestry_data_and_gate() and ok
	ok = _test_sawmill_production() and ok
	ok = _test_physical_wood_cycle() and ok
	ok = _test_sawmill_haul_and_workers() and ok
	ok = _test_manual_wood_gather() and ok
	ok = _test_real_new_game_forestry() and ok
	return ok


# ---------------------------------------------------------------- 1. Данные, технология, UI-доступ

static func _test_forestry_data_and_gate() -> bool:
	var t: MiniTest = MiniTest.new("Лесной цикл: данные лесопилки/рецепта, гейт forestry и UI-доступ")
	var data: GameData = GameData.get_instance()
	var b: Dictionary = data.building_entry("sawmill")
	t.check(not b.is_empty(), "здание sawmill описано в buildings.json")
	t.equal(String(b.get("title", "")), "Лесопилка", "название здания — «Лесопилка»")
	t.equal(String(b.get("default_recipe", "")), "saw_planks", "лесопилка по умолчанию делает saw_planks")
	t.equal(String(b.get("requires_tech", "")), "forestry", "лесопилка требует технологию forestry")
	t.equal(String(data.requires_skill(b)), "construction", "стройка лесопилки идёт с навыком construction")
	t.check(float(b.get("work", 0.0)) >= 18.0 and float(b.get("work", 0.0)) <= 22.0, "work лесопилки в диапазоне 18–22 (%.0f)" % float(b.get("work", 0.0)))
	t.equal(int(b.get("radius", 0)), 4, "радиус строительства лесопилки — 4")
	t.equal(int(b.get("worker_slots", 0)), 3, "у лесопилки 3 ячейки работников")
	t.equal(int(b.get("storage_slots", 0)), 3, "у лесопилки 3 складские ячейки")
	var cost: Dictionary = b.get("cost", {}) as Dictionary
	t.check(float(cost.get("wood", 0.0)) > 0.0 and float(cost.get("iron", 0.0)) > 0.0, "стоимость лесопилки — дерево + железо")
	t.equal(String((b.get("work_requires", {}) as Dictionary).get("skill", "")), "crafting", "работа на лесопилке требует crafting")

	var rec: Dictionary = data.recipe_entry("saw_planks")
	t.check(not rec.is_empty(), "рецепт saw_planks описан в recipes.json")
	t.equal(String(rec.get("building", "")), "sawmill", "saw_planks привязан к лесопилке")
	t.near(float((rec.get("input", {}) as Dictionary).get("wood", 0.0)), 2.0, 1e-6, "вход рецепта — 2 дерева")
	t.near(float((rec.get("output", {}) as Dictionary).get("planks", 0.0)), 2.0, 1e-6, "выход рецепта — 2 доски")
	t.check(float(rec.get("time", 0.0)) >= 3.0 and float(rec.get("time", 0.0)) <= 4.0, "время цикла 3–4 с (%.1f)" % float(rec.get("time", 0.0)))
	t.equal(String(rec.get("requires_tech", "")), "forestry", "рецепт требует технологию forestry")
	t.equal(String(data.requires_skill(rec)), "crafting", "рецепт требует crafting")
	t.equal(data.requires_level(rec), 1, "рецепт требует crafting ≥ 1")
	t.near(float((rec.get("bill", {}) as Dictionary).get("max_stock", 0.0)), 40.0, 1e-6, "bill.max_stock рецепта = 40")
	var wrec: Dictionary = data.recipe_entry("planks")
	t.check(float((rec.get("output", {}) as Dictionary).get("planks", 0.0)) > float((wrec.get("output", {}) as Dictionary).get("planks", 0.0)), "лесопилка эффективнее мастерской: 2 доски против 1 за те же 2 дерева")

	# Технология существует и стоит только материалы (research-очки убраны).
	var tech: Dictionary = data.tech_entry("forestry")
	t.check(not tech.is_empty(), "технология forestry есть в tech_tree.json")
	var tcost: Dictionary = tech.get("cost", {}) as Dictionary
	t.check(not tcost.has("research"), "forestry не требует research-очков")
	t.near(float(tcost.get("wood", 0.0)), 10.0, 1e-9, "forestry стоит 10 дерева")

	# UI-доступ: панель колонии и окно строительства знают лесопилку.
	var panel_script: Script = load("res://scripts/ui/colony_management_panel.gd") as Script
	t.check(panel_script != null and (panel_script.BUILDABLE as Array).has("sawmill"), "лесопилка добавлена в ColonyManagementPanel.BUILDABLE")
	t.check(panel_script != null and (panel_script.SHORT_BUILDINGS as Dictionary).has("sawmill"), "лесопилка есть в SHORT_BUILDINGS панели")
	var menu_script: Script = load("res://scripts/ui/build_menu.gd") as Script
	t.check(menu_script != null and (menu_script.ORDER as Array).has("sawmill"), "карточка лесопилки есть в build_menu.ORDER")
	t.check(menu_script != null and (menu_script.TIPS as Dictionary).has("sawmill"), "подсказка лесопилки есть в build_menu.TIPS")

	# Гейт requires_tech в _do_build: до технологии BUILD отклоняется и ничего не списывает.
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 100.0)
	col.add_stock("iron", 50.0)
	col.add_stock("food", 50.0)
	var cell: Vector2i = Vector2i(4, 4)
	var no_tech: Dictionary = session.commands.execute(Command.make_build(1, col.id, "sawmill", cell, []))
	t.check(not bool(no_tech.get("ok", true)), "без forestry BUILD лесопилки отклоняется")
	t.equal(String(no_tech.get("reason", "")), "tech required", "причина отказа — tech required")
	t.equal(w.buildings.size(), 0, "без технологии здание не создано")
	t.near(col.stock_of("wood"), 100.0, 1e-6, "при отказе дерево не списано")
	t.near(col.stock_of("iron"), 50.0, 1e-6, "при отказе железо не списано")

	w.unlock_tech("forestry", 1)
	t.check(w.has_tech("forestry", 1), "технология forestry открыта владельцу")
	t.check(not w.has_tech("forestry", 2), "у другого игрока forestry по-прежнему закрыта")
	var ok_build: Dictionary = session.commands.execute(Command.make_build(1, col.id, "sawmill", cell, []))
	t.check(bool(ok_build.get("ok", false)), "после forestry BUILD лесопилки принят")
	t.near(col.stock_of("wood"), 100.0 - float(cost.get("wood", 0.0)), 1e-6, "стоимость лесопилки списана (дерево)")
	t.near(col.stock_of("iron"), 50.0 - float(cost.get("iron", 0.0)), 1e-6, "стоимость лесопилки списана (железо)")
	var site: Building = w.get_building(int(ok_build.get("building_id", 0)))
	t.check(site != null and site.type_id == "sawmill" and not site.complete, "лесопилка заложена как стройплощадка")
	t.equal(site.recipe_id, "saw_planks", "стройплощадка лесопилки получила рецепт по умолчанию saw_planks")
	return t.finish()


# ---------------------------------------------------------------- 2. Производство лесопилки и гейт рецепта

static func _test_sawmill_production() -> bool:
	var t: MiniTest = MiniTest.new("Лесной цикл: лесопилка пилит 2 дерева -> 2 доски и уважает requires_tech")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 10.0)
	col.add_stock("food", 50.0)
	w.unlock_tech("forestry", 1)
	var saw: Building = w.add_building(col, "sawmill", 0, Vector2i(4, 3), 0.0)
	saw.recipe_id = String(data.building_entry("sawmill").get("default_recipe", ""))
	t.check(saw.complete and saw.recipe_id == "saw_planks", "готовая лесопилка с рецептом saw_planks создана")
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"crafting": 1})
	worker.priorities["crafting"] = 4
	TestBehavior._step_at_hour(session, 10)
	t.check(worker.order_kind == Unit.ORDER_PRODUCE and worker.order_task_id == saw.id and worker.auto_order, "ремесленник сам встаёт к лесопилке по приоритету «Ремесло»")
	var guard: int = 0
	while col.stock_of("planks") < 2.0 - 1e-6 and guard < 400:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("planks") >= 2.0 - 1e-6, "лесопилка выпустила доски: %.2f (за %d тиков)" % [col.stock_of("planks"), guard])
	t.near(col.stock_of("wood"), 8.0, 1e-6, "на цикл списано ровно 2 дерева")
	t.check(guard < 150, "цикл лесопилки быстрый (%.1f с)" % (float(guard) * 0.1))
	t.check(float(saw.storage.get("planks", 0.0)) >= 2.0 - 1e-6, "выпуск отражён в storage лесопилки")
	t.check(col.stock_of("planks") >= 2.0 * 0.999, "2 дерева -> не меньше 2 досок (базовый выход рецепта)")

	# Без технологии рецепт не идёт, даже если здание уже стоит.
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	var col2: Colony = TestStage5._give_colony(w2)
	col2.add_stock("wood", 10.0)
	col2.add_stock("food", 50.0)
	var saw2: Building = w2.add_building(col2, "sawmill", 0, Vector2i(4, 3), 0.0)
	var worker2: Unit = TestStage5._spawn(data, w2, 1, Vector2i(3, 3), {"crafting": 1})
	worker2.priorities["crafting"] = 4
	TestBehavior._step_at_hour(s2, 10)
	for i: int in range(200):
		s2.sim.step(0.1)
	t.near(col2.stock_of("planks"), 0.0, 1e-6, "без forestry saw_planks не производит доски")
	t.near(col2.stock_of("wood"), 10.0, 1e-6, "без forestry вход не списывается")
	t.check(not (worker2.order_kind == Unit.ORDER_PRODUCE and worker2.order_task_id == saw2.id), "без forestry работник не назначается на лесопилку")
	return t.finish()


# ---------------------------------------------------------------- 3. Физический цикл: рубка -> переноска -> склад -> истощение

static func _test_physical_wood_cycle() -> bool:
	var t: MiniTest = MiniTest.new("Лесной цикл: рубка в руки -> переноска -> склад -> истощение клетки")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("food", 50.0)
	var cell_pos: Vector2i = Vector2i(6, 6)
	var tree: SectorCell = w.get_sector(0).cell_at_vec(cell_pos)
	tree.resource = "wood"
	tree.amount = 12.0
	tree.max_amount = 12.0
	tree.terrain = "forest"
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"mining": 1})
	u.priorities["mining"] = 2
	TestBehavior._step_at_hour(session, 10)
	t.equal(u.order_kind, Unit.ORDER_GATHER, "лесоруб получил авто-добычу дерева (ORDER_GATHER)")
	t.equal(u.order_cell, cell_pos, "цель — лесной гекс")
	t.check(u.carry_amount == 0 and col.stock_of("wood") == 0.0, "на старте руки пусты и дерева на складе нет")

	# Рубит в руки; пока руки не полны — на склад ничего не зачисляется.
	var guard: int = 0
	var stock_before_full_ok: bool = true
	while u.carry_amount < u.carry_capacity and guard < 300:
		session.sim.step(0.1)
		guard += 1
		if col.stock_of("wood") > 0.0 and u.order_kind == Unit.ORDER_GATHER:
			stock_before_full_ok = false
	t.check(u.carry_amount == 5 and u.carry_type == "wood", "лесоруб нарубил 5 дерева в руки (carry_type = wood)")
	t.check(stock_before_full_ok and col.stock_of("wood") == 0.0, "пока руки не полны, дерево на склад не зачисляется (не мгновенно)")
	t.near(tree.amount, 7.0, 1e-6, "запас рощи уменьшился на срубленные 5")
	t.equal(u.order_kind, Unit.ORDER_HAUL, "полные руки — приказ ORDER_HAUL")
	t.equal(u.order_cell, col.cell, "без лесопилки дерево несут в центр колонии")
	t.check(u.auto_order, "переноска осталась автоматическим приказом")

	guard = 0
	while col.stock_of("wood") < 5.0 - 1e-6 and guard < 300:
		session.sim.step(0.1)
		guard += 1
	t.near(col.stock_of("wood"), 5.0, 1e-6, "дерево зачислено в colony.stock только после физической доставки")
	t.equal(u.carry_amount, 0, "после разгрузки руки пусты")
	t.check(u.order_kind == Unit.ORDER_GATHER and u.order_cell == cell_pos, "лесоруб вернулся к той же роще (ORDER_GATHER)")
	t.check(u.auto_order, "возврат к роще — автоматический")

	# Дорубить остаток и истощить клетку.
	guard = 0
	while col.stock_of("wood") < 12.0 - 1e-6 and guard < 1000:
		session.sim.step(0.1)
		guard += 1
	t.near(col.stock_of("wood"), 12.0, 1e-6, "вся роща (12 дерева) доставлена на склад")
	t.near(tree.amount, 0.0, 1e-6, "клетка истощена до amount == 0")
	t.check(not tree.has_resource(), "истощённая клетка больше не считается ресурсной")
	t.check(u.order_kind != Unit.ORDER_HAUL, "лесоруб не застрял в переноске")
	t.check(u.order_kind != Unit.ORDER_GATHER, "после истощения приказ добычи снят")

	# Конечный лес: клетка не восстанавливается и не спавнится заново.
	ResourceRegenSystem.new(data).run_cycle(w)
	ResourceRegenSystem.new(data).run_cycle(w)
	for i: int in range(30):
		session.sim.step(0.1)
	t.near(tree.amount, 0.0, 1e-6, "после цикла регенерации истощённая роща остаётся 0 (лес конечен)")
	t.near(col.stock_of("wood"), 12.0, 1e-6, "нового дерева на складе не появилось")
	return t.finish()


# ---------------------------------------------------------------- 4. Доставка на лесопилку и слоты работников

static func _test_sawmill_haul_and_workers() -> bool:
	var t: MiniTest = MiniTest.new("Лесной цикл: лесоруб несёт дерево на лесопилку, ремесленник пилит")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("food", 50.0)
	w.unlock_tech("forestry", 1)
	var saw: Building = w.add_building(col, "sawmill", 0, Vector2i(5, 5), 0.0)
	t.check(saw.complete, "готовая лесопилка в секторе")
	var cell_pos: Vector2i = Vector2i(8, 8)
	var tree: SectorCell = w.get_sector(0).cell_at_vec(cell_pos)
	tree.resource = "wood"
	tree.amount = 10.0
	tree.max_amount = 10.0
	tree.terrain = "forest"
	var woodcutter: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"mining": 1})
	woodcutter.priorities["mining"] = 2
	TestBehavior._step_at_hour(session, 10)
	t.equal(woodcutter.order_kind, Unit.ORDER_GATHER, "лесоруб получил авто-добычу")
	var guard: int = 0
	while woodcutter.carry_amount < woodcutter.carry_capacity and guard < 300:
		session.sim.step(0.1)
		guard += 1
	t.check(woodcutter.carry_amount == 5 and woodcutter.order_kind == Unit.ORDER_HAUL, "полные руки — лесоруб несёт дерево")
	t.equal(woodcutter.order_cell, saw.cell, "цель переноски — ближайшая готовая лесопилка")
	t.equal(woodcutter.order_task_id, 0, "переноска дерева не занимает id здания (слоты работников свободны)")

	# Ремесленник должен получить лесопилку (а не быть заблокирован «лесорубом в слоте»).
	var smith: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 5), {"crafting": 1})
	smith.priorities["crafting"] = 4
	guard = 0
	while col.stock_of("wood") < 5.0 - 1e-6 and guard < 300:
		session.sim.step(0.1)
		guard += 1
	t.near(col.stock_of("wood"), 5.0, 1e-6, "дерево зачислено на склад колонии")
	t.near(float(saw.storage.get("wood", 0.0)), 5.0, 1e-6, "и учтено в storage лесопилки")
	session.sim.step(0.1)
	t.check(smith.order_kind == Unit.ORDER_PRODUCE and smith.order_task_id == saw.id, "ремесленник назначен на лесопилку (слоты не заняты лесорубом)")
	t.check(woodcutter.order_kind == Unit.ORDER_GATHER and woodcutter.order_cell == cell_pos, "лесоруб вернулся к роще и продолжает цикл")
	guard = 0
	while col.stock_of("planks") < 2.0 - 1e-6 and guard < 500:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("planks") >= 2.0 - 1e-6, "лесопилка переработала принесённое дерево в доски: %.2f" % col.stock_of("planks"))
	t.check(float(saw.storage.get("planks", 0.0)) >= 2.0 - 1e-6, "доски отражены в storage лесопилки")
	t.check(tree.amount < 10.0, "лесоруб продолжил рубить: роща истощается дальше (%.1f)" % tree.amount)
	return t.finish()


# ---------------------------------------------------------------- 5. Ручной приказ по дереву

static func _test_manual_wood_gather() -> bool:
	var t: MiniTest = MiniTest.new("Лесной цикл: ручной ORDER_GATHER дерева рубит и носит, но остаётся ручным")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("food", 50.0)
	var cell_pos: Vector2i = Vector2i(6, 6)
	var tree: SectorCell = w.get_sector(0).cell_at_vec(cell_pos)
	tree.resource = "wood"
	tree.amount = 7.0
	tree.max_amount = 7.0
	tree.terrain = "forest"
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"mining": 1})
	TestBehavior._step_at_hour(session, 10)
	var res: Dictionary = session.commands.execute(Command.make_gather(1, [u.id], cell_pos))
	t.check(bool(res.get("ok", false)), "ручной приказ добычи дерева принят")
	t.check(u.order_kind == Unit.ORDER_GATHER and not u.auto_order, "ручной ORDER_GATHER назначен (auto_order = false)")
	var guard: int = 0
	while col.stock_of("wood") < 5.0 - 1e-6 and guard < 400:
		session.sim.step(0.1)
		guard += 1
	t.near(col.stock_of("wood"), 5.0, 1e-6, "ручной приказ тоже рубит в руки и доставляет 5 дерева")
	t.check(u.order_kind == Unit.ORDER_GATHER and u.order_cell == cell_pos and not u.auto_order, "после разгрузки ручной приказ вернулся к роще и остался ручным")
	t.near(tree.amount, 2.0, 1e-6, "роща истощена на 5")
	guard = 0
	while col.stock_of("wood") < 7.0 - 1e-6 and guard < 600:
		session.sim.step(0.1)
		guard += 1
	t.near(col.stock_of("wood"), 7.0, 1e-6, "остаток рощи (2 дерева) тоже физически доставлен")
	t.near(tree.amount, 0.0, 1e-6, "роща истощена полностью")
	t.check(u.order_kind == Unit.ORDER_NONE, "ручной приказ завершён после истощения рощи")
	t.check(not u.auto_order, "после ручного приказа auto_order не включается")
	return t.finish()


# ---------------------------------------------------------------- 6. Реальная новая партия: лесопилка и лесной цикл

static func _test_real_new_game_forestry() -> bool:
	var t: MiniTest = MiniTest.new("Лесной цикл: новая партия — forestry, лесопилка, рубка, доски")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	var home: Colony = w.colonies_of(1)[0]
	var units: Array[Unit] = w.units_of(1)
	t.equal(units.size(), 3, "в новой партии трое колонистов")
	# Стартовый склад теперь пуст (очки/ресурсы убраны); сценарный тест выдаёт запас,
	# как если бы колонисты уже нарубили дерева и намыли железа.
	home.add_stock("wood", 60.0)
	home.add_stock("iron", 20.0)
	home.add_stock("food", 30.0)
	var sector: Sector = w.get_sector(home.sector_id)
	var wood_cells: int = 0
	for c: SectorCell in sector.cells:
		if c.resource == "wood" and c.amount > 0.0:
			wood_cells += 1
	t.check(wood_cells >= 6, "столица гарантирует минимум 6 лесных гексов (%d)" % wood_cells)
	var tech: Dictionary = data.tech_entry("forestry")
	var tcost: Dictionary = tech.get("cost", {}) as Dictionary
	t.check(not tcost.has("research"), "forestry не требует research-очков (только материалы)")
	t.check(float(tcost.get("wood", 0.0)) <= home.stock_of("wood") + 1e-6, "запаса дерева хватает на оплату forestry")
	t.check(home.stock_of("wood") >= 25.0 + float(tcost.get("wood", 0.0)) - 1e-6, "стартового дерева хватает и на forestry, и на лесопилку")

	var applied: int = TestEconomy._apply_quick_start_roles(session)
	t.check(applied > 0, "роли быстрого старта включены (%d назначений)" % applied)
	w.tick = TestBehavior._hour_tick(data, 10) - 1
	session.sim._pending_ticks = 0.0
	session.world.clock.set_paused(false)
	session.world.clock.speed = 1.0
	# Технология: либо уже открыта research-dev'ом через обычное исследование, либо
	# открываем напрямую (тест не зависит от финальных цифр tech_tree).
	if not w.has_tech("forestry", 1):
		w.unlock_tech("forestry", 1)
	t.check(w.has_tech("forestry", 1), "технология forestry открыта (как после исследования)")

	var build_cell: Vector2i = TestEconomy._free_build_cell(w, home, "sawmill")
	t.check(build_cell.x >= 0, "найдена свободная клетка под лесопилку")
	var wood_before: float = home.stock_of("wood")
	var res: Dictionary = TestEconomy._enqueue_build(session, home, "sawmill", build_cell)
	t.check(bool(res.get("ok", false)), "BUILD лесопилки на стартовой планете принят (%s)" % String(res.get("reason", "")))
	var saw: Building = w.get_building(int(res.get("building_id", 0)))
	if saw == null:
		t.check(false, "лесопилка создана в мире")
		return t.finish()
	t.check(saw.type_id == "sawmill", "создано здание sawmill")
	t.near(home.stock_of("wood"), wood_before - 25.0, 1e-6, "стоимость лесопилки (25 дерева) списана")
	var guard: int = TestEconomy._wait_complete(session, saw, 900)
	t.check(saw.complete, "лесопилка достроена автоматически за %d тиков" % guard)
	t.equal(saw.recipe_id, "saw_planks", "лесопилка взяла рецепт saw_planks")
	if not saw.complete:
		return t.finish()

	# Опустошаем склад дерева, чтобы цикл обязательно прошёл через рубку и переноску:
	# лесопилка не может работать, пока лесорубы не принесут дерево с гексов.
	home.stock["wood"] = 1.0
	var tree_before: float = sector.total_resource("wood")
	var saw_carry: bool = false
	var saw_chop: bool = false
	var saw_haul_to_sawmill: bool = false
	var saw_wood_storage: bool = false
	var saw_produce: bool = false
	guard = 0
	while home.stock_of("planks") < 2.0 - 1e-6 and guard < 3000:
		session.sim.step(0.1)
		guard += 1
		for u: Unit in w.units_of(1):
			if u.carry_type == "wood":
				saw_carry = true
				if u.carry_amount > 0 and u.order_kind == Unit.ORDER_GATHER:
					saw_chop = true
				if u.order_kind == Unit.ORDER_HAUL and u.order_task_id == 0:
					saw_haul_to_sawmill = true
		if float(saw.storage.get("wood", 0.0)) > 0.0:
			saw_wood_storage = true
		if saw.recipe_progress > 0.0 or saw.storage.has("planks"):
			saw_produce = true
	t.check(home.stock_of("planks") >= 2.0 - 1e-6, "лесопилка выпустила доски в новой партии: %.2f (за %d тиков)" % [home.stock_of("planks"), guard])
	t.check(saw_carry, "лесоруб рубил дерево в руки (carry_type = wood)")
	t.check(saw_chop, "рубка шла именно в приказе ORDER_GATHER на лесном гексе")
	t.check(saw_haul_to_sawmill, "лесоруб нёс дерево на лесопилку (ORDER_HAUL, order_task_id = 0)")
	t.check(saw_wood_storage, "принесённое дерево учтено в storage лесопилки")
	t.check(saw_produce, "лесопилка работала по рецепту saw_planks")
	t.check(sector.total_resource("wood") < tree_before - 1e-6, "лес реально вырубается (%.1f -> %.1f)" % [tree_before, sector.total_resource("wood")])
	t.check(sector.total_resource("wood") > 0.0, "запас леса на карте ещё остаётся (не вырублен весь)")
	t.equal(w.units_of(1).size(), 3, "все трое колонистов живы после лесного цикла")
	return t.finish()
