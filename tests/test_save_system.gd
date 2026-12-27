class_name TestSaveSystem
extends RefCounted
## Сохранения/загрузка и локальная синхронизация (без сети/аккаунтов).
##  - save_game/load_game: полный state_hash до/после, ключевые поля, очередь исследований,
##    юниты/здания/задачи/колонии/животные/часы/ГПСЧ/очередь команд/start_setup/настройки;
##  - детерминированное продолжение: оригинал и загруженная сессия после одинаковых тиков
##    дают одинаковый state_hash (включая pending-команду в command_queue);
##  - overwrite/delete/corrupt/checksum, sanitize имён, meta/list/index;
##  - SyncService: двусторонняя локальная синхронизация, конфликты/бэкапы/статус.

const TEST_ROOT: String = "user://test_save_system"


static func run_all() -> bool:
	_rmrf(TEST_ROOT)
	SaveSystem.set_saves_dir(TEST_ROOT.path_join("saves"))
	var ok: bool = true
	ok = _test_sanitize_and_paths() and ok
	ok = _test_save_load_full_state() and ok
	ok = _test_deterministic_continuation() and ok
	ok = _test_overwrite_delete_corrupt() and ok
	ok = _test_start_setup_and_meta() and ok
	ok = _test_large_map_roundtrip() and ok
	ok = _test_sync_two_way_conflicts() and ok
	SaveSystem.reset_saves_dir()
	_rmrf(TEST_ROOT)
	return ok


# ---------------------------------------------------------------- helpers

static func _rmrf(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var f: String = dir.get_next()
	while f != "":
		if f != "." and f != "..":
			var p: String = path.path_join(f)
			if dir.current_is_dir():
				_rmrf(p)
			else:
				DirAccess.remove_absolute(p)
		f = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)


static func _new_session(seed_value: int = 0) -> GameSession:
	var data: GameData = GameData.get_instance()
	var gs: WorldGenSettings = WorldGenSettings.new()
	gs.world_seed = seed_value if seed_value > 0 else data.default_seed()
	return GameSession.new(gs.world_seed, data, [], gs)


static func _add_materials(colony: Colony) -> void:
	colony.add_stock("wood", 300.0)
	colony.add_stock("iron", 100.0)
	colony.add_stock("berries", 100.0)
	colony.add_stock("food", 100.0)
	colony.add_stock("planks", 60.0)
	colony.add_stock("iron_ingot", 40.0)
	colony.add_stock("leather", 20.0)
	colony.add_stock("meat", 20.0)


## Богатая партия: роли, стройка (незавершённая), очередь исследований, изученная технология,
## животные/норы, разведка/кулдауны/союзы, пауза/скорость.
static func _rich_session() -> GameSession:
	var data: GameData = GameData.get_instance()
	var session: GameSession = _new_session()
	var w: WorldState = session.world
	var home: Colony = w.colonies_of(1)[0]
	_add_materials(home)
	TestEconomy._apply_quick_start_roles(session)
	w.tick = TestBehavior._hour_tick(data, 10) - 1
	session.sim._pending_ticks = 0.0
	w.clock.set_paused(false)
	w.clock.set_speed(1.0)
	var cell: Vector2i = TestEconomy._free_build_cell(w, home)
	var build_res: Dictionary = TestEconomy._enqueue_build(session, home, "house", cell)
	if not bool(build_res.get("ok", false)):
		print("    WARN: house build failed: " + String(build_res.get("reason", "")))
	# 8 тиков: работники двигаются/строят, лесорубы рубят, животные живут.
	session.step_ticks(8)
	# Очередь исследований: forestry активна, foraging ждёт; metallurgy изучена напрямую.
	w.unlock_tech("metallurgy", 1)
	w.start_research(1, "forestry")
	w.start_research(1, "foraging")
	w.set_research_progress(1, "forestry", 7.5)
	# v17: не перезаписываем explored целиком — стартовый сектор уже разведан колонией;
	# добавляем ещё два сектора (для проверки глобальной карты/сейва).
	if not w.explored.has(1):
		w.explored[1] = {}
	(w.explored[1] as Dictionary)[1] = true
	(w.explored[1] as Dictionary)[2] = true
	w.loot_cooldowns[7] = 999
	w.alliances[1] = {2: true}
	w.clock.set_speed(2.0)
	w.clock.set_paused(true)
	return session


## Заполнить мета-поля start_setup для сохранения (как это делает мастер новой игры).
static func _attach_setup(session: GameSession, save_name: String) -> void:
	var gs: WorldGenSettings = session.gen_settings if session.gen_settings != null else WorldGenSettings.new()
	session.save_name = save_name
	session.start_setup = {
		"save_name": save_name,
		"seed": session.world.planet.seed_value,
		"settings": gs.to_dict(),
		"colonists": [{"id": 1, "name": "Тестовый колонист", "origin_id": "test"}],
		"picks": [{"id": 1, "alloc": {"mining": 1}}],
	}


# ---------------------------------------------------------------- 1. Имена/пути

static func _test_sanitize_and_paths() -> bool:
	var t: MiniTest = MiniTest.new("Сохранения: санитайз имён и путь user://saves")
	t.equal(SaveSystem.sanitize_name("Моя игра"), "Моя игра", "кириллица и пробелы сохраняются")
	t.equal(SaveSystem.sanitize_name("  Берег-2  "), "Берег-2", "края обрезаются, дефис допустим")
	t.equal(SaveSystem.sanitize_name("a/b:c*?\"<>|"), "a_b_c______", "запрещённые символы заменяются на _")
	t.equal(SaveSystem.sanitize_name("   "), "", "пустое имя -> \"\"")
	t.equal(SaveSystem.sanitize_name("..."), "", "имя из точек -> \"\"")
	t.check(SaveSystem.sanitize_name("../../etc/passwd").find("/") < 0, "path traversal не проходит в имя файла")
	var p: String = SaveSystem.get_save_path("Моя игра")
	t.check(p.begins_with(SaveSystem.get_saves_dir()), "save_path внутри user://saves")
	t.check(p.ends_with(".sav"), "расширение .sav")
	t.check(not p.contains("..") or p.begins_with(SaveSystem.get_saves_dir()), "путь не выходит за папку сохранений")
	t.equal(SaveSystem.get_save_path(""), "", "пустое имя -> пустой путь")
	return t.finish()


# ---------------------------------------------------------------- 2. Полное сохранение/загрузка

static func _test_save_load_full_state() -> bool:
	var t: MiniTest = MiniTest.new("Сохранения: полный round-trip мира (state_hash, очередь, юниты, здания, животные, RNG)")
	var session: GameSession = _rich_session()
	var w: WorldState = session.world
	_attach_setup(session, "Моя партия")
	var seed_value: int = w.planet.seed_value
	var units_before: int = w.units.size()
	var animals_before: int = w.animals.size()
	var dens_before: int = w.planet.capital_sector().dens.size()
	var buildings_before: int = w.buildings.size()
	var tasks_before: int = w.work_tasks.size()
	var hash_before: int = w.state_hash()

	var res: Dictionary = SaveSystem.save_game("Моя партия", session, {"scenario": "test-save", "note": "ручной сейв"})
	t.check(bool(res.get("ok", false)), "save_game ok (reason=%s)" % String(res.get("reason", "")))
	t.equal(String(res.get("name", "")), "Моя партия", "имя сохранения возвращается")
	t.check(SaveSystem.save_exists("Моя партия"), "save_exists = true")
	t.check(FileAccess.file_exists(SaveSystem.get_save_path("Моя партия")), "файл .sav создан")
	t.check(FileAccess.file_exists(SaveSystem.get_saves_dir().path_join("index.json")), "index.json создан")
	t.check(buildings_before >= 1 and tasks_before >= 1, "в сохранении есть незавершённая стройка и WorkTask (%d/%d)" % [buildings_before, tasks_before])
	t.check(animals_before + dens_before > 0, "в мире есть животные/норы (%d/%d)" % [animals_before, dens_before])

	var entries: Array[Dictionary] = SaveSystem.list_saves()
	var found: Dictionary = {}
	for e: Dictionary in entries:
		if String(e.get("name", "")) == "Моя партия":
			found = e
	t.check(not found.is_empty(), "list_saves содержит сохранение")
	if not found.is_empty():
		t.equal(int(found.get("seed", 0)), seed_value, "list: seed")
		t.equal(int(found.get("tick", -1)), w.tick, "list: tick")
		t.equal(int(found.get("colonists", -1)), units_before, "list: colonists = число юнитов")
		t.equal(int(found.get("sector_count", 0)), w.planet.sectors.size(), "list: sector_count")
		t.check(String(found.get("map_size", "")).find(str(w.planet.sectors.size())) >= 0, "list: map_size содержит число секторов")
		t.check(int(found.get("saved_at", 0)) > 0, "list: saved_at")
		t.check(String(found.get("saved_at_text", "")) != "", "list: saved_at_text")
		t.check(bool(found.get("exists", false)), "list: exists = true")
		t.equal(String(found.get("name", "")), String(found.get("save_name", "")), "list: name == save_name")
		var m: Dictionary = found.get("meta", {}) as Dictionary
		t.equal(String(m.get("scenario", "")), "test-save", "meta: пользовательское поле scenario сохранено")
		t.equal(String(m.get("note", "")), "ручной сейв", "meta: пользовательское поле note сохранено")
		t.check(m.has("state_hash"), "meta: state_hash записан")
		t.check(m.has("gen_settings") and m.has("start_setup"), "meta: gen_settings и start_setup записаны")
	t.near(float((found.get("playtime_seconds", 0.0) if not found.is_empty() else 0.0)), float(w.tick) / float(session.data.tick_rate()), 1e-3, "list: playtime_seconds = tick / tick_rate")

	var loaded: GameSession = SaveSystem.load_game("Моя партия")
	t.check(loaded != null, "load_game вернул GameSession (last_error=%s)" % SaveSystem.last_error)
	if loaded == null:
		return t.finish()
	var lw: WorldState = loaded.world
	t.equal(SaveSystem.last_error, "", "last_error пуст после успешной загрузки")
	t.equal(lw.state_hash(), hash_before, "state_hash загруженного мира совпадает с исходным")
	t.equal(lw.tick, w.tick, "tick восстановлен")
	t.equal(lw.planet.seed_value, seed_value, "seed планеты восстановлен")
	t.equal(lw.units.size(), units_before, "все юниты восстановлены")
	t.equal(lw.animals.size(), animals_before, "животные восстановлены (%d)" % animals_before)
	t.equal(lw.planet.capital_sector().dens.size(), dens_before, "норы восстановлены")
	t.equal(lw.buildings.size(), buildings_before, "здания восстановлены")
	t.equal(lw.work_tasks.size(), tasks_before, "задачи восстановлены")
	# Ссылка WorkTask.building после загрузки указывает на восстановленный объект.
	var task_refs_ok: bool = true
	for tk: Variant in lw.work_tasks.keys():
		var task: WorkTask = lw.work_tasks[tk] as WorkTask
		if task != null and task.building != null and lw.get_building(task.building.id) != task.building:
			task_refs_ok = false
	t.check(task_refs_ok, "WorkTask.building ссылается на здание из мира")

	# Колонии/склад/здания — те же значения.
	var home0: Colony = w.colonies_of(1)[0]
	var home1: Colony = lw.colonies_of(1)[0]
	t.equal(home1.name, home0.name, "имя колонии восстановлено")
	t.equal(home1.owner, home0.owner, "владелец колонии восстановлен")
	t.equal(home1.stage, home0.stage, "стадия колонии восстановлена")
	t.equal(home1.population, home0.population, "население колонии восстановлено")
	t.near(home1.fertility, home0.fertility, 1e-9, "плодородие восстановлено")
	t.near(home1.harvest_pressure, home0.harvest_pressure, 1e-9, "harvest_pressure восстановлено")
	t.equal(WorldState.canonical(home1.stock), WorldState.canonical(home0.stock), "склад колонии восстановлен")
	t.equal(home1.buildings.size(), home0.buildings.size(), "список зданий колонии восстановлен")
	# Склад (Stockpile) разделяет тот же Dictionary, что и колония.
	var sp: Stockpile = lw.get_stockpile(home1.stockpile_id)
	t.check(sp != null, "Stockpile колонии восстановлен")
	if sp != null:
		t.check(is_same(sp.stock, home1.stock), "Stockpile.stock — тот же Dictionary, что Colony.stock")
		t.equal(sp.player_id, home0.owner, "Stockpile.player_id восстановлен")
	# Здания: поля и ссылки колонии.
	var b0: Building = w.buildings.values()[0] as Building
	var b1: Building = lw.get_building(b0.id)
	t.check(b1 != null and b1.type_id == b0.type_id, "здание восстановлено по id/типу")
	if b1 != null:
		t.equal(b1.complete, b0.complete, "Building.complete")
		t.near(b1.work_done, b0.work_done, 1e-9, "Building.work_done")
		t.near(b1.work_required, b0.work_required, 1e-9, "Building.work_required")
		t.equal(b1.recipe_id, b0.recipe_id, "Building.recipe_id")
		t.equal(b1.colony_id, b0.colony_id, "Building.colony_id")
		t.near(b1.recipe_progress, b0.recipe_progress, 1e-9, "Building.recipe_progress")
		t.equal(WorldState.canonical(b1.storage), WorldState.canonical(b0.storage), "Building.storage")

	# Юниты: полный to_dict (включая path/move_progress/order_queue/extra).
	var units_ok: bool = true
	for uid: Variant in w.units.keys():
		var u0: Unit = w.units[uid] as Unit
		var u1: Unit = lw.units.get(uid, null) as Unit
		if u1 == null or WorldState.canonical(u0.to_dict()) != WorldState.canonical(u1.to_dict()):
			units_ok = false
	t.check(units_ok, "все юниты совпадают по to_dict (навыки, приказы, груз, path/order_queue, traits/origin)")
	if lw.units.has(1) and w.units.has(1):
		var ua: Unit = w.units[1] as Unit
		var ub: Unit = lw.units[1] as Unit
		t.equal(ub.name, ua.name, "имя юнита")
		t.equal(ub.owner, ua.owner, "владелец юнита")
	# Исследования/технологии/очередь/прогресс.
	t.equal(WorldState.canonical(lw.techs.get(1, {}) as Dictionary), WorldState.canonical(w.techs.get(1, {}) as Dictionary), "techs изученных технологий")
	t.equal(lw.get_research_queue(1), ["forestry", "foraging"] as Array[String], "очередь исследований восстановлена")
	t.equal(lw.active_research(1), "forestry", "активная технология восстановлена")
	t.near(lw.research_progress(1, "forestry"), 7.5, 1e-9, "прогресс активной технологии восстановлен")
	t.check(lw.has_tech("metallurgy", 1), "изученная metallurgy восстановлена")
	t.check(lw.explored == w.explored, "explored восстановлен")
	t.check(lw.loot_cooldowns == w.loot_cooldowns, "loot_cooldowns восстановлен")
	t.check(lw.alliances == w.alliances, "alliances восстановлен")
	t.equal(WorldState.canonical(lw.slots), WorldState.canonical(w.slots), "slots мира восстановлены")
	# Часы, ГПСЧ, счётчики.
	t.equal(lw.clock.speed, 2.0, "скорость часов восстановлена")
	t.equal(lw.clock.paused, true, "пауза восстановлена")
	t.equal(lw.clock.last_speed, w.clock.last_speed, "last_speed восстановлен")
	t.equal(lw.rng.get_state(), w.rng.get_state(), "состояние world.rng восстановлено")
	var rngs_ok: bool = lw.system_rngs.size() == w.system_rngs.size()
	for rname: Variant in w.system_rngs.keys():
		var ra: DetRng = w.system_rngs[rname] as DetRng
		var rb: DetRng = lw.system_rngs.get(rname, null) as DetRng
		if rb == null or ra.get_state() != rb.get_state():
			rngs_ok = false
	t.check(rngs_ok, "состояния всех system_rngs восстановлены")
	t.equal(lw.next_unit_id, w.next_unit_id, "next_unit_id")
	t.equal(lw.next_animal_id, w.next_animal_id, "next_animal_id")
	t.equal(lw.next_building_id, w.next_building_id, "next_building_id")
	t.equal(lw.next_task_id, w.next_task_id, "next_task_id")
	t.equal(lw.next_colony_id, w.next_colony_id, "next_colony_id")
	t.equal(lw.next_stockpile_id, w.next_stockpile_id, "next_stockpile_id")
	t.equal(lw.next_command_seq, w.next_command_seq, "next_command_seq")
	t.equal(lw.wildlife_initialized, w.wildlife_initialized, "wildlife_initialized")
	t.check(lw.state_hashes == w.state_hashes, "state_hashes восстановлены")
	t.equal(WorldState.canonical(loaded.sim_state_to_dict()), WorldState.canonical(session.sim_state_to_dict()), "аккумуляторы систем (фертильность/реген) восстановлены")

	# Мета сессии и настройки.
	t.equal(loaded.save_name, "Моя партия", "session.save_name")
	t.check(loaded.loaded_from_save, "session.loaded_from_save = true")
	t.check(loaded.gen_settings != null and loaded.gen_settings.world_seed == seed_value, "session.gen_settings восстановлен")
	t.equal(String(loaded.start_setup.get("save_name", "")), "Моя партия", "session.start_setup восстановлен")
	t.equal((loaded.start_setup.get("colonists", []) as Array).size(), 1, "session.start_setup.colonists восстановлен")
	t.check(loaded.commands != null and loaded.sim != null, "commands/sim созданы после загрузки")
	t.check(loaded.commands.world == loaded.world, "commands привязан к загруженному миру")
	t.check(loaded.transport == loaded.sim.transport, "transport = sim.transport")
	t.check(loaded.clock == loaded.world.clock, "clock = world.clock")

	# Повторная загрузка даёт тот же хеш; мир не мутируется загрузкой.
	var again: GameSession = SaveSystem.load_game("Моя партия")
	t.check(again != null and again.state_hash() == hash_before, "повторная загрузка даёт тот же state_hash")
	t.equal(lw.state_hash(), hash_before, "загрузка не изменила уже загруженный мир")
	return t.finish()


# ---------------------------------------------------------------- 3. Детерминированное продолжение

static func _test_deterministic_continuation() -> bool:
	var t: MiniTest = MiniTest.new("Сохранения: продолжение после загрузки детерминировано (pending-команда, RNG, движение, стройка)")
	var data: GameData = GameData.get_instance()
	var session: GameSession = _rich_session()
	var w: WorldState = session.world
	var home: Colony = w.colonies_of(1)[0]
	_attach_setup(session, "Продолжение")
	# Pending-команда: должна попасть в command_queue снимка (execute_tick ещё не наступил).
	home.add_stock("wood", 50.0)
	home.add_stock("berries", 20.0)
	session.commands.enqueue(Command.make_start_research(1, "agriculture"))
	session.commands.enqueue(Command.make_set_priority(1, (w.units.values()[0] as Unit).id, "research", 4))
	t.check(w.command_queue.has_pending(), "в очереди команд есть pending-команды на момент сохранения")
	var saved: Dictionary = SaveSystem.save_game("Продолжение", session)
	t.check(bool(saved.get("ok", false)), "save_game для продолжения ok")
	var hash_save: int = w.state_hash()
	var loaded: GameSession = SaveSystem.load_game("Продолжение")
	t.check(loaded != null, "load_game для продолжения ok (last_error=%s)" % SaveSystem.last_error)
	if loaded == null:
		return t.finish()
	t.equal(loaded.state_hash(), hash_save, "state_hash сразу после загрузки совпадает")
	t.equal(loaded.world.command_queue.count, w.command_queue.count, "pending-команды command_queue восстановлены")
	t.check(loaded.world.command_queue.has_pending(), "очередь команд не пуста после загрузки")

	# Одинаковое продолжение: 150 тиков (15 с симуляции) с командами, стройкой, движением и RNG.
	for i: int in range(150):
		session.sim.step(0.1)
	for i2: int in range(150):
		loaded.sim.step(0.1)
	t.equal(loaded.world.tick, w.tick, "тики после продолжения совпадают")
	t.equal(loaded.state_hash(), w.state_hash(), "state_hash после 150 тиков совпадает (детерминизм продолжения)")
	t.equal(WorldState.canonical(loaded.sim_state_to_dict()), WorldState.canonical(session.sim_state_to_dict()), "аккумуляторы систем после продолжения совпадают")
	t.equal(loaded.world.get_research_queue(1), w.get_research_queue(1), "очередь исследований после продолжения совпадает")
	t.check(loaded.world.get_research_queue(1).size() >= 2, "pending-команда research выполнилась после загрузки (очередь выросла)")
	t.equal(loaded.world.units.size(), w.units.size(), "состав юнитов после продолжения совпадает")
	t.equal(loaded.world.animals.size(), w.animals.size(), "состав животных после продолжения совпадает")
	# Повторная загрузка исходного сейва всё ещё даёт исходный хеш (файл не испорчен продолжением).
	var loaded2: GameSession = SaveSystem.load_game("Продолжение")
	t.check(loaded2 != null and loaded2.state_hash() == hash_save, "файл сохранения не изменён продолжением")
	return t.finish()


# ---------------------------------------------------------------- 4. Перезапись/удаление/повреждение

static func _test_overwrite_delete_corrupt() -> bool:
	var t: MiniTest = MiniTest.new("Сохранения: перезапись, удаление, санитайз, corrupt/checksum")
	var session: GameSession = _new_session(424242)
	var w: WorldState = session.world
	_attach_setup(session, "Перезапись")
	session.step_ticks(3)
	var r1: Dictionary = SaveSystem.save_game("Перезапись", session)
	t.check(bool(r1.get("ok", false)), "первое сохранение ok")
	var m1: Dictionary = r1.get("meta", {}) as Dictionary
	session.step_ticks(4)
	var r2: Dictionary = SaveSystem.save_game("Перезапись", session)
	t.check(bool(r2.get("ok", false)), "перезапись тем же именем ok")
	var m2: Dictionary = r2.get("meta", {}) as Dictionary
	t.equal(int(m2.get("created_at", 0)), int(m1.get("created_at", 0)), "created_at сохраняется при перезаписи")
	t.check(int(m2.get("saved_at", 0)) > int(m1.get("saved_at", 0)), "saved_at растёт при перезаписи")
	t.equal(int(m2.get("tick", 0)), w.tick, "meta.tick обновлён")
	var count_same: int = 0
	for e: Dictionary in SaveSystem.list_saves():
		if String(e.get("name", "")) == "Перезапись":
			count_same += 1
	t.equal(count_same, 1, "перезапись не плодит дубликаты в списке")

	# Ошибки: пустое имя/нет сессии/неизвестное имя.
	var bad_name: Dictionary = SaveSystem.save_game("   ", session)
	t.check(not bool(bad_name.get("ok", true)), "пустое имя -> отказ")
	t.equal(String(bad_name.get("reason", "")), "invalid_name", "причина invalid_name")
	t.equal(SaveSystem.last_error, "invalid_name", "last_error = invalid_name")
	var bad_session: Dictionary = SaveSystem.save_game("x", null)
	t.check(not bool(bad_session.get("ok", true)) and String(bad_session.get("reason", "")) == "invalid_session", "null-сессия -> invalid_session")
	var missing: GameSession = SaveSystem.load_game("Нет такого")
	t.check(missing == null, "загрузка несуществующего -> null")
	t.equal(SaveSystem.last_error, "not_found", "last_error = not_found")
	t.check(not SaveSystem.save_exists("Нет такого"), "save_exists = false")

	# Санитайз имени файла.
	var sres: Dictionary = SaveSystem.save_game("bad/name:1", session)
	t.check(bool(sres.get("ok", false)), "имя с запрещёнными символами сохраняется после санитайза")
	t.equal(String(sres.get("name", "")), "bad_name_1", "имя санитайзнуто в bad_name_1")
	t.check(SaveSystem.save_exists("bad_name_1"), "файл bad_name_1.sav существует")
	var sloaded: GameSession = SaveSystem.load_game("bad/name:1")
	t.check(sloaded != null and sloaded.state_hash() == w.state_hash(), "загрузка по исходному имени (санитайзится) работает")

	# Удаление.
	t.check(SaveSystem.delete_save("Перезапись"), "delete_save true")
	t.check(not SaveSystem.save_exists("Перезапись"), "после удаления файла нет")
	t.check(SaveSystem.load_game("Перезапись") == null and SaveSystem.last_error == "not_found", "после удаления load -> not_found")
	t.check(not SaveSystem.delete_save("Перезапись"), "повторное удаление -> false")

	# Повреждённый файл.
	var broken_path: String = SaveSystem.get_save_path("broken")
	DirAccess.make_dir_recursive_absolute(SaveSystem.get_saves_dir())
	var f: FileAccess = FileAccess.open(broken_path, FileAccess.WRITE)
	f.store_string("это не файл сохранения")
	f.close()
	t.check(SaveSystem.load_game("broken") == null, "мусорный .sav -> null")
	t.equal(SaveSystem.last_error, "corrupt_save", "last_error = corrupt_save")
	var broken_in_list: bool = false
	for e: Dictionary in SaveSystem.list_saves():
		if String(e.get("name", "")) == "broken":
			broken_in_list = true
	t.check(not broken_in_list, "битый файл не попадает в list_saves")
	t.check(SaveSystem.delete_save("broken"), "битый файл можно удалить")

	# Подмена содержимого: несовпадение state_hash -> checksum_mismatch.
	var tr: Dictionary = SaveSystem.save_game("tamper", session)
	t.check(bool(tr.get("ok", false)), "сохранение tamper создано")
	var tpath: String = SaveSystem.get_save_path("tamper")
	var payload: Dictionary = bytes_to_var(FileAccess.get_file_as_bytes(tpath)) as Dictionary
	(payload["world"] as Dictionary)["tick"] = int((payload["world"] as Dictionary).get("tick", 0)) + 1
	var tf: FileAccess = FileAccess.open(tpath, FileAccess.WRITE)
	tf.store_buffer(var_to_bytes(payload))
	tf.close()
	t.check(SaveSystem.load_game("tamper") == null, "подменённый сейв не загружается")
	t.equal(SaveSystem.last_error, "checksum_mismatch", "last_error = checksum_mismatch (проверка целостности)")
	t.check(SaveSystem.delete_save("tamper"), "подменённый сейв удаляется")

	# quick_save / autosave — стандартные имена.
	var qres: Dictionary = SaveSystem.quick_save(session)
	t.check(bool(qres.get("ok", false)) and String(qres.get("name", "")) == "quick", "quick_save создаёт сейв «quick»")
	t.check(SaveSystem.save_exists("quick"), "quick-сейв существует")
	var qload: GameSession = SaveSystem.load_game("quick")
	t.check(qload != null and qload.state_hash() == w.state_hash(), "quick-сейв загружается тем же state_hash")
	var ares: Dictionary = SaveSystem.autosave(session)
	t.check(bool(ares.get("ok", false)) and String(ares.get("name", "")) == "autosave", "autosave создаёт сейв «autosave»")
	t.check(SaveSystem.delete_save("quick") and SaveSystem.delete_save("autosave"), "quick/autosave удаляются")
	return t.finish()


# ---------------------------------------------------------------- 5. start_setup / 5-й аргумент GameSession

static func _test_start_setup_and_meta() -> bool:
	var t: MiniTest = MiniTest.new("Сохранения: start_setup (5-й аргумент GameSession), seed/settings/save_name из мастера")
	var data: GameData = GameData.get_instance()
	var gs: WorldGenSettings = WorldGenSettings.new()
	gs.world_seed = 987654
	var setup: Dictionary = {
		"save_name": "Из мастера",
		"seed": 987654,
		"settings": gs.to_dict(),
		"colonists": [{"id": 1, "name": "Мастер-колонист", "origin_id": "test_origin", "traits": ["hardy"]}],
		"picks": [{"id": 1, "alloc": {"mining": 2}}],
	}
	var session: GameSession = GameSession.new(-1, data, [], null, setup)
	t.check(session.world.planet.seed_value == 987654, "seed взят из start_setup, если не передан")
	t.equal(session.save_name, "Из мастера", "save_name взят из start_setup")
	t.check(session.gen_settings != null and session.gen_settings.world_seed == 987654, "gen_settings выведен из start_setup.settings")
	t.equal(session.start_setup.get("colonists", []).size(), 1, "start_setup сохранён в сессии")
	t.equal(session.world.slots.size(), 1, "мир создан с обычными слотами")

	var res: Dictionary = SaveSystem.save_game("Из мастера", session)
	t.check(bool(res.get("ok", false)), "сохранение партии из мастера ok")
	var loaded: GameSession = SaveSystem.load_game("Из мастера")
	t.check(loaded != null, "загрузка партии из мастера ok")
	if loaded == null:
		return t.finish()
	t.equal(loaded.save_name, "Из мастера", "save_name после загрузки")
	t.check(loaded.gen_settings != null and loaded.gen_settings.world_seed == 987654, "gen_settings после загрузки")
	var loaded_colonists: Array = loaded.start_setup.get("colonists", []) as Array
	t.equal(loaded_colonists.size(), 1, "start_setup.colonists после загрузки")
	if loaded_colonists.size() > 0:
		t.equal(String((loaded_colonists[0] as Dictionary).get("name", "")), "Мастер-колонист", "start_setup.colonists[0].name после загрузки")
		t.equal(String((loaded_colonists[0] as Dictionary).get("origin_id", "")), "test_origin", "start_setup.colonists[0].origin_id после загрузки")
	t.equal(loaded.state_hash(), session.state_hash(), "state_hash после round-trip")
	t.check(loaded.world.planet.seed_value == 987654, "seed мира после загрузки")
	# meta в list_saves содержит gen_settings/start_setup.
	var found: Dictionary = {}
	for e: Dictionary in SaveSystem.list_saves():
		if String(e.get("name", "")) == "Из мастера":
			found = e
	t.check(not found.is_empty(), "сохранение из мастера в списке")
	if not found.is_empty():
		var mm: Dictionary = found.get("meta", {}) as Dictionary
		t.check((mm.get("start_setup", {}) as Dictionary).has("colonists"), "meta.start_setup в списке")
		t.check((mm.get("gen_settings", {}) as Dictionary).has("world_seed"), "meta.gen_settings в списке")
	SaveSystem.delete_save("Из мастера")
	return t.finish()


# ---------------------------------------------------------------- 5b. Карта 14 секторов (новая генерация)

static func _test_large_map_roundtrip() -> bool:
	var t: MiniTest = MiniTest.new("Сохранения: карта 14 секторов — полный round-trip и продолжение")
	var data: GameData = GameData.get_instance()
	var gs: WorldGenSettings = WorldGenSettings.new()
	gs.world_seed = 20261225
	gs.sector_count = 14
	var session: GameSession = GameSession.new(gs.world_seed, data, [], gs)
	var w: WorldState = session.world
	t.equal(w.planet.sectors.size(), 14, "сгенерирована карта из 14 секторов")
	var home: Colony = w.colonies_of(1)[0]
	_add_materials(home)
	session.commands.enqueue(Command.make_start_research(1, "forestry"))
	session.commands.enqueue(Command.make_start_research(1, "foraging"))
	session.step_ticks(6)
	w.set_research_progress(1, "forestry", 3.25)
	_attach_setup(session, "Карта 14")
	var h0: int = w.state_hash()
	var r: Dictionary = SaveSystem.save_game("Карта 14", session)
	t.check(bool(r.get("ok", false)), "сохранение карты 14 секторов ok")
	t.equal(int((r.get("meta", {}) as Dictionary).get("sector_count", 0)), 14, "meta.sector_count = 14")
	t.check(String((r.get("meta", {}) as Dictionary).get("map_size", "")).find("14") >= 0, "meta.map_size содержит 14 секторов")
	var loaded: GameSession = SaveSystem.load_game("Карта 14")
	t.check(loaded != null and loaded.world.planet.sectors.size() == 14, "загружена карта 14 секторов")
	if loaded == null:
		return t.finish()
	t.equal(loaded.state_hash(), h0, "state_hash карты 14 секторов совпадает")
	t.equal(loaded.world.get_research_queue(1), ["forestry", "foraging"] as Array[String], "очередь исследований на большой карте восстановлена")
	t.equal(loaded.world.units.size(), w.units.size(), "юниты на большой карте восстановлены")
	# Продолжение на 20 тиков — одинаковый хеш.
	for i: int in range(20):
		session.sim.step(0.1)
	for i2: int in range(20):
		loaded.sim.step(0.1)
	t.equal(loaded.state_hash(), w.state_hash(), "продолжение на карте 14 секторов детерминировано")
	t.check(SaveSystem.delete_save("Карта 14"), "сохранение карты 14 удаляется")
	return t.finish()


# ---------------------------------------------------------------- 6. Локальная синхронизация

static func _test_sync_two_way_conflicts() -> bool:
	var t: MiniTest = MiniTest.new("Синхронизация: локальная папка, новее побеждает, конфликты/бэкапы, status")
	var prev_sync: String = SyncService.get_sync_dir()
	var local_dir: String = TEST_ROOT.path_join("sync_local")
	var remote_dir: String = TEST_ROOT.path_join("sync_remote")
	_rmrf(local_dir)
	_rmrf(remote_dir)
	SaveSystem.set_saves_dir(local_dir)

	# Два локальных сохранения A и B.
	var sA: GameSession = _new_session(111)
	_attach_setup(sA, "A")
	sA.step_ticks(3)
	t.check(bool(SaveSystem.save_game("A", sA).get("ok", false)), "A сохранено локально")
	var sB: GameSession = _new_session(222)
	_attach_setup(sB, "B")
	sB.step_ticks(5)
	t.check(bool(SaveSystem.save_game("B", sB).get("ok", false)), "B сохранено локально")

	# 1) Первый sync: оба новых -> copied=2 в sync.
	var r1: Dictionary = SyncService.sync_now(local_dir, remote_dir)
	t.check(bool(r1.get("ok", false)), "sync_now #1 ok (errors=%s)" % str(r1.get("errors", [])))
	t.equal(int(r1.get("copied", 0)), 2, "sync #1: copied=2")
	t.equal(int(r1.get("copied_to_sync", 0)), 2, "sync #1: copied_to_sync=2")
	t.equal(int(r1.get("updated", 0)), 0, "sync #1: updated=0")
	t.equal(int(r1.get("conflicts", 0)), 0, "sync #1: conflicts=0")
	t.equal(SaveSystem.list_saves_in(remote_dir).size(), 2, "в sync-папке 2 сохранения")
	t.check(FileAccess.file_exists(remote_dir.path_join("A.sav")) and FileAccess.file_exists(remote_dir.path_join("B.sav")), "файлы A/B скопированы в sync")
	t.check(int(r1.get("last_sync", 0)) > 0, "last_sync заполнен")

	# 2) Повторный sync без изменений -> всё skipped.
	var r2: Dictionary = SyncService.sync_now(local_dir, remote_dir)
	t.equal(int(r2.get("copied", 0)), 0, "sync #2: copied=0")
	t.equal(int(r2.get("updated", 0)), 0, "sync #2: updated=0")
	t.equal(int(r2.get("conflicts", 0)), 0, "sync #2: conflicts=0")
	t.equal(int(r2.get("skipped", 0)), 2, "sync #2: skipped=2")

	# 3) Sync-версия A новее: правим A в remote-папке, локальная старая.
	SaveSystem.set_saves_dir(remote_dir)
	var a_remote: GameSession = SaveSystem.load_game("A")
	t.check(a_remote != null, "A загружено из sync-папки")
	if a_remote != null:
		a_remote.step_ticks(6)
		t.check(bool(SaveSystem.save_game("A", a_remote).get("ok", false)), "A перезаписано в sync-папке (новее)")
	SaveSystem.set_saves_dir(local_dir)
	var local_a_tick: int = int(SaveSystem.read_save_meta("A").get("tick", -1))
	var r3: Dictionary = SyncService.sync_now(local_dir, remote_dir)
	t.check(bool(r3.get("ok", false)), "sync #3 (sync A новее) ok")
	t.equal(int(r3.get("conflicts", 0)), 1, "sync #3: конфликт A")
	t.equal(int(r3.get("updated", 0)), 1, "sync #3: updated=1")
	t.equal(int(r3.get("updated_local", 0)), 1, "sync #3: обновлена локальная версия")
	t.check((r3.get("backed_up", []) as Array).size() >= 1, "sync #3: старая локальная версия сохранена в backup")
	t.check(int(SaveSystem.read_save_meta("A").get("tick", -1)) > local_a_tick, "sync #3: локальный A стал новее")
	t.check(DirAccess.dir_exists_absolute(local_dir.path_join("backups")), "папка backups создана локально")
	var local_a_new: GameSession = SaveSystem.load_game("A")
	t.check(local_a_new != null and a_remote != null and local_a_new.state_hash() == a_remote.state_hash(), "после sync загружается именно новая (sync) версия A")
	SaveSystem.set_saves_dir(local_dir)

	# 4) Локальная версия B новее: правим B локально.
	var b_local: GameSession = SaveSystem.load_game("B")
	t.check(b_local != null, "B загружено локально")
	if b_local != null:
		b_local.step_ticks(9)
		t.check(bool(SaveSystem.save_game("B", b_local).get("ok", false)), "B перезаписано локально (новее)")
	var r4: Dictionary = SyncService.sync_now(local_dir, remote_dir)
	t.check(bool(r4.get("ok", false)), "sync #4 (локальная B новее) ok")
	t.equal(int(r4.get("conflicts", 0)), 1, "sync #4: конфликт B")
	t.equal(int(r4.get("updated_sync", 0)), 1, "sync #4: обновлена sync-версия")
	t.check((r4.get("backed_up", []) as Array).size() >= 1, "sync #4: старая sync-версия сохранена в backup")
	t.check(DirAccess.dir_exists_absolute(remote_dir.path_join("backups")), "папка backups создана в sync-папке")
	var b_remote: Dictionary = {}
	for e: Dictionary in SaveSystem.list_saves_in(remote_dir):
		if String(e.get("name", "")) == "B":
			b_remote = e
	t.check(not b_remote.is_empty() and int(b_remote.get("tick", -1)) == b_local.world.tick, "sync-версия B обновилась до локальной")

	# 5) Сохранение только в sync -> копируется локально (C).
	SaveSystem.set_saves_dir(remote_dir)
	var sC: GameSession = _new_session(333)
	sC.step_ticks(2)
	t.check(bool(SaveSystem.save_game("C", sC).get("ok", false)), "C сохранено только в sync-папке")
	SaveSystem.set_saves_dir(local_dir)
	var r5: Dictionary = SyncService.sync_now(local_dir, remote_dir)
	t.equal(int(r5.get("copied_to_local", 0)), 1, "sync #5: новое sync-сохранение C скопировано локально")
	t.check(SaveSystem.save_exists("C"), "C появилось в локальной папке")

	# 6) Сохранение только локально -> копируется в sync (D).
	var sD: GameSession = _new_session(444)
	sD.step_ticks(1)
	t.check(bool(SaveSystem.save_game("D", sD).get("ok", false)), "D сохранено только локально")
	var r6: Dictionary = SyncService.sync_now(local_dir, remote_dir)
	t.equal(int(r6.get("copied_to_sync", 0)), 1, "sync #6: новое локальное D скопировано в sync")
	t.check(FileAccess.file_exists(remote_dir.path_join("D.sav")), "D появилось в sync-папке")

	# 7) После синхронизации всё идентично -> только skipped.
	var r7: Dictionary = SyncService.sync_now(local_dir, remote_dir)
	t.equal(int(r7.get("copied", 0)), 0, "sync #7: copied=0")
	t.equal(int(r7.get("updated", 0)), 0, "sync #7: updated=0")
	t.equal(int(r7.get("conflicts", 0)), 0, "sync #7: conflicts=0")
	t.equal(int(r7.get("skipped", 0)), 4, "sync #7: skipped=4 (A/B/C/D)")

	# 8) status()/set_sync_dir(): локальная папка, не облако.
	var old_sync: String = prev_sync
	t.check(SyncService.set_sync_dir(remote_dir), "set_sync_dir(remote_dir) ok")
	var st: Dictionary = SyncService.status()
	t.equal(String(st.get("mode", "")), "local_folder", "status.mode = local_folder")
	t.equal(bool(st.get("is_cloud", true)), false, "status.is_cloud = false (честно: не облако)")
	t.equal(String(st.get("sync_dir", "")), remote_dir, "status.sync_dir = настроенная папка")
	t.equal(int(st.get("local_saves", 0)), 4, "status.local_saves = 4")
	t.equal(int(st.get("sync_saves", 0)), 4, "status.sync_saves = 4")
	t.check(int(st.get("last_sync", 0)) > 0, "status.last_sync заполнен")
	t.check(bool(st.get("configured", false)), "status.configured = true для кастомной папки")
	# Восстановить прежнюю настройку sync-папки.
	if old_sync == SyncService.DEFAULT_SYNC_DIR:
		SyncService.reset_sync_dir()
	else:
		SyncService.set_sync_dir(old_sync)
	t.equal(SyncService.get_sync_dir(), old_sync, "настройка sync-папки восстановлена после теста")
	SaveSystem.set_saves_dir(TEST_ROOT.path_join("saves"))
	return t.finish()
