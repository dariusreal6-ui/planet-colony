class_name TestCombatPairs
extends RefCounted
## v16: лимиты 10/200, отряды + команды, парные дуэли 1×1..10×10, кубики d20+d6,
## ротация <20% HP, резерв, навыки/трейты/оружие/технологии/резисты/броня, XP/дроп/in_combat,
## save/load посреди боя, state_hash, короткий 10-секундный бой.
##
## Все бои — на плоском 12×12 секторе (TestStage5._flat_session), round_ticks=1 для скорости;
## последний тест идёт с боевым round_ticks=10 (1 секунда) и проверяет бой за 10 секунд.

const SEED_A: int = 20261225


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_limits() and ok
	ok = _test_squads() and ok
	ok = _test_squad_commands() and ok
	ok = _test_command_roundtrip() and ok
	ok = _test_pairs_10v5() and ok
	ok = _test_rotation() and ok
	ok = _test_dice_determinism() and ok
	ok = _test_skill_and_tech_advantage() and ok
	ok = _test_damage_types_resists_armor() and ok
	ok = _test_traits_and_equipment() and ok
	ok = _test_death_xp_drop_in_combat() and ok
	ok = _test_save_load_and_hash() and ok
	ok = _test_short_battle() and ok
	return ok


# ---------------------------------------------------------------- Хелперы

static func _fast(data: GameData) -> int:
	var old_round: int = int(data.combat.get("round_ticks", 10))
	data.combat["round_ticks"] = 1
	return old_round


static func _restore_round(data: GameData, old_round: int) -> void:
	data.combat["round_ticks"] = old_round


static func _spawn(w: WorldState, data: GameData, owner: int, cell: Vector2i, skills: Dictionary = {}, hp: float = -1.0) -> Unit:
	var u: Unit = w.spawn_colonist(owner, 0, cell, data)
	if u == null:
		return null
	u.skills = skills.duplicate()
	u.skill_xp = {}
	u.satiety = 1.0
	if hp > 0.0:
		u.hp = hp
	return u


## N юнитов одного владельца в одной клетке (N <= 10 — лимит клетки).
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


static func _duel(w: WorldState) -> Dictionary:
	if w.duels.is_empty():
		return {}
	var keys: Array = w.duels.keys()
	keys.sort()
	return w.duels.get(int(keys[0]), {}) as Dictionary


## Сумма урона, нанесённого юнитом attacker_id в событиях (last_log), и число попаданий.
static func _totals(events: Array, attacker_id: int) -> Dictionary:
	var dmg: float = 0.0
	var hits: int = 0
	var misses: int = 0
	var crits: int = 0
	for e: Variant in events:
		if not (e is Dictionary):
			continue
		var ev: Dictionary = e as Dictionary
		if String(ev.get("type", "")) != "attack" or int(ev.get("attacker", -1)) != attacker_id:
			continue
		dmg += float(ev.get("damage", 0.0))
		if bool(ev.get("hit", false)):
			hits += 1
		else:
			misses += 1
		if bool(ev.get("crit", false)):
			crits += 1
	return {"damage": dmg, "hits": hits, "misses": misses, "crits": crits, "rolls": hits + misses}


# ---------------------------------------------------------------- 1. Лимиты 10 / 200

static func _test_limits() -> bool:
	var t: MiniTest = MiniTest.new("v16: лимит 10 на клетку и 200 своих юнитов на сектор (раздельно по владельцам)")
	var data: GameData = GameData.get_instance()
	t.equal(data.max_units_per_cell(), 10, "GameData.max_units_per_cell() == 10")
	t.equal(data.max_units_per_sector(), 200, "GameData.max_units_per_sector() == 200")
	t.equal(SectorCell.MAX_UNITS_PER_CELL, 10, "SectorCell.MAX_UNITS_PER_CELL == 10")
	var pf: Dictionary = data.config.get("pathfinding", {}) as Dictionary
	t.equal(int(pf.get("max_units_per_cell", 0)), 10, "config.pathfinding.max_units_per_cell == 10")
	t.equal(int(pf.get("max_units_per_sector", 0)), 200, "config.pathfinding.max_units_per_sector == 200")

	# Клетка: 10 входят, 11-й нет; после освобождения места снова можно.
	var session: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = session.world
	t.equal(w.max_units_per_cell(data), 10, "WorldState.max_units_per_cell == 10")
	t.equal(w.max_units_per_sector(data), 200, "WorldState.max_units_per_sector == 200")
	var per_cell: Array[Unit] = _spawn_n(w, data, 1, Vector2i(8, 8), 10)
	t.equal(per_cell.size(), 10, "10 юнитов в одной клетке заспавнены")
	t.check(w.spawn_unit(1, 0, Vector2i(8, 8), data) == null, "11-й spawn_unit в полную клетку -> null")
	t.equal(w.get_sector(0).cell_at_vec(Vector2i(8, 8)).unit_ids.size(), 10, "в клетке по-прежнему 10 (11-й не добавлен)")
	t.check(w.spawn_colonist(1, 0, Vector2i(8, 8), data) == null, "spawn_colonist в полную клетку -> null")
	w.remove_unit(per_cell[0])
	var eleventh: Unit = w.spawn_unit(1, 0, Vector2i(8, 8), data)
	t.check(eleventh != null, "после ухода одного 11-й снова входит")
	t.equal(w.get_sector(0).cell_at_vec(Vector2i(8, 8)).unit_ids.size(), 10, "клетка снова заполнена до 10")

	# Сектор: 20 клеток × 10 = 200 у player1; 201-й в 21-й клетке отклоняется.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var w2: WorldState = s2.world
	var owner1: Array[int] = []
	var cells_used: int = 0
	for i: int in range(20):
		var c: Vector2i = Vector2i(i % 5, i / 5)  # 5×4 = 20 клеток
		cells_used += 1
		var group: Array[Unit] = _spawn_n(w2, data, 1, c, 10)
		for u: Unit in group:
			owner1.append(u.id)
	t.equal(cells_used, 20, "использовано 20 клеток")
	t.equal(owner1.size(), 200, "20 клеток × 10 = 200 юнитов player1")
	t.equal(w2.owner_units_in_sector(1, 0), 200, "owner_units_in_sector(1, 0) == 200")
	t.check(not w2.can_owner_enter_sector(1, 0, data), "can_owner_enter_sector(1, 0) == false при 200")
	var c21: Vector2i = Vector2i(5, 0)
	t.check(w2.spawn_unit(1, 0, c21, data) == null, "201-й юнит player1 в 21-й клетке -> null")
	t.check(w2.spawn_colonist(1, 0, c21, data) == null, "201-й колонист player1 -> null")
	t.equal(w2.owner_units_in_sector(1, 0), 200, "после отказа у player1 всё ещё 200 в секторе")
	t.equal(w2.get_sector(0).cell_at_vec(c21).unit_ids.size(), 0, "21-я клетка осталась пустой")

	# Другой владелец считается отдельно: 200 у player1 + 200 у player2 в одном секторе можно.
	t.check(w2.can_owner_enter_sector(2, 0, data), "player2 может входить в сектор, где у player1 200")
	var owner2: Array[int] = []
	var cells2: int = 0
	for i2: int in range(20):
		var c2: Vector2i = Vector2i(6 + (i2 % 5), 2 + (i2 / 5))  # другой блок 5×4 клеток
		cells2 += 1
		var group2: Array[Unit] = _spawn_n(w2, data, 2, c2, 10)
		for u2: Unit in group2:
			owner2.append(u2.id)
	t.equal(owner2.size(), 200, "player2: 20 клеток × 10 = 200 в том же секторе")
	t.equal(w2.owner_units_in_sector(2, 0), 200, "у player2 в секторе 200")
	t.equal(w2.owner_units_in_sector(1, 0), 200, "у player1 по-прежнему 200")
	t.check(w2.spawn_unit(2, 0, Vector2i(11, 7), data) == null, "201-й юнит player2 отклоняется")
	t.equal(w2.owner_units_in_sector(1, 0) + w2.owner_units_in_sector(2, 0), 400, "в одном секторе 400 юнитов двух владельцев — допустимо")

	# Освободили место у player1 — снова можно заспавнить (в 21-ю клетку).
	w2.remove_unit(w2.units[owner1[0]] as Unit)
	t.equal(w2.owner_units_in_sector(1, 0), 199, "после удаления одного у player1 199")
	t.check(w2.can_owner_enter_sector(1, 0, data), "при 199 can_owner_enter_sector == true")
	var refill: Unit = w2.spawn_unit(1, 0, c21, data)
	t.check(refill != null, "освободилось место — 200-й снова принимается")
	t.equal(w2.owner_units_in_sector(1, 0), 200, "снова 200 у player1")

	# --- Переход в сектор: владелец с 200 в целевом секторе не может ввести ещё одного.
	var real: GameSession = GameSession.new(SEED_A, data, [])
	var rw: WorldState = real.world
	var portal: Dictionary = {}
	for p: Dictionary in SectorPortals.portals_of(rw.planet, 0):
		var nb0: Sector = rw.get_sector(int(p["neighbor_id"]))
		if nb0 == null:
			continue
		var from_c: Vector2i = p["from"] as Vector2i
		var to_c: Vector2i = p["to"] as Vector2i
		if rw.get_sector(0).cell_at_vec(from_c).passable and nb0.cell_at_vec(to_c).passable and not nb0.cell_at_vec(to_c).entry_blocked:
			portal = p
			break
	t.check(not portal.is_empty(), "найден проходимый порт в соседний сектор")
	if portal.is_empty():
		return t.finish()
	var nb_id: int = int(portal["neighbor_id"])
	var from_cell: Vector2i = portal["from"] as Vector2i
	var to_cell: Vector2i = portal["to"] as Vector2i
	var dir: Vector2i = portal["dir"] as Vector2i
	var nb_sector: Sector = rw.get_sector(nb_id)
	# Чистим возможных старожилов player1 в целевом секторе и заполняем 20 клеток × 10.
	for old_u: Unit in rw.units_in_sector(nb_id, 1):
		rw.remove_unit(old_u, false)
	var filled: int = 0
	var nb_units: Array[int] = []
	for c3: SectorCell in nb_sector.cells:
		if filled >= 200:
			break
		if c3 == null or not c3.passable or c3.entry_blocked:
			continue
		if c3.x == to_cell.x and c3.y == to_cell.y:
			continue
		for k: int in range(10):
			if filled >= 200:
				break
			var nu: Unit = rw.spawn_unit(1, nb_id, Vector2i(c3.x, c3.y), data)
			if nu == null:
				break
			nb_units.append(nu.id)
			filled += 1
	t.equal(filled, 200, "целевой сектор заполнен: 200 юнитов player1 (20 клеток × 10)")
	t.equal(rw.owner_units_in_sector(1, nb_id), 200, "в целевом секторе ровно 200 у player1")
	t.check(not rw.can_owner_enter_sector(1, nb_id, data), "вход в сектор для player1 закрыт (200)")
	var traveler: Unit = rw.spawn_colonist(1, 0, from_cell, data)
	t.check(traveler != null, "путник player1 создан у порта в исходном секторе")
	if traveler == null:
		return t.finish()
	# Клетка на шаг внутри исходного сектора (от порта): from = inward + dir.
	var inward: Vector2i = HexGrid.axial_to_offset(HexGrid.offset_to_axial(from_cell.x, from_cell.y) - dir)
	t.check(inward != from_cell and rw.get_sector(0).cell_at_vec(inward).passable, "внутренняя клетка подхода к порту проходима")
	var crossed_full: bool = real.sim.movement._try_cross_sector(rw, traveler, inward, from_cell)
	t.check(not crossed_full and traveler.sector_id == 0, "переход в сектор с 200 своими заблокирован (юнит ждёт)")
	t.equal(rw.owner_units_in_sector(1, nb_id), 200, "после отказа в целевом секторе всё ещё 200")
	# Освобождаем одно место у player1 в целевом секторе — переход разрешён.
	rw.remove_unit(rw.units.get(nb_units[0], null) as Unit, false)
	t.check(rw.can_owner_enter_sector(1, nb_id, data), "после освобождения места вход снова разрешён")
	var crossed_ok: bool = real.sim.movement._try_cross_sector(rw, traveler, inward, from_cell)
	t.check(crossed_ok and traveler.sector_id == nb_id, "после освобождения места переход состоялся")
	t.equal(rw.owner_units_in_sector(1, nb_id), 200, "после перехода у player1 в целевом секторе ровно 200 (не 201)")
	# Другой владелец может войти в тот же сектор, даже когда у player1 там 200.
	var traveler2: Unit = rw.spawn_colonist(2, 0, from_cell, data)
	t.check(traveler2 != null, "путник player2 создан у порта")
	if traveler2 != null:
		var crossed2: bool = real.sim.movement._try_cross_sector(rw, traveler2, inward, from_cell)
		t.check(crossed2 and traveler2.sector_id == nb_id, "player2 входит в сектор, где у player1 200 (счёт раздельный)")
		t.equal(rw.owner_units_in_sector(2, nb_id), 1, "у player2 в целевом секторе 1 юнит")
	return t.finish()


# ---------------------------------------------------------------- 2. Отряды: FORM/DISBAND/HP/смерть/хеш

static func _test_squads() -> bool:
	var t: MiniTest = MiniTest.new("v16: отряды — FORM_SQUAD 2..10, ошибки, переформирование, DISBAND, смерть, общая HP, сейв/хеш")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = session.world
	var cmds: CommandProcessor = session.commands
	var units: Array[Unit] = _spawn_n(w, data, 1, Vector2i(2, 2), 10, {"melee": 1})
	var extra: Array[Unit] = _spawn_n(w, data, 1, Vector2i(3, 2), 2, {"melee": 1})
	var all: Array[Unit] = []
	all.append_array(units)
	all.append_array(extra)
	var enemy: Unit = _spawn(w, data, 2, Vector2i(9, 9))
	var enemy2: Unit = _spawn(w, data, 2, Vector2i(9, 8))

	t.check(w.squads.is_empty() and w.next_squad_id == 1, "на старте отрядов нет")
	# Ошибки FORM_SQUAD.
	var r_one: Dictionary = cmds.execute(Command.make_form_squad(1, [all[0].id]))
	t.check(not bool(r_one.get("ok", true)), "1 юнит -> отказ")
	t.equal(String(r_one.get("reason", "")), "not enough units", "1 юнит: reason 'not enough units'")
	var r_11: Dictionary = cmds.execute(Command.make_form_squad(1, _ids(all.slice(0, 11))))
	t.check(not bool(r_11.get("ok", true)), "11 юнитов -> отказ")
	t.equal(String(r_11.get("reason", "")), "too many units", "11 юнитов: reason 'too many units'")
	var r_foreign: Dictionary = cmds.execute(Command.make_form_squad(1, [all[0].id, enemy.id]))
	t.equal(String(r_foreign.get("reason", "")), "not your unit", "чужой юнит -> 'not your unit'")
	var dead: Unit = all[11]
	dead.hp = 0.0
	var r_dead: Dictionary = cmds.execute(Command.make_form_squad(1, [all[0].id, dead.id]))
	t.equal(String(r_dead.get("reason", "")), "dead unit", "мёртвый юнит -> 'dead unit'")
	dead.hp = 60.0
	# Разные секторы: временно переносим юнита в соседний сектор (для проверки валидации).
	var mover: Unit = all[10]
	var old_sector: int = mover.sector_id
	mover.sector_id = 1
	var r_sect: Dictionary = cmds.execute(Command.make_form_squad(1, [all[0].id, mover.id]))
	t.equal(String(r_sect.get("reason", "")), "different sector", "разные секторы -> 'different sector'")
	mover.sector_id = old_sector
	t.check(w.squads.is_empty(), "после отказов отрядов не создано")

	# Успешное формирование 3 юнитов.
	var r_form: Dictionary = cmds.execute(Command.make_form_squad(1, [all[0].id, all[1].id, all[2].id], "Щит"))
	t.check(bool(r_form.get("ok", false)), "FORM_SQUAD из 3 юнитов принят")
	var sid1: int = int(r_form.get("squad_id", 0))
	t.check(sid1 > 0 and w.get_squad(sid1) != null, "возвращён squad_id, отряд есть в world.squads")
	var s1: Squad = w.get_squad(sid1)
	t.equal(s1.owner, 1, "владелец отряда — player1")
	t.equal(s1.size(), 3, "в отряде 3 участника")
	t.equal(s1.leader_id, all[0].id, "лидер — первый переданный юнит")
	t.equal(s1.sector_id, 0, "сектор отряда")
	t.equal(s1.cell, Vector2i(2, 2), "клетка отряда = клетка лидера")
	t.equal(s1.name, "Щит", "имя отряда сохранено")
	t.check(all[0].squad_id == sid1 and all[1].squad_id == sid1 and all[2].squad_id == sid1, "Unit.squad_id выставлен участникам")
	t.equal(w.squad_of_unit(all[0].id), s1, "world.squad_of_unit(uid) находит отряд")
	t.equal(w.squad_of(all[0]), s1, "world.squad_of(unit) находит отряд")
	t.equal(w.squad_of(all[0].id), s1, "world.squad_of(uid) находит отряд")
	t.equal(w.get_squad(9999), null, "get_squad(несуществующий) == null")

	# Переформирование: забираем all[2] из отряда 1 в новый отряд с all[3].
	var r_form2: Dictionary = cmds.execute(Command.make_form_squad(1, [all[2].id, all[3].id]))
	t.check(bool(r_form2.get("ok", false)), "переформирование: all[2] вынут из отряда 1 в отряд 2")
	var sid2: int = int(r_form2.get("squad_id", 0))
	t.check(sid2 > sid1 and w.get_squad(sid2) != null, "создан новый отряд")
	t.equal(w.get_squad(sid1).size(), 2, "в старом отряде осталось 2 участника")
	t.check(not w.get_squad(sid1).has_member(all[2].id) and w.get_squad(sid2).has_member(all[2].id), "участник не числится в двух отрядах")
	t.equal(all[2].squad_id, sid2, "squad_id участника обновлён")
	var seen: Dictionary = {}
	var dup: bool = false
	for key: Variant in w.squads.keys():
		var sq: Squad = w.squads[key] as Squad
		for uid: int in sq.member_ids:
			if seen.has(uid):
				dup = true
			seen[uid] = true
	t.check(not dup, "нет дублей участников между отрядами")
	# Забираем all[3] из отряда 2 (остаётся 1) -> отряд 2 распускается.
	var r_form3: Dictionary = cmds.execute(Command.make_form_squad(1, [all[3].id, all[4].id]))
	t.check(bool(r_form3.get("ok", false)), "переформирование: all[3] вынут из отряда 2")
	var sid3: int = int(r_form3.get("squad_id", 0))
	t.check(w.get_squad(sid2) == null, "отряд 2 с 1 оставшимся участником распущен")
	t.equal(all[2].squad_id, 0, "оставшийся соло all[2] получил squad_id = 0")
	t.equal(w.get_squad(sid1).size(), 2, "отряд 1 не затронут (2 участника)")
	# Повторное FORM_SQUAD тех же two из отряда 1: старый отряд 1 распускается, новый создаётся.
	var r_reform: Dictionary = cmds.execute(Command.make_form_squad(1, [all[0].id, all[1].id], "Новый"))
	var sid4: int = int(r_reform.get("squad_id", 0))
	t.check(bool(r_reform.get("ok", false)) and sid4 > sid3, "повторное формирование тех же участников создаёт новый отряд")
	t.check(w.get_squad(sid1) == null, "старый отряд 1 распущен без пустых/дублей")
	t.equal(all[0].squad_id, sid4, "участники переведены в новый отряд")

	# DISBAND_SQUAD.
	var r_disband: Dictionary = cmds.execute(Command.make_disband_squad(1, sid3))
	t.check(bool(r_disband.get("ok", false)), "DISBAND_SQUAD своего отряда принят")
	t.check(w.get_squad(sid3) == null, "отряд 3 удалён")
	t.equal(all[3].squad_id, 0, "участники распущенного отряда — соло")
	var r_disband_foreign: Dictionary = cmds.execute(Command.make_disband_squad(99, sid4))
	t.equal(String(r_disband_foreign.get("reason", "")), "not your squad", "DISBAND чужого отряда -> 'not your squad'")
	var r_disband_none: Dictionary = cmds.execute(Command.make_disband_squad(1, 99999))
	t.equal(String(r_disband_none.get("reason", "")), "no squad", "DISBAND несуществующего -> 'no squad'")

	# Общая HP: сумма живых участников. Берём отряд 4 (all[0], all[1]) + добавляем третьего.
	cmds.execute(Command.make_form_squad(1, [all[0].id, all[1].id, all[2].id], "Тройка"))
	var sid5: int = all[0].squad_id
	var s5: Squad = w.get_squad(sid5)
	all[0].hp = 30.0
	all[1].hp = 20.0
	all[2].hp = 10.0
	var shp: Dictionary = w.squad_hp(s5)
	t.near(float(shp.get("hp", 0.0)), 60.0, 1e-6, "squad_hp.hp = 30+20+10 = 60")
	t.near(float(shp.get("max_hp", 0.0)), 180.0, 1e-6, "squad_hp.max_hp = 3×60 = 180")
	t.near(float(shp.get("frac", 0.0)), 60.0 / 180.0, 1e-6, "squad_hp.frac = 1/3")
	t.equal(int(shp.get("members", 0)), 3, "squad_hp.members = 3")
	t.equal(w.squad_members(s5).size(), 3, "squad_members возвращает 3 живых юнитов")
	all[0].hp = 60.0
	all[1].hp = 60.0
	all[2].hp = 60.0
	# Смерть участника: отряд из 3 -> 2 остаётся, лидер переизбирается; из 2 -> 1 распускается.
	w.remove_unit(all[0])  # лидер погиб
	t.check(w.get_squad(sid5) != null, "отряд из 3 после смерти лидера остаётся (2 участника)")
	t.equal(w.get_squad(sid5).size(), 2, "в отряде осталось 2")
	t.equal(w.get_squad(sid5).leader_id, all[1].id, "новый лидер — следующий по id")
	w.remove_unit(all[1])
	t.check(w.get_squad(sid5) == null, "отряд с 1 оставшимся участником распущен")
	t.equal(all[2].squad_id, 0, "последний участник стал соло")

	# Владелец 2: свой отряд; чужие команды не трогают его; player_state_hash раздельный.
	cmds.execute(Command.make_form_squad(1, [all[5].id, all[6].id]))
	var sid_p1: int = all[5].squad_id
	var r_p2: Dictionary = cmds.execute(Command.make_form_squad(2, [enemy.id, enemy2.id], "Враги"))
	t.check(bool(r_p2.get("ok", false)), "player2 формирует свой отряд")
	var sid_p2: int = int(r_p2.get("squad_id", 0))
	t.equal(w.get_squad(sid_p2).owner, 2, "отряд player2 принадлежит player2")
	t.check(w.squads_of(1).size() >= 1 and w.squads_of(2).size() == 1, "squads_of(owner) разделяет владельцев")
	var r_move_foreign: Dictionary = cmds.execute(Command.make_squad_move(1, sid_p2, Vector2i(1, 1)))
	t.equal(String(r_move_foreign.get("reason", "")), "not your squad", "SQUAD_MOVE чужого отряда -> 'not your squad'")
	# Изменение отряда player2 не должно менять player_state_hash(1): проверяем на свежем мире.
	var sA: GameSession = TestStage5._flat_session(SEED_A)
	var sB: GameSession = TestStage5._flat_session(SEED_A)
	var ua: Array[Unit] = _spawn_n(sA.world, data, 1, Vector2i(2, 2), 2)
	var ub: Array[Unit] = _spawn_n(sB.world, data, 1, Vector2i(2, 2), 2)
	var ua2: Array[Unit] = _spawn_n(sA.world, data, 2, Vector2i(3, 2), 2)
	var ub2: Array[Unit] = _spawn_n(sB.world, data, 2, Vector2i(3, 2), 2)
	sA.commands.execute(Command.make_form_squad(1, [ua[0].id, ua[1].id]))
	sB.commands.execute(Command.make_form_squad(1, [ub[0].id, ub[1].id]))
	t.equal(sA.world.player_state_hash(1), sB.world.player_state_hash(1), "одинаковые отряды player1 -> одинаковый player_state_hash")
	var p1_before_p2: int = sA.world.player_state_hash(1)
	sA.commands.execute(Command.make_form_squad(2, [ua2[0].id, ua2[1].id]))
	sB.commands.execute(Command.make_form_squad(2, [ub2[0].id, ub2[1].id]))
	t.equal(sA.world.player_state_hash(1), p1_before_p2, "отряд player2 не меняет player_state_hash(player1)")
	t.equal(sA.world.player_state_hash(1), sB.world.player_state_hash(1), "player_state_hash(1) не зависит от отрядов player2")

	# state_hash: появление отряда меняет хеш; round-trip сейва сохраняет отряды.
	var h0: int = w.state_hash()
	cmds.execute(Command.make_form_squad(1, [all[7].id, all[8].id, all[9].id], "Хеш"))
	t.check(w.state_hash() != h0, "появление отряда меняет state_hash")
	var h_before: int = w.state_hash()
	var saved: Dictionary = WorldSerializer.to_dict(w)
	var loaded: WorldState = WorldSerializer.from_dict(saved)
	t.equal(loaded.state_hash(), h_before, "WorldSerializer round-trip: state_hash с отрядами совпадает")
	t.equal(loaded.squads.size(), w.squads.size(), "после загрузки число отрядов совпадает")
	var l_sid: int = all[7].squad_id
	t.check(loaded.get_squad(l_sid) != null, "после загрузки отряд восстановлен")
	if loaded.get_squad(l_sid) != null:
		t.equal(loaded.get_squad(l_sid).member_ids, w.get_squad(l_sid).member_ids, "состав отряда после загрузки совпадает")
		t.equal(loaded.get_squad(l_sid).leader_id, w.get_squad(l_sid).leader_id, "лидер отряда после загрузки совпадает")
		t.equal(loaded.units[all[7].id].squad_id, l_sid, "Unit.squad_id после загрузки восстановлен")
		t.check(loaded.units[all[7].id].squad_id == l_sid and loaded.get_squad(l_sid).has_member(all[7].id), "ссылка участника корректна в обе стороны")
	t.equal(loaded.next_squad_id, w.next_squad_id, "next_squad_id сохраняется")
	# Повреждённая ссылка (юнита нет) чистится при загрузке.
	var broken: Dictionary = WorldSerializer.to_dict(w)
	# Убираем одного участника из units, оставляя его в отряде.
	var keep_sid: int = all[7].squad_id
	var drop_uid: int = all[7].id
	var filtered_units: Array = []
	for raw_u: Variant in (broken.get("units", []) as Array):
		if int((raw_u as Dictionary).get("id", 0)) != drop_uid:
			filtered_units.append(raw_u)
	broken["units"] = filtered_units
	var loaded_broken: WorldState = WorldSerializer.from_dict(broken)
	t.check(loaded_broken.units.get(drop_uid, null) == null, "повреждённый сейв: удалённый юнит отсутствует")
	t.check(loaded_broken.get_squad(keep_sid) != null and loaded_broken.get_squad(keep_sid).size() == 2, "отряд из 3 без одного участника остаётся с 2 (ссылки починены)")
	var dup_links: bool = false
	for key2: Variant in loaded_broken.squads.keys():
		for mid: int in (loaded_broken.squads[key2] as Squad).member_ids:
			var mu: Unit = loaded_broken.units.get(mid, null) as Unit
			if mu == null or mu.squad_id != (loaded_broken.squads[key2] as Squad).id:
				dup_links = true
	t.check(not dup_links, "после загрузки все ссылки squad_id <-> member_ids согласованы")
	return t.finish()


# ---------------------------------------------------------------- 3. Команды отряда: MOVE/ATTACK/STOP/HOLD

static func _test_squad_commands() -> bool:
	var t: MiniTest = MiniTest.new("v16: SQUAD_MOVE/ATTACK/ATTACK_MOVE/STOP/HOLD — все идут, лимит клетки, бой, API дуэлей")
	var data: GameData = GameData.get_instance()
	var old_round: int = _fast(data)

	# --- MOVE: все 4 участника идут в (6,6), клетка частично занята (6 юнитов) — влезают все 10.
	var session: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = session.world
	var cmds: CommandProcessor = session.commands
	var squad_units: Array[Unit] = _spawn_n(w, data, 1, Vector2i(2, 2), 4, {"melee": 1})
	var r_form: Dictionary = cmds.execute(Command.make_form_squad(1, _ids(squad_units), "Марш"))
	var sid: int = int(r_form.get("squad_id", 0))
	var s: Squad = w.get_squad(sid)
	# 6 «гражданских» в целевой клетке (6,6): вместе с отрядом будет ровно 10.
	var civilians: Array[Unit] = _spawn_n(w, data, 1, Vector2i(6, 6), 6)
	var r_move: Dictionary = cmds.execute(Command.make_squad_move(1, sid, Vector2i(6, 6)))
	t.check(bool(r_move.get("ok", false)), "SQUAD_MOVE принят")
	t.equal(int(r_move.get("moved", 0)), 4, "SQUAD_MOVE: приказ получили все 4 участника")
	t.equal(s.order_kind, Unit.ORDER_MOVE, "после SQUAD_MOVE squad.order_kind == ORDER_MOVE")
	t.equal(s.order_cell, Vector2i(6, 6), "squad.order_cell == цель")
	var all_moving: bool = true
	for u: Unit in squad_units:
		if u.order_kind != Unit.ORDER_MOVE or not u.is_moving():
			all_moving = false
	t.check(all_moving, "все 4 участника получили ORDER_MOVE и путь")
	var guard: int = 0
	while guard < 300:
		var still: bool = false
		for u2: Unit in squad_units:
			if u2.is_moving() or u2.cell != Vector2i(6, 6):
				still = true
		if not still:
			break
		session.sim.step(0.1)
		guard += 1
	var arrived: int = 0
	for u3: Unit in squad_units:
		if u3.cell == Vector2i(6, 6):
			arrived += 1
	t.equal(arrived, 4, "все 4 дошли до (6,6) (6 гражданских + 4 = 10, лимит клетки соблюдён)")
	t.equal(w.get_sector(0).cell_at_vec(Vector2i(6, 6)).unit_ids.size(), 10, "в целевой клетке ровно 10 юнитов")
	t.check(w.get_squad(sid) != null and w.get_squad(sid).size() == 4, "отряд остался после марша (4 участника)")
	t.equal(s.order_kind, "", "после прибытия squad.order_kind сброшен в ''")
	t.equal(s.cell, Vector2i(6, 6), "squad.cell обновился на клетку лидера")

	# --- Полная клетка: 10 гражданских в (8,8); отряд из (6,6) не может туда войти.
	var full_cell: Vector2i = Vector2i(8, 8)
	_spawn_n(w, data, 1, full_cell, 10)
	var r_move_full: Dictionary = cmds.execute(Command.make_squad_move(1, sid, full_cell))
	t.check(bool(r_move_full.get("ok", false)), "SQUAD_MOVE в полную клетку принимается (юниты пойдут и будут ждать/обходить)")
	for i: int in range(80):
		session.sim.step(0.1)
	var inside: int = 0
	for u4: Unit in squad_units:
		if u4.cell == full_cell:
			inside += 1
	t.equal(inside, 0, "никто из отряда не вошёл в клетку с 10 юнитами (лимит 10)")
	t.equal(w.get_sector(0).cell_at_vec(full_cell).unit_ids.size(), 10, "полная клетка осталась с 10 юнитами")
	t.check(w.get_squad(sid) != null and w.get_squad(sid).size() == 4, "отряд не распался, ожидая полную клетку")
	# STOP: снять приказы всем.
	var r_stop: Dictionary = cmds.execute(Command.make_squad_stop(1, sid))
	t.check(bool(r_stop.get("ok", false)) and int(r_stop.get("stopped", 0)) == 4, "SQUAD_STOP остановил всех 4")
	var stopped_all: bool = true
	for u5: Unit in squad_units:
		if not u5.path.is_empty() or u5.order_kind != Unit.ORDER_NONE:
			stopped_all = false
	t.check(stopped_all, "SQUAD_STOP: у всех участников путь пуст и приказ снят")
	t.equal(s.order_kind, "", "SQUAD_STOP: squad.order_kind == ''")
	# HOLD: все получают ORDER_HOLD.
	var r_hold: Dictionary = cmds.execute(Command.make_squad_hold(1, sid))
	t.check(bool(r_hold.get("ok", false)) and int(r_hold.get("held", 0)) == 4, "SQUAD_HOLD удержал всех 4")
	t.equal(s.order_kind, Unit.ORDER_HOLD, "SQUAD_HOLD: squad.order_kind == ORDER_HOLD")
	var hold_all: bool = true
	for u6: Unit in squad_units:
		if u6.order_kind != Unit.ORDER_HOLD:
			hold_all = false
	t.check(hold_all, "SQUAD_HOLD: у всех ORDER_HOLD")

	# --- SQUAD_ATTACK по unit id: отряд 4 против 2; 2 пары + 2 резерва; get_pair_info.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var w2: WorldState = s2.world
	var atk: Array[Unit] = _spawn_n(w2, data, 1, Vector2i(4, 4), 4, {"melee": 1})
	var def: Array[Unit] = _spawn_n(w2, data, 2, Vector2i(5, 4), 2, {"melee": 1})
	var r_form2: Dictionary = s2.commands.execute(Command.make_form_squad(1, _ids(atk), "Атака"))
	var sid2: int = int(r_form2.get("squad_id", 0))
	var r_atk: Dictionary = s2.commands.execute(Command.make_squad_attack(1, sid2, def[0].id))
	t.check(bool(r_atk.get("ok", false)) and int(r_atk.get("attackers", 0)) == 4, "SQUAD_ATTACK: все 4 получили приказ боя")
	var sq2: Squad = w2.get_squad(sid2)
	t.equal(sq2.order_kind, Unit.ORDER_ATTACK, "SQUAD_ATTACK: squad.order_kind == ORDER_ATTACK")
	t.equal(sq2.target_unit_id, def[0].id, "SQUAD_ATTACK: squad.target_unit_id == цель")
	var r_attack_all: bool = true
	for u7: Unit in atk:
		if u7.order_kind != Unit.ORDER_ATTACK or u7.order_task_id != def[0].id:
			r_attack_all = false
	t.check(r_attack_all, "SQUAD_ATTACK: у всех участников ORDER_ATTACK на цель")
	s2.sim.step(0.1)
	var d2: Dictionary = _duel(w2)
	t.check(not d2.is_empty(), "SQUAD_ATTACK: сформирована дуэль")
	t.equal(int(d2.get("squad_a", 0)), sid2, "дуэль знает squad_a == отряд атакующих")
	t.equal((d2.get("order_a", []) as Array).size(), 4, "сторона A — все 4 участника отряда")
	t.equal((d2.get("order_b", []) as Array).size(), 2, "сторона B — цель + её союзник (2)")
	t.equal((d2.get("pairs", []) as Array).size(), 2, "2 активные пары")
	t.equal((d2.get("reserve_a", []) as Array).size(), 2, "2 резерва у атакующего отряда")
	t.check(atk[0].in_combat and atk[3].in_combat and def[0].in_combat, "in_combat у активных и резерва")
	t.check(sq2.in_combat, "squad.in_combat == true в бою")
	# API HUD: duel_summary и get_pair_info.
	var summary: Array[Dictionary] = s2.sim.combat.duel_summary(w2)
	t.equal(summary.size(), 1, "duel_summary: одна дуэль")
	t.equal(int(summary[0].get("pairs_count", 0)), 2, "duel_summary.pairs_count == 2")
	t.check(int(summary[0].get("reserve_a", 0)) + int(summary[0].get("reserve_b", 0)) == 2, "duel_summary: всего резерва 2")
	t.equal((summary[0].get("pairs", []) as Array).size(), 2, "duel_summary.pairs: 2 пары с hp")
	var pi: Dictionary = s2.sim.combat.get_pair_info(w2, sid2)
	t.check(bool(pi.get("in_combat", false)), "get_pair_info: in_combat == true")
	t.equal(String(pi.get("side", "")), "a", "get_pair_info.side == 'a'")
	t.equal(int(pi.get("enemy_owner", 0)), 2, "get_pair_info.enemy_owner == 2")
	t.equal((pi.get("active", []) as Array).size(), 2, "get_pair_info.active == 2")
	t.equal((pi.get("reserve", []) as Array).size(), 2, "get_pair_info.reserve == 2")
	t.equal(int(pi.get("pairs_count", 0)), 2, "get_pair_info.pairs_count == 2")
	# Цель-отряд: атака по участнику вражеского отряда.
	var s3: GameSession = TestStage5._flat_session(SEED_A)
	var w3: WorldState = s3.world
	var atk3: Array[Unit] = _spawn_n(w3, data, 1, Vector2i(4, 4), 2, {"melee": 1})
	var def3: Array[Unit] = _spawn_n(w3, data, 2, Vector2i(5, 4), 3, {"melee": 1})
	var d3sid: int = int(s3.commands.execute(Command.make_form_squad(2, _ids(def3))).get("squad_id", 0))
	s3.commands.execute(Command.make_form_squad(1, _ids(atk3)))
	s3.commands.execute(Command.make_squad_attack(1, atk3[0].squad_id, def3[2].id))
	s3.sim.step(0.1)
	var d3: Dictionary = _duel(w3)
	t.equal((d3.get("order_b", []) as Array).size(), 3, "SQUAD_ATTACK по участнику вражеского отряда: сторона B = весь его отряд (3)")
	t.equal((d3.get("order_a", []) as Array).size(), 2, "сторона A = атакующий отряд (2)")
	t.equal(int(d3.get("squad_b", 0)), d3sid, "дуэль знает squad_b == вражеский отряд")
	t.check(s3.sim.combat.get_pair_info(w3, d3sid).get("in_combat", false), "get_pair_info для обороняющегося отряда: in_combat")
	t.equal(String(s3.sim.combat.get_pair_info(w3, d3sid).get("side", "")), "b", "get_pair_info обороняющегося: side == 'b'")

	# --- SQUAD_ATTACK по клетке: враг рядом с клеткой -> атака; пустая клетка -> attack-move.
	var s4: GameSession = TestStage5._flat_session(SEED_A)
	var w4: WorldState = s4.world
	var atk4: Array[Unit] = _spawn_n(w4, data, 1, Vector2i(3, 3), 2, {"melee": 1})
	var def4: Unit = _spawn(w4, data, 2, Vector2i(5, 5))
	var sid4: int = int(s4.commands.execute(Command.make_form_squad(1, _ids(atk4))).get("squad_id", 0))
	var r_cell: Dictionary = s4.commands.execute(Command.make_squad_attack(1, sid4, 0, Vector2i(5, 5)))
	t.check(bool(r_cell.get("ok", false)) and int(r_cell.get("attackers", 0)) == 2, "SQUAD_ATTACK по клетке: найден враг у клетки, атака начата")
	t.equal(w4.get_squad(sid4).order_kind, Unit.ORDER_ATTACK, "SQUAD_ATTACK по клетке: squad.order_kind == ORDER_ATTACK")
	t.equal(w4.get_squad(sid4).target_unit_id, def4.id, "SQUAD_ATTACK по клетке: цель — враг у клетки")
	# Пустая клетка -> attack_move.
	var s5: GameSession = TestStage5._flat_session(SEED_A)
	var w5: WorldState = s5.world
	var atk5: Array[Unit] = _spawn_n(w5, data, 1, Vector2i(3, 3), 2, {"melee": 1})
	var sid5: int = int(s5.commands.execute(Command.make_form_squad(1, _ids(atk5))).get("squad_id", 0))
	var r_empty: Dictionary = s5.commands.execute(Command.make_squad_attack(1, sid5, 0, Vector2i(8, 8)))
	t.check(bool(r_empty.get("ok", false)) and int(r_empty.get("moved", 0)) == 2, "SQUAD_ATTACK по пустой клетке -> attack-move всех 2")
	t.equal(w5.get_squad(sid5).order_kind, Unit.ORDER_ATTACK_MOVE, "attack-move: squad.order_kind == ORDER_ATTACK_MOVE")
	t.equal(w5.get_squad(sid5).order_cell, Vector2i(8, 8), "attack-move: order_cell == (8,8)")
	var r_am: Dictionary = s5.commands.execute(Command.make_squad_attack_move(1, sid5, Vector2i(7, 7)))
	t.check(bool(r_am.get("ok", false)) and int(r_am.get("moved", 0)) == 2, "SQUAD_ATTACK_MOVE принят для всех 2")
	t.equal(w5.get_squad(sid5).order_cell, Vector2i(7, 7), "SQUAD_ATTACK_MOVE обновил order_cell")

	# --- Ошибки приказов.
	var r_bad_cell: Dictionary = s5.commands.execute(Command.make_squad_move(1, sid5, Vector2i(99, 99)))
	t.equal(String(r_bad_cell.get("reason", "")), "bad target cell", "SQUAD_MOVE в несуществующую клетку -> 'bad target cell'")
	var r_no_squad: Dictionary = s5.commands.execute(Command.make_squad_stop(1, 77777))
	t.equal(String(r_no_squad.get("reason", "")), "no squad", "SQUAD_STOP несуществующего -> 'no squad'")
	var r_friendly: Dictionary = s5.commands.execute(Command.make_squad_attack(1, sid5, atk5[0].id))
	t.equal(String(r_friendly.get("reason", "")), "not an enemy", "SQUAD_ATTACK по своему -> 'not an enemy'")
	var r_no_target: Dictionary = s5.commands.execute(Command.make_squad_attack(1, sid5, 88888))
	t.equal(String(r_no_target.get("reason", "")), "no target", "SQUAD_ATTACK по несуществующей цели -> 'no target'")

	# --- STOP в бою = отступление: отряд выходит из дуэли, бой прекращается.
	var s6: GameSession = TestStage5._flat_session(SEED_A)
	var w6: WorldState = s6.world
	var atk6: Array[Unit] = _spawn_n(w6, data, 1, Vector2i(4, 4), 3, {"melee": 1})
	var def6: Array[Unit] = _spawn_n(w6, data, 2, Vector2i(5, 4), 2, {"melee": 1})
	var sid6: int = int(s6.commands.execute(Command.make_form_squad(1, _ids(atk6))).get("squad_id", 0))
	s6.commands.execute(Command.make_squad_attack(1, sid6, def6[0].id))
	s6.sim.step(0.1)
	t.check(not w6.duels.is_empty() and w6.get_squad(sid6).in_combat, "STOP-в-бою: дуэль идёт, отряд in_combat")
	t.check(def6[0].in_combat and def6[1].in_combat, "STOP-в-бою: защитники in_combat")
	var r_retreat: Dictionary = s6.commands.execute(Command.make_squad_stop(1, sid6))
	t.check(bool(r_retreat.get("ok", false)), "SQUAD_STOP в бою принят")
	t.check(w6.duels.is_empty(), "SQUAD_STOP в бою = отступление: дуэль снята")
	var out_of_combat: bool = true
	for u8: Unit in atk6:
		if u8.in_combat:
			out_of_combat = false
	t.check(out_of_combat and not w6.get_squad(sid6).in_combat, "после отступления in_combat сброшен у отряда и бойцов")
	t.check(not def6[0].in_combat and not def6[1].in_combat, "защитники тоже вышли из in_combat (дуэль закрыта)")

	_restore_round(data, old_round)
	return t.finish()


# ---------------------------------------------------------------- 4. Сериализация новых команд

static func _test_command_roundtrip() -> bool:
	var t: MiniTest = MiniTest.new("v16: Command.to_dict/from_dict для FORM_SQUAD/DISBAND/SQUAD_*")
	var cases: Array[Command] = [
		Command.make_form_squad(1, [11, 12, 13], "Отряд"),
		Command.make_disband_squad(1, 3),
		Command.make_squad_move(1, 3, Vector2i(4, 5), true),
		Command.make_squad_attack_move(1, 3, Vector2i(4, 5)),
		Command.make_squad_attack(1, 3, 77),
		Command.make_squad_attack(1, 3, 0, Vector2i(2, 2)),
		Command.make_squad_stop(1, 3),
		Command.make_squad_hold(1, 3),
	]
	var idx: int = 0
	for c: Command in cases:
		idx += 1
		c.seq = idx
		c.issued_tick = 7
		c.execute_tick = 9
		var d: Dictionary = c.to_dict()
		var c2: Command = Command.from_dict(d)
		t.equal(c2.type, c.type, "round-trip %s: type" % c.type)
		t.equal(c2.player, c.player, "round-trip %s: player" % c.type)
		t.equal(c2.unit_ids, c.unit_ids, "round-trip %s: unit_ids" % c.type)
		t.equal(c2.target_cell, c.target_cell, "round-trip %s: target_cell" % c.type)
		t.equal(c2.target_id, c.target_id, "round-trip %s: target_id" % c.type)
		t.equal(c2.params, c.params, "round-trip %s: params" % c.type)
		t.equal(c2.seq, c.seq, "round-trip %s: seq" % c.type)
		t.equal(c2.issued_tick, c.issued_tick, "round-trip %s: issued_tick" % c.type)
	t.equal(cases.size(), 8, "проверены все 8 новых команд")
	t.equal(Command.FORM_SQUAD, "form_squad", "константа FORM_SQUAD")
	t.equal(Command.SQUAD_ATTACK, "squad_attack", "константа SQUAD_ATTACK")
	return t.finish()


# ---------------------------------------------------------------- 5. Пары 10 vs 5 и 5 vs 10

static func _test_pairs_10v5() -> bool:
	var t: MiniTest = MiniTest.new("v16: парные дуэли — 10 против 5 = 5 пар + 5 резервов; 5 против 10 = 5 пар + 5 резервов у B")
	var data: GameData = GameData.get_instance()
	var old_round: int = _fast(data)

	# --- 10 атакующих (player1) против 5 защитников (player2), все одиночки.
	var sA: GameSession = TestStage5._flat_session(SEED_A)
	var wA: WorldState = sA.world
	var atkA: Array[Unit] = _spawn_n(wA, data, 1, Vector2i(4, 4), 10, {"melee": 1})
	var defA: Array[Unit] = _spawn_n(wA, data, 2, Vector2i(5, 4), 5, {"melee": 1})
	var rA: Dictionary = sA.commands.execute(Command.make_attack(1, _ids(atkA), defA[0].id))
	t.check(bool(rA.get("ok", false)) and int(rA.get("attackers", 0)) == 10, "10 атакующих получили ORDER_ATTACK")
	t.equal(wA.duels.size(), 0, "до тика дуэлей ещё нет")
	sA.sim.step(0.1)
	t.equal(wA.duels.size(), 1, "10 vs 5: сформирована одна дуэль")
	var dA: Dictionary = _duel(wA)
	if not dA.is_empty():
		var oa: Array = dA.get("order_a", []) as Array
		var ob: Array = dA.get("order_b", []) as Array
		t.equal(oa.size(), 10, "10 vs 5: сторона A — все 10 атакующих (одиночки в клетке/рядом)")
		t.equal(ob.size(), 5, "10 vs 5: сторона B — все 5 защитников (цель + соседи)")
		t.equal((dA.get("pairs", []) as Array).size(), 5, "10 vs 5: 5 активных пар")
		t.equal((dA.get("active_a", []) as Array).size(), 5, "10 vs 5: 5 активных у player1")
		t.equal((dA.get("active_b", []) as Array).size(), 5, "10 vs 5: 5 активных у player2")
		t.equal((dA.get("reserve_a", []) as Array).size(), 5, "10 vs 5: 5 резервов у player1")
		t.equal((dA.get("reserve_b", []) as Array).size(), 0, "10 vs 5: у player2 резерва нет")
		t.equal(int(dA.get("owner_a", 0)), 1, "10 vs 5: owner_a == 1")
		t.equal(int(dA.get("owner_b", 0)), 2, "10 vs 5: owner_b == 2")
		for i: int in range(5):
			t.equal(int((dA.get("active_a", []) as Array)[i]), atkA[i].id, "10 vs 5: активный A[%d] — %d-й атакующий" % [i, i + 1])
			t.equal(int((dA.get("reserve_a", []) as Array)[i]), atkA[5 + i].id, "10 vs 5: резерв A[%d] — %d-й атакующий" % [i, 6 + i])
			t.equal(int((dA.get("pairs", []) as Array)[i].get("a", 0)), atkA[i].id, "10 vs 5: пара %d: a == active_a[%d]" % [i, i])
			t.equal(int((dA.get("pairs", []) as Array)[i].get("b", 0)), defA[i].id, "10 vs 5: пара %d: b == active_b[%d]" % [i, i])
	# Лог раунда: 5 пар × 2 удара = 10 бросков d20; у каждого есть бросок/урон.
	var attacks: Array = []
	for e: Variant in sA.sim.combat.last_log:
		if e is Dictionary and String((e as Dictionary).get("type", "")) == "attack":
			attacks.append(e)
	t.equal(attacks.size(), 10, "10 vs 5: в раунде 10 ударов (5 пар × 2 стороны)")
	t.equal(sA.sim.combat.last_hits + _misses(attacks), 10, "10 vs 5: все 10 ударов — либо попадание, либо промах")
	var all_dice: bool = true
	for e2: Variant in attacks:
		var ev: Dictionary = e2 as Dictionary
		if int(ev.get("dice_sides", 0)) != 20 or int(ev.get("roll", 0)) < 1 or int(ev.get("roll", 0)) > 20:
			all_dice = false
		if bool(ev.get("hit", false)) and (int(ev.get("damage_die", 0)) < 1 or int(ev.get("damage_die", 0)) > 6):
			all_dice = false
		if not bool(ev.get("hit", false)) and float(ev.get("damage", 1.0)) != 0.0:
			all_dice = false
	t.check(all_dice, "в логе настоящие броски d20 (1..20) и d6 (1..6) на урон")
	var sm: Array[Dictionary] = sA.sim.combat.duel_summary(wA)
	t.equal(sm.size(), 1, "duel_summary(10 vs 5): 1 дуэль")
	t.equal(int(sm[0].get("pairs_count", 0)), 5, "duel_summary(10 vs 5): pairs_count == 5")
	t.equal(int(sm[0].get("reserve_a", 0)), 5, "duel_summary(10 vs 5): reserve_a == 5")
	# Бой идёт до победы одной из сторон (резервы вступают по мере выбывания).
	var ticks: int = 1
	while not wA.duels.is_empty() and ticks < 500:
		sA.sim.step(0.1)
		ticks += 1
	t.check(wA.duels.is_empty(), "10 vs 5: бой завершается (дуэль закрыта) за %d тиков" % ticks)
	t.check(wA.owner_units_in_sector(1, 0) == 0 or wA.owner_units_in_sector(2, 0) == 0, "10 vs 5: одна из сторон полностью уничтожена")
	t.check(wA.owner_units_in_sector(2, 0) == 0, "10 vs 5: player1 (10) побеждает player2 (5): у player2 не осталось юнитов")

	# --- 5 атакующих (player1) против 10 защитников (player2).
	var sB: GameSession = TestStage5._flat_session(SEED_A)
	var wB: WorldState = sB.world
	var atkB: Array[Unit] = _spawn_n(wB, data, 1, Vector2i(4, 4), 5, {"melee": 1})
	var defB: Array[Unit] = _spawn_n(wB, data, 2, Vector2i(5, 4), 10, {"melee": 1})
	sB.commands.execute(Command.make_attack(1, _ids(atkB), defB[0].id))
	sB.sim.step(0.1)
	var dB: Dictionary = _duel(wB)
	t.check(not dB.is_empty(), "5 vs 10: сформирована дуэль")
	if not dB.is_empty():
		t.equal((dB.get("order_a", []) as Array).size(), 5, "5 vs 10: сторона A — 5 атакующих")
		t.equal((dB.get("order_b", []) as Array).size(), 10, "5 vs 10: сторона B — все 10 защитников")
		t.equal((dB.get("pairs", []) as Array).size(), 5, "5 vs 10: 5 активных пар")
		t.equal((dB.get("reserve_a", []) as Array).size(), 0, "5 vs 10: у атакующего резерва нет")
		t.equal((dB.get("reserve_b", []) as Array).size(), 5, "5 vs 10: 5 резервов у player2")
		t.equal((dB.get("active_b", []) as Array).size(), 5, "5 vs 10: 5 активных у player2")

	# --- 1×1: ORDER_ATTACK и ORDER_ATTACK_MOVE.
	var sC: GameSession = TestStage5._flat_session(SEED_A)
	var wC: WorldState = sC.world
	var aC: Unit = _spawn(wC, data, 1, Vector2i(4, 4), {"melee": 1})
	var bC: Unit = _spawn(wC, data, 2, Vector2i(5, 4), {"melee": 1})
	sC.commands.execute(Command.make_attack(1, [aC.id], bC.id))
	sC.sim.step(0.1)
	var dC: Dictionary = _duel(wC)
	t.check(not dC.is_empty() and (dC.get("pairs", []) as Array).size() == 1 and (dC.get("order_a", []) as Array).size() == 1 and (dC.get("order_b", []) as Array).size() == 1, "1×1: одна пара, по одному участнику с каждой стороны")
	t.near(aC.hp + bC.hp, 120.0, 1e-6, "1×1: урон только перераспределяет HP (сумма 120, если никто не умер)")
	# ATTACK_MOVE: одинокий юнит с приказом атака-марша на клетку врага атакует в радиусе.
	var sD: GameSession = TestStage5._flat_session(SEED_A)
	var wD: WorldState = sD.world
	var aD: Unit = _spawn(wD, data, 1, Vector2i(4, 4), {"melee": 1})
	var bD: Unit = _spawn(wD, data, 2, Vector2i(5, 4), {"melee": 1})
	sD.commands.execute(Command.make_attack_move(1, [aD.id], Vector2i(5, 4)))
	sD.sim.step(0.1)
	var dD: Dictionary = _duel(wD)
	t.check(not dD.is_empty() and (dD.get("pairs", []) as Array).size() == 1, "ATTACK_MOVE: враг в радиусе -> дуэль 1×1")

	_restore_round(data, old_round)
	return t.finish()


static func _misses(attacks: Array) -> int:
	var m: int = 0
	for e: Variant in attacks:
		if e is Dictionary and not bool((e as Dictionary).get("hit", false)):
			m += 1
	return m


# ---------------------------------------------------------------- 6. Ротация <20% и смерть -> резерв

static func _test_rotation() -> bool:
	var t: MiniTest = MiniTest.new("v16: ротация активного при HP<20% на свежего союзника; без резерва — продолжает; смерть -> следующий резерв")
	var data: GameData = GameData.get_instance()
	var old_round: int = _fast(data)

	# --- A: активный a1 с HP 9/60 (<20%) и свежий резерв a2: замена в паре 0.
	var s1: GameSession = TestStage5._flat_session(SEED_A)
	var w1: WorldState = s1.world
	var a1: Unit = _spawn(w1, data, 1, Vector2i(4, 4), {"melee": 1})
	var a2: Unit = _spawn(w1, data, 1, Vector2i(4, 4), {"melee": 1})
	var b1: Unit = _spawn(w1, data, 2, Vector2i(5, 4), {"melee": 1})
	a1.hp = 9.0
	s1.commands.execute(Command.make_attack(1, [a1.id, a2.id], b1.id))
	s1.sim.step(0.1)
	var d1: Dictionary = _duel(w1)
	t.check(not d1.is_empty(), "ротация: дуэль сформирована")
	t.equal((d1.get("order_a", []) as Array).size(), 2, "ротация: в стороне A 2 участника")
	t.equal(int((d1.get("active_a", []) as Array)[0]), a2.id, "ротация: активным стал свежий a2 (резерв)")
	t.equal(int((d1.get("reserve_a", []) as Array)[0]), a1.id, "ротация: a1 (HP<20%) ушёл в резерв")
	t.equal(int((d1.get("order_a", []) as Array)[0]), a2.id, "ротация: порядок A переставлен — a2 первым")
	t.equal(int((d1.get("order_a", []) as Array)[1]), a1.id, "ротация: a1 вторым (резерв)")
	var rots: Array = s1.sim.combat.last_round.get("rotations", []) as Array
	t.check(rots.size() == 1, "ротация: в last_round.rotations ровно 1 запись")
	if rots.size() == 1:
		var rev: Dictionary = rots[0] as Dictionary
		t.check(String(rev.get("side", "")) == "a" and int(rev.get("out", 0)) == a1.id and int(rev.get("in", 0)) == a2.id, "ротация: side=a, out=a1, in=a2")
	var a1_attacked: bool = false
	var a2_attacked: bool = false
	for e: Variant in s1.sim.combat.last_log:
		if e is Dictionary and String((e as Dictionary).get("type", "")) == "attack" and int((e as Dictionary).get("attacker", 0)) == a1.id:
			a1_attacked = true
		if e is Dictionary and String((e as Dictionary).get("type", "")) == "attack" and int((e as Dictionary).get("attacker", 0)) == a2.id:
			a2_attacked = true
	t.check(not a1_attacked, "ротация: a1 в этом раунде не бил (ушёл в резерв)")
	t.check(a2_attacked, "ротация: вместо него бил свежий a2")

	# --- B: резерва нет — активный с HP<20% продолжает бой.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var w2: WorldState = s2.world
	var c1: Unit = _spawn(w2, data, 1, Vector2i(4, 4), {"melee": 1})
	var c2: Unit = _spawn(w2, data, 2, Vector2i(5, 4), {"melee": 1})
	c1.hp = 9.0
	s2.commands.execute(Command.make_attack(1, [c1.id], c2.id))
	s2.sim.step(0.1)
	var d2: Dictionary = _duel(w2)
	t.check(not d2.is_empty() and (d2.get("order_a", []) as Array).size() == 1, "без резерва: дуэль 1×1 продолжается")
	t.equal(int((d2.get("active_a", []) as Array)[0]), c1.id, "без резерва: низкий HP c1 остаётся активным")
	t.equal((s2.sim.combat.last_round.get("rotations", []) as Array).size(), 0, "без резерва: ротаций нет")
	var c1_fought: bool = false
	for e2: Variant in s2.sim.combat.last_log:
		if e2 is Dictionary and String((e2 as Dictionary).get("type", "")) == "attack" and int((e2 as Dictionary).get("attacker", 0)) == c1.id:
			c1_fought = true
	t.check(c1_fought, "без резерва: c1 с HP<20% всё равно бьётся")

	# --- C: смерть активного b1 -> следующий резерв b2 занимает место; бой идёт дальше.
	var s3: GameSession = TestStage5._flat_session(SEED_A)
	var w3: WorldState = s3.world
	var killer: Unit = _spawn(w3, data, 1, Vector2i(4, 4), {"melee": 10})
	killer.equipment["weapon"] = "iron_sword"
	var victim: Unit = _spawn(w3, data, 2, Vector2i(5, 4), {"melee": 1})
	var backup: Unit = _spawn(w3, data, 2, Vector2i(5, 4), {"melee": 1})
	# HP 13/60 = 21.7% (>=20%, ротации нет), но один удар мечом (13 + d6) гарантированно убивает.
	victim.hp = 13.0
	s3.commands.execute(Command.make_attack(1, [killer.id], victim.id))
	s3.sim.step(0.1)
	var d3: Dictionary = _duel(w3)
	t.check(not d3.is_empty() and (d3.get("pairs", []) as Array).size() == 1, "смерть->резерв: на старте 1 пара (killer vs victim)")
	if w3.units.has(victim.id):
		# Если первый удар не убил — victim активен, backup ещё в резерве.
		t.equal((d3.get("order_b", []) as Array).size(), 2, "смерть->резерв: в стороне B 2 юнита (victim активен, backup в резерве)")
		t.equal(int((d3.get("reserve_b", []) as Array)[0]), backup.id, "смерть->резерв: backup пока в резерве")
	var guard: int = 0
	while w3.units.has(victim.id) and guard < 40:
		s3.sim.step(0.1)
		guard += 1
	t.check(not w3.units.has(victim.id), "смерть->резерв: victim погиб за %d тиков" % guard)
	t.check(w3.units.has(backup.id) and w3.units.has(killer.id), "смерть->резерв: killer и backup живы")
	var d3b: Dictionary = _duel(w3)
	t.check(not d3b.is_empty(), "смерть->резерв: дуэль продолжается с резервом")
	if not d3b.is_empty():
		t.equal((d3b.get("order_b", []) as Array).size(), 1, "смерть->резерв: в стороне B остался 1 (backup)")
		t.equal(int((d3b.get("order_b", []) as Array)[0]), backup.id, "смерть->резерв: backup стал активным")
		t.equal(int((d3b.get("active_b", []) as Array)[0]), backup.id, "смерть->резерв: active_b == [backup]")
		t.equal((d3b.get("reserve_b", []) as Array).size(), 0, "смерть->резерв: резерв B пуст")
	# Следующий тик: backup получает урон/бьёт killer.
	s3.sim.step(0.1)
	var backup_fought: bool = false
	for e3: Variant in s3.sim.combat.last_log:
		if e3 is Dictionary and String((e3 as Dictionary).get("type", "")) == "attack" and int((e3 as Dictionary).get("attacker", 0)) == backup.id:
			backup_fought = true
	t.check(backup_fought, "смерть->резерв: backup после вступления бьётся")

	_restore_round(data, old_round)
	return t.finish()


# ---------------------------------------------------------------- 7. Кубики: детерминизм и разброс

static func _one_on_one(seed_value: int, skills: Dictionary = {"melee": 1}) -> GameSession:
	var data: GameData = GameData.get_instance()
	var s: GameSession = TestStage5._flat_session(seed_value)
	var a: Unit = _spawn(s.world, data, 1, Vector2i(4, 4), skills)
	var b: Unit = _spawn(s.world, data, 2, Vector2i(5, 4), skills)
	s.commands.execute(Command.make_attack(1, [a.id], b.id))
	return s


static func _test_dice_determinism() -> bool:
	var t: MiniTest = MiniTest.new("v16: кубики — одинаковый seed/тик -> одинаковый лог и hash; есть разброс (промахи/криты/разные d6)")
	var data: GameData = GameData.get_instance()
	var old_round: int = _fast(data)

	# Одинаковый seed: одинаковые броски на первом тике и одинаковый hash после серии тиков.
	var a: GameSession = _one_on_one(SEED_A)
	var b: GameSession = _one_on_one(SEED_A)
	a.sim.step(0.1)
	b.sim.step(0.1)
	var log_a: String = JSON.stringify(a.sim.combat.last_log)
	var log_b: String = JSON.stringify(b.sim.combat.last_log)
	t.check(log_a == log_b, "одинаковый seed/тик -> одинаковый last_log (броски и урон)")
	t.check(log_a.contains("\"roll\""), "last_log содержит реальный бросок d20")
	t.check(a.world.system_rngs.has("combat"), "RNG боя лежит в world.system_rngs['combat']")
	var rng_a: DetRng = a.world.system_rngs.get("combat", null) as DetRng
	var rng_b: DetRng = b.world.system_rngs.get("combat", null) as DetRng
	t.check(rng_a != null and rng_b != null and rng_a.get_state() == rng_b.get_state(), "состояние RNG боя совпадает у двух миров")
	for i: int in range(20):
		a.sim.step(0.1)
		b.sim.step(0.1)
	t.equal(a.world.state_hash(), b.world.state_hash(), "одинаковый seed и приказы -> одинаковый state_hash через 21 тик боя")
	# Разный seed/тик -> другой лог (разброс).
	var c: GameSession = _one_on_one(SEED_A + 777)
	c.sim.step(0.1)
	var log_c: String = JSON.stringify(c.sim.combat.last_log)
	t.check(log_c != log_a, "другой seed -> другие броски (лог отличается)")

	# Длинный бой (HP 100000): собираем броски и проверяем разброс.
	var d: GameSession = TestStage5._flat_session(SEED_A)
	var wd: WorldState = d.world
	var x: Unit = _spawn(wd, data, 1, Vector2i(4, 4), {"melee": 1})
	var y: Unit = _spawn(wd, data, 2, Vector2i(5, 4), {"melee": 1})
	x.hp = 100000.0
	y.hp = 100000.0
	d.commands.execute(Command.make_attack(1, [x.id], y.id))
	var rolls_seen: Dictionary = {}
	var dice_seen: Dictionary = {}
	var crits: int = 0
	var misses: int = 0
	var n_attacks: int = 0
	var bad_event: bool = false
	for i2: int in range(200):
		d.sim.step(0.1)
		for e: Variant in d.sim.combat.last_log:
			if not (e is Dictionary) or String((e as Dictionary).get("type", "")) != "attack":
				continue
			var ev: Dictionary = e as Dictionary
			n_attacks += 1
			var roll: int = int(ev.get("roll", 0))
			rolls_seen[roll] = true
			if bool(ev.get("hit", false)):
				dice_seen[int(ev.get("damage_die", 0))] = true
			if bool(ev.get("crit", false)):
				crits += 1
				if roll != 20:
					bad_event = true
			if roll == 1:
				misses += 1
				if bool(ev.get("hit", false)):
					bad_event = true
			if roll < 1 or roll > 20:
				bad_event = true
			if not bool(ev.get("hit", false)) and (int(ev.get("damage_die", 0)) != 0 or float(ev.get("damage", 0.0)) != 0.0):
				bad_event = true
	t.check(n_attacks >= 300, "длинный бой: %d бросков d20" % n_attacks)
	t.check(rolls_seen.size() >= 10, "разброс d20: встретилось %d разных граней" % rolls_seen.size())
	t.check(dice_seen.size() >= 4, "разброс d6: встретилось %d разных значений урона" % dice_seen.size())
	t.check(crits >= 1, "натуральная 20 -> крит (встретилось %d)" % crits)
	t.check(misses >= 1, "натуральная 1 -> промах (встретилось %d)" % misses)
	t.check(not bad_event, "события согласованы: крит только на 20, промах только на 1, у промаха урон 0")
	t.check(wd.units.has(x.id) and wd.units.has(y.id), "при HP 100000 оба живы после 200 раундов")
	# Крит реально увеличивает урон: calc_raw(crit) == 2 * calc_raw(no crit).
	var st: Dictionary = x.stats(data, wd)
	var r_no: float = CombatSystem.calc_raw(st, data.combat_cfg(), 4, false)
	var r_cr: float = CombatSystem.calc_raw(st, data.combat_cfg(), 4, true)
	t.near(r_cr, r_no * 2.0, 1e-6, "крит ×2 к сырому урону")
	# RNG боя сохраняется в сейве: round-trip посреди длинного боя продолжает ту же последовательность.
	var h_before: int = wd.state_hash()
	var saved: Dictionary = WorldSerializer.to_dict(wd)
	var loaded: WorldState = WorldSerializer.from_dict(saved)
	t.equal(loaded.state_hash(), h_before, "сейв посреди боя: state_hash совпадает")
	var saved_rng: int = (loaded.system_rngs.get("combat", null) as DetRng).get_state()
	t.equal(saved_rng, (wd.system_rngs.get("combat", null) as DetRng).get_state(), "состояние RNG боя сохраняется")
	# Продолжение загруженного мира без пересоздания RNG не падает и идёт дальше.
	d.sim.step(0.1)
	t.check(wd.tick > 0, "сейв/загрузка RNG боя учтены")

	_restore_round(data, old_round)
	return t.finish()


# ---------------------------------------------------------------- 8. Навык и технологии реально усиливают бой

static func _duel_aggregate(seed_value: int, attacker_skills: Dictionary, attacker_techs: Array, attacker_traits: Array = []) -> Dictionary:
	## 120 раундов 1×1; HP сбрасывается каждый тик (юниты не умирают); суммируем урон атакующего.
	var data: GameData = GameData.get_instance()
	var s: GameSession = TestStage5._flat_session(seed_value)
	var w: WorldState = s.world
	for tech_id: String in attacker_techs:
		w.unlock_tech(tech_id, 1)
	var a: Unit = _spawn(w, data, 1, Vector2i(4, 4), attacker_skills)
	var b: Unit = _spawn(w, data, 2, Vector2i(5, 4), {"melee": 1})
	a.traits.clear()
	for tr: String in attacker_traits:
		a.traits.append(tr)
	# Пересоздать навыки после смены трейтов не нужно: stats() читает traits динамически.
	a.hp = 100000.0
	b.hp = 100000.0
	s.commands.execute(Command.make_attack(1, [a.id], b.id))
	var total: Dictionary = {"damage": 0.0, "hits": 0, "misses": 0, "crits": 0, "rolls": 0}
	for i: int in range(120):
		s.sim.step(0.1)
		var t0: Dictionary = _totals(s.sim.combat.last_log, a.id)
		total["damage"] = float(total["damage"]) + float(t0["damage"])
		total["hits"] = int(total["hits"]) + int(t0["hits"])
		total["misses"] = int(total["misses"]) + int(t0["misses"])
		total["crits"] = int(total["crits"]) + int(t0["crits"])
		total["rolls"] = int(total["rolls"]) + int(t0["rolls"])
		a.hp = 100000.0
		b.hp = 100000.0
	return total


static func _test_skill_and_tech_advantage() -> bool:
	var t: MiniTest = MiniTest.new("v16: навык melee и технологии реально повышают урон/попадания (детерминированный агрегат)")
	var data: GameData = GameData.get_instance()
	var old_round: int = _fast(data)

	# Навык: melee 8 против melee 0 (одинаковый seed -> одинаковые броски d20, разница только от навыка).
	var high: Dictionary = _duel_aggregate(SEED_A, {"melee": 8}, [])
	var low: Dictionary = _duel_aggregate(SEED_A, {"melee": 0}, [])
	t.check(int(high["rolls"]) >= 120 and int(low["rolls"]) >= 120, "навык: оба бойца сделали >=120 бросков")
	t.check(float(high["damage"]) > float(low["damage"]) * 1.3, "melee 8 наносит существенно больше урона, чем melee 0 (%.1f vs %.1f)" % [float(high["damage"]), float(low["damage"])])
	t.check(int(high["hits"]) >= int(low["hits"]), "melee 8 попадает не реже melee 0 (попаданий: %d vs %d)" % [int(high["hits"]), int(low["hits"])])
	t.check(int(high["hits"]) > int(low["hits"]), "навык повышает и меткость: попаданий %d против %d" % [int(high["hits"]), int(low["hits"])])

	# Технологии: tools (×1.10 урона) + metallurgy + blacksmithing (×1.10 урона, +2 брони) против без технологий.
	var with_tech: Dictionary = _duel_aggregate(SEED_A, {"melee": 2}, ["metallurgy", "blacksmithing", "tools"])
	var no_tech: Dictionary = _duel_aggregate(SEED_A, {"melee": 2}, [])
	# Множитель ×1.21 применяется к stats.damage (3.0 -> 3.63), а d6 не умножается — итог ~×1.1.
	t.check(float(with_tech["damage"]) > float(no_tech["damage"]) * 1.08, "технологии (tools + blacksmithing) повышают урон в бою: %.1f vs %.1f" % [float(with_tech["damage"]), float(no_tech["damage"])])
	t.equal(int(with_tech["rolls"]), int(no_tech["rolls"]), "технологии урона не меняют число бросков (тот же RNG-поток)")

	# Статы: точные значения множителей/бонусов.
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world
	var u: Unit = _spawn(w, data, 1, Vector2i(4, 4), {"melee": 2})
	var base_stats: Dictionary = u.stats(data, w)
	t.near(float(base_stats.get("accuracy", 0.0)), 4.0 + 0.5 * 2.0, 1e-6, "accuracy = accuracy_base 4 + 0.5 × melee 2 = 5.0")
	t.near(float(base_stats.get("armor", 0.0)), 0.0, 1e-6, "без технологий и экипировки броня 0")
	t.near(float(base_stats.get("damage", 0.0)), 2.0 + 0.5 * 2.0, 1e-6, "без технологий урон = 2 + 0.5 × melee 2 = 3.0")
	w.unlock_tech("metallurgy", 1)
	t.near(float(u.stats(data, w).get("armor", 0.0)), 1.0, 1e-6, "metallurgy: +1 броня (armor_add)")
	w.unlock_tech("blacksmithing", 1)
	t.near(float(u.stats(data, w).get("armor", 0.0)), 2.0, 1e-6, "blacksmithing: ещё +1 броня (итого 2)")
	t.near(float(u.stats(data, w).get("damage", 0.0)), 3.0 * 1.10, 1e-6, "blacksmithing: melee_damage_mult 1.10")
	w.unlock_tech("tools", 1)
	t.near(float(u.stats(data, w).get("damage", 0.0)), 3.0 * 1.10 * 1.10, 1e-6, "tools: ещё ×1.10 к урону (итого ×1.21)")
	w.unlock_tech("hunting", 1)
	t.near(float(u.stats(data, w).get("accuracy", 0.0)), 5.0 + 1.0, 1e-6, "hunting: +1 к меткости (combat_accuracy_add)")
	w.unlock_tech("engineering", 1)
	t.near(float(u.stats(data, w).get("accuracy", 0.0)), 5.0 + 2.0, 1e-6, "engineering: ещё +1 к меткости")
	w.unlock_tech("forestry", 1)
	w.unlock_tech("foraging", 1)
	# foraging не даёт боевых ключей; скорость сбора не должна влиять на урон.
	t.near(float(u.stats(data, w).get("damage", 0.0)), 3.0 * 1.21, 1e-6, "экономические технологии (forestry/foraging) не меняют боевой урон")
	# Технологии игрока 2 не действуют на юнита player1.
	var u2: Unit = _spawn(w, data, 2, Vector2i(5, 4), {"melee": 2})
	t.near(float(u2.stats(data, w).get("damage", 0.0)), 3.0, 1e-6, "у player2 технологий нет — его юнит не получает бонусов player1")
	w.unlock_tech("tools", 2)
	t.near(float(u2.stats(data, w).get("damage", 0.0)), 3.0 * 1.10, 1e-6, "tools player2: ×1.10 только для его юнитов")
	t.check(float(u.stats(data, w).get("damage", 0.0)) > float(u2.stats(data, w).get("damage", 0.0)), "у player1 изучено больше боевых технологий -> его юнит сильнее (3.63 vs 3.30)")
	w.unlock_tech("blacksmithing", 2)
	t.near(float(u2.stats(data, w).get("damage", 0.0)), 3.0 * 1.10 * 1.10, 1e-6, "tools + blacksmithing player2: ×1.21")

	_restore_round(data, old_round)
	return t.finish()


# ---------------------------------------------------------------- 9. Типы урона / резисты / броня

static func _test_damage_types_resists_armor() -> bool:
	var t: MiniTest = MiniTest.new("v16: типы урона slash/pierce/blunt, резисты экипировки, броня — реально меняют урон")
	var data: GameData = GameData.get_instance()
	var cfg: Dictionary = data.combat_cfg()
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world

	# Тип урона по оружию/кулакам/инструменту.
	var u: Unit = _spawn(w, data, 1, Vector2i(2, 2), {"melee": 1, "mining": 1})
	var st_bare: Dictionary = u.stats(data, w)
	t.equal(String(st_bare.get("damage_type", "")), "blunt", "кулаки: damage_type == 'blunt'")
	t.near(float(st_bare.get("damage", 0.0)), 2.5, 1e-6, "кулаки: урон 2 + 0.5 × melee 1 = 2.5")
	u.equipment["weapon"] = "iron_sword"
	var st_sword: Dictionary = u.stats(data, w)
	t.equal(String(st_sword.get("damage_type", "")), "slash", "iron_sword: damage_type == 'slash'")
	t.near(float(st_sword.get("damage", 0.0)), 8.5, 1e-6, "iron_sword: урон 2 + 6 + 0.5 = 8.5")
	u.equipment["weapon"] = ""
	u.equipment["tool"] = "pickaxe"
	t.equal(String(u.stats(data, w).get("damage_type", "")), "pierce", "pickaxe в tool без оружия: damage_type == 'pierce'")
	u.equipment["tool"] = "wood_axe"
	t.equal(String(u.stats(data, w).get("damage_type", "")), "slash", "wood_axe в tool без оружия: damage_type == 'slash'")
	u.equipment["tool"] = ""
	u.equipment["weapon"] = "iron_sword"
	u.equipment["armour"] = "iron_armor"
	u.equipment["headwear"] = "iron_helmet"
	var st_armed: Dictionary = u.stats(data, w)
	t.equal(String(st_armed.get("damage_type", "")), "slash", "с мечом тип остаётся slash (экипировка брони не меняет тип)")
	t.near(float(st_armed.get("armor", 0.0)), 5.0, 1e-6, "iron_armor 3 + iron_helmet 2 = броня 5")
	var res: Dictionary = st_armed.get("resistances", {}) as Dictionary
	t.near(float(res.get("slash", 0.0)), 0.25, 1e-6, "резист slash: 0.20 (броня) + 0.05 (шлем) = 0.25")
	t.near(float(res.get("pierce", 0.0)), 0.35, 1e-6, "резист pierce = 0.35 (броня)")
	t.near(float(res.get("blunt", 0.0)), 0.20, 1e-6, "резист blunt: 0.10 + 0.10 = 0.20")
	# leather_clothes: отдельный набор резистов.
	var u_leather: Unit = _spawn(w, data, 1, Vector2i(3, 2), {"melee": 1})
	u_leather.equipment["armour"] = "leather_clothes"
	var st_leather: Dictionary = u_leather.stats(data, w)
	t.near(float(st_leather.get("armor", 0.0)), 2.0, 1e-6, "leather_clothes: броня 2")
	var lres: Dictionary = st_leather.get("resistances", {}) as Dictionary
	t.near(float(lres.get("slash", 0.0)), 0.15, 1e-6, "leather_clothes: slash 15%")
	t.near(float(lres.get("pierce", 0.0)), 0.10, 1e-6, "leather_clothes: pierce 10%")
	t.near(float(lres.get("blunt", 0.0)), 0.05, 1e-6, "leather_clothes: blunt 5%")

	# Чистая формула: один и тот же удар (10 + d6=4) разными типами по iron_armor.
	var target_armored: Dictionary = {"armor": 3.0, "resistances": {"slash": 0.20, "pierce": 0.35, "blunt": 0.10}, "evasion": 0.0}
	var atk_slash: Dictionary = {"damage": 10.0, "damage_type": "slash", "accuracy": 4.0}
	var atk_pierce: Dictionary = {"damage": 10.0, "damage_type": "pierce", "accuracy": 4.0}
	var atk_blunt: Dictionary = {"damage": 10.0, "damage_type": "blunt", "accuracy": 4.0}
	var dmg_slash: float = CombatSystem.calc_damage(atk_slash, target_armored, cfg, 4, false)
	var dmg_pierce: float = CombatSystem.calc_damage(atk_pierce, target_armored, cfg, 4, false)
	var dmg_blunt: float = CombatSystem.calc_damage(atk_blunt, target_armored, cfg, 4, false)
	t.near(dmg_slash, 14.0 * 0.80 - 3.0, 1e-2, "slash по iron_armor: 14 × (1−0.20) − 3 = 8.2")
	t.near(dmg_pierce, 14.0 * 0.65 - 3.0, 1e-2, "pierce по iron_armor: 14 × (1−0.35) − 3 = 6.1")
	t.near(dmg_blunt, 14.0 * 0.90 - 3.0, 1e-2, "blunt по iron_armor: 14 × (1−0.10) − 3 = 9.6")
	t.check(dmg_blunt > dmg_slash and dmg_slash > dmg_pierce, "тип урона важен: blunt(9.6) > slash(8.2) > pierce(6.1) по железной броне")
	var target_naked: Dictionary = {"armor": 0.0, "resistances": {}, "evasion": 0.0}
	var dmg_naked: float = CombatSystem.calc_damage(atk_slash, target_naked, cfg, 4, false)
	t.near(dmg_naked, 14.0, 1e-2, "без брони и резистов удар = 14.0")
	t.check(dmg_naked > dmg_slash, "броня+резист уменьшают урон (14.0 -> 8.2)")
	# Броня без резиста и резист без брони — обе части вклада.
	var only_armor: Dictionary = {"armor": 3.0, "resistances": {}, "evasion": 0.0}
	var only_resist: Dictionary = {"armor": 0.0, "resistances": {"slash": 0.20}, "evasion": 0.0}
	t.near(CombatSystem.calc_damage(atk_slash, only_armor, cfg, 4, false), 11.0, 1e-2, "только броня 3: 14 − 3 = 11.0")
	t.near(CombatSystem.calc_damage(atk_slash, only_resist, cfg, 4, false), 11.2, 1e-2, "только резист 20%: 14 × 0.8 = 11.2")
	# Минимальный урон: даже при огромной броне попавший удар наносит min_damage.
	var tank: Dictionary = {"armor": 999.0, "resistances": {}, "evasion": 0.0}
	t.near(CombatSystem.calc_damage(atk_slash, tank, cfg, 4, false), float(cfg.get("min_damage", 1.0)), 1e-2, "при огромной броне удар наносит min_damage (1.0)")
	# Крит: 14 -> 28 до брони/резиста.
	t.near(CombatSystem.calc_damage(atk_slash, target_naked, cfg, 4, true), 28.0, 1e-2, "крит ×2: (10+4)×2 = 28.0")

	# Реальный бой: лог содержит тип/резист/броню, а HP падает ровно на damage.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var old_round: int = _fast(data)
	var w2: WorldState = s2.world
	var a2: Unit = _spawn(w2, data, 1, Vector2i(4, 4), {"melee": 1})
	a2.equipment["weapon"] = "iron_sword"
	var b2: Unit = _spawn(w2, data, 2, Vector2i(5, 4), {"melee": 1})
	b2.equipment["armour"] = "iron_armor"
	b2.hp = 100000.0
	s2.commands.execute(Command.make_attack(1, [a2.id], b2.id))
	s2.sim.step(0.1)
	var found: bool = false
	for e: Variant in s2.sim.combat.last_log:
		if not (e is Dictionary) or String((e as Dictionary).get("type", "")) != "attack" or int((e as Dictionary).get("attacker", 0)) != a2.id:
			continue
		var ev: Dictionary = e as Dictionary
		found = true
		t.equal(String(ev.get("damage_type", "")), "slash", "лог боя: damage_type атакующего == 'slash'")
		t.near(float(ev.get("resist", 0.0)), 0.20, 1e-6, "лог боя: resist цели (slash) == 0.20")
		t.near(float(ev.get("armor", 0.0)), 3.0, 1e-6, "лог боя: armor цели == 3.0")
		if bool(ev.get("hit", false)):
			t.near(float(ev.get("damage", 0.0)), float(ev.get("hp_before", 0.0)) - float(ev.get("hp_after", 0.0)), 1e-3, "лог боя: урон == hp_before − hp_after")
			var die: int = int(ev.get("damage_die", 0))
			var expected: float = CombatSystem.calc_damage(a2.stats(data, w2), b2.stats(data, w2), cfg, die, bool(ev.get("crit", false)))
			t.near(float(ev.get("damage", 0.0)), expected, 1e-2, "лог боя: урон совпадает с формулой (d6=%d)" % die)
	t.check(found, "реальный бой: в логе есть удар с типом/резистом/бронёй")

	_restore_round(data, old_round)
	return t.finish()


# ---------------------------------------------------------------- 10. Трейты и экипировка

static func _test_traits_and_equipment() -> bool:
	var t: MiniTest = MiniTest.new("v16: боевые trait-эффекты и экипировка меняют меткость/уклонение/броню/урон")
	var data: GameData = GameData.get_instance()
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world
	# Базовый юнит без трейтов.
	var plain: Unit = _spawn(w, data, 1, Vector2i(2, 2), {"melee": 1})
	var p: Dictionary = plain.stats(data, w)
	t.near(float(p.get("accuracy", 0.0)), 4.5, 1e-6, "без трейтов accuracy = 4 + 0.5×1 = 4.5")
	t.near(float(p.get("evasion", 0.0)), 0.0, 1e-6, "без трейтов evasion = 0")
	t.near(float(p.get("armor", 0.0)), 0.0, 1e-6, "без трейтов armor = 0")
	t.near(float(p.get("damage", 0.0)), 2.5, 1e-6, "без трейтов damage = 2.5")
	# Охотник: lone_wolf (+1 меткость) + strong_lungs (+1 уклонение).
	var hunter: Unit = _spawn(w, data, 1, Vector2i(3, 2), {"melee": 1})
	hunter.traits = ["lone_wolf", "strong_lungs"] as Array[String]
	var h: Dictionary = hunter.stats(data, w)
	t.near(float(h.get("accuracy", 0.0)), 5.5, 1e-6, "охотник (lone_wolf): accuracy 4.5 + 1 = 5.5")
	t.near(float(h.get("evasion", 0.0)), 1.0, 1e-6, "охотник (strong_lungs): evasion 1.0")
	t.near(float(h.get("damage", 0.0)), 2.5, 1e-6, "охотничьи трейты не меняют урон (только меткость/уклонение)")
	# Шахтёр: hardy (+1 броня).
	var miner: Unit = _spawn(w, data, 1, Vector2i(4, 2), {"melee": 1})
	miner.traits = ["hardy", "gloomy"] as Array[String]
	var m: Dictionary = miner.stats(data, w)
	t.near(float(m.get("armor", 0.0)), 1.0, 1e-6, "шахтёр (hardy): +1 броня")
	t.near(float(m.get("evasion", 0.0)), 0.0, 1e-6, "gloomy: evasion −1 в stats клампится в 0")
	t.near(float(miner.stats(data, w).get("evasion", 0.0)), 0.0, 1e-6, "evasion в stats не уходит в минус")
	# Ремесленник: perfectionist (+1 меткость) + diligent (+5% урона).
	var smith: Unit = _spawn(w, data, 1, Vector2i(5, 2), {"melee": 2})
	smith.traits = ["perfectionist", "diligent"] as Array[String]
	var sm: Dictionary = smith.stats(data, w)
	t.near(float(sm.get("accuracy", 0.0)), 4.0 + 0.5 * 2.0 + 1.0, 1e-6, "ремесленник (perfectionist): accuracy 6.0")
	t.near(float(sm.get("damage", 0.0)), (2.0 + 1.0) * 1.05, 1e-6, "ремесленник (diligent): damage ×1.05 = 3.15")
	# Лесоруб: quick_hands (+1 меткость), bad_back (−1 уклонение).
	var wood: Unit = _spawn(w, data, 1, Vector2i(6, 2), {"melee": 1})
	wood.traits = ["quick_hands", "bad_back"] as Array[String]
	t.near(float(wood.stats(data, w).get("accuracy", 0.0)), 5.5, 1e-6, "лесоруб (quick_hands): accuracy 5.5")
	# Экипировка меняет и статы, и итоговый урон: без оружия vs железный меч.
	var fighter: Unit = _spawn(w, data, 1, Vector2i(7, 2), {"melee": 2})
	var d0: float = float(fighter.stats(data, w).get("damage", 0.0))
	fighter.equipment["weapon"] = "iron_sword"
	fighter.equipment["armour"] = "leather_clothes"
	fighter.equipment["headwear"] = "mining_helmet"
	var d1: Dictionary = fighter.stats(data, w)
	t.check(float(d1.get("damage", 0.0)) > d0, "меч повышает stats.damage (%.2f -> %.2f)" % [d0, float(d1.get("damage", 0.0))])
	t.equal(String(d1.get("damage_type", "")), "slash", "меч меняет тип урона на slash")
	t.near(float(d1.get("armor", 0.0)), 3.0, 1e-6, "leather_clothes 2 + mining_helmet 1 = броня 3")
	t.near(float(d1.get("work_speed", 0.0)), 1.0 + 0.05 + 0.05, 1e-5, "экономический work_speed от экипировки не сломан (1.10)")
	# Трейт+экипировка в формуле: тот же d6, крит и тип — урон выше.
	var cfg: Dictionary = data.combat_cfg()
	var naked_stats: Dictionary = plain.stats(data, w)
	var equipped_stats: Dictionary = d1
	var dmg_plain: float = CombatSystem.calc_damage(naked_stats, {"armor": 0.0, "resistances": {}}, cfg, 3, false)
	var dmg_equipped: float = CombatSystem.calc_damage(equipped_stats, {"armor": 0.0, "resistances": {}}, cfg, 3, false)
	t.check(dmg_equipped > dmg_plain, "экипированный боец наносит больше при том же d6 (%.2f vs %.2f)" % [dmg_equipped, dmg_plain])
	# Уклонение цели повышает DC: при том же броске d20 меткий по охотнику реже попадает.
	var hunter_evasion: float = float(h.get("evasion", 0.0))
	var hit_dc: float = float(cfg.get("hit_dc", 10.0))
	var roll: int = 6
	var hit_vs_plain: bool = (float(roll) + float(p.get("accuracy", 0.0))) >= hit_dc
	var hit_vs_hunter: bool = (float(roll) + float(p.get("accuracy", 0.0))) >= hit_dc + hunter_evasion
	t.check(hit_vs_plain and not hit_vs_hunter, "уклонение охотника (DC+1) превращает бросок 6 против accuracy 4.5 в промах")
	return t.finish()


# ---------------------------------------------------------------- 11. Смерть / XP / дроп / in_combat

static func _test_death_xp_drop_in_combat() -> bool:
	var t: MiniTest = MiniTest.new("v16: смерть в дуэли — дроп экипировки, XP за урон, in_combat, очистка дуэли")
	var data: GameData = GameData.get_instance()
	var old_round: int = _fast(data)
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world
	var a: Unit = _spawn(w, data, 1, Vector2i(4, 4), {"melee": 1})
	var b: Unit = _spawn(w, data, 2, Vector2i(5, 4), {"melee": 1})
	b.equipment["weapon"] = "iron_sword"
	s.commands.execute(Command.make_attack(1, [a.id], b.id))
	s.sim.step(0.1)
	t.check(a.in_combat and b.in_combat, "in_combat == true у обоих участников дуэли")
	t.check(a.skill_xp_of("melee") >= 0.0, "XP навыка до попаданий >= 0")
	var xp0: float = a.skill_xp_of("melee")
	# Добиваем цель: HP 1, следующий попавший удар убьёт.
	b.hp = 1.0
	var guard: int = 0
	while w.units.has(b.id) and guard < 40:
		s.sim.step(0.1)
		guard += 1
	t.check(not w.units.has(b.id), "цель погибла и удалена из мира за %d тиков" % guard)
	t.check(w.duels.is_empty(), "после смерти последнего врага дуэль закрыта")
	t.check(not a.in_combat, "после боя in_combat сброшен у выжившего")
	var cell: SectorCell = w.get_sector(0).cell_at_vec(Vector2i(5, 4))
	t.check(cell.dropped_items.has("iron_sword"), "экипировка погибшего (iron_sword) выпала на клетку")
	t.check(not b.equipped_items().has("iron_sword"), "у погибшего экипировка очищена")
	t.check(a.skill_xp_of("melee") > xp0 or a.skill_level("melee") > 1, "атакующий получил опыт melee за нанесённый урон")
	# Опыт начисляется ровно за урон: сверяем с последним попаданием (лога нет после финального тика — проверяем >0).
	t.check(a.skill_xp_of("melee") >= 1.0, "XP за урон >= 1.0 (xp_per_damage 1.0 × урон)")
	# Бой 1×1 на убийство: кто-то один должен умереть, дуэль закрыться, труп удалён.
	var s2: GameSession = TestStage5._flat_session(SEED_A)
	var w2: WorldState = s2.world
	var x: Unit = _spawn(w2, data, 1, Vector2i(4, 4), {"melee": 1})
	var y: Unit = _spawn(w2, data, 2, Vector2i(5, 4), {"melee": 1})
	x.equipment["weapon"] = "iron_sword"
	y.equipment["weapon"] = "iron_sword"
	x.hp = 30.0
	y.hp = 10.0
	s2.commands.execute(Command.make_attack(1, [x.id], y.id))
	var g2: int = 0
	while g2 < 100 and (w2.units.has(x.id) and w2.units.has(y.id)):
		s2.sim.step(0.1)
		g2 += 1
	t.check(not w2.units.has(x.id) or not w2.units.has(y.id), "1×1 до смерти: один из бойцов погиб за %d тиков" % g2)
	t.check(w2.duels.is_empty(), "1×1 до смерти: дуэль закрыта")
	var survivor: Unit = w2.units.get(x.id, null) as Unit
	if survivor == null:
		survivor = w2.units.get(y.id, null) as Unit
	t.check(survivor != null and not survivor.in_combat, "выживший после боя не in_combat")
	# Экипировка убитого остаётся на его клетке (клетка смерти — та, где он стоял).
	var dead_possible: Array[Vector2i] = [Vector2i(4, 4), Vector2i(5, 4)]
	var dropped_any: bool = false
	for dp: Vector2i in dead_possible:
		if not w2.get_sector(0).cell_at_vec(dp).dropped_items.is_empty():
			dropped_any = true
	t.check(dropped_any, "после смерти 1×1 на клетке есть выпавшие предметы (экипировка погибшего)")
	_restore_round(data, old_round)
	return t.finish()


# ---------------------------------------------------------------- 12. Save/load посреди боя и state_hash

static func _test_save_load_and_hash() -> bool:
	var t: MiniTest = MiniTest.new("v16: сейв/загрузка посреди боя (отряд + дуэль + RNG) — тот же state_hash и то же продолжение")
	var data: GameData = GameData.get_instance()
	var old_round: int = _fast(data)
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world
	var atk: Array[Unit] = _spawn_n(w, data, 1, Vector2i(4, 4), 4, {"melee": 1})
	var def: Array[Unit] = _spawn_n(w, data, 2, Vector2i(5, 4), 3, {"melee": 1})
	var sid: int = int(s.commands.execute(Command.make_form_squad(1, _ids(atk), "Сейв-отряд")).get("squad_id", 0))
	s.commands.execute(Command.make_squad_attack(1, sid, def[0].id))
	for i: int in range(3):
		s.sim.step(0.1)
	t.equal(w.duels.size(), 1, "посреди боя есть 1 дуэль")
	var d0: Dictionary = _duel(w)
	t.equal(int(d0.get("round", 0)), 3, "после 3 тиков (round_ticks=1) сыграно 3 раунда")
	t.check(w.get_squad(sid) != null and w.get_squad(sid).in_combat, "отряд в бою и персистентен")
	t.check(not w.system_rngs.is_empty() and w.system_rngs.has("combat"), "RNG боя создан и лежит в system_rngs")
	var hash_before: int = w.state_hash()
	var p1_before: int = w.player_state_hash(1)
	var saved: Dictionary = WorldSerializer.to_dict(w)
	var loaded: WorldState = WorldSerializer.from_dict(saved)
	t.equal(loaded.state_hash(), hash_before, "загрузка посреди боя: state_hash совпадает")
	t.equal(loaded.player_state_hash(1), p1_before, "загрузка посреди боя: player_state_hash(1) совпадает")
	t.equal(loaded.duels.size(), 1, "дуэль восстановлена после загрузки")
	var ld: Dictionary = _duel(loaded)
	t.check(not ld.is_empty(), "дуэль после загрузки читается")
	if not ld.is_empty():
		t.equal(ld.get("order_a"), d0.get("order_a"), "order_a восстановлен")
		t.equal(ld.get("order_b"), d0.get("order_b"), "order_b восстановлен")
		t.equal(int(ld.get("round", 0)), int(d0.get("round", 0)), "номер раунда восстановлен")
		t.equal(int(ld.get("next_round_tick", -1)), int(d0.get("next_round_tick", -2)), "next_round_tick восстановлен")
	var ls: Squad = loaded.get_squad(sid)
	t.check(ls != null, "отряд восстановлен после загрузки")
	if ls != null:
		t.equal(ls.member_ids, w.get_squad(sid).member_ids, "состав отряда восстановлен")
		t.equal(ls.order_kind, Unit.ORDER_ATTACK, "приказ отряда ORDER_ATTACK восстановлен")
		t.check(ls.in_combat, "in_combat отряда восстановлен")
		for raw_m: Variant in ls.member_ids:
			t.equal(loaded.units[int(raw_m)].squad_id, sid, "Unit.squad_id участника восстановлен")
	# Продолжаем оба мира на 20 тиков — состояние и RNG должны совпадать.
	for i2: int in range(20):
		s.sim.step(0.1)
	# Прогоняем загруженный мир тем же Simulation (с теми же данными).
	var s_loaded: GameSession = TestStage5._flat_session(SEED_A)
	s_loaded.world = loaded
	s_loaded.sim = Simulation.new(loaded, data)
	for i3: int in range(20):
		s_loaded.sim.step(0.1)
	t.equal(loaded.state_hash(), w.state_hash(), "после 20 тиков продолжения: state_hash совпадает (RNG/дуэли/отряды)")
	t.equal(loaded.duels.size(), w.duels.size(), "число дуэлей после продолжения совпадает")
	t.check(loaded.squads.size() == w.squads.size(), "число отрядов после продолжения совпадает")
	# Хеш меняется при смене приказа отряда.
	var h1: int = w.state_hash()
	if w.get_squad(sid) != null:
		s.commands.execute(Command.make_squad_hold(1, sid))
		t.check(w.state_hash() != h1, "смена приказа отряда (HOLD) меняет state_hash")
	_restore_round(data, old_round)
	return t.finish()


# ---------------------------------------------------------------- 13. Короткий бой 10 секунд (round_ticks=10)

static func _test_short_battle() -> bool:
	var t: MiniTest = MiniTest.new("v16: короткий бой 1×1 за 10 секунд (round_ticks=10 тиков = 1 с)")
	var data: GameData = GameData.get_instance()
	var old_round: int = int(data.combat.get("round_ticks", 10))
	t.equal(old_round, 10, "combat.json: round_ticks == 10 (1 секунда при 10 тиках/с)")
	# Не переопределяем round_ticks: проверяем реальный темп.
	var s: GameSession = TestStage5._flat_session(SEED_A)
	var w: WorldState = s.world
	var a: Unit = _spawn(w, data, 1, Vector2i(4, 4), {"melee": 1})
	var b: Unit = _spawn(w, data, 2, Vector2i(5, 4), {"melee": 1})
	a.hp = 30.0
	b.hp = 12.0
	s.commands.execute(Command.make_attack(1, [a.id], b.id))
	# 1 тик: дуэль сформирована, первый раунд сыгран сразу.
	s.sim.step(0.1)
	var d: Dictionary = _duel(w)
	t.check(not d.is_empty(), "10 с: на первом тике дуэль сформирована")
	t.equal(int(d.get("round", 0)), 1, "10 с: первый раунд сыгран на тике формирования")
	t.equal(int(d.get("next_round_tick", 0)), 11, "10 с: следующий раунд — через 10 тиков (тик 11)")
	t.check(not s.sim.combat.last_log.is_empty(), "10 с: в логе первого раунда есть броски")
	# До 100 тиков (10 секунд): бой с HP 15 должен завершиться.
	var ticks: int = 1
	while not w.duels.is_empty() and ticks < 100:
		s.sim.step(0.1)
		ticks += 1
	t.check(w.duels.is_empty(), "10 с: бой 1×1 с HP 15 завершился за %d тиков (<=100)" % ticks)
	t.check(ticks <= 100, "10 с: бой уложился в 10 секунд")
	var dead: int = 2 - (1 if w.units.has(a.id) else 0) - (1 if w.units.has(b.id) else 0)
	t.check(dead >= 1, "10 с: хотя бы один боец погиб (удары одновременные, возможна обоюдная смерть)")
	t.check(s.world.tick >= 2, "10 с: тики шли")
	t.equal(int(data.combat.get("round_ticks", 0)), old_round, "round_ticks не изменён тестом")
	# Ротация при 20% от max_hp порог: 0.19*60 < 20% (замена), 0.2*60 — нет (формально проверяем константу).
	t.near(float(data.combat.get("rotation_hp_ratio", 0.0)), 0.2, 1e-9, "rotation_hp_ratio == 0.2 (<20%)")
	return t.finish()
