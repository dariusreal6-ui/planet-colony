class_name TestBehavior
extends RefCounted
## Тесты этапа B: поведение колонистов по расписанию и приоритетам.
## Проверяются реальные тики симуляции: сон/отдых/свободное время, выбор работы
## по приоритету, добыча, стройка, производство, разовые задания, ручные приказы,
## голод и детерминизм/сериализация.

static func run_all() -> bool:
	var ok: bool = true
	ok = _test_schedule_blocks() and ok
	ok = _test_weekend_and_free() and ok
	ok = _test_priority_and_manual() and ok
	ok = _test_mining_and_production() and ok
	ok = _test_unavailable_and_odd() and ok
	ok = _test_hunger_resumes_auto() and ok
	ok = _test_serialization_and_determinism() and ok
	ok = _test_real_starting_planet() and ok
	ok = _test_dynamic_reevaluation() and ok
	return ok


# ---------------------------------------------------------------- Вспомогательные функции

## Тик, в котором наступает hour (v18: с учётом старта утром; 0..23 → тик внутри суток от tick0).
static func _hour_tick(data: GameData, hour: int) -> int:
	var tpd: int = data.ticks_per_day()
	return posmod((hour - data.calendar_start_hour()) * tpd / data.schedule_hours_per_day(), tpd)


## Перевести часы мира на час hour (будний день) и выполнить один тик.
static func _step_at_hour(session: GameSession, hour: int) -> void:
	session.world.tick = _hour_tick(session.data, hour) - 1
	session.sim._pending_ticks = 0.0
	session.sim.step(1.0 / float(session.data.tick_rate()))


## Колония с запасом и плоский сектор; возвращает колонию.
static func _base(session: GameSession) -> Colony:
	var colony: Colony = TestStage5._give_colony(session.world)
	colony.add_stock("wood", 100.0)
	colony.add_stock("iron", 50.0)
	colony.add_stock("food", 50.0)
	return colony


static func _add_resource_cell(world: WorldState, cell: Vector2i, res_id: String, amount: float) -> void:
	var c: SectorCell = world.get_sector(0).cell_at_vec(cell)
	c.resource = res_id
	c.amount = amount
	c.max_amount = amount
	c.terrain = "forest" if res_id == "wood" else "hills"


# ---------------------------------------------------------------- 1. Блоки расписания

static func _test_schedule_blocks() -> bool:
	var t: MiniTest = MiniTest.new("Этап B: сон, отдых и свободное время по расписанию")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var home: Colony = _base(session)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(5, 5), {"mining": 2})

	# v18: 00:00 буднего дня — сон. Без дома колонист идёт на своё стабильное место у колонии.
	_step_at_hour(session, 0)
	t.equal(u.order_kind, Unit.ORDER_SLEEP, "00:00 — приказ ORDER_SLEEP")
	t.check(u.auto_order, "сон поставлен системой (auto_order = true)")
	t.check(u.is_moving(), "до колонии далеко — колонист идёт спать")
	t.equal(w.decision_log.last_for_unit(u.id), "по расписанию: Сон", "сон записан в журнал решений")
	var sleep_spot: Vector2i = u.order_cell
	t.check(u.order_task_id == home.id, "цель сна — своя колония (order_task_id)")
	t.check(sleep_spot != home.cell, "v18: без дома место сна — не colony.cell (распределённо)")
	t.check(maxi(absi(sleep_spot.x - home.cell.x), absi(sleep_spot.y - home.cell.y)) <= 2, "место сна в кольце 1–2 у колонии")

	# Доходит до колонии, приказ сна сохраняется.
	var guard: int = 0
	while u.is_moving() and guard < 80:
		session.sim.step(0.1)
		guard += 1
	t.check(not u.is_moving(), "колонист дошёл до колонии")
	t.check(u.cell == sleep_spot and maxi(absi(u.cell.x - 2), absi(u.cell.y - 2)) <= 2, "спит на своём месте рядом с колонией")
	t.equal(u.order_kind, Unit.ORDER_SLEEP, "на месте сон продолжается")
	t.check(u.auto_order, "приказ сна по-прежнему автоматический")

	# v18: 06:00 — свободное время; 08:00 — работа; 18:00 — отдых; 20:00 — свободное; 22:00 — работа; 23:00 — сон.
	_step_at_hour(session, 6)
	t.equal(u.order_kind, Unit.ORDER_NONE, "06:00 — свободное время без авто-заданий")
	t.check(u.is_idle(), "06:00 — колонист свободен")
	_step_at_hour(session, 8)
	t.equal(u.order_kind, Unit.ORDER_NONE, "08:00 — рабочий блок (без ресурсов/приоритетов заданий нет)")
	_step_at_hour(session, 18)
	t.equal(u.order_kind, Unit.ORDER_REST, "18:00 — вечерний отдых (ORDER_REST)")
	t.check(u.auto_order, "отдых — автоматический приказ")
	t.check(w.decision_log.last_for_unit(u.id).find("Отдых") >= 0, "отдых отражён в журнале")
	_step_at_hour(session, 20)
	t.equal(u.order_kind, Unit.ORDER_NONE, "20:00 — свободное время без авто-заданий")
	t.check(not u.auto_order, "в свободное время auto_order снят")
	t.check(u.is_idle(), "20:00 — колонист свободен")
	_step_at_hour(session, 23)
	t.equal(u.order_kind, Unit.ORDER_SLEEP, "23:00 — ночной сон")
	_step_at_hour(session, 3)
	t.equal(u.order_kind, Unit.ORDER_SLEEP, "03:00 — ещё сон (5 ч сна: 23,0,1,2,3)")
	_step_at_hour(session, 4)
	t.equal(u.order_kind, Unit.ORDER_REST, "04:00 — сон сменяется отдыхом")
	return t.finish()


# ---------------------------------------------------------------- 2. Выходной и свобода

static func _test_weekend_and_free() -> bool:
	var t: MiniTest = MiniTest.new("Этап B: будни и выходные, свободное время не работает")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	_base(session)
	_add_resource_cell(w, Vector2i(6, 6), "wood", 20.0)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"mining": 2})
	u.priorities["mining"] = 3
	var tpd: int = data.ticks_per_day()
	var weekend_start: int = tpd * data.weekend_weekday_index() - data.calendar_offset_ticks()

	# Будний день 10:00 — рабочее время.
	_step_at_hour(session, 10)
	t.equal(u.order_kind, Unit.ORDER_GATHER, "будний день 10:00 — авто-добыча")

	# Воскресенье 10:00 — свободное время по шаблону weekend.
	w.tick = weekend_start + 10 * tpd / 24 - 1
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_NONE, "выходной 10:00 — свободное время, добыча снята")
	t.check(not u.auto_order and not u.is_moving(), "авто-приказ и путь очищены")

	# Воскресенье 14:00 — рабочее окно выходного (13..16).
	w.tick = weekend_start + 14 * tpd / 24 - 1
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_GATHER, "выходной 14:00 — снова работа по приоритету")
	t.check(u.auto_order, "добыча в выходной — автоматическая")
	return t.finish()


# ---------------------------------------------------------------- 3. Приоритеты и ручные приказы

static func _test_priority_and_manual() -> bool:
	var t: MiniTest = MiniTest.new("Этап B: приоритеты, стройка, ручные приказы")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = _base(session)
	_add_resource_cell(w, Vector2i(7, 7), "wood", 20.0)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"construction": 4, "mining": 1})
	u.priorities["mining"] = 1
	u.priorities["construction"] = 4
	var built: Dictionary = session.commands.execute(Command.make_build(1, colony.id, "house", Vector2i(5, 4), []))
	t.check(bool(built.get("ok", false)), "задача стройки создана командой BUILD")
	var task_id: int = int(built.get("task_id", 0))
	# Колонист без навыка стройки не получает задачу, даже если приоритет проставлен в обход команды.
	var low_skill: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 5), {"construction": 0})
	low_skill.priorities["construction"] = 4

	_step_at_hour(session, 10)
	t.equal(u.order_kind, Unit.ORDER_BUILD, "приоритет 4 (стройка) важнее приоритета 1 (добыча)")
	t.equal(u.order_task_id, task_id, "авто-стройка назначена на существующую задачу")
	t.check(u.auto_order, "стройка поставлена системой")
	t.equal(low_skill.order_kind, Unit.ORDER_NONE, "правило уровня 0: без навыка стройки авто-задача не назначается")
	t.check(not low_skill.auto_order and not low_skill.is_moving(), "неквалифицированный колонист остаётся свободен")

	# Доводим дом до конца: после завершения колонист сам берётся за добычу.
	var guard: int = 0
	while not w.get_building(int(built.get("building_id", 0))).complete and guard < 260:
		session.sim.step(0.1)
		guard += 1
	var b: Building = w.get_building(int(built.get("building_id", 0)))
	t.check(b != null and b.complete, "дом достроен автоматическим работником")
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_GATHER, "после стройки выбран следующий приоритет — добыча")
	t.check(u.auto_order, "новая добыча тоже автоматическая")

	# Выключенная работа (0) не выполняется, даже если навык есть.
	var idle_u: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 4), {"plants": 2})
	idle_u.priorities["plants"] = 0
	var before_kind: String = idle_u.order_kind
	session.sim.step(0.1)
	t.check(idle_u.order_kind == Unit.ORDER_NONE or idle_u.order_kind == before_kind, "приоритет 0 — работа не назначается")
	t.check(not idle_u.auto_order or idle_u.order_kind != Unit.ORDER_PRODUCE, "без зданий производство не назначается")

	# Ручной приказ игрока неприкосновенен, даже в час сна.
	session.world.tick = _hour_tick(data, 23) - 1
	u.clear_orders()
	var mv: Dictionary = session.commands.execute(Command.make_move(1, [u.id], Vector2i(9, 4)))
	t.check(bool(mv.get("ok", false)), "ручной MOVE принят")
	t.check(not u.auto_order, "ручной приказ помечен auto_order = false")
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_MOVE, "в час сна ручной MOVE не перебит расписанием")
	t.check(not u.auto_order, "ручной приказ остался ручным")
	guard = 0
	while u.order_kind != Unit.ORDER_SLEEP and guard < 120:
		session.sim.step(0.1)
		guard += 1
	t.equal(u.order_kind, Unit.ORDER_SLEEP, "после завершения MOVE расписание снова берёт своё: сон")
	t.check(u.auto_order, "сон после ручного приказа — автоматический")

	# Ручной HOLD удерживается и в рабочий час, STOP возвращает управление расписанию.
	var hold: Dictionary = session.commands.execute(Command.make_hold_position(1, [u.id]))
	t.check(bool(hold.get("ok", false)), "ручной HOLD принят")
	_step_at_hour(session, 10)
	t.equal(u.order_kind, Unit.ORDER_HOLD, "ручной HOLD сохраняется в рабочее время")
	t.check(not u.auto_order, "HOLD остаётся ручным")
	session.commands.execute(Command.make_stop(1, [u.id]))
	t.equal(u.order_kind, Unit.ORDER_NONE, "STOP снимает HOLD")
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_GATHER, "после STOP расписание снова назначает работу")
	t.check(u.auto_order, "назначенная после STOP добыча автоматическая")
	return t.finish()


# ---------------------------------------------------------------- 4. Добыча и производство

static func _test_mining_and_production() -> bool:
	var t: MiniTest = MiniTest.new("Этап B: авто-добыча и работа на ферме")
	var data: GameData = GameData.get_instance()

	# --- Добыча ---
	var s1: GameSession = TestStage5._flat_session()
	var w1: WorldState = s1.world
	var col1: Colony = _base(s1)
	_add_resource_cell(w1, Vector2i(6, 6), "wood", 20.0)
	var miner: Unit = TestStage5._spawn(data, w1, 1, Vector2i(4, 4), {"mining": 1})
	miner.priorities["mining"] = 2
	_step_at_hour(s1, 10)
	t.equal(miner.order_kind, Unit.ORDER_GATHER, "шахтёр получил авто-добычу")
	t.equal(miner.order_cell, Vector2i(6, 6), "цель — ближайшая ресурсная клетка")
	var wood_before: float = col1.stock_of("wood")
	# Лесной цикл: колонист идёт к роще, рубит 5 дерева в руки (~10 с при mining 1),
	# несёт на склад колонии и только потом зачисляет дерево в colony.stock.
	var guard: int = 0
	while col1.stock_of("wood") <= wood_before + 1e-6 and guard < 300:
		s1.sim.step(0.1)
		guard += 1
	t.check(col1.stock_of("wood") > wood_before + 1e-6, "срубленное дерево физически доставлено на склад колонии (за %d тиков)" % guard)
	t.check(guard >= 100, "дерево не зачислено мгновенно: понадобилась рубка и переноска (%d тиков)" % guard)
	t.check((w1.get_sector(0).cell_at(6, 6) as SectorCell).amount < 20.0, "запас клетки уменьшается")
	t.equal(miner.order_kind, Unit.ORDER_GATHER, "после разгрузки лесоруб возвращается к роще (пока ресурс есть)")
	t.equal(miner.order_cell, Vector2i(6, 6), "цель возврата — та же роща")
	t.equal(miner.carry_amount, 0, "груда дерева выложена с рук на склад")

	# --- Ферма: работник сам встаёт к готовому зданию ---
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	var col2: Colony = _base(s2)
	col2.stock["food"] = 0.0
	var farm: Building = w2.add_building(col2, "farm", 0, Vector2i(4, 4), 0.0)
	t.check(farm.complete, "готовая ферма создана")
	var farmer: Unit = TestStage5._spawn(data, w2, 1, Vector2i(3, 3), {"plants": 1, "construction": 1})
	farmer.priorities["plants"] = 2
	_step_at_hour(s2, 10)
	t.equal(farmer.order_kind, Unit.ORDER_PRODUCE, "растениевод получил авто-работу на ферме")
	t.equal(farmer.order_task_id, farm.id, "приказ привязан к зданию фермы")
	t.check(farmer.auto_order, "работа на ферме автоматическая")
	guard = 0
	while col2.stock_of("food") < 2.0 - 1e-6 and guard < 220:
		s2.sim.step(0.1)
		guard += 1
	t.check(col2.stock_of("food") >= 2.0 - 1e-6, "ферма вырастила еду без ручного приказа")
	t.check(farm.recipe_progress > 0.0 or farm.recipe_id == "grow_food", "производственный цикл идёт по рецепту grow_food")
	t.equal(farmer.order_kind, Unit.ORDER_PRODUCE, "работник продолжает цикл, пока здание может работать")

	# Повышение приоритета стройки до 4 командно прерывает авто-работу на ферме.
	var repeat: Dictionary = s2.commands.execute(Command.make_set_priority(1, farmer.id, "plants", 2))
	t.check(bool(repeat.get("ok", false)) and farmer.order_kind == Unit.ORDER_PRODUCE and farmer.auto_order, "повтор того же приоритета не прерывает текущую работу")
	var site: Dictionary = s2.commands.execute(Command.make_build(1, col2.id, "house", Vector2i(5, 3), []))
	t.check(bool(site.get("ok", false)), "создана задача стройки для переназначения")
	var raise: Dictionary = s2.commands.execute(Command.make_set_priority(1, farmer.id, "construction", 4))
	t.check(bool(raise.get("ok", false)), "приоритет стройки 4 принят")
	t.check(farmer.order_kind == Unit.ORDER_NONE and not farmer.auto_order, "смена приоритета снимает прежнее авто-задание")
	s2.sim.step(0.1)
	t.equal(farmer.order_kind, Unit.ORDER_BUILD, "в том же тике выбран новый более важный труд — стройка")
	t.equal(farmer.order_task_id, int(site.get("task_id", 0)), "новое авто-задание относится к стройплощадке")
	t.check(farmer.auto_order, "переназначение произошло автоматически")
	return t.finish()


# ---------------------------------------------------------------- 5. Недоступная работа и разовые задания

static func _test_unavailable_and_odd() -> bool:
	var t: MiniTest = MiniTest.new("Этап B: недоступная работа пропускается, разовые задания по приоритету")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = _base(session)
	colony.stock["wood"] = 0.0
	# Мастерская с рецептом planks, но без дерева на складе: вход недоступен.
	var workshop: Building = w.add_building(colony, "workshop", 0, Vector2i(4, 4), 0.0)
	workshop.recipe_id = "planks"
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"crafting": 1, "construction": 1, "social": 1})
	u.priorities["crafting"] = 4
	_step_at_hour(session, 10)
	t.equal(u.order_kind, Unit.ORDER_NONE, "рецепт без входа не назначается даже с приоритетом 4")

	# Высокий приоритет разового задания: пока навык ниже max_level, растёт опыт.
	u.priorities["crafting"] = 0
	u.priorities["haul"] = 3
	var xp0: float = u.skill_xp_of("social")
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_ODD_JOB, "приоритет haul назначает разовое задание")
	t.equal(u.order_job, "odd_carry", "haul соответствует odd_carry из work_priorities.json")
	t.check(u.auto_order, "разовое задание автоматическое")
	t.check(u.skill_xp_of("social") > xp0, "выполнение разового задания даёт опыт social")

	# Когда дерево появилось, мастерская становится доступна — но приоритет haul выше.
	colony.add_stock("wood", 4.0)
	u.skills["social"] = 2
	u.priorities["crafting"] = 4
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_PRODUCE, "после max_level разового задания выбирается доступная мастерская")
	t.equal(u.order_task_id, workshop.id, "авто-производство привязано к мастерской")
	t.check(u.auto_order, "производство в мастерской автоматическое")
	return t.finish()


# ---------------------------------------------------------------- 6. Голод важнее расписания

static func _test_hunger_resumes_auto() -> bool:
	var t: MiniTest = MiniTest.new("Этап B: голод прерывает авто-приказ и возвращает его после еды")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = _base(session)
	_add_resource_cell(w, Vector2i(7, 7), "wood", 20.0)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"mining": 1})
	u.priorities["mining"] = 2
	_step_at_hour(session, 10)
	t.equal(u.order_kind, Unit.ORDER_GATHER, "колонист начал авто-добычу")
	t.check(u.auto_order, "добыча автоматическая")
	var food_before: float = colony.stock_of("food")
	u.satiety = 0.55
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_EAT, "голод прерывает добычу — колонист идёт есть")
	t.equal(String(u.eat_resume.get("kind", "")), Unit.ORDER_GATHER, "прежний приказ сохранён в eat_resume")
	t.check(bool(u.eat_resume.get("auto", false)), "признак авто-приказа сохранён для восстановления")
	var guard: int = 0
	while colony.stock_of("food") >= food_before - 1e-6 and guard < 160:
		session.sim.step(0.1)
		guard += 1
	t.check(colony.stock_of("food") < food_before, "колонист поел со склада")
	t.equal(u.order_kind, Unit.ORDER_GATHER, "после еды авто-добыча восстановлена")
	t.check(u.auto_order, "восстановленный приказ снова автоматический")
	t.equal(u.order_cell, Vector2i(7, 7), "цель добычи сохранилась после еды")
	return t.finish()


# ---------------------------------------------------------------- 7. Сериализация и детерминизм

static func _test_serialization_and_determinism() -> bool:
	var t: MiniTest = MiniTest.new("Этап B: сериализация auto_order и детерминизм поведения")
	var data: GameData = GameData.get_instance()

	var s: GameSession = TestStage5._flat_session()
	var u: Unit = TestStage5._spawn(data, s.world, 1, Vector2i(3, 3), {"mining": 1})
	u.auto_order = true
	u.order_kind = Unit.ORDER_SLEEP
	var copy: Unit = Unit.new()
	copy.from_dict(u.to_dict())
	t.check(copy.auto_order, "auto_order сохраняется в to_dict/from_dict")
	t.equal(copy.order_kind, Unit.ORDER_SLEEP, "вид авто-приказа сохраняется")
	t.equal(WorldState.canonical(copy.to_dict()), WorldState.canonical(u.to_dict()), "round-trip auto_order канонически совпадает")

	# Два одинаковых мира с включёнными приоритетами проживают 60 тиков одинаково.
	var a: GameSession = TestStage5._flat_session(424242)
	var b: GameSession = TestStage5._flat_session(424242)
	for sess: GameSession in [a, b]:
		var col: Colony = _base(sess)
		_add_resource_cell(sess.world, Vector2i(6, 6), "wood", 20.0)
		var worker: Unit = TestStage5._spawn(data, sess.world, 1, Vector2i(4, 4), {"mining": 2})
		worker.priorities["mining"] = 3
		worker.satiety = 1.0
		sess.world.tick = _hour_tick(data, 10) - 1
		sess.sim._pending_ticks = 0.0
		for i: int in range(60):
			sess.sim.step(0.1)
		t.check(col.stock_of("wood") > 0.0, "мир %s: авто-добыча дала дерево" % ("A" if sess == a else "B"))
	t.equal(a.state_hash(), b.state_hash(), "одинаковый seed и приоритеты -> одинаковый state_hash через 60 тиков")
	t.equal(a.world.decision_log.text(), b.world.decision_log.text(), "журнал решений тоже детерминирован")
	return t.finish()


# ---------------------------------------------------------------- 8. Реальная стартовая партия

static func _test_real_starting_planet() -> bool:
	var t: MiniTest = MiniTest.new("Этап B: реальная стартовая планета — колонисты сами добывают ресурсы")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var w: WorldState = session.world
	var units: Array[Unit] = w.units_of(1)
	t.check(units.size() >= 3, "в реальной партии есть стартовые колонисты")
	var wood0: float = w.player_stock_of(1, "wood")
	var iron0: float = w.player_stock_of(1, "iron")
	# Включаем только доступные по стартовым навыкам работы, как кнопка «Включить доступные».
	var accepted: int = 0
	for u: Unit in units:
		for wt: String in data.work_type_ids():
			var entry: Dictionary = data.work_type_entry(wt)
			var skill: String = data.requires_skill(entry)
			if data.requires_failure(entry, u.skill_level(skill)) != "":
				continue
			var res: Dictionary = session.commands.execute(Command.make_set_priority(1, u.id, wt, 2))
			if bool(res.get("ok", false)):
				accepted += 1
	t.check(accepted > 0, "команды SET_PRIORITY приняты для доступных работ реальных колонистов")
	# Рабочее окно буднего дня: 10:00..16:00 (900 тиков по 0.1 с).
	w.tick = _hour_tick(data, 10) - 1
	session.sim._pending_ticks = 0.0
	for i: int in range(900):
		session.sim.step(0.1)
	var wood_gain: float = w.player_stock_of(1, "wood") - wood0
	var iron_gain: float = w.player_stock_of(1, "iron") - iron0
	t.check(wood_gain > 0.0 or iron_gain > 0.0, "за рабочее окно колонисты сами принесли на склад ресурсы (дерево +%.2f, железо +%.2f)" % [wood_gain, iron_gain])
	var working: int = 0
	for u2: Unit in w.units_of(1):
		if u2.auto_order and [Unit.ORDER_GATHER, Unit.ORDER_BUILD, Unit.ORDER_PRODUCE, Unit.ORDER_ODD_JOB, Unit.ORDER_HAUL, Unit.ORDER_MINE].has(u2.order_kind):
			working += 1
	t.check(working > 0, "в рабочее время колонисты заняты автоматическими приказами (%d)" % working)
	t.check(w.decision_log.size() > 0, "журнал решений заполнен объяснениями системы")
	var late: bool = Unit.hour_of_day(w.tick, data) >= 10 and Unit.hour_of_day(w.tick, data) < 18
	t.check(late, "прогон остался внутри рабочего окна буднего дня (час %d)" % Unit.hour_of_day(w.tick, data))
	t.check(w.state_hash() != 0, "состояние реальной партии хешируется после автономной работы")
	return t.finish()


# ---------------------------------------------------------------- 9. Этап C: пересмотр при появлении лучшей работы

static func _test_dynamic_reevaluation() -> bool:
	var t: MiniTest = MiniTest.new("Этап C: авто-работник замечает более важную работу и переключается")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = _base(session)
	_add_resource_cell(w, Vector2i(7, 8), "wood", 20.0)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"construction": 1, "mining": 1})
	u.priorities["mining"] = 2
	u.priorities["construction"] = 4
	_step_at_hour(session, 10)
	t.equal(u.order_kind, Unit.ORDER_GATHER, "до появления стройки строитель занят фоновой добычей")
	t.check(u.auto_order, "добыча автоматическая")
	var built: Dictionary = session.commands.execute(Command.make_build(1, colony.id, "house", Vector2i(5, 3), []))
	t.check(bool(built.get("ok", false)), "строительная задача появилась в мире")
	# Следующий тик: добыча ещё структурно возможна, но стройка важнее (4 > 2).
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_BUILD, "колонист сразу переключился с добычи на более важную стройку")
	t.equal(u.order_task_id, int(built.get("task_id", 0)), "новый приказ относится к появившейся задаче")
	t.check(u.auto_order, "переключение осталось автоматическим")
	# Понижение приоритета текущей авто-работы до нуля снимает её и выбирает следующую.
	var off: Dictionary = session.commands.execute(Command.make_set_priority(1, u.id, "construction", 0))
	t.check(bool(off.get("ok", false)), "приоритет стройки можно понизить до 0")
	t.check(u.order_kind == Unit.ORDER_NONE and not u.auto_order, "выключение профессии снимает её авто-задание")
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_GATHER, "колонист вернулся к следующей доступной работе — добыче")
	# Возврат высокого приоритета снова переназначает на стройку.
	session.commands.execute(Command.make_set_priority(1, u.id, "construction", 4))
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_BUILD, "возвращённый высокий приоритет снова важнее добычи")
	t.equal(u.order_task_id, int(built.get("task_id", 0)), "стройка снова выбрана для незавершённой задачи")
	return t.finish()
