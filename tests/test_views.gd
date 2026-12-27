class_name TestViews
extends RefCounted
## Тесты этапа 6 (раздел 6 спецификации) — СЛОЙ СИМУЛЯЦИИ глобальной карты:
## query_actions (меню ПКМ), FOUND_SETTLEMENT / DESTROY_SETTLEMENT / LOOT_SETTLEMENT,
## not_owner и late_command для новых команд, переименование/выбор вида и смена тайлов
## не меняют state_hash, детерминизм, согласованные значения config.json.
##
## ВАЖНО: проверки визуального слоя (отрисовка кадра не пишет в WorldState) и
## переключение экранов GlobalMapScreen <-> ColonyView появятся вместе с UI (фаза 3–5),
## пока покрыт только слой команд/состояния.

static func run_all() -> bool:
	var ok: bool = true
	ok = _test_config() and ok
	ok = _test_query_actions() and ok
	ok = _test_found_settlement() and ok
	ok = _test_destroy_settlement() and ok
	ok = _test_loot_settlement() and ok
	ok = _test_hash_neutral_actions() and ok
	ok = _test_late_and_owner() and ok
	ok = _test_determinism() and ok
	return ok


# ---------------------------------------------------------------- Вспомогательное

static func _planet_session(seed_value: int = 20261225) -> GameSession:
	return GameSession.new(seed_value, GameData.get_instance(), [])


## Первый пустой нейтральный сектор на расстоянии >= min_hops от поселений игрока.
static func _free_sector(w: WorldState, min_hops: int) -> int:
	for sec: Sector in w.planet.sectors:
		if w.colony_in_sector(sec.id) != null or sec.owner != 0:
			continue
		if w.settlement_distance(1, sec.id) >= min_hops:
			return sec.id
	return -1


## Соседний сектор столицы (расстояние 1 переход).
static func _close_sector(w: WorldState) -> int:
	var cap: Sector = w.get_sector(w.planet.capital_sector_id)
	if cap == null:
		return -1
	for nb: int in cap.neighbors:
		return nb
	return -1


static func _free_cell(sector: Sector) -> Vector2i:
	for c: SectorCell in sector.cells:
		if c.passable and c.is_free():
			return Vector2i(c.x, c.y)
	return Vector2i(-1, -1)


static func _find_action(actions: Array[Dictionary], action_name: String) -> Dictionary:
	for a: Dictionary in actions:
		if String(a.get("action", "")) == action_name:
			return a
	return {}


# ---------------------------------------------------------------- 1. config.json

static func _test_config() -> bool:
	var t: MiniTest = MiniTest.new("Глобальная карта: согласованные значения config")
	var data: GameData = GameData.get_instance()
	t.equal(data.ticks_per_day(), 4800, "v18: ticks_per_day == 4800 (сутки = 4800 тиков, 8 минут при x1)")
	t.equal(int(data.start_cfg().get("colonists", 0)), 3, "start.colonists == 3")
	var all_ten: bool = true
	for sid: String in data.skill_ids():
		if int(data.skill_entry(sid).get("max_level", 0)) != 10:
			all_ten = false
	t.check(all_ten, "max_level == 10 у всех навыков")
	var found: Dictionary = data.colony_cfg("found", {}) as Dictionary
	t.check(found.has("min_sector_hops"), "colony.json -> found: задано min_sector_hops")
	t.check(not found.has("min_distance") and not found.has("sector_min_distance"),
		"неиспользуемые поля минимума удалены (min_distance / sector_min_distance)")
	t.equal(int(found.get("min_sector_hops", 0)), 2, "min_sector_hops == 2")
	var loot: Dictionary = data.settlement_cfg("loot")
	t.near(float(loot.get("share", 0.0)), 0.2, 1e-6, "settlement_actions.json: loot.share == 0.2")
	t.check(float(loot.get("cooldown_days", 0.0)) > 0.0, "settlement_actions.json: кулдаун грабежа в днях задан")
	return t.finish()


# ---------------------------------------------------------------- 2. query_actions

static func _test_query_actions() -> bool:
	var t: MiniTest = MiniTest.new("query_actions: меню ПКМ по секторам")
	var data: GameData = GameData.get_instance()
	var s: GameSession = _planet_session()
	var w: WorldState = s.world
	var cmds: CommandProcessor = s.commands
	# Новый старт пустой: для проверки доступности «Основать» явно выдаём ресурсы.
	for cq: Colony in w.colonies_of(1):
		cq.add_stock("wood", 50.0)
		cq.add_stock("iron", 20.0)

	# Пустой сектор без владельца: «Основать поселение» и «Разведать».
	var far: int = _free_sector(w, 2)
	t.check(far >= 0, "на планете есть пустой сектор за пределами min_distance")
	var empty_actions: Array[Dictionary] = cmds.query_actions(1, far)
	var found_a: Dictionary = _find_action(empty_actions, Command.FOUND_SETTLEMENT)
	t.check(not found_a.is_empty(), "пустой сектор: есть пункт FOUND_SETTLEMENT («Основать поселение»)")
	t.check(bool(found_a.get("enabled", false)), "пустой сектор: «Основать» доступно при достатке ресурсов")
	t.check(not (found_a.get("cost", {}) as Dictionary).is_empty(), "пустой сектор: у пункта есть стоимость из colony.json")
	t.check(not _find_action(empty_actions, Command.EXPLORE).is_empty(), "пустой сектор: есть пункт EXPLORE («Разведать»)")

	# Свой сектор с поселением: «Войти», «Переименовать», «Отправить ресурсы» (заготовка), «Уничтожить».
	var own_sector: int = w.planet.capital_sector_id
	var own_actions: Array[Dictionary] = cmds.query_actions(1, own_sector)
	t.check(not _find_action(own_actions, "enter_colony").is_empty(), "своё поселение: есть пункт «Войти в поселение»")
	t.check(not _find_action(own_actions, Command.DESTROY_SETTLEMENT).is_empty(), "своё поселение: есть пункт «Уничтожить поселение»")
	t.check(bool(_find_action(own_actions, Command.DESTROY_SETTLEMENT).get("needs_confirm", false)), "уничтожение требует подтверждения")
	t.check(not _find_action(own_actions, Command.RENAME_SETTLEMENT).is_empty(), "своё поселение: есть пункт «Переименовать»")
	var logistics: Dictionary = _find_action(own_actions, Command.SEND_RESOURCES)
	t.check(not logistics.is_empty(), "своё поселение: есть пункт «Отправить ресурсы»")
	t.equal(bool(logistics.get("enabled", true)), false, "«Отправить ресурсы»: enabled=false (заготовка)")
	t.equal(String(logistics.get("reason", "")), "logistics_not_implemented", "«Отправить ресурсы»: reason=logistics_not_implemented")

	# Чужой сектор с поселением: «Разведать», «Атаковать», «Разграбить», «Предложить союз».
	var foreign_sector: int = _free_sector(w, 2)
	var sec: Sector = w.get_sector(foreign_sector)
	var fcell: Vector2i = _free_cell(sec)
	var fcol: Colony = w.create_colony(2, foreign_sector, fcell)
	sec.owner = 2
	fcol.add_stock("food", 50.0)
	var foreign_actions: Array[Dictionary] = cmds.query_actions(1, foreign_sector)
	t.check(not _find_action(foreign_actions, Command.LOOT_SETTLEMENT).is_empty(), "чужое поселение: есть пункт «Разграбить»")
	t.check(not _find_action(foreign_actions, Command.INVADE_SETTLEMENT).is_empty(), "чужое поселение: есть пункт «Атаковать»")
	t.check(not _find_action(foreign_actions, Command.EXPLORE).is_empty(), "чужое поселение: есть пункт «Разведать»")
	var alliance: Dictionary = _find_action(foreign_actions, Command.SET_ALLIANCE)
	t.check(not alliance.is_empty(), "чужое поселение: есть пункт «Предложить союз»")
	t.equal(bool(alliance.get("enabled", true)), false, "«Предложить союз»: enabled=false (заготовка)")
	t.equal(String(alliance.get("reason", "")), "alliances_not_implemented", "«Предложить союз»: reason=alliances_not_implemented")
	# Защитники живы -> грабёж недоступен с причиной.
	var def: Unit = w.spawn_colonist(2, foreign_sector, _free_cell(sec), data)
	var loot_a: Dictionary = _find_action(cmds.query_actions(1, foreign_sector), Command.LOOT_SETTLEMENT)
	t.equal(bool(loot_a.get("enabled", true)), false, "защитники живы: «Разграбить» disabled")
	t.equal(String(loot_a.get("reason", "")), "defenders_alive", "защитники живы: reason=defenders_alive")
	w.remove_unit(def)
	var loot_b: Dictionary = _find_action(cmds.query_actions(1, foreign_sector), Command.LOOT_SETTLEMENT)
	t.check(bool(loot_b.get("enabled", false)), "защитников нет: «Разграбить» доступно")
	# Меню — только чтение: состояние мира не изменилось.
	var h0: int = w.state_hash()
	cmds.query_actions(1, foreign_sector)
	cmds.query_actions(1, far)
	cmds.query_actions(1, own_sector)
	t.equal(w.state_hash(), h0, "query_actions не меняет мир (state_hash тот же)")
	return t.finish()


# ---------------------------------------------------------------- 3. FOUND_SETTLEMENT

static func _test_found_settlement() -> bool:
	var t: MiniTest = MiniTest.new("FOUND_SETTLEMENT: отказы и успех")
	var data: GameData = GameData.get_instance()
	var s: GameSession = _planet_session()
	var w: WorldState = s.world
	var cmds: CommandProcessor = s.commands

	# Занятый сектор (столица с поселением).
	var r_occ: Dictionary = cmds.execute(Command.make_found_settlement(1, w.planet.capital_sector_id))
	t.equal(bool(r_occ.get("ok", true)), false, "занятый сектор: отказ")
	t.equal(String(r_occ.get("reason", "")), "sector_occupied", "занятый сектор: reason=sector_occupied")

	# Слишком близко (соседний сектор, расстояние 1 < sector_min_distance).
	var near: int = _close_sector(w)
	var r_near: Dictionary = cmds.execute(Command.make_found_settlement(1, near))
	t.equal(bool(r_near.get("ok", true)), false, "расстояние меньше min_distance: отказ")
	t.equal(String(r_near.get("reason", "")), "too_close", "расстояние меньше min_distance: reason=too_close")

	# Нехватка ресурсов.
	var far: int = _free_sector(w, 2)
	t.check(far >= 0, "есть свободный сектор для основания")
	var sp: Stockpile = w.stockpiles_of(1)[0]
	# Новый старт: 0 ресурсов; явно выдаём запас, чтобы проверить отказ/успех основания.
	sp.stock["wood"] = 100.0
	sp.stock["iron"] = 50.0
	var saved_wood: float = sp.stock_of("wood")
	var saved_iron: float = sp.stock_of("iron")
	sp.stock["wood"] = 0.0
	sp.stock["iron"] = 0.0
	var r_poor: Dictionary = cmds.execute(Command.make_found_settlement(1, far))
	t.equal(bool(r_poor.get("ok", true)), false, "нехватка ресурсов: отказ")
	t.equal(String(r_poor.get("reason", "")), "not enough resources", "нехватка ресурсов: reason=\"not enough resources\"")
	t.check(w.colony_in_sector(far) == null, "после отказа поселение не создано")

	# Успех: списывается стоимость, сектор принадлежит игроку.
	sp.stock["wood"] = saved_wood
	sp.stock["iron"] = saved_iron
	var r_ok: Dictionary = cmds.execute(Command.make_found_settlement(1, far))
	t.check(bool(r_ok.get("ok", false)), "основание в свободном секторе: успех")
	var new_col: Colony = w.get_colony(int(r_ok.get("colony_id", 0)))
	t.check(new_col != null, "новая колония создана")
	t.equal(w.get_sector(far).owner, 1, "сектор стал собственным (owner == 1)")
	t.near(sp.stock_of("wood"), saved_wood - float((data.colony_cfg("found", {}) as Dictionary).get("cost", {}).get("wood", 0.0)), 1e-4, "стоимость основания списана (wood)")
	return t.finish()


# ---------------------------------------------------------------- 4. DESTROY_SETTLEMENT

static func _test_destroy_settlement() -> bool:
	var t: MiniTest = MiniTest.new("DESTROY_SETTLEMENT: not_owner, свободный сектор, предметы на клетке")
	var s: GameSession = _planet_session()
	var w: WorldState = s.world
	var cmds: CommandProcessor = s.commands
	var far: int = _free_sector(w, 2)
	var sec: Sector = w.get_sector(far)
	var fcol: Colony = w.create_colony(2, far, _free_cell(sec))
	sec.owner = 2

	# Чужое поселение: not_owner.
	var r_foreign: Dictionary = cmds.execute(Command.make_destroy_settlement(1, fcol.id))
	t.equal(bool(r_foreign.get("ok", true)), false, "уничтожение чужого поселения: отказ")
	t.equal(String(r_foreign.get("reason", "")), "not_owner", "уничтожение чужого поселения: reason=not_owner")

	# Предмет на клетке остаётся после уничтожения.
	var drop_cell: SectorCell = sec.cell_at(3, 3)
	drop_cell.dropped_items.append("iron_sword")

	# Уничтожение своего поселения.
	var r_own: Dictionary = cmds.execute(Command.make_destroy_settlement(2, fcol.id))
	t.check(bool(r_own.get("ok", false)), "уничтожение своего поселения: успех")
	t.check(w.get_colony(fcol.id) == null, "колония удалена")
	t.equal(sec.owner, 0, "сектор после уничтожения свободен (owner == 0)")
	t.equal(w.colony_in_sector(far), null, "в секторе больше нет поселения")
	t.check(drop_cell.dropped_items.has("iron_sword"), "предметы на клетках остались")
	return t.finish()


# ---------------------------------------------------------------- 5. LOOT_SETTLEMENT

static func _test_loot_settlement() -> bool:
	var t: MiniTest = MiniTest.new("LOOT_SETTLEMENT: защитники, loot_share, кулдаун")
	var data: GameData = GameData.get_instance()
	var s: GameSession = _planet_session()
	var w: WorldState = s.world
	var cmds: CommandProcessor = s.commands
	var far: int = _free_sector(w, 2)
	var sec: Sector = w.get_sector(far)
	var fcol: Colony = w.create_colony(2, far, _free_cell(sec))
	sec.owner = 2
	fcol.add_stock("food", 50.0)

	# Защитник — колонист с боевым навыком выше 0 (melee/shooting).
	var def: Unit = w.spawn_colonist(2, far, _free_cell(sec), data)
	def.skills = {"melee": 1}
	var r_def: Dictionary = cmds.execute(Command.make_loot_settlement(1, fcol.id))
	t.equal(bool(r_def.get("ok", true)), false, "грабёж при живых защитниках: отказ")
	t.equal(String(r_def.get("reason", "")), "defenders_alive", "грабёж при живых защитниках: reason=defenders_alive")
	t.near(fcol.stock_of("food"), 50.0, 1e-4, "при отказе склад чужого поселения не изменён")

	# Колонист без боевых навыков защитником НЕ считается (проверяем без грабежа: он ещё идёт).
	t.equal(cmds.defenders_in_sector(far, 2).size(), 1, "колонист с melee > 0 — защитник")
	def.skills = {"mining": 5, "construction": 4, "melee": 0, "shooting": 0}
	t.equal(cmds.defenders_in_sector(far, 2).size(), 0, "колонист без боевых навыков защитником не считается")
	w.remove_unit(def)
	# Обычный юнит без type_id (не колонист) с боевым навыком — тоже не защитник.
	var plain: Unit = w.spawn_unit(2, far, _free_cell(sec))
	plain.type_id = ""
	plain.skills = {"melee": 3}
	t.equal(cmds.defenders_in_sector(far, 2).size(), 0, "обычный юнит (не колонист) не считается защитником")
	w.remove_unit(plain)
	# Стрелок с shooting > 0 — защитник.
	var archer: Unit = w.spawn_colonist(2, far, _free_cell(sec), data)
	archer.skills = {"shooting": 2}
	t.equal(cmds.defenders_in_sector(far, 2).size(), 1, "колонист с shooting > 0 — защитник")
	w.remove_unit(archer)
	# Чужой колонист не защищает поселение другого владельца.
	var foreign_def: Unit = w.spawn_colonist(1, far, _free_cell(sec), data)
	foreign_def.skills = {"melee": 2}
	t.equal(cmds.defenders_in_sector(far, 2).size(), 0, "юнит другого владельца не считается защитником")
	w.remove_unit(foreign_def)

	# Нулевая защита -> забирается loot_share (0.2).
	var before: float = w.player_stock_of(1, "food")
	var r_ok: Dictionary = cmds.execute(Command.make_loot_settlement(1, fcol.id))
	t.check(bool(r_ok.get("ok", false)), "грабёж без защитников: успех")
	var share: float = float(data.settlement_cfg("loot").get("share", 0.2))
	t.near(w.player_stock_of(1, "food") - before, 50.0 * share, 1e-4, "забрана доля loot_share от ресурсов поселения")
	t.near(fcol.stock_of("food"), 50.0 * (1.0 - share), 1e-4, "у чужого поселения осталась (1 - loot_share) ресурса")

	# Повтор в кулдауне -> loot_cooldown.
	var r_cd: Dictionary = cmds.execute(Command.make_loot_settlement(1, fcol.id))
	t.equal(bool(r_cd.get("ok", true)), false, "повторный грабёж в кулдауне: отказ")
	t.equal(String(r_cd.get("reason", "")), "loot_cooldown", "повторный грабёж в кулдауне: reason=loot_cooldown")

	# Кулдаун истекает по дням: прокручиваем сутки тиков -> грабёж снова доступен.
	var days: float = float(data.settlement_cfg("loot").get("cooldown_days", 1.0))
	s.step_ticks(int(ceil(days * float(data.ticks_per_day()))) + 1)
	t.check(not w.loot_blocked(fcol.id), "кулдаун истёк через cooldown_days суток")
	var r_again: Dictionary = cmds.execute(Command.make_loot_settlement(1, fcol.id))
	t.check(bool(r_again.get("ok", false)), "после кулдауна грабёж снова доступен")
	return t.finish()


# ---------------------------------------------------------------- 6. Переименование, вид, тайлы не в state_hash

static func _test_hash_neutral_actions() -> bool:
	var t: MiniTest = MiniTest.new("Переименование, выбор вида и смена тайлов не меняют state_hash")
	var s: GameSession = _planet_session()
	var w: WorldState = s.world
	var cmds: CommandProcessor = s.commands
	var colony: Colony = w.colonies_of(1)[0]

	# Переименование — только отображаемое имя.
	var h0: int = w.state_hash()
	var r_ren: Dictionary = cmds.execute(Command.make_rename_settlement(1, colony.id, "Новая столица"))
	t.check(bool(r_ren.get("ok", false)), "переименование своего поселения: успех")
	t.equal(colony.name, "Новая столица", "имя поселения изменилось (отображаемое)")
	t.equal(w.state_hash(), h0, "переименование НЕ меняет state_hash")
	var r_foreign: Dictionary = cmds.execute(Command.make_rename_settlement(2, colony.id, "Чужое имя"))
	t.equal(String(r_foreign.get("reason", "")), "not_owner", "переименование чужого поселения: not_owner")

	# Выделение/группы/закладки камеры — модель вида, не состояние мира.
	var sel: SelectionModel = SelectionModel.new()
	var ids: Array = []
	for u: Unit in w.units_of(1):
		ids.append(u.id)
	sel.select_units(ids)
	sel.assign_group(1, ids)
	sel.save_bookmark(2, w.planet.capital_sector_id, Vector2(120.0, 80.0), 1.5)
	t.equal(w.state_hash(), h0, "выделение, группы и закладки камеры НЕ меняют state_hash")

	# Смена тайла (рельеф клетки) не входит в state_hash (визуальный слой).
	var sec: Sector = w.get_sector(w.planet.capital_sector_id)
	sec.cell_at(0, 0).terrain = "water"
	t.equal(w.state_hash(), h0, "смена типа тайла клетки НЕ меняет state_hash")
	return t.finish()


# ---------------------------------------------------------------- 7. late_command и not_owner для новых команд

static func _test_late_and_owner() -> bool:
	var t: MiniTest = MiniTest.new("Новые команды: late_command и not_owner")
	var s: GameSession = _planet_session()
	var w: WorldState = s.world
	var cmds: CommandProcessor = s.commands
	var colony: Colony = w.colonies_of(1)[0]
	s.step_ticks(6)
	var tick_now: int = w.tick

	# Опоздавшие команды: execute_tick в прошлом -> late_command.
	var late_types: Array[String] = [
		Command.RENAME_SETTLEMENT, Command.DESTROY_SETTLEMENT, Command.LOOT_SETTLEMENT, Command.EXPLORE,
	]
	var late_ok: bool = true
	for tp: String in late_types:
		var c: Command = Command.new()
		c.type = tp
		c.player = 1
		c.target_id = colony.id
		c.target_type = Command.TARGET_COLONY
		c.params["sector_id"] = w.planet.capital_sector_id
		c.params["name"] = "Поздно"
		c.issued_tick = 1
		c.execute_tick = 2
		c.seq = w.next_command_seq
		w.next_command_seq += 1
		w.command_queue.add(c)
		s.sim.step(0.1)
		if String(cmds.results[cmds.results.size() - 1].get("reason", "")) != "late_command":
			late_ok = false
		if w.get_colony(colony.id) == null:
			late_ok = false
	t.check(late_ok, "опоздавшие RENAME/DESTROY/LOOT/EXPLORE -> late_command")
	t.check(w.tick >= tick_now + 1, "мир шёл дальше после опоздавших команд")
	t.check(w.get_colony(colony.id) != null, "опоздавшее DESTROY не уничтожило поселение")

	# not_owner для чужого поселения.
	var far: int = _free_sector(w, 2)
	var sec: Sector = w.get_sector(far)
	var fcol: Colony = w.create_colony(2, far, _free_cell(sec))
	sec.owner = 2
	var r_d: Dictionary = cmds.execute(Command.make_destroy_settlement(1, fcol.id))
	var r_l: Dictionary = cmds.execute(Command.make_loot_settlement(1, fcol.id))
	t.equal(String(r_d.get("reason", "")), "not_owner", "DESTROY чужого -> not_owner")
	t.check(String(r_l.get("reason", "")) != "not_owner", "LOOT чужого проходит проверку владения (это не своё поселение, а цель грабежа)")
	t.check(bool(r_l.get("ok", false)), "LOOT чужого поселения без защитников-юнитов разрешён (владелец не мешает грабежу)")

	# Союз и логистика — явный отказ not_implemented.
	var r_a: Dictionary = cmds.execute(Command.make_set_alliance(1, 2))
	t.equal(String(r_a.get("reason", "")), "not_implemented", "SET_ALLIANCE -> not_implemented")
	var r_s: Dictionary = cmds.execute(Command.make_send_resources(1, colony.id, fcol.id, {"wood": 5.0}))
	t.equal(String(r_s.get("reason", "")), "not_implemented", "SEND_RESOURCES -> not_implemented")

	# Вторжение: защитников в секторе нет -> отказ; с защитником и атакующим — приказ атаки.
	var r_inv0: Dictionary = cmds.execute(Command.make_invade_settlement(1, fcol.id, []))
	t.equal(String(r_inv0.get("reason", "")), "no defenders", "INVADE без защитников -> no defenders")
	var data: GameData = GameData.get_instance()
	var defender: Unit = w.spawn_colonist(2, far, _free_cell(sec), data)
	var attacker: Unit = w.spawn_colonist(1, far, _free_cell(sec), data)
	var r_inv1: Dictionary = cmds.execute(Command.make_invade_settlement(1, fcol.id, [attacker.id]))
	t.check(bool(r_inv1.get("ok", false)), "INVADE с атакующим и защитником: успех")
	t.equal(attacker.order_kind, Unit.ORDER_ATTACK, "INVADE ставит атакующему приказ атаки (CombatSystem)")
	t.check(defender != null, "защитник на месте")

	# Сериализация новых команд без потерь.
	var msgs: Array[Command] = [
		Command.make_found_settlement(1, far),
		Command.make_destroy_settlement(1, colony.id),
		Command.make_rename_settlement(1, colony.id, "Имя"),
		Command.make_loot_settlement(1, fcol.id),
		Command.make_invade_settlement(1, fcol.id, [attacker.id]),
		Command.make_send_resources(1, colony.id, fcol.id, {"wood": 1.0}),
		Command.make_set_alliance(1, 2),
		Command.make_explore(1, far),
	]
	var round_ok: bool = true
	for c2: Command in msgs:
		var back: Command = Command.from_dict(c2.to_dict())
		if back.type != c2.type or back.player != c2.player or back.target_id != c2.target_id or back.target_type != c2.target_type:
			round_ok = false
		if str(back.params.get("sector_id", -1)) != str(c2.params.get("sector_id", -1)):
			round_ok = false
	t.check(round_ok, "to_dict -> from_dict для 8 новых команд без потерь")
	return t.finish()


# ---------------------------------------------------------------- 8. Детерминизм

static func _test_determinism() -> bool:
	var t: MiniTest = MiniTest.new("Детерминизм глобальной карты: seed + команды -> state_hash")
	var a: GameSession = _planet_session()
	var b: GameSession = _planet_session()
	t.equal(a.state_hash(), b.state_hash(), "одинаковый seed -> одинаковый state_hash на старте (планета + стартовые поселения)")
	var far_a: int = _free_sector(a.world, 2)
	var col_a: Colony = a.world.colonies_of(1)[0]
	var col_b: Colony = b.world.colonies_of(1)[0]
	for cg: Colony in [col_a, col_b]:
		cg.add_stock("wood", 100.0)
		cg.add_stock("iron", 50.0)
	a.commands.enqueue(Command.make_explore(1, far_a))
	b.commands.enqueue(Command.make_explore(1, far_a))
	a.commands.enqueue(Command.make_rename_settlement(1, col_a.id, "Одинаково"))
	b.commands.enqueue(Command.make_rename_settlement(1, col_b.id, "Одинаково"))
	a.commands.enqueue(Command.make_found_settlement(1, far_a))
	b.commands.enqueue(Command.make_found_settlement(1, far_a))
	a.step_ticks(30)
	b.step_ticks(30)
	t.equal(a.state_hash(), b.state_hash(), "одинаковый seed и команды -> одинаковый state_hash через 30 тиков")
	t.check(a.world.colony_in_sector(far_a) != null, "основание поселения исполнилось в обоих мирах")
	var c: GameSession = _planet_session(777)
	t.check(a.state_hash() != c.state_hash(), "другой seed -> другой state_hash")
	return t.finish()
