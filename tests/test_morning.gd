class_name TestMorning
extends RefCounted
## v18: утренний старт (08:00), удлинённый день (4800 тиков, light_share 0.68), короткий сон (5 ч),
## ручной приказ поверх авто-сна (GATHER/MOVE), распределённый сон без дома, обычная скорость,
## авто-fallback новых колонистов (origin_id != "") при нулевых приоритетах.

const SEED_A: int = 20261225


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_morning_calendar() and ok
	ok = _test_manual_gather_over_sleep() and ok
	ok = _test_sleep_spots_and_speed() and ok
	ok = _test_origin_fallback() and ok
	return ok


static func _hour_tick(data: GameData, hour: int) -> int:
	var tpd: int = data.ticks_per_day()
	return posmod((hour - data.calendar_start_hour()) * tpd / data.schedule_hours_per_day(), tpd)


# ---------------------------------------------------------------- 1. Утро, длинный день, 5 ч сна

static func _test_morning_calendar() -> bool:
	var t: MiniTest = MiniTest.new("v18: старт в 08:00, день 4800 тиков, свет 0.68, сон 5 ч")
	var data: GameData = GameData.get_instance()
	t.equal(data.calendar_start_hour(), 8, "calendar.json start_hour == 8")
	t.equal(data.ticks_per_day(), 4800, "config ticks_per_day == 4800")
	t.equal(data.calendar_offset_ticks(), 1600, "сдвиг старта = 8/24 суток = 1600 тиков")
	var cal: Dictionary = GameCalendar.info(data, SEED_A, 0)
	t.equal(int(cal.get("hour", -1)), 8, "tick0: hour == 8")
	t.equal(String(cal.get("time", "")), "08:00", "tick0: time == 08:00")
	t.equal(bool(cal.get("is_night", true)), false, "tick0: is_night == false (утро)")
	t.equal(String(cal.get("phase", "")), "Свет", "tick0: phase == Свет")
	t.near(float(cal.get("frac", 0.0)), 8.0 / 24.0, 0.001, "tick0: frac ~= 0.333")
	t.near(float(cal.get("light_share", 0.0)), 0.68, 1e-9, "light_share == 0.68")
	t.equal(String(cal.get("weekday", "")), "Пн", "tick0: Пн")
	t.equal(GameCalendar.phase_label(cal), "Свет", "phase_label утром — Свет")
	t.near(GameCalendar.night_factor(cal), 0.0, 1e-9, "ночной фактор утром 0")
	t.equal(Unit.hour_of_day(0, data), 8, "Unit.hour_of_day(0) == 8")
	t.equal(Unit.hour_of_day(data.ticks_per_day(), data), 8, "через сутки снова 08:00")
	# Ночь/свет по реальному часу: 16:00 — ещё светло (frac 0.667), 17:00 и 20:00 — ночь.
	var c16: Dictionary = GameCalendar.info(data, SEED_A, _hour_tick(data, 16))
	t.equal(int(c16.get("hour", -1)), 16, "16:00 — hour 16")
	t.equal(bool(c16.get("is_night", true)), false, "16:00 — ещё светло")
	var c17: Dictionary = GameCalendar.info(data, SEED_A, _hour_tick(data, 17))
	t.equal(bool(c17.get("is_night", false)), true, "17:00 — уже ночь (light_share 0.68 => ночь с ~16:19)")
	var c20: Dictionary = GameCalendar.info(data, SEED_A, _hour_tick(data, 20))
	t.equal(bool(c20.get("is_night", false)), true, "20:00 — ночь")
	t.check(GameCalendar.night_factor(c20) > 0.3, "ночной фактор вечером > 0.3 (не чёрный экран, плавно)")
	# Сутки/неделя перекатываются в полночь: 00:00 вторника = tick 3200.
	var c0: Dictionary = GameCalendar.info(data, SEED_A, _hour_tick(data, 0))
	t.equal(int(c0.get("hour", -1)), 0, "00:00 — hour 0")
	t.equal(String(c0.get("weekday", "")), "Вт", "после полуночи — уже вторник")
	t.equal(int(c0.get("day", 0)), 2, "после полуночи — день 2")
	t.equal(Unit.weekday_index(_hour_tick(data, 0), data), 1, "weekday_index в 00:00 вторника == 1")
	t.equal(Unit.weekday_index(0, data), 0, "tick0 — понедельник")
	# Шаблон сна: 5 часов в будни и выходные; 08:00 — работа.
	var weekday: Array[String] = data.day_kind_template(Unit.DAY_KIND_WEEKDAY)
	var weekend: Array[String] = data.day_kind_template(Unit.DAY_KIND_WEEKEND)
	var ws: int = 0
	var we: int = 0
	for b: String in weekday:
		if b == Unit.BLOCK_SLEEP:
			ws += 1
	for b2: String in weekend:
		if b2 == Unit.BLOCK_SLEEP:
			we += 1
	t.equal(ws, 5, "будний шаблон: 5 часов сна (23,0,1,2,3)")
	t.equal(we, 5, "выходной шаблон: 5 часов сна")
	t.equal(weekday[0], Unit.BLOCK_SLEEP, "00:00 — сон")
	t.equal(weekday[23], Unit.BLOCK_SLEEP, "23:00 — сон")
	t.equal(weekday[8], Unit.BLOCK_WORK, "08:00 — работа")
	t.equal(weekday[17], Unit.BLOCK_WORK, "17:00 — работа")
	t.equal(weekday[18], Unit.BLOCK_REST, "18:00 — отдых")
	t.equal(weekday[22], Unit.BLOCK_WORK, "22:00 — работа")
	for h: int in range(8, 18):
		if weekday[h] != Unit.BLOCK_WORK:
			t.check(false, "будний шаблон: час %d должен быть work" % h)
	t.check(data.min_sleep_hours_per_day() == 0, "обязательного минимума сна нет (0)")
	# Реальный старт: колонисты в рабочем блоке не спят.
	var session: GameSession = GameSession.new(SEED_A, data, [])
	var start_u: Unit = session.world.units_of(1)[0]
	t.equal(start_u.block_at_tick(0, data), Unit.BLOCK_WORK, "tick0: блок расписания — work")
	session.sim.step(0.1)
	var sleeping: int = 0
	for u: Unit in session.world.units_of(1):
		if u.order_kind == Unit.ORDER_SLEEP:
			sleeping += 1
	t.equal(sleeping, 0, "на старте в 08:00 никто не ушёл спать")
	return t.finish()


# ---------------------------------------------------------------- 2. Ручной приказ поверх авто-сна

static func _test_manual_gather_over_sleep() -> bool:
	var t: MiniTest = MiniTest.new("v18: ручной GATHER/MOVE отменяет авто-сон и старый путь; сбор идёт")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var home: Colony = TestStage5._give_colony(w)
	var wood_cell: Vector2i = Vector2i(7, 7)
	var wc: SectorCell = w.get_sector(0).cell_at_vec(wood_cell)
	wc.resource = "wood"
	wc.amount = 15.0
	wc.max_amount = 15.0
	wc.terrain = "forest"
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(5, 5), {"mining": 2})
	u.priorities["mining"] = 0
	# Ночь, авто-сон: колонист уже идёт к своему месту сна (старый путь).
	w.tick = _hour_tick(data, 23) - 1
	session.sim.step(0.1)
	t.equal(u.order_kind, Unit.ORDER_SLEEP, "23:00 — авто-сон назначен")
	t.check(u.auto_order, "сон автоматический")
	t.check(u.is_moving(), "колонист идёт спать")
	var old_sleep_cell: Vector2i = u.order_cell
	u.path = [Vector2i(4, 5), Vector2i(3, 5), Vector2i(2, 5)] as Array[Vector2i]
	var old_path: Array[Vector2i] = u.path.duplicate()
	# Ручной GATHER по дереву ночью (в блок сна) — приказ игрока важнее.
	var r: Dictionary = session.commands.execute(Command.make_gather(1, [u.id], wood_cell))
	t.check(bool(r.get("ok", false)), "GATHER поверх авто-сна принят (%s)" % String(r.get("reason", "")))
	t.equal(u.order_kind, Unit.ORDER_GATHER, "order_kind == GATHER")
	t.check(not u.auto_order, "auto_order == false у ручного приказа")
	t.check(u.order_cell == wood_cell, "order_cell == клетка дерева")
	t.check(u.path != old_path, "старый путь к месту сна сброшен/заменён")
	# Идёт и реально рубит дерево, несмотря на ночной блок сна.
	var guard: int = 0
	while wc.amount >= 15.0 and u.carry_amount == 0 and guard < 160:
		session.sim.step(0.1)
		guard += 1
	t.check(wc.amount < 15.0 or u.carry_amount > 0, "ручной сбор реально идёт (amount %.1f -> %.1f, carry %d)" % [15.0, wc.amount, u.carry_amount])
	t.check(u.order_kind == Unit.ORDER_GATHER or u.order_kind == Unit.ORDER_HAUL or u.order_kind == Unit.ORDER_CARRY, "не проваливается в сон во время ручного сбора (kind=%s)" % u.order_kind)
	# Ресурс исчерпан: приказ снимается/переключается, а не висит вечно.
	wc.amount = 0.0
	guard = 0
	while u.order_kind == Unit.ORDER_GATHER and guard < 40:
		session.sim.step(0.1)
		guard += 1
	t.check(u.order_kind != Unit.ORDER_GATHER or u.order_cell != wood_cell, "после исчезновения ресурса приказ снят/переключён")
	# Рабочий блок: авто-сон поверх ручного MOVE не выигрывает.
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	TestStage5._give_colony(w2)
	var u2: Unit = TestStage5._spawn(data, w2, 1, Vector2i(5, 5), {"mining": 2})
	w2.tick = _hour_tick(data, 10) - 1
	s2.sim.step(0.1)
	u2.order_kind = Unit.ORDER_SLEEP
	u2.order_task_id = 1
	u2.order_cell = Vector2i(3, 3)
	u2.auto_order = true
	u2.path = [Vector2i(4, 4)] as Array[Vector2i]
	var far: Vector2i = Vector2i(9, 9)
	var rm: Dictionary = s2.commands.execute(Command.make_move(1, [u2.id], far))
	t.check(bool(rm.get("ok", false)), "MOVE поверх auto-сна принят")
	t.equal(u2.order_kind, Unit.ORDER_MOVE, "order_kind == MOVE")
	t.check(not u2.auto_order, "MOVE снял auto_order")
	var g2: int = 0
	while u2.cell != far and g2 < 120:
		s2.sim.step(0.1)
		g2 += 1
	t.equal(u2.cell, far, "ручной MOVE дошёл до цели (не ушёл спать)")
	return t.finish()


# ---------------------------------------------------------------- 3. Сон не в одну точку, скорость не растёт

static func _test_sleep_spots_and_speed() -> bool:
	var t: MiniTest = MiniTest.new("v18: сон без дома — распределённые места у колонии, обычная скорость")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	w.tick = _hour_tick(data, 23)
	w.clock.set_paused(false)
	var home: Colony = TestStage5._give_colony(w)
	var units: Array[Unit] = []
	for i: int in range(4):
		var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(5 + i, 5), {"mining": 1})
		u.speed = 2.0
		units.append(u)
	session.sim.step(0.1)
	var spots: Dictionary = {}
	var all_sleep: bool = true
	var bad_spot: bool = false
	var speed_ok: bool = true
	for u2: Unit in units:
		if u2.order_kind != Unit.ORDER_SLEEP or not u2.auto_order:
			all_sleep = false
		spots[u2.order_cell] = true
		if u2.order_cell == home.cell:
			bad_spot = true
		if maxi(absi(u2.order_cell.x - home.cell.x), absi(u2.order_cell.y - home.cell.y)) > 2:
			bad_spot = true
		if absf(u2.speed - 2.0) > 1e-9:
			speed_ok = false
	t.check(all_sleep, "все 4 колониста получили авто-сон")
	t.check(spots.size() >= 3, "места сна распределены, а не одна точка (%d разных клеток)" % spots.size())
	t.check(not bad_spot, "места сна — в кольце 1–2 вокруг колонии, не colony.cell")
	t.check(speed_ok, "скорость сна не повышена (speed == 2.0 у всех)")
	# Доходят до своих мест; после прибытия всё ещё сон; места остаются разными.
	var guard: int = 0
	while guard < 80 and (units[0].is_moving() or units[1].is_moving() or units[2].is_moving() or units[3].is_moving()):
		session.sim.step(0.1)
		guard += 1
	var arrived: Dictionary = {}
	var stay_sleep: bool = true
	for u3: Unit in units:
		arrived[u3.cell] = true
		if u3.order_kind != Unit.ORDER_SLEEP:
			stay_sleep = false
	t.check(arrived.size() >= 3, "пришли и спят в разных клетках (%d)" % arrived.size())
	t.check(stay_sleep, "сон сохраняется на месте")
	# С домами: спящие идут в дом (order_cell == house.cell), а не в colony.cell.
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	var home2: Colony = TestStage5._give_colony(w2)
	var house: Building = w2.add_building(home2, "house", 0, Vector2i(4, 4), 0.0)
	house.complete = true
	var hb: Unit = TestStage5._spawn(data, w2, 1, Vector2i(6, 6), {"mining": 1})
	w2.tick = _hour_tick(data, 23)
	s2.sim.step(0.1)
	t.equal(hb.order_kind, Unit.ORDER_SLEEP, "с домом — сон")
	t.equal(hb.order_cell, house.cell, "с домом — идёт в дом (order_cell == house.cell)")
	return t.finish()


# ---------------------------------------------------------------- 4. Авто-fallback новых колонистов

static func _test_origin_fallback() -> bool:
	var t: MiniTest = MiniTest.new("v18: новый колонист (origin_id) без приоритетов в рабочий блок не стоит")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	TestStage5._give_colony(w)
	var wc: SectorCell = w.get_sector(0).cell_at_vec(Vector2i(7, 7))
	wc.resource = "wood"
	wc.amount = 20.0
	wc.max_amount = 20.0
	wc.terrain = "forest"
	var u_org: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"mining": 2})
	u_org.origin_id = "woodcutter"
	u_org.origin_title = "Лесоруб"
	var u_plain: Unit = TestStage5._spawn(data, w, 1, Vector2i(5, 5), {"mining": 2})
	w.tick = _hour_tick(data, 10) - 1
	session.sim.step(0.1)
	t.check(u_org.order_kind == Unit.ORDER_GATHER and u_org.auto_order, "новый колонист (origin) в 10:00 сам взялся за работу (kind=%s)" % u_org.order_kind)
	t.equal(u_org.priority_of("mining"), 0, "при этом его приоритеты не изменены (0 — авто)")
	t.check(u_plain.order_kind == Unit.ORDER_NONE, "обычный/старый юнит без приоритетов — по-прежнему стоит (совместимость)")
	return t.finish()
