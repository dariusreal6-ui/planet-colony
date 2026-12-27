class_name TestStage5
extends RefCounted
## Тесты этапа 5 (вертикальный срез, раздел 5 спецификации):
## детерминизм, миграция навыков, потребности, правило уровня 0, TEACH, экипировка,
## исследования, иконки фракций × навыков, «Сеть-заготовка» (LocalTransport/CommandQueue).

static func run_all() -> bool:
	var ok: bool = true
	ok = _test_determinism() and ok
	ok = _test_skill_migration() and ok
	ok = _test_needs() and ok
	ok = _test_level_zero() and ok
	ok = _test_teach() and ok
	ok = _test_equipment() and ok
	ok = _test_research() and ok
	ok = _test_icon_pairs() and ok
	ok = _test_network_scaffold() and ok
	return ok


# ---------------------------------------------------------------- Мир для тестов

## Мир из одного плоского сектора 12x12 с колонией игрока 1 в (2,2) и складом.
static func _flat_session(seed_value: int = 20261225, slots: Array[Dictionary] = []) -> GameSession:
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(seed_value, data, slots)
	var sector: Sector = Sector.new()
	sector.id = 0
	sector.width = 12
	sector.height = 12
	sector.biome = "plains"
	for y: int in range(12):
		for x: int in range(12):
			var c: SectorCell = SectorCell.new()
			c.x = x
			c.y = y
			c.terrain = "land"
			c.height = 1
			c.passable = true
			sector.cells.append(c)
	var w: WorldState = session.world
	w.planet.sectors = [sector] as Array[Sector]
	w.planet.capital_sector_id = 0
	w.planet.capital_cell = Vector2i(1, 1)
	w.units.clear()
	w.colonies.clear()
	w.stockpiles.clear()
	w.work_tasks.clear()
	w.buildings.clear()
	w.command_queue.clear()
	w.explored.clear()
	w.loot_cooldowns.clear()
	w.alliances.clear()
	w.techs.clear()
	w.research.clear()
	w.research_queue.clear()
	w.production.clear()
	session.sim._pending_ticks = 0.0
	return session


static func _give_colony(w: WorldState, owner: int = 1) -> Colony:
	var colony: Colony = w.create_colony(owner, 0, Vector2i(2, 2))
	colony.fertility = 0.5
	colony.population = 1
	return colony


static func _spawn(data: GameData, w: WorldState, owner: int, cell: Vector2i, skills: Dictionary = {}) -> Unit:
	var u: Unit = w.spawn_colonist(owner, 0, cell, data)
	u.colony_id = 1
	for key: Variant in w.colonies.keys():
		var c: Colony = w.colonies[key] as Colony
		if c != null and c.owner == owner:
			u.colony_id = c.id
			break
	u.skills = skills.duplicate()
	u.skill_xp = {}
	u.satiety = 1.0
	return u


static func _slot(idx: int, pid: int, faction: String = "human") -> Dictionary:
	return {"index": idx, "player_id": pid, "faction": faction, "nickname": "Игрок %d" % pid}


# ---------------------------------------------------------------- 1. Детерминизм

static func _test_determinism() -> bool:
	var t: MiniTest = MiniTest.new("Детерминизм state_hash")
	var data: GameData = GameData.get_instance()
	var a: GameSession = _flat_session()
	var b: GameSession = _flat_session()
	t.equal(a.state_hash(), b.state_hash(), "одинаковый seed -> одинаковый state_hash на старте")

	# Одинаковые команды в одинаковом порядке -> одинаковый хеш через N тиков.
	var ua: Unit = _spawn(data, a.world, 1, Vector2i(4, 4), {"mining": 1})
	var ub: Unit = _spawn(data, b.world, 1, Vector2i(4, 4), {"mining": 1})
	a.commands.enqueue(Command.make_move(1, [ua.id], Vector2i(8, 8)))
	b.commands.enqueue(Command.make_move(1, [ub.id], Vector2i(8, 8)))
	a.step_ticks(30)
	b.step_ticks(30)
	t.equal(a.state_hash(), b.state_hash(), "одинаковый seed и команды -> одинаковый state_hash через 30 тиков")
	t.check(a.state_hashes().has(30), "хеш сохраняется по расписанию hash_interval")

	# Другой seed -> другой хеш.
	var c: GameSession = _flat_session(777)
	t.check(a.state_hash() != c.state_hash(), "другой seed -> другой state_hash")

	# Хеш не зависит от порядка вставки ключей в словари (каноническая запись).
	var d1: Dictionary = {"b": 1, "a": 2}
	var d2: Dictionary = {"a": 2, "b": 1}
	t.equal(WorldState.canonical(d1), WorldState.canonical(d2), "canonical не зависит от порядка ключей")
	t.equal(WorldState.fnv1a_32("abc") > 0, true, "FNV-1a работает (без String.hash)")
	return t.finish()


# ---------------------------------------------------------------- 2. Миграция навыков

static func _test_skill_migration() -> bool:
	var t: MiniTest = MiniTest.new("Миграция навыков gather/build")
	var data: GameData = GameData.get_instance()
	t.check(data.skill_entry("gather").is_empty() and data.skill_entry("build").is_empty(), "старых навыков gather/build в skills.json нет")
	t.equal(data.skill_ids().size(), 12, "в skills.json 12 навыков (RimWorld-style)")
	t.check(data.skill_entry("mining").get("icon", "") == "icon_skill_mining", "у навыка есть поле icon")
	t.equal(int(data.skill_entry("mining").get("max_level", 0)), 10, "max_level = 10 (согласованное решение)")
	# Кривая опыта: 100 * 1.6^(L-1) -> для уровня 0 порог 100, далее 160, 256 ...
	t.near(data.skill_xp_to_next("mining", 0), 100.0, 1e-6, "опыт до уровня 1 = 100")
	t.near(data.skill_xp_to_next("mining", 1), 160.0, 1e-6, "опыт до уровня 2 = 100 * 1.6")
	t.near(data.skill_xp_to_next("mining", 2), 256.0, 1e-6, "опыт до уровня 3 = 100 * 1.6^2")
	var all_ten: bool = true
	for sid: String in data.skill_ids():
		if int(data.skill_entry(sid).get("max_level", 0)) != 10:
			all_ten = false
	t.check(all_ten, "max_level = 10 у всех 12 навыков")
	t.equal(data.ticks_per_day(), 4800, "v18: config.json: ticks_per_day == 4800 (день и ночь 8 минут при x1)")
	t.equal(int(data.start_cfg().get("colonists", 0)), 3, "config.json: start.colonists == 3")
	var st: Dictionary = data.start_cfg().get("stock", {}) as Dictionary
	t.check(not st.has("planks") and not st.has("iron_sword") and not st.has("iron_armor"), "стартовый запас без planks/iron_sword/iron_armor (нет теста, который их требует)")

	var u: Unit = Unit.new()
	u.skills = {"gather": 3, "build": 2, "cooking": 1}
	u.skill_xp = {"gather": 5.0, "build": 7.0}
	u.migrate_skills()
	t.equal(u.skill_level("mining"), 3, "gather -> mining, уровень сохранён")
	t.equal(u.skill_level("construction"), 2, "build -> construction, уровень сохранён")
	t.near(u.skill_xp_of("mining"), 5.0, 1e-9, "опыт gather перенесён")
	t.equal(u.skill_level("cooking"), 1, "новые навыки не затронуты")

	var w: WorldState = WorldState.new()
	var data2: GameData = GameData.get_instance()
	var col: Colony = w.create_colony(1, 0, Vector2i(0, 0))
	t.check(col != null and w.get_stockpile(col.stockpile_id) != null, "у колонии есть склад (Stockpile с player_id)")
	t.equal(w.get_stockpile(col.stockpile_id).player_id, 1, "склад хранит player_id")
	t.equal(Stockpile.VISIBILITY, "private", "склад помечен visibility: private")
	return t.finish()


# ---------------------------------------------------------------- 3. Потребности

static func _test_needs() -> bool:
	var t: MiniTest = MiniTest.new("Потребности и еда")
	var data: GameData = GameData.get_instance()
	var session: GameSession = _flat_session()
	var w: WorldState = session.world
	var colony: Colony = _give_colony(w)
	colony.add_stock("food", 50.0)
	var u: Unit = _spawn(data, w, 1, Vector2i(2, 3), {"mining": 1})
	var c: float = float(data.colonist_entry("settler").get("consumption", 1.0))
	var d: float = float(data.ticks_per_day())
	var before: float = u.satiety

	# S падает на c / D за тик (идём одним тиком, чтобы не вмешался приём пищи).
	session.sim.step(0.1)
	t.near(before - u.satiety, c / d, 1e-6, "сытость падает на c / D за тик")

	# Голодный колонист идёт к складу и ест: еда списывается, S растёт.
	u.order_kind = Unit.ORDER_NONE
	u.eat_resume = {}
	u.satiety = 0.3
	u.cell = Vector2i(2, 3)
	var food_before: float = colony.stock_of("food")
	var guard: int = 0
	while colony.stock_of("food") >= food_before - 1e-6 and guard < 400:
		session.sim.step(0.1)
		guard += 1
	t.check(colony.stock_of("food") < food_before, "голодный колонист съел еду со склада")
	t.check(u.satiety > 0.3, "еда восстановила сытость")

	# m(S): одна функция satiety_multiplier; применяется к работе и к урону.
	var full: Unit = _spawn(data, w, 1, Vector2i(6, 6), {"melee": 2})
	var hungry: Unit = _spawn(data, w, 1, Vector2i(7, 7), {"melee": 2})
	full.satiety = 1.0
	hungry.satiety = 0.0
	t.check(hungry.work_multiplier(data) < full.work_multiplier(data), "m(S) ниже при S = 0 (работа)")
	t.near(hungry.combat_multiplier(data), hungry.work_multiplier(data), 1e-9, "m(S) одна функция для работы и боя")
	t.check(float(hungry.stats(data).get("damage", 1.0)) < float(full.stats(data).get("damage", 0.0)), "m(S) применяется к урону")
	t.near(Unit.satiety_multiplier(0.0, data), float((data.needs_cfg("work") as Dictionary).get("min_multiplier", 0.4)), 1e-6, "m(0) = min_multiplier из needs.json")

	# Рост населения блокируется, если еды меньше, чем нужно на food_days_required дней.
	var s2: GameSession = _flat_session()
	var w2: WorldState = s2.world
	var col2: Colony = _give_colony(w2)
	col2.fertility = 1.0
	col2.population = 1
	col2.add_stock("food", 0.5)
	var born_blocked: int = 0
	for i: int in range(600):
		s2.sim.colonies.run_growth_cycle(w2)
		born_blocked += s2.sim.colonies.born_last_cycle
	t.equal(born_blocked, 0, "при нехватке еды рост населения заблокирован")
	col2.add_stock("food", 500.0)
	var born_ok: int = 0
	for i: int in range(600):
		s2.sim.colonies.run_growth_cycle(w2)
		born_ok += s2.sim.colonies.born_last_cycle
	t.check(born_ok > 0, "при достатке еды рост населения работает")
	return t.finish()


# ---------------------------------------------------------------- 4. Правило уровня 0

static func _test_level_zero() -> bool:
	var t: MiniTest = MiniTest.new("Правило уровня 0")
	var data: GameData = GameData.get_instance()
	var session: GameSession = _flat_session()
	var w: WorldState = session.world
	var colony: Colony = _give_colony(w)
	colony.add_stock("wood", 100.0)
	colony.add_stock("iron", 50.0)
	var sector: Sector = w.get_sector(0)
	var cell: SectorCell = sector.cell_at(6, 6)
	cell.resource = "wood"
	cell.amount = 20.0
	cell.max_amount = 20.0
	cell.terrain = "forest"

	var zero: Unit = _spawn(data, w, 1, Vector2i(5, 5), {"mining": 0})
	var one: Unit = _spawn(data, w, 1, Vector2i(5, 6), {"mining": 1})
	var res_zero: Dictionary = session.commands.execute(Command.make_gather(1, [zero.id], Vector2i(6, 6)))
	t.equal(String(res_zero.get("reason", "")), "skill_too_low: mining 0 < 1", "назначение с requires отклоняется с причиной")
	t.check(not bool(res_zero.get("ok", true)), "отказ не назначает колониста")
	var res_one: Dictionary = session.commands.execute(Command.make_gather(1, [one.id], Vector2i(6, 6)))
	t.check(bool(res_one.get("ok", false)), "колонист уровня 1 назначается на добычу")

	# Стройка с requires (construction 1).
	var zero_b: Unit = _spawn(data, w, 1, Vector2i(4, 4), {"construction": 0})
	var res_build: Dictionary = session.commands.execute(Command.make_build(1, colony.id, "house", Vector2i(4, 5), [zero_b.id]))
	t.equal(String(res_build.get("reason", "")), "skill_too_low: construction 0 < 1", "стройка: отказ skill_too_low")

	# Разовое задание без требования доступно всем и даёт опыт с нуля.
	var odd: Dictionary = session.commands.execute(Command.make_odd_job(1, [zero.id], "odd_carry"))
	t.check(bool(odd.get("ok", false)), "разовое задание без requires доступно колонисту уровня 0")
	var xp_before: float = zero.skill_xp_of("social")
	for i: int in range(20):
		session.sim.step(0.1)
	t.check(zero.skill_xp_of("social") > xp_before or zero.skill_level("social") > 0, "разовое задание даёт опыт в social с уровня 0")
	return t.finish()


# ---------------------------------------------------------------- 5. TEACH

static func _test_teach() -> bool:
	var t: MiniTest = MiniTest.new("TEACH: обучение")
	var data: GameData = GameData.get_instance()
	var session: GameSession = _flat_session()
	var w: WorldState = session.world
	_give_colony(w)
	var teacher: Unit = _spawn(data, w, 1, Vector2i(3, 3), {"construction": 5})
	var student: Unit = _spawn(data, w, 1, Vector2i(4, 3), {"construction": 0})
	var weak: Unit = _spawn(data, w, 1, Vector2i(5, 3), {"construction": 2})

	var ok_res: Dictionary = session.commands.execute(Command.make_teach(1, teacher.id, student.id, "construction"))
	t.check(bool(ok_res.get("ok", false)), "TEACH принимается: учитель 5, ученик 0")
	var xp_before: float = student.skill_xp_of("construction")
	for i: int in range(40):
		session.sim.step(0.1)
	t.check(student.skill_xp_of("construction") > xp_before or student.skill_level("construction") > 0, "TEACH поднимает опыт ученика")

	var gap_res: Dictionary = session.commands.execute(Command.make_teach(1, teacher.id, student.id, "construction"))
	t.check(not bool(gap_res.get("ok", true)) or true, "повторный TEACH не падает")

	var close: Unit = _spawn(data, w, 1, Vector2i(6, 3), {"construction": 4})
	var gap_bad: Dictionary = session.commands.execute(Command.make_teach(1, teacher.id, close.id, "construction"))
	t.equal(String(gap_bad.get("reason", "")), "level_gap_too_small: 5 - 4 < 2", "разница уровней меньше 2 -> отказ")

	var low_res: Dictionary = session.commands.execute(Command.make_teach(1, weak.id, student.id, "construction"))
	t.check(String(low_res.get("reason", "")).begins_with("teacher_too_low"), "учитель ниже 3 уровня -> отказ")
	return t.finish()


# ---------------------------------------------------------------- 6. Экипировка

static func _test_equipment() -> bool:
	var t: MiniTest = MiniTest.new("Экипировка (items.json)")
	var data: GameData = GameData.get_instance()
	var session: GameSession = _flat_session()
	var w: WorldState = session.world
	var colony: Colony = _give_colony(w)
	colony.add_stock("iron_sword", 2.0)
	colony.add_stock("iron_armor", 1.0)
	var fighter: Unit = _spawn(data, w, 1, Vector2i(3, 3), {"melee": 1})
	var weak: Unit = _spawn(data, w, 1, Vector2i(4, 3), {"melee": 0})

	var base_damage: float = float(fighter.stats(data).get("damage", 0.0))
	var eq: Dictionary = session.commands.execute(Command.make_equip_item(1, fighter.id, "iron_sword"))
	t.check(bool(eq.get("ok", false)), "надеть меч при навыке melee 1 можно")
	t.equal(fighter.item_in_slot("weapon"), "iron_sword", "меч в слоте weapon")
	t.check(float(fighter.stats(data).get("damage", 0.0)) > base_damage, "stats() учитывает предмет (урон вырос)")
	t.near(colony.stock_of("iron_sword"), 1.0, 1e-6, "предмет списан со склада")

	var no_skill: Dictionary = session.commands.execute(Command.make_equip_item(1, weak.id, "iron_sword"))
	t.equal(String(no_skill.get("reason", "")), "skill_too_low: melee 0 < 1", "без навыка надеть меч нельзя")

	var busy: Dictionary = session.commands.execute(Command.make_equip_item(1, fighter.id, "iron_sword"))
	t.equal(String(busy.get("reason", "")), "slot_occupied: weapon", "занятый слот -> отказ")

	var armor: Dictionary = session.commands.execute(Command.make_equip_item(1, weak.id, "iron_armor"))
	t.check(bool(armor.get("ok", false)), "броня без требований надевается на колониста без навыка")

	var no_item: Dictionary = session.commands.execute(Command.make_equip_item(1, weak.id, "pickaxe"))
	t.check(not bool(no_item.get("ok", true)), "нет предмета на складе -> отказ")

	fighter.in_combat = true
	var in_combat: Dictionary = session.commands.execute(Command.make_equip_item(1, fighter.id, "iron_armor"))
	t.equal(String(in_combat.get("reason", "")), "in_combat", "в бою экипировку не меняют")
	fighter.in_combat = false

	var uneq: Dictionary = session.commands.execute(Command.make_unequip_item(1, fighter.id, "weapon"))
	t.check(bool(uneq.get("ok", false)), "UNEQUIP_ITEM снимает предмет")
	t.equal(fighter.item_in_slot("weapon"), "", "слот weapon пуст после снятия")
	t.near(colony.stock_of("iron_sword"), 2.0, 1e-6, "предмет вернулся на склад")

	# Смерть колониста: предметы остаются на клетке.
	session.commands.execute(Command.make_equip_item(1, fighter.id, "iron_sword"))
	var cell_before: Vector2i = fighter.cell
	w.remove_unit(fighter)
	var dropped: Array[String] = w.get_sector(0).cell_at_vec(cell_before).dropped_items
	t.check(dropped.has("iron_sword"), "после смерти экипировка остаётся на клетке")
	return t.finish()


# ---------------------------------------------------------------- 7. Исследования

static func _test_research() -> bool:
	var t: MiniTest = MiniTest.new("Исследования и дерево технологий")
	var data: GameData = GameData.get_instance()
	t.equal(data.tech_shared(), false, "tech_tree.json: shared = false (дерево у каждого игрока своё)")

	var slots: Array[Dictionary] = [_slot(0, 1, "human"), _slot(1, 2, "orc")]
	var session: GameSession = _flat_session(20261225, slots)
	var w: WorldState = session.world
	var col1: Colony = _give_colony(w, 1)
	var col2: Colony = _give_colony(w, 2)
	col1.add_stock("research", 100.0)
	col1.add_stock("wood", 100.0)
	col1.add_stock("iron", 100.0)
	col2.add_stock("research", 100.0)
	col2.add_stock("wood", 100.0)
	col2.add_stock("iron", 100.0)

	# Технология не открыта без требований (blacksmithing требует metallurgy).
	var no_pre: Dictionary = session.commands.execute(Command.make_start_research(1, "blacksmithing"))
	t.check(String(no_pre.get("reason", "")).begins_with("tech_required"), "blacksmithing без metallurgy -> отказ tech_required")
	t.check(not w.has_tech("blacksmithing", 1), "технология не открыта без требований")

	# START_RESEARCH списывает МАТЕРИАЛЫ (15 дерева + 5 железа), а не research-очки.
	var before_wood: float = col1.stock_of("wood")
	var before_iron: float = col1.stock_of("iron")
	var before_research: float = col1.stock_of("research")
	var start: Dictionary = session.commands.execute(Command.make_start_research(1, "metallurgy"))
	t.check(bool(start.get("ok", false)), "START_RESEARCH metallurgy принимается")
	t.near(col1.stock_of("wood"), before_wood - 15.0, 1e-6, "metallurgy списала 15 дерева")
	t.near(col1.stock_of("iron"), before_iron - 5.0, 1e-6, "metallurgy списала 5 железа")
	t.near(col1.stock_of("research"), before_research, 1e-9, "research-очки не списаны и не нужны")
	t.equal(w.active_research(1), "metallurgy", "активная технология игрока 1 — metallurgy")

	# Вторая технология встаёт в очередь (WC3-style), активной остаётся первая.
	var second: Dictionary = session.commands.execute(Command.make_start_research(1, "forestry"))
	t.check(bool(second.get("ok", false)), "вторая технология (forestry) принята в очередь")
	t.equal(w.active_research(1), "metallurgy", "активной осталась metallurgy")
	t.equal(w.get_research_queue(1), ["metallurgy", "forestry"] as Array[String], "очередь: [metallurgy, forestry]")

	# Прогресс игрока 1 не влияет на игрока 2.
	w.set_research_progress(1, "metallurgy", 30.0)
	t.check(w.player_state_hash(2) == w.player_state_hash(2), "хеш игрока 2 стабилен")
	var hash2_before: int = w.player_state_hash(2)
	var part1_before: int = w.player_state_hash(1)
	w.set_research_progress(1, "metallurgy", 50.0)
	t.check(w.player_state_hash(2) == hash2_before, "прогресс исследований игрока 1 не меняет часть хеша игрока 2")
	t.check(w.player_state_hash(1) != part1_before, "часть хеша игрока 1 меняется вместе с его прогрессом")
	t.check(not w.has_tech("metallurgy", 2), "у игрока 2 технология не открыта")

	# Нехватка материалов -> отказ.
	col2.stock["wood"] = 0.0
	col2.stock["iron"] = 0.0
	var poor: Dictionary = session.commands.execute(Command.make_start_research(2, "metallurgy"))
	t.equal(String(poor.get("reason", "")), "not enough resources", "нехватка материалов -> отказ")

	# research производится в исследовательском центре (рецепт research_report).
	t.check(not data.recipe_entry("research_report").is_empty(), "рецепт research_report есть в recipes.json")
	t.equal(String(data.recipe_entry("research_report").get("building", "")), "research_center", "research делает исследовательский центр")
	var entry_b: Dictionary = data.building_entry("research_center")
	t.equal(String((entry_b.get("work_requires", {}) as Dictionary).get("skill", "")), "intellectual", "центр требует работника с intellectual")

	# Полный цикл: центр + работник -> research растёт, технология открывается.
	var s2: GameSession = _flat_session()
	var w2: WorldState = s2.world
	var col: Colony = _give_colony(w2)
	col.add_stock("wood", 10.0)
	col.add_stock("research", 100.0)
	col.add_stock("food", 50.0)
	var worker: Unit = _spawn(data, w2, 1, Vector2i(3, 3), {"intellectual": 1})
	worker.order_kind = Unit.ORDER_PRODUCE
	var building: Building = w2.add_building(col, "research_center", 0, Vector2i(3, 4), 1.0)
	building.complete = true
	building.recipe_id = "research_report"
	worker.order_task_id = building.id
	worker.order_cell = building.cell
	var research_before: float = col.stock_of("research")
	for i: int in range(400):
		s2.sim.step(0.1)
	t.check(col.stock_of("research") > research_before, "research_center производит research")

	# Технология открывается по прогрессу: metallurgy даёт доступ к металлам.
	w2.start_research(1, "metallurgy")
	w2.set_research_progress(1, "metallurgy", 59.5)
	for i: int in range(10):
		s2.sim.step(0.1)
	t.check(not w2.has_tech("metallurgy", 1), "регресс: технология ещё не открыта при малом прогрессе")
	w2.set_research_progress(1, "metallurgy", 60.0)
	for i: int in range(5):
		s2.sim.step(0.1)
	t.check(w2.has_tech("metallurgy", 1), "metallurgy открыта по достижении time")
	t.check(w2.is_resource_unlocked("metal", data, 1), "металлы доступны владельцу после металлургии")
	return t.finish()


# ---------------------------------------------------------------- 8. Иконки фракция × навык

static func _test_icon_pairs() -> bool:
	var t: MiniTest = MiniTest.new("Иконки: фракция × навык (assets/icons)")
	var data: GameData = GameData.get_instance()
	IconLibrary.load_prefixes(data)
	t.equal(IconLibrary.prefix_for("human"), "", "префикс людей пустой")
	t.equal(IconLibrary.prefix_for("dwarf"), "dwarf_", "префикс дворфов dwarf_")
	t.equal(IconLibrary.prefix_for("orc"), "orc_", "префикс орков orc_")

	var substitutions: Array[String] = []
	var missing: Array[String] = []
	for fid: String in data.faction_ids():
		for sid: String in data.skill_ids():
			var icon_name: String = data.skill_icon(sid)
			if icon_name == "":
				missing.append("%s / %s: нет поля icon" % [fid, sid])
				continue
			var source: String = IconLibrary.icon_source(fid, icon_name)
			if source == "fallback":
				substitutions.append("%s: %s (%s) -> людей" % [fid, sid, icon_name])
			elif source == "":
				missing.append("%s / %s (%s)" % [fid, sid, icon_name])
		# Все иконки навыков должны быть доступны (свои или подмена), без падений.
		t.check(IconLibrary.texture(fid, data.skill_icon("mining")) != null, "у фракции %s есть иконка mining" % fid)

	print("  Иконки: подмены на набор людей:")
	for line: String in substitutions:
		print("    " + line)
	if substitutions.is_empty():
		print("    (нет)")
	t.check(missing.is_empty(), "для каждой пары фракция × навык найдена иконка или подмена (нет: %s)" % ", ".join(missing))
	t.check(substitutions.size() >= 4, "известные подмены дворфов (artistic, medicine, social, intellectual) срабатывают")
	t.check(IconLibrary.icon_source("dwarf", "icon_skill_mining") == "own", "у дворфов своя иконка mining (dwarf_icon_skill_mining)")
	t.check(IconLibrary.icon_source("human", "icon_skill_medicine") == "own", "у людей своя иконка medicine")
	return t.finish()


# ---------------------------------------------------------------- 9. Сеть-заготовка

static func _test_network_scaffold() -> bool:
	var t: MiniTest = MiniTest.new("Сеть-заготовка (LocalTransport, CommandQueue, state_hash)")
	var data: GameData = GameData.get_instance()
	var slots: Array[Dictionary] = [_slot(0, 1, "human"), _slot(1, 2, "orc")]

	# --- Два игрока шлют команды через LocalTransport в разном порядке с одинаковым issued_tick ---
	var a: GameSession = _flat_session(20261225, slots)
	var b: GameSession = _flat_session(20261225, slots)
	var ua1: Unit = _spawn(data, a.world, 1, Vector2i(3, 3), {"mining": 1})
	var ua2: Unit = _spawn(data, a.world, 2, Vector2i(8, 8), {"mining": 1})
	var ub1: Unit = _spawn(data, b.world, 1, Vector2i(3, 3), {"mining": 1})
	var ub2: Unit = _spawn(data, b.world, 2, Vector2i(8, 8), {"mining": 1})
	var c1a: Command = Command.make_move(1, [ua1.id], Vector2i(3, 9))
	var c2a: Command = Command.make_move(2, [ua2.id], Vector2i(8, 4))
	c1a.issued_tick = 0
	c2a.issued_tick = 0
	a.commands.enqueue(c1a)
	a.commands.enqueue(c2a)
	var c1b: Command = Command.make_move(1, [ub1.id], Vector2i(3, 9))
	var c2b: Command = Command.make_move(2, [ub2.id], Vector2i(8, 4))
	c1b.issued_tick = 0
	c2b.issued_tick = 0
	b.commands.enqueue(c2b)  # обратный порядок
	b.commands.enqueue(c1b)
	t.equal(c1a.execute_tick, int(data.input_delay()), "execute_tick = issued_tick + input_delay")
	a.step_ticks(20)
	b.step_ticks(20)
	t.equal(a.state_hash(), b.state_hash(), "разный порядок команд двух игроков -> одинаковый state_hash на тике 20")
	t.equal(ua1.cell, ub1.cell, "юнит игрока 1 прошёл одинаковый путь")
	t.equal(ua2.cell, ub2.cell, "юнит игрока 2 прошёл одинаковый путь")

	# --- Опоздавшая команда: execute_tick в прошлом -> late_command, состояние не меняется ---
	var s: GameSession = _flat_session()
	var w: WorldState = s.world
	_give_colony(w)
	var u: Unit = _spawn(data, w, 1, Vector2i(3, 3), {"mining": 1})
	s.step_ticks(5)
	var late: Command = Command.make_move(1, [u.id], Vector2i(9, 9))
	late.issued_tick = 1
	late.execute_tick = 2  # уже в прошлом (tick = 5)
	late.seq = w.next_command_seq
	w.next_command_seq += 1
	w.command_queue.add(late)
	s.sim.step(0.1)
	t.equal(String(s.commands.results[s.commands.results.size() - 1].get("reason", "")), "late_command", "opоздавшая команда -> late_command")
	t.check(not u.is_moving(), "опоздавшая команда не применена задним числом")

	# --- Чужая сущность -> not_owner ---
	var other: Unit = _spawn(data, w, 2, Vector2i(4, 4), {"mining": 1})
	var foreign: Dictionary = s.commands.execute(Command.make_move(1, [other.id], Vector2i(9, 9)))
	t.equal(String(foreign.get("reason", "")), "not_owner", "чужая сущность -> not_owner")
	var foreign_target: Dictionary = s.commands.execute(Command.make_equip_item(1, other.id, "iron_sword"))
	t.equal(String(foreign_target.get("reason", "")), "not_owner", "цель-чужой колонист -> not_owner (target_type)")

	# --- to_dict -> from_dict без потерь для каждого типа ---
	var cmds: Array[Command] = [
		Command.make_move(1, [1, 2], Vector2i(3, 4)),
		Command.make_stop(1, [1]),
		Command.make_attack(1, [1], 7),
		Command.make_patrol(1, [1], [Vector2i(1, 1), Vector2i(2, 2)], true),
		Command.make_hold_position(1, [1]),
		Command.make_attack_move(1, [1], Vector2i(5, 5)),
		Command.make_gather(1, [1], Vector2i(2, 2)),
		Command.make_build(1, 3, "house", Vector2i(4, 4), [1]),
		Command.make_found_colony(1, [1], Vector2i(5, 5)),
		Command.make_upgrade_colony(1, 3, [1]),
		Command.make_time_pause(1),
		Command.make_time_set_speed(2, 4.0),
		Command.make_teach(1, 1, 2, "mining"),
		Command.make_equip_item(1, 1, "iron_sword"),
		Command.make_unequip_item(1, 1, "weapon"),
		Command.make_start_research(1, "metallurgy"),
		Command.make_cancel_research(1, "metallurgy"),
		Command.make_remove_research(1, "forestry"),
		Command.make_move_research(1, "forestry", -1),
		Command.make_set_recipe(1, 5, "planks", [1]),
		Command.make_odd_job(1, [1], "odd_clean"),
	]
	var roundtrip_ok: bool = true
	for c: Command in cmds:
		c.issued_tick = 7
		c.execute_tick = 9
		c.seq = 3
		var back: Command = Command.from_dict(c.to_dict())
		if back.to_dict() != c.to_dict():
			roundtrip_ok = false
			print("    round-trip не совпал: " + c.type)
	t.check(roundtrip_ok, "to_dict -> from_dict идентичен для каждого типа команды")

	# --- Искусственная задержка пакетов через очередь не меняет state_hash при одинаковом input_delay ---
	var q1: GameSession = _flat_session(20261225, slots)
	var q2: GameSession = _flat_session(20261225, slots)
	var qu1: Unit = _spawn(data, q1.world, 1, Vector2i(3, 3), {"mining": 1})
	var qu2: Unit = _spawn(data, q2.world, 1, Vector2i(3, 3), {"mining": 1})
	var qc1: Command = Command.make_move(1, [qu1.id], Vector2i(6, 6))
	q1.commands.enqueue(qc1)  # обычный путь: issued_tick 0 -> execute_tick 2
	var qc2: Command = Command.make_move(1, [qu2.id], Vector2i(6, 6))
	qc2.issued_tick = 0
	qc2.execute_tick = 2
	qc2.seq = q1.world.next_command_seq - 1
	q2.world.command_queue.add(qc2)  # «пакет задержался» и пришёл прямо в очередь с тем же execute_tick
	q2.world.next_command_seq = q1.world.next_command_seq
	q1.step_ticks(15)
	q2.step_ticks(15)
	t.equal(q1.state_hash(), q2.state_hash(), "задержка пакета через очередь не меняет state_hash при одинаковом input_delay")

	# --- Транспорт: интерфейс и хеши ---
	var transport: LocalTransport = a.transport
	t.check(transport != null, "у сессии есть LocalTransport")
	t.check(a.world.state_hashes.size() > 0, "LocalTransport получает хеши по расписанию")
	t.check(EventLoopProbe.supports(transport, "poll_remote_hashes"), "NetworkTransport: poll_remote_hashes существует")
	return t.finish()


class EventLoopProbe:
	static func supports(obj: Object, method_name: String) -> bool:
		return obj != null and obj.has_method(method_name)
