class_name TestFatigue
extends RefCounted
## v17: сон без обязательных 6 часов + усталость (sleep_debt): накопление без сна,
## восстановление во сне/отдыхе, штрафы work_speed и joy_target, 0 ч сна разрешено,
## save/load/state_hash.

const SEED_A: int = 20261225


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_zero_sleep_allowed() and ok
	ok = _test_debt_growth_and_penalties() and ok
	ok = _test_sleep_rest_recovery() and ok
	ok = _test_serialization_and_hash() and ok
	return ok


static func _awake_ticks(session: GameSession, u: Unit, ticks: int) -> void:
	var w: WorldState = session.world
	for i: int in range(ticks):
		u.satiety = 1.0
		u.hp = u.max_hp
		session.sim.needs.tick(w, 0.1)


# ---------------------------------------------------------------- 1. 0 часов сна разрешено

static func _test_zero_sleep_allowed() -> bool:
	var t: MiniTest = MiniTest.new("Сон: min_sleep_hours_per_day == 0, 0 часов сна/без сна разрешены")
	var data: GameData = GameData.get_instance()
	t.equal(data.min_sleep_hours_per_day(), 0, "data/schedule.json: min_sleep_hours_per_day == 0")
	t.near(float((data.schedule_cfg().get("fatigue", {}) as Dictionary).get("awake_per_hour", 0.0)), 0.05, 1e-9, "schedule.fatigue.awake_per_hour == 0.05")
	t.near(float((data.schedule_cfg().get("fatigue", {}) as Dictionary).get("sleep_per_hour", 0.0)), 0.14, 1e-9, "schedule.fatigue.sleep_per_hour == 0.14")
	var session: GameSession = GameSession.new(SEED_A, data, [])
	var w: WorldState = session.world
	var u: Unit = w.units_of(1)[0]
	t.check(u.sleep_hours(Unit.DAY_KIND_WEEKDAY) > 0, "в шаблоне по умолчанию ещё есть часы сна (%d)" % u.sleep_hours(Unit.DAY_KIND_WEEKDAY))
	var all_ok: bool = true
	var reasons: Array[String] = []
	var changed: int = 0
	for h: int in range(24):
		if u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, h) != Unit.BLOCK_SLEEP:
			continue
		var r: Dictionary = session.commands.execute(Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKDAY, h, Unit.BLOCK_WORK))
		if bool(r.get("ok", false)):
			changed += 1
		else:
			all_ok = false
			reasons.append(String(r.get("reason", "")))
	t.check(all_ok and changed > 0, "все часы сна можно заменить работой (%d), отказов нет: %s" % [changed, ",".join(reasons)])
	t.equal(u.sleep_hours(Unit.DAY_KIND_WEEKDAY), 0, "расписание с 0 часов сна принято")
	# Ещё одна команда в будний день по-прежнему работает (никакого sleep_below_min).
	var again: Dictionary = session.commands.execute(Command.make_set_schedule(1, u.id, Unit.DAY_KIND_WEEKDAY, 0, Unit.BLOCK_WORK))
	t.check(bool(again.get("ok", false)), "после 0 часов сна команда расписания не блокируется (%s)" % String(again.get("reason", "")))
	t.check(not String(again.get("reason", "")).begins_with("sleep_below_min"), "reason не sleep_below_min")
	# Выходной: тоже можно убрать весь сон.
	var u2: Unit = w.units_of(1)[1]
	var wk_ok: bool = true
	for h2: int in range(24):
		if u2.schedule_block_at(Unit.DAY_KIND_WEEKEND, h2) != Unit.BLOCK_SLEEP:
			continue
		var r2: Dictionary = session.commands.execute(Command.make_set_schedule(1, u2.id, Unit.DAY_KIND_WEEKEND, h2, Unit.BLOCK_FREE))
		if not bool(r2.get("ok", false)):
			wk_ok = false
	t.check(wk_ok, "выходной: все часы сна можно заменить (0 ч)")
	t.equal(u2.sleep_hours(Unit.DAY_KIND_WEEKEND), 0, "выходной: 0 часов сна принято")
	return t.finish()


# ---------------------------------------------------------------- 2. Рост долга и штрафы

static func _test_debt_growth_and_penalties() -> bool:
	var t: MiniTest = MiniTest.new("Усталость: без сна debt растёт, work_speed и joy_target падают")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(5, 5), {"mining": 1})
	u.order_kind = Unit.ORDER_NONE
	var ws0: float = float(u.stats(data).get("work_speed", 0.0))
	t.near(ws0, 1.0, 1e-6, "debt=0: work_speed базовый (1.0, как раньше)")
	t.near(u.fatigue_work_mult(data), 1.0, 1e-9, "debt=0: fatigue_work_mult == 1.0")
	t.near(u.fatigue_joy_penalty(data), 0.0, 1e-9, "debt=0: fatigue_joy_penalty == 0.0")
	# 8 часов бодрствования (v18: 1 час = 4800/24 = 200 тиков): debt = 0.05*8 = 0.4.
	_awake_ticks(session, u, 1600)
	t.near(u.sleep_debt, 0.4, 0.002, "8 ч без сна: sleep_debt ~= 0.40")
	var ws1: float = float(u.stats(data).get("work_speed", 0.0))
	t.near(ws1, ws0 * (1.0 - 0.35 * u.sleep_debt), 1e-3, "work_speed умножен на 1 - 0.35*debt (~0.86)")
	t.check(ws1 < ws0 - 0.1, "work_speed заметно упал (%.3f -> %.3f)" % [ws0, ws1])
	t.near(u.fatigue_work_mult(data), 1.0 - 0.35 * u.sleep_debt, 1e-6, "fatigue_work_mult == 1 - 0.35*debt")
	t.check(u.fatigue_joy_penalty(data) > 10.0, "fatigue_joy_penalty растёт (~12 при debt 0.4)")
	# Сравнение joy_target: два одинаковых юнита, debt 0 vs 0.4 -> разница ~= 30*0.4*0.04 = 0.48.
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	var ua: Unit = TestStage5._spawn(data, w2, 1, Vector2i(2, 2), {"mining": 1})
	var ub: Unit = TestStage5._spawn(data, w2, 1, Vector2i(8, 8), {"mining": 1})
	for uu: Unit in [ua, ub]:
		uu.satiety = 1.0
		uu.hp = uu.max_hp
		uu.joy = 50.0
		uu.order_kind = Unit.ORDER_NONE
		uu.in_combat = false
	ua.sleep_debt = 0.0
	ub.sleep_debt = 0.4
	s2.sim.needs.tick(w2, 0.1)
	t.check(ub.joy < ua.joy, "при усталости joy растёт медленнее (ua=%.4f > ub=%.4f)" % [ua.joy, ub.joy])
	t.near(ua.joy - ub.joy, 30.0 * 0.4 * 0.04, 0.02, "разница joy за тик ~= fatigue_joy_penalty*0.04 = 0.48")
	# 24 часа без сна: debt упирается в 1.0, штрафы максимальные (-35% скорость, -30 настроение).
	var s3: GameSession = TestStage5._flat_session()
	var w3: WorldState = s3.world
	var u3: Unit = TestStage5._spawn(data, w3, 1, Vector2i(5, 5), {"mining": 1})
	u3.order_kind = Unit.ORDER_NONE
	var ws3: float = float(u3.stats(data).get("work_speed", 0.0))
	_awake_ticks(s3, u3, 4800)
	t.near(u3.sleep_debt, 1.0, 1e-6, "24 ч без сна: sleep_debt == 1.0 (clamp)")
	t.near(float(u3.stats(data).get("work_speed", 0.0)), ws3 * 0.65, 1e-3, "debt=1: work_speed = 0.65 от базового (-35%)")
	t.near(u3.fatigue_work_mult(data), 0.65, 1e-9, "fatigue_work_mult(1.0) == 0.65")
	t.near(u3.fatigue_joy_penalty(data), 30.0, 1e-9, "fatigue_joy_penalty(1.0) == 30")
	return t.finish()


# ---------------------------------------------------------------- 3. Сон/отдых восстанавливают

static func _test_sleep_rest_recovery() -> bool:
	var t: MiniTest = MiniTest.new("Усталость: сон и отдых восстанавливают sleep_debt (6+ ч сна — норма)")
	var data: GameData = GameData.get_instance()
	# Сон 8 часов с debt=1.0: 0.14*8 = 1.12 -> 0.
	var s1: GameSession = TestStage5._flat_session()
	var u1: Unit = TestStage5._spawn(data, s1.world, 1, Vector2i(5, 5), {"mining": 1})
	u1.sleep_debt = 1.0
	u1.order_kind = Unit.ORDER_SLEEP
	var ws0: float = float(u1.stats(data).get("work_speed", 0.0))
	for i: int in range(1600):
		s1.sim.needs.tick(s1.world, 0.1)
	t.near(u1.sleep_debt, 0.0, 1e-6, "8 ч сна: debt 1.0 -> 0.0 (полностью восстановился)")
	t.near(float(u1.stats(data).get("work_speed", 0.0)), 1.0, 1e-4, "после сна work_speed снова 1.0 (как при debt=0)")
	# Сон 6 часов: 1.0 - 0.14*6 = 0.16 — уже почти отдохнул, штраф небольшой.
	var s2: GameSession = TestStage5._flat_session()
	var u2: Unit = TestStage5._spawn(data, s2.world, 1, Vector2i(5, 5), {"mining": 1})
	u2.sleep_debt = 1.0
	u2.order_kind = Unit.ORDER_SLEEP
	for i2: int in range(1200):
		s2.sim.needs.tick(s2.world, 0.1)
	t.near(u2.sleep_debt, 0.16, 0.002, "6 ч сна: debt 1.0 -> ~0.16")
	t.check(float(u2.stats(data).get("work_speed", 0.0)) > 0.9, "после 6 ч сна work_speed > 0.9 (почти норма)")
	# Отдых 8 часов: 0.07*8 = 0.56 -> 0.44.
	var s3: GameSession = TestStage5._flat_session()
	var u3: Unit = TestStage5._spawn(data, s3.world, 1, Vector2i(5, 5), {"mining": 1})
	u3.sleep_debt = 1.0
	u3.order_kind = Unit.ORDER_REST
	for i3: int in range(1600):
		s3.sim.needs.tick(s3.world, 0.1)
	t.near(u3.sleep_debt, 0.44, 0.002, "8 ч отдыха: debt 1.0 -> ~0.44 (медленнее сна)")
	# Бодрствование во время отдыха не растёт; без сна в расписании (0 ч) — растёт.
	var s4: GameSession = TestStage5._flat_session()
	var u4: Unit = TestStage5._spawn(data, s4.world, 1, Vector2i(5, 5), {"mining": 1})
	u4.order_kind = Unit.ORDER_NONE
	u4.sleep_debt = 0.5
	_awake_ticks(s4, u4, 800)  # 4 ч (v18: 800 тиков)
	t.near(u4.sleep_debt, 0.7, 0.002, "4 ч бодрствования: 0.5 -> ~0.70")
	return t.finish()


# ---------------------------------------------------------------- 4. Сериализация, state_hash

static func _test_serialization_and_hash() -> bool:
	var t: MiniTest = MiniTest.new("Усталость: Unit.to_dict/from_dict, save/load, state_hash")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(5, 5), {"mining": 1})
	u.sleep_debt = 0.4
	var d: Dictionary = u.to_dict()
	t.near(float(d.get("sleep_debt", -1.0)), 0.4, 1e-9, "Unit.to_dict содержит sleep_debt")
	var copy: Unit = Unit.new()
	copy.from_dict(d)
	t.near(copy.sleep_debt, 0.4, 1e-9, "Unit.from_dict восстанавливает sleep_debt")
	var old_d: Dictionary = d.duplicate(true)
	old_d.erase("sleep_debt")
	var old_u: Unit = Unit.new()
	old_u.from_dict(old_d)
	t.near(old_u.sleep_debt, 0.0, 1e-9, "старый сейв без sleep_debt -> 0.0")
	t.near(old_u.fatigue_work_mult(data), 1.0, 1e-9, "старый сейв: штрафа нет")
	# Save/load через WorldSerializer.
	var h0: int = w.state_hash()
	var dump: Dictionary = WorldSerializer.to_dict(w)
	var w2: WorldState = WorldSerializer.from_dict(dump)
	var u2: Unit = w2.units.get(u.id, null) as Unit
	t.check(u2 != null, "юнит восстановлен после загрузки")
	if u2 != null:
		t.near(u2.sleep_debt, 0.4, 1e-9, "sleep_debt восстановлен после save/load")
		t.near(u2.fatigue_work_mult(data), 1.0 - 0.35 * 0.4, 1e-9, "штраф после загрузки тот же")
	t.equal(w2.state_hash(), h0, "state_hash совпадает до/после save/load (debt в хеше)")
	# state_hash чувствителен к sleep_debt.
	var w3: WorldState = WorldSerializer.from_dict(dump)
	var u3: Unit = w3.units.get(u.id, null) as Unit
	if u3 != null:
		u3.sleep_debt = 0.9
		t.check(w3.state_hash() != h0, "state_hash учитывает sleep_debt")
	return t.finish()
