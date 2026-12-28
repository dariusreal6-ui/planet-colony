class_name TestAutoSquad
extends RefCounted
## v17: автосбор отряда через 5 с (50 тиков) стоянки; фикс «отбрасывания назад» при приказе;
## ядро ПКМ-строительства (ASSIGN_BUILD: 1..10 своих, отряд, footprint 2/6, несколько зданий).
##
## Все тесты — на плоском 12×12 секторе (TestStage5._flat_session), расписание/приоритеты
## у тестовых колонистов отключены (пустые schedule/priorities), чтобы приказы не менялись
## автоматически. Время: 1 тик = 0.1 с, 50 тиков = 5 с.

const SEED_A: int = 20261225


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_no_auto_squad_by_default() and ok
	ok = _test_threshold_50() and ok
	ok = _test_reset_and_regroup() and ok
	ok = _test_sleep_work_combat() and ok
	ok = _test_group_rules() and ok
	ok = _test_save_load_hash_lockstep() and ok
	ok = _test_order_no_backtrack() and ok
	ok = _test_assign_build_core() and ok
	return ok


# ---------------------------------------------------------------- Хелперы

static func _spawn(w: WorldState, data: GameData, owner: int, cell: Vector2i, skills: Dictionary = {}, order_kind: String = "") -> Unit:
	# Этап В: автосбор для колонистов отключён по умолчанию; тесты механики
	# порога 50 тиков включают его явным opt-in-флагом.
	w.auto_squad_for_colonists = true
	var u: Unit = w.spawn_colonist(owner, 0, cell, data)
	if u == null:
		return null
	u.skills = skills.duplicate()
	u.skill_xp = {}
	u.satiety = 1.0
	u.schedule = {}
	u.priorities = {}
	u.eat_resume = {}
	# Тестовые юниты не должны быть голодными/уставшими за время стоянки.
	u.sleep_debt = 0.0
	if order_kind != "":
		u.order_kind = order_kind
		u.order_cell = u.cell
	return u


static func _spawn_n(w: WorldState, data: GameData, owner: int, cell: Vector2i, count: int, skills: Dictionary = {}) -> Array[Unit]:
	var out: Array[Unit] = []
	for i: int in range(count):
		var u: Unit = _spawn(w, data, owner, cell, skills)
		if u != null:
			out.append(u)
	return out


static func _ids(units: Array[Unit]) -> Array[int]:
	var out: Array[int] = []
	for u: Unit in units:
		if u != null:
			out.append(u.id)
	return out


static func _sorted_ids(units: Array[Unit]) -> Array[int]:
	var out: Array[int] = _ids(units)
	out.sort()
	return out


static func _find_place(w: WorldState, colony: Colony, type_id: String, skip: Array = []) -> Vector2i:
	for r: int in range(1, 9):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var pos: Vector2i = colony.cell + Vector2i(dx, dy)
				if skip.has(pos):
					continue
				if BuildingFootprint.placement_reason(w, colony, type_id, pos) == "":
					return pos
	return Vector2i(-1, -1)


static func _give_rich_colony(w: WorldState) -> Colony:
	var colony: Colony = TestStage5._give_colony(w)
	for rid: String in ["wood", "planks", "iron", "iron_ingot", "stone", "food"]:
		colony.add_stock(rid, 500.0)
	return colony


# ---------------------------------------------------------------- 1. Порог 50 тиков

## Этап В: мирные колонисты больше НЕ собираются в отряд после 5 с стоянки.
static func _test_no_auto_squad_by_default() -> bool:
	var t: MiniTest = MiniTest.new("Этап В: автосбор отряда для мирных колонистов отключён по умолчанию")
	var data: GameData = GameData.get_instance()
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world
	var cell: Vector2i = Vector2i(4, 4)
	t.check(not w.auto_squad_for_colonists, "флаг автосбора для колонистов по умолчанию false")
	var a: Unit = w.spawn_colonist(1, 0, cell, data)
	var b: Unit = w.spawn_colonist(1, 0, cell, data)
	for u: Unit in [a, b]:
		if u != null:
			u.schedule = {}
			u.priorities = {}
			u.satiety = 1.0
			u.sleep_debt = 0.0
	t.check(a != null and b != null, "два колониста стоят в одной клетке")
	if a == null or b == null:
		return t.finish()
	s.sim.run_ticks(70)
	t.equal(w.squads.size(), 0, "70 тиков (> 50) стоянки: отряд НЕ создан автоматически")
	t.check(w.last_auto_squad.is_empty(), "last_auto_squad пуст")
	t.equal(a.squad_id, 0, "первый колонист остаётся соло")
	t.equal(b.squad_id, 0, "второй колонист остаётся соло")
	return t.finish()


static func _test_threshold_50() -> bool:
	var t: MiniTest = MiniTest.new("v17 автосбор: 2 юнита стоят вместе 5 с (50 тиков) -> отряд; на 49-м тике отряда ещё нет")
	var data: GameData = GameData.get_instance()
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world
	var cell: Vector2i = Vector2i(4, 4)
	var a: Unit = _spawn(w, data, 1, cell)
	var b: Unit = _spawn(w, data, 1, cell)
	t.check(a != null and b != null, "два юнита созданы в одной клетке (4,4)")
	if a == null or b == null:
		return t.finish()
	t.equal(WorldState.AUTO_SQUAD_TICKS, 50, "WorldState.AUTO_SQUAD_TICKS == 50 (5 с при 10 тик/с)")
	t.equal(w.auto_squad_ticks(), 50, "world.auto_squad_ticks() == 50")
	t.equal(a.idle_ticks, 0, "новый юнит: idle_ticks == 0")

	s.sim.run_ticks(49)
	t.equal(w.tick, 49, "прошло 49 тиков (4.9 с)")
	t.check(w.squads.is_empty(), "49 тиков стоянки: отряд ещё НЕ создан")
	t.equal(w.squads.size(), 0, "world.squads пуст на 49-м тике")
	t.equal(a.idle_ticks, 49, "idle_ticks == 49 у первого")
	t.equal(b.idle_ticks, 49, "idle_ticks == 49 у второго")
	t.check(a.idle_cell == cell and b.idle_cell == cell, "idle_cell == клетка стоянки")
	t.check(w.last_auto_squad.is_empty(), "last_auto_squad пуст до срабатывания")

	s.sim.step(0.1)
	t.equal(w.tick, 50, "прошёл 50-й тик (5.0 с)")
	t.equal(w.squads.size(), 1, "50 тиков: автоотряд создан")
	var sq: Squad = w.get_squad(int(w.squads.keys()[0]))
	t.check(sq != null, "отряд доступен через world.get_squad")
	if sq == null:
		return t.finish()
	var exp: Array[int] = [a.id, b.id]
	exp.sort()
	t.equal(sq.member_ids, exp, "состав = оба юнита (по возрастанию id)")
	t.equal(sq.leader_id, exp[0], "лидер — минимальный id")
	t.equal(sq.owner, 1, "владелец отряда — player1")
	t.equal(sq.sector_id, 0, "сектор отряда")
	t.equal(sq.cell, cell, "клетка отряда — клетка стоянки")
	t.check(sq.auto_formed, "Squad.auto_formed == true")
	t.equal(sq.name, "", "имя автоотряда пустое (как ручной FORM_SQUAD по умолчанию)")
	t.check(sq.order_kind == "" and not sq.in_combat, "новый отряд без приказа и не в бою")
	t.equal(a.squad_id, sq.id, "Unit.squad_id первого == id отряда")
	t.equal(b.squad_id, sq.id, "Unit.squad_id второго == id отряда")
	t.check(w.squad_of_unit(a.id) == sq and w.squad_of(b.id) == sq, "squad_of_unit находит отряд")
	t.equal(a.idle_ticks, 0, "после автосбора idle_ticks первого сброшен")
	t.equal(b.idle_ticks, 0, "после автосбора idle_ticks второго сброшен")
	t.check(a.cell == cell and b.cell == cell and a.path.is_empty() and b.path.is_empty(), "автосбор не двигает/не телепортирует юнитов")
	# Событие для HUD.
	t.check(not w.last_auto_squad.is_empty(), "last_auto_squad заполнен")
	t.equal(int(w.last_auto_squad.get("squad_id", 0)), sq.id, "last_auto_squad.squad_id == id отряда")
	t.equal(int(w.last_auto_squad.get("tick", 0)), 50, "last_auto_squad.tick == 50")
	t.equal(int(w.last_auto_squad.get("owner", 0)), 1, "last_auto_squad.owner == 1")
	t.equal(int(w.last_auto_squad.get("sector_id", -1)), 0, "last_auto_squad.sector_id == 0")
	t.check(w.last_auto_squad.get("cell") == [cell.x, cell.y], "last_auto_squad.cell == [4,4]")
	t.equal(w.last_auto_squad.get("member_ids"), exp, "last_auto_squad.member_ids == состав")
	# Дальше отряд не дублируется.
	s.sim.run_ticks(20)
	t.equal(w.squads.size(), 1, "после 70 тиков отряд всё ещё один (без дублей)")
	t.equal(w.get_squad(sq.id).size(), 2, "состав не изменился")
	t.check(w.get_squad(sq.id).auto_formed, "auto_formed сохраняется")
	return t.finish()


# ---------------------------------------------------------------- 2. Сброс счётчика и повторный набор

static func _test_reset_and_regroup() -> bool:
	var t: MiniTest = MiniTest.new("v17 автосбор: HOLD — не сбрасывает; MOVE сбрасывает; в разных клетках — нет; после возвращения нужны новые 5 с")
	var data: GameData = GameData.get_instance()

	# --- HOLD допустим (ORDER_HOLD входит в разрешённые): счётчик продолжается, отряд собирается.
	var s1: GameSession = TestStage5._flat_session(SEED_A)
	var w1: WorldState = s1.world
	var h1: Unit = _spawn(w1, data, 1, Vector2i(4, 4))
	var h2: Unit = _spawn(w1, data, 1, Vector2i(4, 4))
	s1.sim.run_ticks(30)
	t.equal(h1.idle_ticks, 30, "HOLD-тест: после 30 тиков idle_ticks == 30")
	var r_hold: Dictionary = s1.commands.execute(Command.make_hold_position(1, [h1.id, h2.id]))
	t.check(bool(r_hold.get("ok", false)), "HOLD принят")
	t.equal(h1.order_kind, Unit.ORDER_HOLD, "приказ ORDER_HOLD")
	s1.sim.run_ticks(19)
	t.equal(h1.idle_ticks, 49, "HOLD не сбрасывает счётчик: 30+19=49")
	t.check(w1.squads.is_empty(), "HOLD, 49 тиков — отряда нет")
	s1.sim.step(0.1)
	t.equal(w1.squads.size(), 1, "HOLD, 50 тиков — автоотряд создан (ORDER_HOLD допустим)")
	if not w1.squads.is_empty():
		var sqh: Squad = w1.get_squad(int(w1.squads.keys()[0]))
		t.check(sqh.auto_formed and sqh.order_kind == Unit.ORDER_HOLD, "HOLD-отряд: auto_formed=true, order_kind=ORDER_HOLD")
		t.check(bool(h1.order_kind == Unit.ORDER_HOLD), "HOLD-приказ участника сохранён")

	# --- MOVE сбрасывает счётчик; в разных клетках автосбор не идёт; после возвращения — новые 5 с.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var w2: WorldState = s2.world
	var a: Unit = _spawn(w2, data, 1, Vector2i(4, 4))
	var b: Unit = _spawn(w2, data, 1, Vector2i(4, 4))
	s2.sim.run_ticks(30)
	t.equal(a.idle_ticks, 30, "MOVE-тест: после 30 тиков idle_ticks == 30")
	var r_move: Dictionary = s2.commands.execute(Command.make_move(1, [a.id], Vector2i(5, 4)))
	t.check(bool(r_move.get("ok", false)), "MOVE одного из двух принят")
	s2.sim.step(0.1)
	t.equal(a.idle_ticks, 0, "MOVE сбросил счётчик ушедшего (idle_ticks == 0)")
	t.equal(b.idle_ticks, 31, "оставшийся на месте продолжил счёт (31)")
	t.check(a.order_kind == Unit.ORDER_MOVE, "у ушедшего ORDER_MOVE")
	var guard: int = 0
	while a.cell != Vector2i(5, 4) and guard < 30:
		s2.sim.step(0.1)
		guard += 1
	t.check(a.cell == Vector2i(5, 4), "ушедший дошёл до соседней клетки (5,4)")
	# В разных клетках можно стоять сколько угодно — отряд не собирается.
	s2.sim.run_ticks(60)
	t.check(w2.squads.is_empty(), "в разных клетках автосбор не срабатывает (даже если оба стоят >5 с)")
	t.check(a.idle_ticks >= 50 and b.idle_ticks >= 90, "оба накопили >=50 тиков поодиночке (a=%d, b=%d)" % [a.idle_ticks, b.idle_ticks])
	# Возвращаем b к a: его счётчик сбрасывается; группа ждёт, пока ОБА наберут 50 в одной клетке.
	var r_back: Dictionary = s2.commands.execute(Command.make_move(1, [b.id], Vector2i(5, 4)))
	t.check(bool(r_back.get("ok", false)), "MOVE второго к первому принят")
	s2.sim.step(0.1)
	t.equal(b.idle_ticks, 0, "MOVE второго сбросил его счётчик")
	guard = 0
	while b.cell != Vector2i(5, 4) and guard < 30:
		s2.sim.step(0.1)
		guard += 1
	t.check(b.cell == Vector2i(5, 4), "второй дошёл до (5,4)")
	var g2: int = 0
	while b.idle_ticks < 49 and g2 < 120 and w2.squads.is_empty():
		s2.sim.step(0.1)
		g2 += 1
	t.check(w2.squads.is_empty(), "первый стоит давно, но второй набрал 49 — группа ещё не готова")
	t.check(a.idle_ticks >= 50, "первый к этому моменту набрал >=50 (a=%d)" % a.idle_ticks)
	s2.sim.step(0.1)
	t.equal(w2.squads.size(), 1, "второй набрал 50 — автоотряд из 2 создан")
	if not w2.squads.is_empty():
		var sq2: Squad = w2.get_squad(int(w2.squads.keys()[0]))
		var exp2: Array[int] = [a.id, b.id]
		exp2.sort()
		t.equal(sq2.member_ids, exp2, "состав нового отряда — оба юнита")
		t.check(sq2.auto_formed, "новый отряд auto_formed")
	t.check(a.cell == Vector2i(5, 4) and b.cell == Vector2i(5, 4), "оба в клетке сбора")
	return t.finish()


# ---------------------------------------------------------------- 3. Сон / работа / бой

static func _test_sleep_work_combat() -> bool:
	var t: MiniTest = MiniTest.new("v17 автосбор: сон и стройка не собираются; бой сбрасывает и блокирует; после STOP — новые 5 с")
	var data: GameData = GameData.get_instance()

	# --- Сон и работа: не подходят для автосбора, счётчик 0.
	var s1: GameSession = TestStage5._flat_session(SEED_A)
	var w1: WorldState = s1.world
	var sleeper: Unit = _spawn(w1, data, 1, Vector2i(5, 5), {}, Unit.ORDER_SLEEP)
	var builder: Unit = _spawn(w1, data, 1, Vector2i(5, 5), {"construction": 1}, Unit.ORDER_BUILD)
	# сон/стройка стоят в одной клетке; даже вместе 60 тиков — не отряд.
	s1.sim.run_ticks(60)
	t.check(w1.squads.is_empty(), "сон + стройка в одной клетке 60 тиков: автосбора нет")
	t.equal(sleeper.idle_ticks, 0, "спящий: idle_ticks == 0")
	t.equal(builder.idle_ticks, 0, "строящий: idle_ticks == 0")
	t.equal(sleeper.order_kind, Unit.ORDER_SLEEP, "сон не снят системами")
	t.equal(builder.order_kind, Unit.ORDER_BUILD, "стройка не снята системами")
	# Рабочий приказ (стройка) на 2 юнитах: тоже не отряд.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var w2: WorldState = s2.world
	var wk1: Unit = _spawn(w2, data, 1, Vector2i(6, 6), {"construction": 1}, Unit.ORDER_BUILD)
	var wk2: Unit = _spawn(w2, data, 1, Vector2i(6, 6), {"construction": 1}, Unit.ORDER_BUILD)
	s2.sim.run_ticks(70)
	t.check(w2.squads.is_empty(), "2 работающих (ORDER_BUILD) 70 тиков: автосбора нет")
	t.equal(wk1.idle_ticks, 0, "работающий 1: idle_ticks == 0")
	t.equal(wk2.idle_ticks, 0, "работающий 2: idle_ticks == 0")

	# --- Бой: сбрасывает счётчик и блокирует автосбор; после STOP (отступление) — новые 50 тиков.
	var s3: GameSession = TestStage5._flat_session(SEED_A)
	var w3: WorldState = s3.world
	var a: Unit = _spawn(w3, data, 1, Vector2i(4, 4), {"melee": 1})
	var b: Unit = _spawn(w3, data, 1, Vector2i(4, 4), {"melee": 1})
	var enemy: Unit = _spawn(w3, data, 2, Vector2i(5, 4), {"melee": 1})
	s3.sim.run_ticks(30)
	t.equal(a.idle_ticks, 30, "до боя: idle_ticks == 30")
	var r_atk: Dictionary = s3.commands.execute(Command.make_attack(1, [a.id, b.id], enemy.id))
	t.check(bool(r_atk.get("ok", false)), "ATTACK обоих по врагу принят")
	s3.sim.step(0.1)
	t.check(not w3.duels.is_empty(), "дуэль сформирована")
	t.check(a.in_combat and b.in_combat, "оба в бою (in_combat)")
	t.equal(a.idle_ticks, 0, "бой сбросил idle_ticks (a)")
	t.equal(b.idle_ticks, 0, "бой сбросил idle_ticks (b)")
	s3.sim.run_ticks(34)
	t.check(w3.squads.is_empty(), "в бою (35 тиков) автосбор не срабатывает, несмотря на стоянку в одной клетке")
	t.check(w3.units.has(a.id) and w3.units.has(b.id) and w3.units.has(enemy.id), "после 35 тиков боя все живы (сценарий без смертей)")
	# STOP = отступление: дуэль снята, in_combat=false, затем счёт с нуля.
	var r_stop: Dictionary = s3.commands.execute(Command.make_stop(1, [a.id, b.id]))
	t.check(bool(r_stop.get("ok", false)), "STOP принят")
	t.check(w3.duels.is_empty(), "STOP вывел обоих из дуэли (дуэль закрыта)")
	t.check(not a.in_combat and not b.in_combat, "in_combat сброшен после STOP")
	s3.sim.run_ticks(49)
	t.check(w3.squads.is_empty(), "после боя прошло 49 тиков — отряда ещё нет")
	t.check(a.idle_ticks == 49 and b.idle_ticks == 49, "после боя счётчики идут с нуля (49)")
	s3.sim.step(0.1)
	t.equal(w3.squads.size(), 1, "после боя + 50 тиков стоянки — автоотряд создан")
	if not w3.squads.is_empty():
		var sq: Squad = w3.get_squad(int(w3.squads.keys()[0]))
		t.check(sq.auto_formed and sq.member_ids.size() == 2, "отряд из 2, auto_formed=true")
	return t.finish()


# ---------------------------------------------------------------- 4. Состав: 10, >10, уже в отряде, смерть, роспуск, новый юнит

static func _test_group_rules() -> bool:
	var t: MiniTest = MiniTest.new("v17 автосбор: 10 -> отряд; >10 -> первые 10; уже в отряде не дублируется; новый юнит ждёт свои 5 с; смерть/роспуск")
	var data: GameData = GameData.get_instance()

	# --- 10 юнитов в одной клетке -> один отряд из 10 (лидер min id).
	var s1: GameSession = TestStage5._flat_session(SEED_A)
	var w1: WorldState = s1.world
	var ten: Array[Unit] = _spawn_n(w1, data, 1, Vector2i(6, 6), 10)
	s1.sim.run_ticks(50)
	t.equal(w1.squads.size(), 1, "10 юнитов в клетке: создан 1 отряд")
	if w1.squads.size() == 1:
		var sq10: Squad = w1.get_squad(int(w1.squads.keys()[0]))
		t.equal(sq10.size(), 10, "в отряде 10 участников")
		t.equal(sq10.member_ids, _sorted_ids(ten), "состав — все 10 по возрастанию id")
		t.equal(sq10.leader_id, int(_sorted_ids(ten)[0]), "лидер — минимальный id")
		t.check(sq10.auto_formed, "auto_formed == true")
		var all_in: bool = true
		for u0: Unit in ten:
			if u0.squad_id != sq10.id:
				all_in = false
		t.check(all_in, "все 10 имеют squad_id отряда")

	# --- >10 (синтетика: 12 в одной клетке, обходя лимит 10) -> первые 10 по id.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var w2: WorldState = s2.world
	var first10: Array[Unit] = _spawn_n(w2, data, 1, Vector2i(4, 4), 10)
	var extra2: Array[Unit] = _spawn_n(w2, data, 1, Vector2i(5, 4), 2)
	var cell_ll: SectorCell = w2.get_sector(0).cell_at_vec(Vector2i(4, 4))
	var cell_ol: SectorCell = w2.get_sector(0).cell_at_vec(Vector2i(5, 4))
	for ex: Unit in extra2:
		cell_ol.remove_unit(ex.id)
		ex.cell = Vector2i(4, 4)  # синтетически ставим 11-го/12-го в ту же клетку
		cell_ll.add_unit(ex.id, 12)  # обход лимита 10 только для проверки cap «первые 10»
	t.equal(cell_ll.unit_ids.size(), 12, "синтетика: в клетке 12 юнитов (проверка >10)")
	s2.sim.run_ticks(50)
	t.equal(w2.squads.size(), 1, ">10: создан ровно один отряд")
	if w2.squads.size() == 1:
		var sq12: Squad = w2.get_squad(int(w2.squads.keys()[0]))
		t.equal(sq12.size(), 10, ">10: в отряде первые 10 (не больше лимита)")
		var exp12: Array[int] = _sorted_ids(first10)
		exp12.sort()
		t.equal(sq12.member_ids, exp12, ">10: состав — первые 10 по id (младшие id)")
		t.check(extra2[0].squad_id == 0 and extra2[1].squad_id == 0, ">10: лишние 2 остались соло")
		t.equal(extra2[0].idle_ticks, 0, ">10: таймеры лишних сброшены")
	s2.sim.run_ticks(70)
	t.equal(w2.squads.size(), 1, ">10: пока в клетке есть отряд, второй не создаётся")
	t.check(extra2[0].squad_id == 0 and extra2[1].squad_id == 0, ">10: лишние так и остались соло (не смешаны)")

	# --- Уже в отряде: ручной отряд из 2 + третий стоит рядом; 60 тиков — без нового отряда и без смешивания.
	var s3: GameSession = TestStage5._flat_session(SEED_A)
	var w3: WorldState = s3.world
	var m1: Unit = _spawn(w3, data, 1, Vector2i(5, 5))
	var m2: Unit = _spawn(w3, data, 1, Vector2i(5, 5))
	var solo: Unit = _spawn(w3, data, 1, Vector2i(5, 5))
	var r_manual: Dictionary = s3.commands.execute(Command.make_form_squad(1, [m1.id, m2.id]))
	t.check(bool(r_manual.get("ok", false)), "ручной FORM_SQUAD из 2 принят")
	var manual_id: int = int(r_manual.get("squad_id", 0))
	var manual_sq: Squad = w3.get_squad(manual_id)
	t.check(manual_sq != null and not manual_sq.auto_formed, "ручной отряд: auto_formed == false")
	s3.sim.run_ticks(70)
	t.equal(w3.squads.size(), 1, "уже в отряде + третий рядом 70 тиков: второго отряда нет")
	t.check(w3.get_squad(manual_id) != null and w3.get_squad(manual_id).member_ids.size() == 2, "ручной отряд не изменён (2 участника)")
	t.check(not w3.get_squad(manual_id).auto_formed, "ручной отряд не помечен auto_formed")
	t.equal(m1.idle_ticks, 0, "участник отряда не копит idle_ticks")
	t.equal(m2.idle_ticks, 0, "второй участник не копит idle_ticks")
	t.check(solo.squad_id == 0, "третий (соло) не втянут в чужой отряд")
	t.check(solo.idle_ticks >= 50, "третий накопил >=50, но автосбор подавлен отрядом в клетке (idle=%d)" % solo.idle_ticks)

	# --- DISBAND: счётчики с нуля; через 50 тиков вся тройка собирается автоматически.
	var r_dis: Dictionary = s3.commands.execute(Command.make_disband_squad(1, manual_id))
	t.check(bool(r_dis.get("ok", false)), "DISBAND ручного отряда принят")
	t.check(w3.get_squad(manual_id) == null, "отряд распущен")
	t.equal(m1.idle_ticks, 0, "после DISBAND счётчик m1 сброшен")
	t.equal(m2.idle_ticks, 0, "после DISBAND счётчик m2 сброшен")
	s3.sim.run_ticks(49)
	t.check(w3.squads.is_empty(), "после DISBAND 49 тиков — автоотряда нет")
	s3.sim.step(0.1)
	t.equal(w3.squads.size(), 1, "после DISBAND + 50 тиков — автоотряд создан")
	if w3.squads.size() == 1:
		var sq3: Squad = w3.get_squad(int(w3.squads.keys()[0]))
		t.check(sq3.id > manual_id, "создан новый отряд (новый id)")
		t.check(sq3.auto_formed, "новый отряд auto_formed == true")
		t.equal(sq3.size(), 3, "в новый отряд вошли все 3 стоящих в клетке (включая третьего)")
		var exp3: Array[int] = [m1.id, m2.id, solo.id]
		exp3.sort()
		t.equal(sq3.member_ids, exp3, "состав — m1, m2 и соло (по id)")

	# --- Смерть: 3 -> 2 (отряд остаётся, таймеры сброшены); 2 -> 1 (роспуск); одиночка не собирается; новый сосед -> новый отряд.
	var s4: GameSession = TestStage5._flat_session(SEED_A)
	var w4: WorldState = s4.world
	var d1: Unit = _spawn(w4, data, 1, Vector2i(7, 7))
	var d2: Unit = _spawn(w4, data, 1, Vector2i(7, 7))
	var d3: Unit = _spawn(w4, data, 1, Vector2i(7, 7))
	s4.sim.run_ticks(50)
	t.equal(w4.squads.size(), 1, "смерть-тест: автоотряд из 3 создан")
	var sid4: int = int(w4.squads.keys()[0])
	w4.remove_unit(d1)
	t.check(w4.get_squad(sid4) != null and w4.get_squad(sid4).size() == 2, "после смерти 1 из 3: отряд остался с 2")
	s4.sim.run_ticks(60)
	t.equal(w4.squads.size(), 1, "после смерти: дублей нет, отряд всё ещё один")
	t.check(w4.get_squad(sid4).size() == 2, "в отряде по-прежнему 2")
	w4.remove_unit(d2)
	t.check(w4.get_squad(sid4) == null, "после смерти 2 из 3: отряд с 1 участником распущен")
	t.equal(d3.squad_id, 0, "оставшийся соло: squad_id == 0")
	s4.sim.run_ticks(60)
	t.check(w4.squads.is_empty(), "одинокий выживший 60 тиков: автоотряд не создаётся (нужно >=2)")
	var d4: Unit = _spawn(w4, data, 1, Vector2i(7, 7))
	t.check(d4 != null, "к выжившему подсел новый юнит")
	s4.sim.run_ticks(50)
	t.equal(w4.squads.size(), 1, "двое снова стоят 5 с -> новый автоотряд")
	if w4.squads.size() == 1:
		var sq4: Squad = w4.get_squad(int(w4.squads.keys()[0]))
		t.check(sq4.auto_formed and sq4.member_ids.size() == 2, "новый отряд из 2, auto_formed")
		var exp4: Array[int] = [d3.id, d4.id]
		exp4.sort()
		t.equal(sq4.member_ids, exp4, "состав — d3 + d4")

	# --- Свои владельцы: у player1 и player2 в разных клетках — по своему автоотряду.
	var s5: GameSession = TestStage5._flat_session(SEED_A)
	var w5: WorldState = s5.world
	var own1: Array[Unit] = _spawn_n(w5, data, 1, Vector2i(3, 3), 2)
	var own2: Array[Unit] = _spawn_n(w5, data, 2, Vector2i(8, 8), 2)
	s5.sim.run_ticks(50)
	t.equal(w5.squads.size(), 2, "два владельца в разных клетках: 2 автоотряда")
	t.check(w5.squad_of_unit(own1[0].id).owner == 1 and w5.squad_of_unit(own2[0].id).owner == 2, "отряды принадлежат своим владельцам")
	t.equal(w5.squad_of_unit(own1[0].id).size(), 2, "отряд player1 из 2")
	t.equal(w5.squad_of_unit(own2[0].id).size(), 2, "отряд player2 из 2")
	return t.finish()


# ---------------------------------------------------------------- 5. Сейв/загрузка/hash/lockstep

static func _test_save_load_hash_lockstep() -> bool:
	var t: MiniTest = MiniTest.new("v17 автосбор: idle-поля в state_hash, сейв/загрузка посреди отсчёта, автоотряд в сейве, lockstep")
	var data: GameData = GameData.get_instance()
	# На время этого теста отключаем 50-тиковый цикл регенерации ресурсов: его внутренний
	# счётчик _accum не входит в WorldSerializer (его персистит SaveSystem через sim_state),
	# поэтому при переходе через тик 50 полный state_hash разошёлся бы не из-за автосбора.
	var res_cfg: Dictionary = data.config.get("resources", {}) as Dictionary
	var old_cycle: int = int(res_cfg.get("regen_cycle_ticks", 50))
	res_cfg["regen_cycle_ticks"] = 100000
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world
	var a: Unit = _spawn(w, data, 1, Vector2i(4, 4))
	var b: Unit = _spawn(w, data, 1, Vector2i(4, 4))
	s.sim.run_ticks(30)
	t.equal(a.idle_ticks, 30, "30 тиков: idle_ticks == 30")
	var h30: int = w.state_hash()
	s.sim.step(0.1)
	var h31: int = w.state_hash()
	t.check(h31 != h30, "idle_ticks входит в state_hash (31-й тик изменил хеш)")
	# Сейв посреди отсчёта (tick=31, idle=31).
	var saved: Dictionary = WorldSerializer.to_dict(w)
	var loaded: WorldState = WorldSerializer.from_dict(saved)
	# Этап В: тест проверяет саму механику автосбора — включаем её явный opt-in
	# и на восстановленном мире (в сейв/хеш флаг не входит).
	loaded.auto_squad_for_colonists = true
	t.equal(loaded.state_hash(), w.state_hash(), "round-trip сейва посреди отсчёта: state_hash совпадает")
	var la: Unit = loaded.units.get(a.id, null) as Unit
	t.check(la != null, "юнит восстановлен после загрузки")
	if la != null:
		t.equal(la.idle_ticks, 31, "idle_ticks восстановлен (31)")
		t.check(la.idle_cell == Vector2i(4, 4), "idle_cell восстановлен (4,4)")
		t.check(loaded.squads.is_empty(), "посреди отсчёта отрядов ещё нет")
	# Продолжаем оба мира на 19 тиков: 31 + 19 = 50 -> оба должны собрать отряд.
	s.sim.run_ticks(19)
	var s_load: GameSession = TestStage5._flat_session(SEED_A)
	s_load.world = loaded
	s_load.sim = Simulation.new(loaded, data)
	s_load.sim.run_ticks(19)
	t.equal(w.tick, 50, "оригинал на тике 50")
	t.equal(loaded.tick, 50, "загруженный мир на тике 50")
	t.equal(w.squads.size(), 1, "оригинал: автоотряд создан на 50-м тике")
	t.equal(loaded.squads.size(), 1, "загруженный мир: автоотряд создан на 50-м тике")
	t.equal(loaded.state_hash(), w.state_hash(), "после продолжения до 50-го тика state_hash совпадает (idle/отряды/счётчики)")
	if w.squads.size() == 1 and loaded.squads.size() == 1:
		var sq_a: Squad = w.get_squad(int(w.squads.keys()[0]))
		var sq_b: Squad = loaded.get_squad(int(loaded.squads.keys()[0]))
		t.check(sq_b != null and sq_b.auto_formed, "загруженный автоотряд: auto_formed == true")
		t.equal(sq_b.member_ids, sq_a.member_ids, "состав автоотряда после загрузки совпадает")
		t.equal(sq_b.leader_id, sq_a.leader_id, "лидер совпадает")
		t.equal(sq_b.id, sq_a.id, "id автоотряда совпадает")
	# Сейв уже с автоотрядом: auto_formed сохраняется.
	var saved2: Dictionary = WorldSerializer.to_dict(w)
	var loaded2: WorldState = WorldSerializer.from_dict(saved2)
	t.equal(loaded2.state_hash(), w.state_hash(), "сейв с автоотрядом: state_hash round-trip")
	if loaded2.squads.size() == 1:
		var lsq: Squad = loaded2.get_squad(int(loaded2.squads.keys()[0]))
		t.check(lsq.auto_formed, "auto_formed сохранён в сейве")
	else:
		t.check(false, "автоотряд не восстановлен из сейва")
	# В state_hash auto_formed различает ручной и автоотряд (разные id/флаги — хеш разный).
	# (Проверяем, что ручной FORM_SQUAD с тем же составом даёт другое состояние.)
	var s_manual: GameSession = TestStage5._flat_session(SEED_A)
	var wm: WorldState = s_manual.world
	var ma: Unit = _spawn(wm, data, 1, Vector2i(4, 4))
	var mb: Unit = _spawn(wm, data, 1, Vector2i(4, 4))
	s_manual.commands.execute(Command.make_form_squad(1, [ma.id, mb.id]))
	t.check(wm.get_squad(ma.squad_id) != null and not wm.get_squad(ma.squad_id).auto_formed, "ручной отряд с тем же составом: auto_formed == false")

	# --- Lockstep: два одинаковых мира с одинаковыми приказами -> одинаковый hash на каждом тике.
	var p1: GameSession = TestStage5._flat_session(SEED_A)
	var p2: GameSession = TestStage5._flat_session(SEED_A)
	for pid: int in [1, 2]:
		var sess: GameSession = p1 if pid == 1 else p2
		_spawn(sess.world, data, 1, Vector2i(3, 3))
		_spawn(sess.world, data, 1, Vector2i(3, 3))
		_spawn(sess.world, data, 1, Vector2i(8, 8))
		_spawn(sess.world, data, 2, Vector2i(8, 8))
	var hashes_ok: bool = true
	var formed_at: int = 0
	for i: int in range(1, 71):
		p1.sim.step(0.1)
		p2.sim.step(0.1)
		if p1.world.state_hash() != p2.world.state_hash():
			hashes_ok = false
			break
		if formed_at == 0 and not p1.world.squads.is_empty():
			formed_at = p1.world.tick
	t.check(hashes_ok, "lockstep: state_hash совпадает на каждом тике 1..70 (включая момент автосбора)")
	t.equal(formed_at, 50, "lockstep: автосбор на 50-м тике в обоих мирах")
	t.equal(p1.world.squads.size(), p2.world.squads.size(), "lockstep: одинаковое число автоотрядов")
	t.equal(p1.world.state_hash(), p2.world.state_hash(), "lockstep: итоговый hash совпадает")
	res_cfg["regen_cycle_ticks"] = old_cycle
	return t.finish()


# ---------------------------------------------------------------- 6. «Отбрасывание назад» при приказе

static func _test_order_no_backtrack() -> bool:
	var t: MiniTest = MiniTest.new("v17: новый приказ на середине шага не отбрасывает юнита назад (cell/move_progress/next_cell/render_pos)")
	var data: GameData = GameData.get_instance()

	# --- MOVE на середине шага (юнит между (3,2) и (4,2)).
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world
	var u: Unit = _spawn(w, data, 1, Vector2i(2, 2), {"melee": 1})
	u.speed = 2.0
	var r1: Dictionary = s.commands.execute(Command.make_move(1, [u.id], Vector2i(9, 2)))
	t.check(bool(r1.get("ok", false)), "MOVE к (9,2) принят")
	s.sim.run_ticks(6)
	var cell0: Vector2i = u.cell
	var next0: Vector2i = u.next_cell()
	var prog0: float = u.move_progress
	var render0: Vector2 = u.render_pos
	t.check(cell0 == Vector2i(3, 2), "после 6 тиков (2 кл/с): клетка (3,2), получено %s" % str(cell0))
	t.check(next0 == Vector2i(4, 2), "следующая клетка (4,2), получено %s" % str(next0))
	t.check(prog0 > 0.1 and prog0 < 0.9, "юнит на середине шага: move_progress=%.2f" % prog0)
	# Новый приказ в ДРУГУЮ цель на середине шага.
	var r2: Dictionary = s.commands.execute(Command.make_move(1, [u.id], Vector2i(9, 5)))
	t.check(bool(r2.get("ok", false)), "новый MOVE к (9,5) принят на середине шага")
	t.check(u.cell == cell0, "cell НЕ откатился: было %s, стало %s" % [str(cell0), str(u.cell)])
	t.check(u.next_cell() == next0, "next_cell НЕ изменился: было %s, стало %s" % [str(next0), str(u.next_cell())])
	t.near(u.move_progress, prog0, 1e-6, "move_progress сохранён: было %.2f, стало %.2f" % [prog0, u.move_progress])
	t.check(not u.path.is_empty() and u.path[0] == next0, "новый путь начинается со старой следующей клетки (4,2)")
	t.check(u.path[u.path.size() - 1] == Vector2i(9, 5), "новый путь ведёт к новой цели (9,5)")
	t.equal(u.order_cell, Vector2i(9, 5), "order_cell == новая цель")
	t.near(u.render_pos.x, render0.x, 1e-6, "render_pos не откатился: было %.2f, стало %.2f" % [render0.x, u.render_pos.x])
	# Следующий тик: позиция только вперёд (не назад).
	s.sim.step(0.1)
	t.check(u.render_pos.x >= render0.x - 1e-6, "после следующего тика render_pos.x не уменьшился (%.2f -> %.2f)" % [render0.x, u.render_pos.x])
	t.check(u.cell == cell0 or u.cell == next0, "клетка — прежняя (3,2) или следующая (4,2), но не предыдущая")
	# Тот же пункт назначения: путь/прогресс не пересчитываются.
	var path_before: Array[Vector2i] = u.path.duplicate()
	var prog_before: float = u.move_progress
	var r3: Dictionary = s.commands.execute(Command.make_move(1, [u.id], Vector2i(9, 5)))
	t.check(bool(r3.get("ok", false)), "повторный MOVE в тот же пункт принят")
	t.equal(u.path, path_before, "повторный MOVE в тот же пункт: путь не изменился")
	t.near(u.move_progress, prog_before, 1e-9, "повторный MOVE в тот же пункт: прогресс не сброшен")
	# Разворот назад: сначала доходим старый шаг вперёд, только потом поворачиваем.
	var cell_mid: Vector2i = u.cell
	var next_mid: Vector2i = u.next_cell()
	var prog_mid: float = u.move_progress
	var render_mid: Vector2 = u.render_pos
	var r4: Dictionary = s.commands.execute(Command.make_move(1, [u.id], Vector2i(1, 2)))
	t.check(bool(r4.get("ok", false)), "разворот MOVE к (1,2) принят")
	t.check(u.cell == cell_mid and u.next_cell() == next_mid, "разворот: cell/next_cell не откатились")
	t.near(u.move_progress, prog_mid, 1e-6, "разворот: move_progress сохранён")
	t.check(u.path[0] == next_mid and u.path[u.path.size() - 1] == Vector2i(1, 2), "разворот: путь [старая следующая клетка, ..., (1,2)]")
	var g: int = 0
	while u.cell != next_mid and g < 5:
		s.sim.step(0.1)
		g += 1
	t.equal(u.cell, next_mid, "разворот: сначала дошёл до старой следующей клетки (не откатился мгновенно)")
	t.check(u.render_pos.x >= render_mid.x - 1e-6, "разворот: render_pos.x не уменьшился до достижения следующей клетки (%.2f -> %.2f)" % [render_mid.x, u.render_pos.x])

	# --- ATTACK на середине шага: _do_attack тоже issue_move -> прогресс сохраняется.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var w2: WorldState = s2.world
	var a2: Unit = _spawn(w2, data, 1, Vector2i(2, 2), {"melee": 1})
	var e2: Unit = _spawn(w2, data, 2, Vector2i(9, 9), {"melee": 1})
	s2.commands.execute(Command.make_move(1, [a2.id], Vector2i(9, 2)))
	s2.sim.run_ticks(6)
	var c2: Vector2i = a2.cell
	var n2: Vector2i = a2.next_cell()
	var p2: float = a2.move_progress
	var r_a: Dictionary = s2.commands.execute(Command.make_attack(1, [a2.id], e2.id))
	t.check(bool(r_a.get("ok", false)), "ATTACK по дальней цели принят (юнит пойдёт к ней)")
	t.check(a2.order_kind == Unit.ORDER_ATTACK, "приказ боя выставлен")
	t.check(a2.cell == c2 and a2.next_cell() == n2, "ATTACK на середине шага: cell/next_cell не откатились")
	t.near(a2.move_progress, p2, 1e-6, "ATTACK на середине шага: move_progress сохранён")

	# --- GATHER на середине шага: _assign_gather -> _send_near -> issue_move -> прогресс сохраняется.
	var s3: GameSession = TestStage5._flat_session(SEED_A)
	var w3: WorldState = s3.world
	var col3: Colony = _give_rich_colony(w3)
	var g3: Unit = _spawn(w3, data, 1, Vector2i(2, 2), {"mining": 1})
	g3.colony_id = col3.id
	var rc: SectorCell = w3.get_sector(0).cell_at_vec(Vector2i(2, 8))
	rc.resource = "wood"
	rc.amount = 20.0
	rc.max_amount = 20.0
	rc.terrain = "forest"
	s3.commands.execute(Command.make_move(1, [g3.id], Vector2i(9, 2)))
	s3.sim.run_ticks(6)
	var c3: Vector2i = g3.cell
	var n3: Vector2i = g3.next_cell()
	var p3: float = g3.move_progress
	var r_g: Dictionary = s3.commands.execute(Command.make_gather(1, [g3.id], Vector2i(2, 8)))
	t.check(bool(r_g.get("ok", false)), "GATHER на середине шага принят")
	t.equal(g3.order_kind, Unit.ORDER_GATHER, "приказ добычи выставлен")
	t.check(g3.cell == c3 and g3.next_cell() == n3, "GATHER на середине шага: cell/next_cell не откатились")
	t.near(g3.move_progress, p3, 1e-6, "GATHER на середине шага: move_progress сохранён")
	t.check(not g3.path.is_empty() and g3.path[0] == n3, "GATHER: новый путь начинается со старой следующей клетки")

	# --- Движущийся юнит не выталкивает стоящих: двое стоят в клетке, третий входит.
	var s4: GameSession = TestStage5._flat_session(SEED_A)
	var w4: WorldState = s4.world
	var st1: Unit = _spawn(w4, data, 1, Vector2i(5, 5))
	var st2: Unit = _spawn(w4, data, 1, Vector2i(5, 5))
	var mover: Unit = _spawn(w4, data, 1, Vector2i(4, 5))
	var r_mv: Dictionary = s4.commands.execute(Command.make_move(1, [mover.id], Vector2i(5, 5)))
	t.check(bool(r_mv.get("ok", false)), "MOVE третьего в занятую (2 юнита) клетку принят")
	var g4: int = 0
	while mover.cell != Vector2i(5, 5) and g4 < 20:
		s4.sim.step(0.1)
		g4 += 1
	t.check(mover.cell == Vector2i(5, 5), "третий вошёл в клетку (лимит 10 соблюдён)")
	t.check(st1.cell == Vector2i(5, 5) and st2.cell == Vector2i(5, 5), "стоящие юниты не вытолкнуты/не сдвинуты")
	var c4: SectorCell = w4.get_sector(0).cell_at_vec(Vector2i(5, 5))
	t.check(c4.unit_ids.has(st1.id) and c4.unit_ids.has(st2.id) and c4.unit_ids.has(mover.id), "в клетке учтены все трое (unit_ids)")
	t.equal(c4.unit_ids.size(), 3, "в клетке ровно 3 юнита")
	t.check(st1.squad_id == 0 and st2.squad_id == 0 and mover.squad_id == 0, "движение не создаёт отряд само по себе")
	# Стоящие продолжают копить счётчик, пришедший — с нуля: группа ждёт его 5 с.
	var g5: int = 0
	while mover.idle_ticks < 49 and g5 < 80 and w4.squads.is_empty():
		s4.sim.step(0.1)
		g5 += 1
	t.check(w4.squads.is_empty(), "пришедший набрал 49 — группа ещё не собрана (стоящие набрали больше)")
	s4.sim.step(0.1)
	t.equal(w4.squads.size(), 1, "пришедший набрал 50 — все трое в автоотряде")
	if w4.squads.size() == 1:
		var sq4: Squad = w4.get_squad(int(w4.squads.keys()[0]))
		t.equal(sq4.size(), 3, "в автоотряде все 3 (стоявшие + пришедший)")
		t.check(sq4.auto_formed, "auto_formed == true")
	return t.finish()


# ---------------------------------------------------------------- 7. ASSIGN_BUILD (ядро ПКМ-стройки)

static func _test_assign_build_core() -> bool:
	var t: MiniTest = MiniTest.new("v17 ПКМ-стройка: ASSIGN_BUILD ядром — 1..10 своих, отряд, footprint 2/6, несколько зданий, ошибки")
	var data: GameData = GameData.get_instance()

	# --- 3 выбранных БЕЗ отряда стоят НА клетке стройки (склад, footprint 2) -> ASSIGN_BUILD, не FORM_SQUAD.
	var s1: GameSession = TestStage5._flat_session(SEED_A)
	var w1: WorldState = s1.world
	var col1: Colony = _give_rich_colony(w1)
	var pos1: Vector2i = _find_place(w1, col1, "warehouse")
	t.check(pos1.x >= 0, "найдено место для склада (fp 2)")
	if pos1.x < 0:
		return t.finish()
	var rb: Dictionary = s1.commands.execute(Command.make_build(1, col1.id, "warehouse", pos1, []))
	t.check(bool(rb.get("ok", false)), "BUILD склада принят (без рабочих)")
	var wh: Building = w1.get_building(int(rb.get("building_id", 0)))
	var tid: int = int(rb.get("task_id", 0))
	t.check(wh != null and not wh.complete and w1.work_tasks.has(tid), "стройплощадка склада и задача созданы")
	if wh == null:
		return t.finish()
	t.equal(wh.footprint, 2, "склад: footprint == 2")
	var occ_ok: bool = true
	for bc: Vector2i in wh.cells:
		var sc: SectorCell = w1.get_sector(0).cell_at_vec(bc)
		if sc == null or sc.occupant_kind != "building" or sc.occupant_id != wh.id:
			occ_ok = false
	t.check(occ_ok, "обе клетки склада помечены occupant=building (ПКМ по любой клетке)")
	# 3 рабочих БЕЗ отряда стоят в клетке стройки (как это бывает в игре).
	var workers: Array[Unit] = _spawn_n(w1, data, 1, pos1, 3, {"construction": 1})
	var wids: Array[int] = _ids(workers)
	t.equal(workers.size(), 3, "3 рабочих стоят на клетке стройки (без отряда)")
	t.check(w1.squads.is_empty(), "до приказа отряда нет")
	var ra: Dictionary = s1.commands.execute(Command.make_assign_build(1, wids, wh.id))
	t.check(bool(ra.get("ok", false)) and int(ra.get("workers", 0)) == 3, "ASSIGN_BUILD: назначены все 3 выбранных (ядро не путает с FORM_SQUAD)")
	var all_build: bool = true
	for wu: Unit in workers:
		if wu.order_kind != Unit.ORDER_BUILD or wu.order_task_id != tid or wu.auto_order:
			all_build = false
	t.check(all_build, "все 3 получили ORDER_BUILD на задачу склада, auto_order=false")
	t.check(w1.squads.is_empty(), "ASSIGN_BUILD не создаёт отряд (автосбор не перехватывает приказ)")
	var task1: WorkTask = w1.work_tasks.get(tid, null) as WorkTask
	s1.sim.run_ticks(30)
	t.check(task1 != null and task1.work_done > 0.0, "стройка идёт: work_done > 0 (%.2f)" % (task1.work_done if task1 != null else -1.0))
	var guard: int = 0
	while not wh.complete and guard < 900:
		s1.sim.step(0.1)
		guard += 1
	t.check(wh.complete, "склад достроен назначенными рабочими (за %d тиков)" % guard)

	# --- Отряд (2 рабочих) по ASSIGN_BUILD; на середине шага — без отката; переназначение на другое здание; отряд остаётся.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var w2: WorldState = s2.world
	var col2: Colony = _give_rich_colony(w2)
	var p_a: Vector2i = _find_place(w2, col2, "warehouse")
	var r_ba: Dictionary = s2.commands.execute(Command.make_build(1, col2.id, "warehouse", p_a, []))
	var b_a: Building = w2.get_building(int(r_ba.get("building_id", 0)))
	var task_a: int = int(r_ba.get("task_id", 0))
	var p_b: Vector2i = _find_place(w2, col2, "farm", [p_a])
	var r_bb: Dictionary = s2.commands.execute(Command.make_build(1, col2.id, "farm", p_b, []))
	t.check(bool(r_ba.get("ok", false)) and bool(r_bb.get("ok", false)), "два здания (склад и ферма) заложены — несколько строек")
	var b_b: Building = w2.get_building(int(r_bb.get("building_id", 0)))
	var task_b: int = int(r_bb.get("task_id", 0))
	t.check(b_a != null and b_b != null and b_a.id != b_b.id and task_a != task_b, "у двух зданий разные id и задачи")
	var wk: Array[Unit] = _spawn_n(w2, data, 1, Vector2i(5, 6), 2, {"construction": 1})
	var r_sq: Dictionary = s2.commands.execute(Command.make_form_squad(1, _ids(wk), "Стройотряд"))
	var sqid: int = int(r_sq.get("squad_id", 0))
	t.check(bool(r_sq.get("ok", false)) and w2.get_squad(sqid) != null, "ручной отряд строителей из 2 создан")
	# Уводим отряд в сторону, чтобы поймать середину шага.
	s2.commands.execute(Command.make_squad_move(1, sqid, Vector2i(9, 6)))
	s2.sim.run_ticks(6)
	var w0: Unit = wk[0]
	var wc0: Vector2i = w0.cell
	var wn0: Vector2i = w0.next_cell()
	var wp0: float = w0.move_progress
	t.check(wp0 > 0.1 and wp0 < 0.9, "отряд на середине шага (move_progress=%.2f)" % wp0)
	var r_ab: Dictionary = s2.commands.execute(Command.make_assign_build(1, _ids(wk), b_a.id))
	t.check(bool(r_ab.get("ok", false)) and int(r_ab.get("workers", 0)) == 2, "ASSIGN_BUILD отряда (2 участника) принят")
	t.check(w0.cell == wc0 and w0.next_cell() == wn0, "ASSIGN_BUILD на середине шага: cell/next_cell не откатились")
	t.near(w0.move_progress, wp0, 1e-6, "ASSIGN_BUILD на середине шага: move_progress сохранён (%.2f)" % wp0)
	var both_build: bool = true
	for wu2: Unit in wk:
		if wu2.order_kind != Unit.ORDER_BUILD or wu2.order_task_id != task_a or wu2.auto_order:
			both_build = false
	t.check(both_build, "оба участника отряда получили ORDER_BUILD на склад")
	t.check(w2.get_squad(sqid) != null and w2.get_squad(sqid).size() == 2, "отряд остаётся после ASSIGN_BUILD (не распущен)")
	t.check(w2.get_squad(sqid).order_kind == "" and not w2.get_squad(sqid).in_combat, "squad.order_kind == '' (работа не в агрегате), in_combat=false")
	t.equal(w0.idle_ticks, 0, "рабочий не копит idle_ticks (ORDER_BUILD не автосбор)")
	guard = 0
	while (task_a == 0 or (w2.work_tasks.get(task_a, null) as WorkTask).work_done <= 0.0) and guard < 400:
		s2.sim.step(0.1)
		guard += 1
	t.check(guard < 400 and (w2.work_tasks.get(task_a, null) as WorkTask).work_done > 0.0, "стройка склада идёт отрядом (work_done > 0 за %d тиков)" % guard)
	# Переназначаем тот же отряд на ферму: приказ меняется на её задачу.
	var r_re: Dictionary = s2.commands.execute(Command.make_assign_build(1, _ids(wk), b_b.id))
	t.check(bool(r_re.get("ok", false)) and int(r_re.get("workers", 0)) == 2, "переназначение отряда на ферму принято")
	var retarget_ok: bool = true
	for wu3: Unit in wk:
		if wu3.order_task_id != task_b or wu3.order_kind != Unit.ORDER_BUILD:
			retarget_ok = false
	t.check(retarget_ok, "оба участника перенацелены на задачу фермы")
	t.check(w2.get_squad(sqid) != null and w2.get_squad(sqid).size() == 2, "отряд остался после переназначения")
	guard = 0
	while (w2.work_tasks.get(task_b, null) as WorkTask).work_done <= 0.0 and guard < 500:
		s2.sim.step(0.1)
		guard += 1
	t.check(guard < 500 and (w2.work_tasks.get(task_b, null) as WorkTask).work_done > 0.0, "ферма строится после переназначения (work_done > 0 за %d тиков)" % guard)

	# --- 6-клеточная ратуша: все клетки footprint = building; ПКМ по крайней клетке (id здания) -> стройка идёт.
	var s3: GameSession = TestStage5._flat_session(SEED_A)
	var w3: WorldState = s3.world
	var col3: Colony = _give_rich_colony(w3)
	var center3: Vector2i = Vector2i(7, 7)
	var th: Building = w3.add_building(col3, "town_hall", 0, center3, 20.0)
	var th_task: WorkTask = w3.add_work_task(WorkTask.CONSTRUCT, col3.id, center3, 20.0, th, 0, 1)
	t.equal(th.cells.size(), 6, "ратуша: 6 клеток footprint")
	t.equal(th.footprint, 6, "ратуша: footprint == 6")
	var cells6_ok: bool = true
	for bc6: Vector2i in th.cells:
		var sc6: SectorCell = w3.get_sector(0).cell_at_vec(bc6)
		if sc6 == null or sc6.occupant_kind != "building" or sc6.occupant_id != th.id:
			cells6_ok = false
	t.check(cells6_ok, "все 6 клеток ратуши помечены occupant=building")
	t.check(not th.complete, "ратуша — стройплощадка (complete=false)")
	var fringe: Vector2i = center3
	for bc7: Vector2i in th.cells:
		if bc7 != center3:
			fringe = bc7
			break
	t.check(fringe != center3, "выбрана крайняя клетка footprint (не центр)")
	var thworkers: Array[Unit] = _spawn_n(w3, data, 1, fringe, 2, {"construction": 1})
	var r_th: Dictionary = s3.commands.execute(Command.make_assign_build(1, _ids(thworkers), th.id))
	t.check(bool(r_th.get("ok", false)) and int(r_th.get("workers", 0)) == 2, "ASSIGN_BUILD ратуши по клетке footprint (id здания) принят для 2")
	var th_orders_ok: bool = true
	for tw: Unit in thworkers:
		if tw.order_kind != Unit.ORDER_BUILD or tw.order_task_id != th_task.id:
			th_orders_ok = false
	t.check(th_orders_ok, "рабочие получили ORDER_BUILD на задачу ратуши (6 клеток)")
	guard = 0
	while th_task.work_done <= 0.0 and guard < 400:
		s3.sim.step(0.1)
		guard += 1
	t.check(guard < 400 and th_task.work_done > 0.0, "6-клеточная стройка идёт (work_done > 0 за %d тиков)" % guard)

	# --- Бой -> ASSIGN_BUILD: выводит из дуэли; отряд остаётся; стройка стартует.
	var s4: GameSession = TestStage5._flat_session(SEED_A)
	var w4: WorldState = s4.world
	var col4: Colony = _give_rich_colony(w4)
	var p4: Vector2i = _find_place(w4, col4, "warehouse")
	var rb4: Dictionary = s4.commands.execute(Command.make_build(1, col4.id, "warehouse", p4, []))
	var b4: Building = w4.get_building(int(rb4.get("building_id", 0)))
	var task4: int = int(rb4.get("task_id", 0))
	var fighters: Array[Unit] = _spawn_n(w4, data, 1, Vector2i(4, 4), 2, {"construction": 1, "melee": 1})
	var enemy4: Unit = _spawn(w4, data, 2, Vector2i(5, 4), {"melee": 1})
	var fsid: int = int(s4.commands.execute(Command.make_form_squad(1, _ids(fighters))).get("squad_id", 0))
	s4.commands.execute(Command.make_squad_attack(1, fsid, enemy4.id))
	s4.sim.step(0.1)
	t.check(not w4.duels.is_empty() and w4.get_squad(fsid).in_combat, "стройотряд в бою: дуэль идёт, in_combat")
	var r_ab4: Dictionary = s4.commands.execute(Command.make_assign_build(1, _ids(fighters), b4.id))
	t.check(bool(r_ab4.get("ok", false)) and int(r_ab4.get("workers", 0)) == 2, "ASSIGN_BUILD в бою принят для обоих")
	t.check(w4.duels.is_empty(), "ASSIGN_BUILD вывел бойцов из дуэли (отступление к стройке)")
	t.check(not fighters[0].in_combat and not fighters[1].in_combat and not w4.get_squad(fsid).in_combat, "in_combat сброшен у бойцов и отряда")
	t.check(w4.get_squad(fsid) != null and w4.get_squad(fsid).size() == 2, "отряд остаётся после ASSIGN_BUILD в бою")
	t.check(fighters[0].order_kind == Unit.ORDER_BUILD and fighters[0].order_task_id == task4, "боец получил ORDER_BUILD после выхода из боя")
	guard = 0
	while guard < 400 and (w4.work_tasks.get(task4, null) as WorkTask).work_done <= 0.0:
		s4.sim.step(0.1)
		guard += 1
	t.check(guard < 400 and (w4.work_tasks.get(task4, null) as WorkTask).work_done > 0.0, "после боя стройка идёт (work_done > 0 за %d тиков)" % guard)

	# --- Отказы ASSIGN_BUILD (ядро): готовое, чужое, нет задачи, нет/чужие юниты, нет навыка.
	var s5: GameSession = TestStage5._flat_session(SEED_A)
	var w5: WorldState = s5.world
	var col5: Colony = _give_rich_colony(w5)
	var done_b: Building = w5.add_building(col5, "house", 0, Vector2i(8, 8), 0.0)
	t.check(done_b.complete, "готовый дом создан (complete=true)")
	var good_worker: Unit = _spawn(w5, data, 1, Vector2i(3, 3), {"construction": 1})
	var r_done: Dictionary = s5.commands.execute(Command.make_assign_build(1, [good_worker.id], done_b.id))
	t.equal(String(r_done.get("reason", "")), "already built", "ASSIGN_BUILD по готовому зданию -> 'already built' (ПКМ должен вести на рецепт, не стройку)")
	var p5: Vector2i = _find_place(w5, col5, "warehouse")
	var rb5: Dictionary = s5.commands.execute(Command.make_build(1, col5.id, "warehouse", p5, []))
	var b5: Building = w5.get_building(int(rb5.get("building_id", 0)))
	t.check(b5 != null and not b5.complete, "склад-стройплощадка для отказов создан")
	var r_foreign: Dictionary = s5.commands.execute(Command.make_assign_build(2, [], b5.id))
	t.equal(String(r_foreign.get("reason", "")), "not_owner", "ASSIGN_BUILD чужого здания -> 'not_owner'")
	var r_nounits: Dictionary = s5.commands.execute(Command.make_assign_build(1, [], b5.id))
	t.equal(String(r_nounits.get("reason", "")), "not_owner", "ASSIGN_BUILD без юнитов -> 'not_owner'")
	var r_foreign_unit: Dictionary = s5.commands.execute(Command.make_assign_build(1, [999999], b5.id))
	t.equal(String(r_foreign_unit.get("reason", "")), "not_owner", "ASSIGN_BUILD с несуществующим/чужим юнитом -> 'not_owner'")
	var lazy: Unit = _spawn(w5, data, 1, Vector2i(3, 4), {"construction": 0})
	var r_skill: Dictionary = s5.commands.execute(Command.make_assign_build(1, [lazy.id], b5.id))
	t.check(String(r_skill.get("reason", "")).begins_with("skill_too_low: construction 0 < 1"), "ASSIGN_BUILD без навыка стройки -> 'skill_too_low: construction 0 < 1' (получено '%s')" % String(r_skill.get("reason", "")))
	var r_good: Dictionary = s5.commands.execute(Command.make_assign_build(1, [good_worker.id], b5.id))
	t.check(bool(r_good.get("ok", false)) and int(r_good.get("workers", 0)) == 1, "ASSIGN_BUILD одного подходящего рабочего принят (1..10 своих)")
	# without-task building: add a new building without task
	var notask_b: Building = w5.add_building(col5, "workshop", 0, Vector2i(9, 3), 20.0)
	var r_nt: Dictionary = s5.commands.execute(Command.make_assign_build(1, [good_worker.id], notask_b.id))
	t.equal(String(r_nt.get("reason", "")), "no build task", "ASSIGN_BUILD здания без CONSTRUCT-задачи -> 'no build task'")
	return t.finish()
