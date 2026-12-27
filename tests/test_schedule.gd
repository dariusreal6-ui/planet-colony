class_name TestSchedule
extends RefCounted
## Тесты этапа A (управление колонистами, ядро): данные расписания и приоритетов,
## поля Unit (schedule, priorities, имя/пол/возраст), сериализация round-trip,
## команды SET_PRIORITY / SET_SCHEDULE и причины отказа.
##
## Проверяется только ядро (без интерфейса): данные из data/*.json, состояние мира
## и слой команд через CommandProcessor. Скриншоты и UI — этапы D–E.

static func run_all() -> bool:
	var ok: bool = true
	ok = _test_data() and ok
	ok = _test_defaults() and ok
	ok = _test_set_priority() and ok
	ok = _test_set_schedule() and ok
	ok = _test_serialization() and ok
	ok = _test_hash_and_determinism() and ok
	return ok


# ---------------------------------------------------------------- 1. Данные

static func _test_data() -> bool:
	var t: MiniTest = MiniTest.new("Расписание и приоритеты: данные")
	var data: GameData = GameData.get_instance()

	# --- Блоки расписания: 4 блока, у каждого цвет ---
	var blocks: Array[String] = data.schedule_block_ids()
	t.equal(blocks.size(), 4, "блоков расписания 4 (sleep, work, rest, free)")
	for b: String in [Unit.BLOCK_SLEEP, Unit.BLOCK_WORK, Unit.BLOCK_REST, Unit.BLOCK_FREE]:
		t.check(data.has_schedule_block(b), "блок расписания есть: " + b)
		var e: Dictionary = data.schedule_block(b)
		t.check(String(e.get("title", "")) != "", "у блока %s есть заглавие" % b)
		t.check(e.has("color") and (e.get("color", []) as Array).size() >= 3, "у блока %s есть цвет (3 канала)" % b)
		t.check(String(e.get("color_key", "")) != "", "у блока %s указан color_key из visual.json" % b)

	# --- Минимум сна ---
	t.check(data.min_sleep_hours_per_day() > 0, "min_sleep_hours_per_day > 0")
	t.equal(data.schedule_hours_per_day(), 24, "в сутках 24 часа")

	# --- Шаблоны: будний день и выходной, по 24 часа, все блоки из списка ---
	var kinds: Array[String] = data.day_kind_ids()
	t.check(kinds.has(Unit.DAY_KIND_WEEKDAY), "есть вид дня weekday")
	t.check(kinds.has(Unit.DAY_KIND_WEEKEND), "есть вид дня weekend")
	t.equal(data.weekend_weekday_index(), 6, "выходной — день недели 6 (воскресенье)")
	for kind: String in kinds:
		var tpl: Array[String] = data.day_kind_template(kind)
		t.equal(tpl.size(), 24, "шаблон %s: 24 часа" % kind)
		var valid: bool = true
		for b: String in tpl:
			if not data.has_schedule_block(b):
				valid = false
		t.check(valid, "шаблон %s: все блоки из data/schedule.json" % kind)
		var sleep: int = 0
		for b2: String in tpl:
			if b2 == Unit.BLOCK_SLEEP:
				sleep += 1
		t.check(sleep >= data.min_sleep_hours_per_day(), "шаблон %s: часов сна %d >= минимума %d" % [kind, sleep, data.min_sleep_hours_per_day()])

	# --- Виды работ: 12 штук (10 базовых + сбор ягод и охота), default 0, диапазон 1..4 ---
	var works: Array[String] = data.work_type_ids()
	t.equal(works.size(), 12, "видов работ 12")
	for w: String in ["mining", "construction", "cooking", "plants", "animals", "crafting", "research", "medicine", "haul", "clean", "foraging", "hunting"]:
		t.check(works.has(w), "вид работы есть: " + w)
	t.equal(data.work_priority_default(), 0, "приоритет по умолчанию — 0 (выключено)")
	t.equal(data.work_priority_min(), 1, "минимальный приоритет 1")
	t.equal(data.work_priority_max(), 4, "максимальный приоритет 4")
	t.check(data.is_valid_priority(0), "0 (выключено) — допустимый приоритет")
	for v: int in [1, 2, 3, 4]:
		t.check(data.is_valid_priority(v), "приоритет %d допустим" % v)
	t.check(not data.is_valid_priority(5), "приоритет 5 недопустим")
	t.check(not data.is_valid_priority(-1), "приоритет -1 недопустим")

	# --- requires по навыку: навык есть в skills.json ---
	var skill_ids: Array = data.skill_ids()
	var all_skills_exist: bool = true
	for w2: String in works:
		var req: Dictionary = data.work_type_requires(w2)
		var sk: String = String(req.get("skill", ""))
		if sk == "" or not skill_ids.has(sk):
			all_skills_exist = false
		if int(req.get("min_level", 0)) < 1:
			all_skills_exist = false
	t.check(all_skills_exist, "у каждого вида работы requires с навыком из skills.json и min_level >= 1")

	# --- Навыки из recipes.json покрыты видами работ ---
	var recipe_skills_ok: bool = true
	for rid: String in data.recipe_ids():
		var rsk: String = data.requires_skill(data.recipe_entry(rid))
		if rsk == "":
			continue
		var covered: bool = false
		for w3: String in works:
			if String(data.work_type_requires(w3).get("skill", "")) == rsk:
				covered = true
		if not covered:
			recipe_skills_ok = false
	t.check(recipe_skills_ok, "навыки рецептов (plants, crafting, intellectual) покрыты видами работ")

	# --- Имена: пул по полу ---
	t.check(data.names_for_gender("male").size() >= 8, "пул мужских имён заполнен")
	t.check(data.names_for_gender("female").size() >= 8, "пул женских имён заполнен")

	# --- colonists.json: стартовые профили пол/возраст ---
	var entry: Dictionary = data.colonist_entry("settler")
	var profiles: Array = entry.get("profiles", []) as Array
	t.check(profiles.size() >= 3, "в colonists.json есть стартовые профили (пол, возраст)")
	var prof_ok: bool = true
	for p: Variant in profiles:
		var pd: Dictionary = p as Dictionary
		if String(pd.get("gender", "")) == "" or int(pd.get("age", 0)) <= 0:
			prof_ok = false
	t.check(prof_ok, "у каждого стартового профиля есть пол и возраст")
	return t.finish()


# ---------------------------------------------------------------- 2. Значения по умолчанию

static func _test_defaults() -> bool:
	var t: MiniTest = MiniTest.new("Колонист: расписание, приоритеты, профиль по умолчанию")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	TestStage5._give_colony(w)
	var u: Unit = w.spawn_colonist(1, 0, Vector2i(3, 3), data)

	t.check(u != null, "колонист создан")
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 0).length() > 0, true, "расписание weekday заполнено")
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKEND, 0).length() > 0, true, "расписание weekend заполнено")
	t.equal((u.schedule.get(Unit.DAY_KIND_WEEKDAY, []) as Array).size(), 24, "в расписании weekday 24 часа")
	t.equal((u.schedule.get(Unit.DAY_KIND_WEEKEND, []) as Array).size(), 24, "в расписании weekend 24 часа")

	var all_zero: bool = true
	for wt: String in data.work_type_ids():
		if u.priority_of(wt) != 0:
			all_zero = false
	t.check(all_zero, "все приоритеты работ по умолчанию — 0 (выключено)")

	t.check(u.name != "", "у колониста есть имя")
	t.check(u.gender == "male" or u.gender == "female", "пол — male или female")
	t.check(u.age >= 18 and u.age <= 40, "возраст в диапазоне colonists.json age_range")

	# --- Детерминизм профиля: два одинаковых мира -> одинаковые имя/пол/возраст ---
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	TestStage5._give_colony(w2)
	var u2: Unit = w2.spawn_colonist(1, 0, Vector2i(3, 3), data)
	t.equal(u2.name, u.name, "имя колониста детерминировано (тот же seed и id)")
	t.equal(u2.gender, u.gender, "пол детерминирован")
	t.equal(u2.age, u.age, "возраст детерминирован")

	# --- Часы суток и вид дня: только целые вычисления ---
	t.equal(Unit.hour_of_day(0, data), 0, "тик 0 -> час 0")
	t.equal(Unit.hour_of_day(data.ticks_per_day() / 24, data), 1, "через 1/24 суток -> час 1")
	var tpd: int = data.ticks_per_day()
	t.equal(Unit.hour_of_day(tpd - 1, data), 23, "последний тик суток -> час 23")
	t.equal(Unit.hour_of_day(tpd, data), 0, "новые сутки -> час 0")
	t.equal(Unit.day_kind_at(0, data), Unit.DAY_KIND_WEEKDAY, "день 0 — будний")
	var weekend_tick: int = tpd * data.weekend_weekday_index()
	t.equal(Unit.day_kind_at(weekend_tick, data), Unit.DAY_KIND_WEEKEND, "день недели 6 — выходной")
	t.equal(Unit.day_kind_at(tpd * (data.weekend_weekday_index() + 1), data), Unit.DAY_KIND_WEEKDAY, "следующий после выходного — будний")
	return t.finish()


# ---------------------------------------------------------------- 3. SET_PRIORITY

static func _test_set_priority() -> bool:
	var t: MiniTest = MiniTest.new("SET_PRIORITY: применение и отказы")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var cmds: CommandProcessor = session.commands
	TestStage5._give_colony(w)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"mining": 2})

	# --- Успех: приоритет 1..4 ---
	var r: Dictionary = cmds.execute(Command.make_set_priority(1, u.id, "mining", 2))
	t.check(bool(r.get("ok", false)), "SET_PRIORITY(2) выполнена")
	t.equal(u.priority_of("mining"), 2, "приоритет mining стал 2")
	var r_max: Dictionary = cmds.execute(Command.make_set_priority(1, u.id, "mining", 4))
	t.check(bool(r_max.get("ok", false)), "SET_PRIORITY(4) выполнена")
	t.equal(u.priority_of("mining"), 4, "приоритет mining стал 4")
	var r_off: Dictionary = cmds.execute(Command.make_set_priority(1, u.id, "mining", 0))
	t.check(bool(r_off.get("ok", false)), "SET_PRIORITY(0) (выключено) выполнена")
	t.equal(u.priority_of("mining"), 0, "приоритет mining сброшен в 0")

	# --- Отказ: значение вне диапазона ---
	var bad: Dictionary = cmds.execute(Command.make_set_priority(1, u.id, "mining", 5))
	t.check(not bool(bad.get("ok", true)), "SET_PRIORITY(5) отклонена")
	t.check(String(bad.get("reason", "")).begins_with("bad_priority"), "причина bad_priority: ... (получено: " + String(bad.get("reason", "")) + ")")
	t.equal(u.priority_of("mining"), 0, "после отказа приоритет не изменился")
	var bad_neg: Dictionary = cmds.execute(Command.make_set_priority(1, u.id, "mining", -1))
	t.check(not bool(bad_neg.get("ok", true)), "SET_PRIORITY(-1) отклонена")
	t.check(String(bad_neg.get("reason", "")) != "", "отказ -1 с причиной")

	# --- Отказ: неизвестный вид работы ---
	var unknown: Dictionary = cmds.execute(Command.make_set_priority(1, u.id, "dancing", 1))
	t.check(not bool(unknown.get("ok", true)), "неизвестный вид работы отклонён")
	t.check(String(unknown.get("reason", "")).begins_with("unknown work type"), "причина unknown work type: ...")

	# --- Отказ: not_owner ---
	var other: Unit = TestStage5._spawn(data, w, 2, Vector2i(4, 4), {"mining": 2})
	var foreign: Dictionary = cmds.execute(Command.make_set_priority(1, other.id, "mining", 1))
	t.check(not bool(foreign.get("ok", true)), "чужой колонист отклонён")
	t.equal(String(foreign.get("reason", "")), "not_owner", "причина not_owner")
	t.equal(other.priority_of("mining"), 0, "приоритет чужого колониста не изменился")

	# --- Отказ: нет такого колониста ---
	var ghost: Dictionary = cmds.execute(Command.make_set_priority(1, 9999, "mining", 1))
	t.check(not bool(ghost.get("ok", true)), "несуществующий колонист отклонён")
	t.check(String(ghost.get("reason", "")) != "", "отказ несуществующего колониста с причиной")

	# --- Отказ: правило уровня 0 (skill_too_low) ---
	var weak: Unit = TestStage5._spawn(data, w, 1, Vector2i(5, 5), {})
	var low: Dictionary = cmds.execute(Command.make_set_priority(1, weak.id, "mining", 1))
	t.check(not bool(low.get("ok", true)), "включить mining при навыке 0 нельзя")
	t.equal(String(low.get("reason", "")), "skill_too_low: mining 0 < 1", "причина skill_too_low: mining 0 < 1")
	t.equal(weak.priority_of("mining"), 0, "приоритет не изменился после skill_too_low")
	# Выключить (0) можно всегда — даже при навыке 0.
	var off_low: Dictionary = cmds.execute(Command.make_set_priority(1, weak.id, "mining", 0))
	t.check(bool(off_low.get("ok", false)), "выключить работу (0) можно при любом навыке")

	# --- Отказ: late_command (команда с execute_tick в прошлом) ---
	session.step_ticks(5)
	var late: Command = Command.make_set_priority(1, u.id, "mining", 3)
	late.issued_tick = 1
	late.execute_tick = 2
	late.seq = w.next_command_seq
	w.next_command_seq += 1
	w.command_queue.add(late)
	session.sim.step(0.1)
	t.equal(String(cmds.results[cmds.results.size() - 1].get("reason", "")), "late_command", "опоздавшая SET_PRIORITY -> late_command")
	t.equal(u.priority_of("mining"), 0, "опоздавшая команда не применена")
	return t.finish()


# ---------------------------------------------------------------- 4. SET_SCHEDULE

static func _test_set_schedule() -> bool:
	var t: MiniTest = MiniTest.new("SET_SCHEDULE: применение и отказы")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var cmds: CommandProcessor = session.commands
	TestStage5._give_colony(w)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"mining": 1})

	# --- Успех: заменить блок ---
	var before: String = u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 18)
	var new_block: String = Unit.BLOCK_REST if before != Unit.BLOCK_REST else Unit.BLOCK_FREE
	var r: Dictionary = cmds.execute(Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKDAY, 18, new_block))
	t.check(bool(r.get("ok", false)), "SET_SCHEDULE(weekday, 18, %s) выполнена" % new_block)
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 18), new_block, "блок в час 18 изменился")

	# --- Отказ: неизвестный блок ---
	var bad_block: Dictionary = cmds.execute(Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKDAY, 18, "party"))
	t.check(not bool(bad_block.get("ok", true)), "неизвестный блок отклонён")
	t.check(String(bad_block.get("reason", "")).begins_with("unknown block"), "причина unknown block: ...")

	# --- Отказ: час вне суток ---
	var bad_hour: Dictionary = cmds.execute(Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKDAY, 24, Unit.BLOCK_REST))
	t.check(not bool(bad_hour.get("ok", true)), "час 24 отклонён")
	t.check(String(bad_hour.get("reason", "")).begins_with("bad_hour"), "причина bad_hour: ...")
	var bad_hour2: Dictionary = cmds.execute(Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKDAY, -1, Unit.BLOCK_REST))
	t.check(not bool(bad_hour2.get("ok", true)), "час -1 отклонён")

	# --- Отказ: неизвестный вид дня ---
	var bad_kind: Dictionary = cmds.execute(Command.make_set_schedule(1, u.id, "holiday", 18, Unit.BLOCK_REST))
	t.check(not bool(bad_kind.get("ok", true)), "неизвестный вид дня отклонён")
	t.check(String(bad_kind.get("reason", "")).begins_with("unknown day kind"), "причина unknown day kind: ...")

	# --- Отказ: not_owner ---
	var other: Unit = TestStage5._spawn(data, w, 2, Vector2i(4, 4), {"mining": 1})
	var foreign: Dictionary = cmds.execute(Command.make_set_schedule(1, other.id, Unit.DAY_KIND_WEEKDAY, 18, Unit.BLOCK_REST))
	t.check(not bool(foreign.get("ok", true)), "чужой колонист отклонён")
	t.equal(String(foreign.get("reason", "")), "not_owner", "причина not_owner")

	# --- Отказ: сон ниже минимума ---
	var min_sleep: int = data.min_sleep_hours_per_day()
	# Сбрасываем расписание в шаблон, чтобы не зависеть от предыдущих правок.
	u.schedule = Unit.default_schedule(data)
	var sleep_total: int = u.sleep_hours(Unit.DAY_KIND_WEEKDAY)
	t.check(sleep_total >= min_sleep, "в шаблоне weekday сна не меньше минимума")
	var changed: int = 0
	while u.sleep_hours(Unit.DAY_KIND_WEEKDAY) > min_sleep:
		var hour: int = -1
		for h: int in range(24):
			if u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, h) == Unit.BLOCK_SLEEP:
				hour = h
				break
		if hour < 0:
			break
		var rr: Dictionary = cmds.execute(Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKDAY, hour, Unit.BLOCK_WORK))
		if bool(rr.get("ok", false)):
			changed += 1
		else:
			break
	t.check(changed > 0, "снижение сна до минимума разрешено (%d часов)" % changed)
	t.equal(u.sleep_hours(Unit.DAY_KIND_WEEKDAY), min_sleep, "осталось ровно min_sleep_hours_per_day часов сна")
	# Ещё одна замена сна на работу -> отказ.
	var sleep_hour: int = -1
	for h2: int in range(24):
		if u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, h2) == Unit.BLOCK_SLEEP:
			sleep_hour = h2
			break
	t.check(sleep_hour >= 0, "нашли час сна для проверки отказа")
	var below: Dictionary = cmds.execute(Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKDAY, sleep_hour, Unit.BLOCK_WORK))
	t.check(not bool(below.get("ok", true)), "замена последнего часа сна на работу отклонена")
	t.check(String(below.get("reason", "")).begins_with("sleep_below_min"), "причина sleep_below_min: ... (получено: " + String(below.get("reason", "")) + ")")
	t.equal(u.sleep_hours(Unit.DAY_KIND_WEEKDAY), min_sleep, "число часов сна не изменилось после отказа")

	# --- Выходной: минимум сна применяется и к нему ---
	u.schedule = Unit.default_schedule(data)
	var rest_ok: bool = true
	var guard: int = 0
	while u.sleep_hours(Unit.DAY_KIND_WEEKEND) > min_sleep and guard < 32:
		guard += 1
		var h3: int = -1
		for h: int in range(24):
			if u.schedule_block_at(Unit.DAY_KIND_WEEKEND, h) == Unit.BLOCK_SLEEP:
				h3 = h
				break
		if h3 < 0:
			break
		var r2: Dictionary = cmds.execute(Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKEND, h3, Unit.BLOCK_FREE))
		if not bool(r2.get("ok", false)):
			rest_ok = false
			break
	t.check(rest_ok, "выходной: сон можно снизить до минимума")
	t.equal(u.sleep_hours(Unit.DAY_KIND_WEEKEND), min_sleep, "выходной: осталось ровно min_sleep_hours_per_day часов сна")

	# --- late_command ---
	session.step_ticks(5)
	var late: Command = Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKDAY, 18, Unit.BLOCK_WORK)
	late.issued_tick = 1
	late.execute_tick = 2
	late.seq = w.next_command_seq
	w.next_command_seq += 1
	w.command_queue.add(late)
	session.sim.step(0.1)
	t.equal(String(cmds.results[cmds.results.size() - 1].get("reason", "")), "late_command", "опоздавшая SET_SCHEDULE -> late_command")
	return t.finish()


# ---------------------------------------------------------------- 5. Сериализация

static func _test_serialization() -> bool:
	var t: MiniTest = MiniTest.new("Сериализация колониста: round-trip")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	TestStage5._give_colony(w)
	var u: Unit = w.spawn_colonist(1, 0, Vector2i(3, 3), data)
	u.priorities["mining"] = 3
	u.schedule[Unit.DAY_KIND_WEEKDAY][18] = Unit.BLOCK_REST
	u.name = "Проверочный"
	u.gender = "female"
	u.age = 33
	u.skill_xp = {"mining": 12.5}

	var d: Dictionary = u.to_dict()
	var copy: Unit = Unit.new()
	copy.from_dict(d)

	t.equal(copy.id, u.id, "id совпал")
	t.equal(copy.owner, u.owner, "owner совпал")
	t.equal(copy.type_id, u.type_id, "type_id совпал")
	t.equal(copy.cell, u.cell, "клетка совпала")
	t.near(copy.hp, u.hp, 1e-9, "hp совпал")
	t.near(copy.satiety, u.satiety, 1e-9, "сытость совпала")
	t.equal(copy.name, u.name, "имя совпало")
	t.equal(copy.gender, u.gender, "пол совпал")
	t.equal(copy.age, u.age, "возраст совпал")
	t.equal(copy.priorities, u.priorities, "приоритеты совпали")
	t.equal(copy.schedule, u.schedule, "расписание совпало")
	t.equal(copy.skills, u.skills, "навыки совпали")
	t.near(copy.skill_xp_of("mining"), 12.5, 1e-9, "опыт навыка совпал")
	t.equal(WorldState.canonical(copy.to_dict()), WorldState.canonical(d), "to_dict после from_dict совпадает канонически")
	t.equal(copy.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 18), Unit.BLOCK_REST, "блок расписания читается у копии")
	t.equal(copy.priority_of("mining"), 3, "приоритет читается у копии")
	return t.finish()


# ---------------------------------------------------------------- 6. Хеш и детерминизм

static func _test_hash_and_determinism() -> bool:
	var t: MiniTest = MiniTest.new("Хеш состояния: приоритеты и расписание")
	var data: GameData = GameData.get_instance()

	# --- SET_PRIORITY меняет state_hash ---
	var s: GameSession = TestStage5._flat_session()
	var w: WorldState = s.world
	TestStage5._give_colony(w)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"mining": 2})
	var h0: int = w.state_hash()
	s.commands.enqueue(Command.make_set_priority(1, u.id, "mining", 2))
	s.step_ticks(4)
	var h1: int = w.state_hash()
	t.check(h1 != h0, "SET_PRIORITY меняет state_hash")
	t.equal(u.priority_of("mining"), 2, "приоритет применён через очередь команд")

	# --- Повтор той же команды не меняет состояние и хеш ---
	# Повтор даём через execute() (немедленно): постановка в очередь увеличила бы
	# next_command_seq, а он входит в state_hash и меняет хеш сам по себе.
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	TestStage5._give_colony(w2)
	var u2: Unit = TestStage5._spawn(data, w2, 1, Vector2i(3, 3), {"mining": 2})
	s2.commands.enqueue(Command.make_set_priority(1, u2.id, "mining", 2))
	s2.step_ticks(4)
	var h2: int = w2.state_hash()
	var again: Dictionary = s2.commands.execute(Command.make_set_priority(1, u2.id, "mining", 2))
	t.check(bool(again.get("ok", false)), "повторная SET_PRIORITY с тем же значением выполняется")
	t.equal(w2.state_hash(), h2, "повтор той же SET_PRIORITY не меняет state_hash")
	t.equal(u2.priority_of("mining"), 2, "приоритет тот же после повтора")
	# Контрольная сессия: одна команда на старте, 8 тиков без повтора -> тот же хеш на тике 8.
	var s3: GameSession = TestStage5._flat_session()
	var w3: WorldState = s3.world
	TestStage5._give_colony(w3)
	var u3: Unit = TestStage5._spawn(data, w3, 1, Vector2i(3, 3), {"mining": 2})
	s3.commands.enqueue(Command.make_set_priority(1, u3.id, "mining", 2))
	s3.step_ticks(8)
	s2.step_ticks(4)
	t.equal(w2.state_hash(), w3.state_hash(), "повтор SET_PRIORITY не меняет хеш на том же тике (контроль: 8 тиков с одной командой)")

	# --- SET_SCHEDULE меняет state_hash ---
	var s4: GameSession = TestStage5._flat_session()
	var w4: WorldState = s4.world
	TestStage5._give_colony(w4)
	var u4: Unit = TestStage5._spawn(data, w4, 1, Vector2i(3, 3), {"mining": 2})
	var h4: int = w4.state_hash()
	s4.commands.enqueue(Command.make_set_schedule(1, u4.id, Unit.DAY_KIND_WEEKDAY, 18, Unit.BLOCK_REST))
	s4.step_ticks(4)
	t.check(w4.state_hash() != h4, "SET_SCHEDULE меняет state_hash")
	t.equal(u4.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 18), Unit.BLOCK_REST, "блок расписания применён через очередь команд")

	# --- Детерминизм: одинаковый seed и одинаковые команды -> одинаковый хеш ---
	var a: GameSession = TestStage5._flat_session(20261225)
	var b: GameSession = TestStage5._flat_session(20261225)
	for sess: GameSession in [a, b]:
		TestStage5._give_colony(sess.world)
		var uu: Unit = TestStage5._spawn(data, sess.world, 1, Vector2i(3, 3), {"mining": 2})
		sess.commands.enqueue(Command.make_set_priority(1, uu.id, "mining", 3))
		sess.commands.enqueue(Command.make_set_schedule(1, uu.id, Unit.DAY_KIND_WEEKDAY, 18, Unit.BLOCK_REST))
		sess.step_ticks(30)
	t.equal(a.state_hash(), b.state_hash(), "одинаковый seed и команды -> одинаковый state_hash через 30 тиков")
	return t.finish()
