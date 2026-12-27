class_name TestFog
extends RefCounted
## v17: туман войны — по-клеточная видимость (радиус 4 от живых юнитов/колоний/зданий),
## память explored_by, тёмные сектора, чужие владельцы, вход в сектор, save/load/hash,
## много юнитов на нескольких клетках.

const SEED_A: int = 20261225


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_radius_and_sources() and ok
	ok = _test_movement_memory_and_enter() and ok
	ok = _test_start_dark_sector_and_owners() and ok
	ok = _test_save_load_and_hash() and ok
	ok = _test_many_units_several_cells() and ok
	return ok


static func _hex_d(a: Vector2i, b: Vector2i) -> int:
	return HexGrid.distance(HexGrid.offset_to_axial(a.x, a.y), HexGrid.offset_to_axial(b.x, b.y))


static func _cells_at(sector: Sector, center: Vector2i, dist: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c: SectorCell in sector.cells:
		if _hex_d(center, Vector2i(c.x, c.y)) == dist:
			out.append(Vector2i(c.x, c.y))
	return out


# ---------------------------------------------------------------- 1. Радиус 4: юнит и колония

static func _test_radius_and_sources() -> bool:
	var t: MiniTest = MiniTest.new("Туман: радиус 4 от юнита и колонии (distance 4 видно, 5 — нет)")
	var data: GameData = GameData.get_instance()
	t.equal(data.visibility_cfg("unit_radius", 0), 4, "config: unit_radius == 4")
	t.equal(data.visibility_cfg("colony_radius", 0), 4, "config: colony_radius == 4")
	t.equal(data.visibility_cfg("building_radius", 0), 4, "config: building_radius == 4")
	# --- Юнит: один колонист в (5,5), без колонии.
	var s1: GameSession = TestStage5._flat_session()
	var w1: WorldState = s1.world
	var u: Unit = TestStage5._spawn(data, w1, 1, Vector2i(5, 5), {"mining": 1})
	var sec: Sector = w1.get_sector(0)
	var bad_vis: int = 0
	var d4: int = 0
	var d5: int = 0
	for c: SectorCell in sec.cells:
		var d: int = _hex_d(Vector2i(5, 5), Vector2i(c.x, c.y))
		var vis: bool = w1.is_cell_visible(1, 0, Vector2i(c.x, c.y))
		if d <= 4 and not vis:
			bad_vis += 1
		if d == 5 and vis:
			bad_vis += 1
		if d == 4:
			d4 += 1
		if d == 5:
			d5 += 1
		if d >= 5 and w1.is_cell_explored(1, 0, Vector2i(c.x, c.y)):
			bad_vis += 1
	t.check(d4 > 0 and d5 > 0, "в плоском секторе есть клетки на расстоянии 4 (%d) и 5 (%d)" % [d4, d5])
	t.equal(bad_vis, 0, "юнит: все клетки distance <= 4 видимы, distance >= 5 — нет и не разведаны")
	t.equal(w1.visible_cells(1, 0).size(), d4 + 1 + 6 + 12 + 18, "visible_cells: ровно гекс-шар радиуса 4 (61 клетка в центре)")
	t.check(w1.is_cell_visible(1, 0, Vector2i(5, 5)) and w1.is_cell_explored(1, 0, Vector2i(5, 5)), "клетка юнита видима и разведана")
	t.check(u.cell == Vector2i(5, 5), "юнит на месте")
	# --- Колония: без юнитов, только колония (2,2) — лагерь виден, когда все ушли.
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	var col: Colony = TestStage5._give_colony(w2)
	var sec2: Sector = w2.get_sector(0)
	var bad_col: int = 0
	for c2: SectorCell in sec2.cells:
		var d2: int = _hex_d(col.cell, Vector2i(c2.x, c2.y))
		var vis2: bool = w2.is_cell_visible(1, 0, Vector2i(c2.x, c2.y))
		if d2 <= 4 and not vis2:
			bad_col += 1
		if d2 >= 5 and vis2:
			bad_col += 1
	t.equal(w2.units_of(1).size(), 0, "в мире нет юнитов — только колония")
	t.equal(bad_col, 0, "колония светит радиус 4 (лагерь виден без юнитов)")
	t.check(w2.is_cell_visible(1, 0, col.cell) and w2.is_cell_explored(1, 0, col.cell), "клетка колонии видима и разведана")
	t.check(w2.is_sector_known(1, 0) and w2.sector_explored(1, 0), "сектор колонии разведан")
	# --- Здание (без юнитов рядом): центр здания светит радиус 4.
	var s3: GameSession = TestStage5._flat_session()
	var w3: WorldState = s3.world
	var c3c: Colony = w3.create_colony(1, 0, Vector2i(10, 10))
	var b: Building = w3.add_building(c3c, "house", 0, Vector2i(4, 4), 0.0)
	w3.update_visibility(1, data)
	t.check(w3.is_cell_visible(1, 0, b.cell), "здание светит вокруг себя (центр видим)")
	var b_ok: bool = true
	for c3: SectorCell in w3.get_sector(0).cells:
		var db: int = _hex_d(b.cell, Vector2i(c3.x, c3.y))
		if db <= 4 and not w3.is_cell_visible(1, 0, Vector2i(c3.x, c3.y)):
			b_ok = false
	t.check(b_ok, "здание: все клетки в радиусе 4 от центра видимы")
	return t.finish()


# ---------------------------------------------------------------- 2. Движение открывает, память остаётся, вход в сектор

static func _test_movement_memory_and_enter() -> bool:
	var t: MiniTest = MiniTest.new("Туман: движение открывает клетки, память остаётся, вход в новый сектор")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"mining": 1})
	var far_target: Vector2i = Vector2i(9, 8)
	t.check(_hex_d(Vector2i(3, 3), far_target) >= 6, "цель движения далеко (>= 6 гексов)")
	t.check(not w.is_cell_visible(1, 0, far_target) and not w.is_cell_explored(1, 0, far_target), "до движения цель не видна и не разведана")
	t.check(session.sim.movement.issue_move(w, u, far_target), "приказ движения выдан")
	var guard: int = 0
	while u.cell != far_target and guard < 120:
		session.sim.step(0.1)
		guard += 1
	t.equal(u.cell, far_target, "юнит дошёл до цели")
	t.check(w.is_cell_visible(1, 0, far_target), "новая клетка видна после прихода")
	t.check(w.is_cell_explored(1, 0, far_target), "новая клетка разведана")
	t.check(not w.is_cell_visible(1, 0, Vector2i(3, 3)), "старая клетка больше не видна (далеко)")
	t.check(w.is_cell_explored(1, 0, Vector2i(3, 3)), "старая клетка осталась в памяти (explored)")
	var old_cell: SectorCell = w.get_sector(0).cell_at_vec(Vector2i(3, 3))
	t.check(old_cell.explored_by.has(1) and not old_cell.visible_by.has(1), "explored_by хранит память, visible_by снят")
	# Вход в новый сектор: юнит переносится в соседний сектор (как через порт) -> сектор explored.
	var real: GameSession = GameSession.new(SEED_A, data, [])
	var rw: WorldState = real.world
	var home: Colony = rw.colonies_of(1)[0]
	var ru: Unit = rw.units_of(1)[0]
	var nb_id: int = -1
	var nb_cell: Vector2i = Vector2i(-1, -1)
	for sid: int in rw.get_sector(home.sector_id).neighbors:
		var nbs: Sector = rw.get_sector(sid)
		if nbs == null:
			continue
		for c4: SectorCell in nbs.cells:
			if c4.passable and c4.is_free() and c4.entry_blocked == false and PlanetGenerator.in_island(nbs, c4.x, c4.y):
				nb_id = sid
				nb_cell = Vector2i(c4.x, c4.y)
				break
		if nb_id >= 0:
			break
	t.check(nb_id >= 0, "найден проходимый соседний сектор для входа")
	if nb_id >= 0:
		var old_sc: SectorCell = rw.get_sector(ru.sector_id).cell_at_vec(ru.cell)
		if old_sc != null:
			old_sc.remove_unit(ru.id)
		ru.sector_id = nb_id
		ru.cell = nb_cell
		rw.get_sector(nb_id).cell_at_vec(nb_cell).add_unit(ru.id)
		t.check(not rw.is_cell_visible(1, nb_id, nb_cell), "до пересчёта новый сектор не виден")
		rw.update_visibility(1, data)
		t.check(rw.is_cell_visible(1, nb_id, nb_cell), "в новом секторе клетка юнита видна")
		t.check(rw.is_cell_explored(1, nb_id, nb_cell), "клетка в новом секторе разведана")
		t.check(rw.sector_explored(1, nb_id) and rw.is_sector_known(1, nb_id), "вошедший сектор стал explored (глобальная карта)")
		t.check(bool((rw.explored.get(1, {}) as Dictionary).get(nb_id, false)), "world.explored[1][новый сектор] == true")
	return t.finish()


# ---------------------------------------------------------------- 3. Старт, тёмный сектор, чужие владельцы

static func _test_start_dark_sector_and_owners() -> bool:
	var t: MiniTest = MiniTest.new("Туман: старт разведан, пустой сектор тёмный, чужие владельцы не светят")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(SEED_A, data, [])
	var w: WorldState = session.world
	var home: Colony = w.colonies_of(1)[0]
	var sec: Sector = w.get_sector(home.sector_id)
	t.check(w.is_cell_visible(1, home.sector_id, home.cell) and w.is_cell_explored(1, home.sector_id, home.cell), "старт: клетка колонии видима и разведана")
	t.check(w.sector_explored(1, home.sector_id) and w.is_sector_known(1, home.sector_id), "стартовый сектор разведан")
	var vis_start: Dictionary = w.visible_cells(1, home.sector_id)
	t.check(not vis_start.is_empty(), "в стартовом секторе есть видимые клетки (%d)" % vis_start.size())
	t.check(vis_start.size() < sec.cells.size(), "видна не вся карта сектора (%d из %d)" % [vis_start.size(), sec.cells.size()])
	for u0: Unit in w.units_of(1):
		t.check(vis_start.has(u0.cell), "клетка каждого стартового колониста видима")
	# Тёмный сектор без юнитов/зданий/колоний игрока.
	var dark_id: int = -1
	for s: Sector in w.planet.sectors:
		if s.id == home.sector_id or s.owner == 1:
			continue
		if w.colony_in_sector(s.id) == null and w.units_in_sector(s.id).is_empty():
			dark_id = s.id
			break
	t.check(dark_id >= 0, "найден сектор без юнитов/колоний игрока 1")
	if dark_id >= 0:
		var ds: Sector = w.get_sector(dark_id)
		w.update_visibility(1, data)
		var any_vis: bool = false
		for c: SectorCell in ds.cells:
			if w.is_cell_visible(1, dark_id, Vector2i(c.x, c.y)) or w.is_cell_explored(1, dark_id, Vector2i(c.x, c.y)):
				any_vis = true
		t.check(not any_vis, "сектор без юнитов/зданий/колоний игрока — полностью тёмный (0 видимых/разведанных клеток)")
		t.check(w.visible_cells(1, dark_id).is_empty(), "visible_cells тёмного сектора пуст")
		t.check(not w.sector_explored(1, dark_id) and not w.is_sector_known(1, dark_id), "тёмный сектор не разведан на глобальной карте")
	# Чужие владельцы не подсвечивают клетки игроку 1.
	var flat: GameSession = TestStage5._flat_session()
	var fw: WorldState = flat.world
	var u1: Unit = TestStage5._spawn(data, fw, 1, Vector2i(2, 2), {"mining": 1})
	var u2: Unit = TestStage5._spawn(data, fw, 2, Vector2i(9, 9), {"mining": 1})
	fw.update_visibility(1, data)
	fw.update_visibility(2, data)
	t.check(fw.is_cell_visible(2, 0, Vector2i(9, 9)), "юнит игрока 2 виден игроку 2")
	t.check(not fw.is_cell_visible(1, 0, Vector2i(9, 9)), "юнит игрока 2 НЕ виден игроку 1")
	t.check(not fw.is_cell_explored(1, 0, Vector2i(9, 9)), "клетка игрока 2 не разведана игроком 1")
	t.check(fw.is_cell_visible(1, 0, Vector2i(2, 2)) and not fw.is_cell_visible(2, 0, Vector2i(2, 2)), "юнит игрока 1 не светит игроку 2")
	var c_owner: SectorCell = fw.get_sector(0).cell_at_vec(Vector2i(9, 9))
	t.check(c_owner.visible_by.has(2) and not c_owner.visible_by.has(1), "visible_by клетки: только владелец 2")
	# Владение колонией: колония игрока 2 не светит игроку 1.
	var fw2: WorldState = TestStage5._flat_session().world
	var c2: Colony = fw2.create_colony(2, 0, Vector2i(8, 8))
	var uc1: Unit = TestStage5._spawn(data, fw2, 1, Vector2i(1, 1), {"mining": 1})
	fw2.update_visibility(1, data)
	fw2.update_visibility(2, data)
	t.check(fw2.is_cell_visible(2, 0, c2.cell) and not fw2.is_cell_visible(1, 0, c2.cell), "колония игрока 2 не видна игроку 1")
	return t.finish()


# ---------------------------------------------------------------- 4. Сохранение/загрузка и state_hash

static func _test_save_load_and_hash() -> bool:
	var t: MiniTest = MiniTest.new("Туман: save/load explored_by/visible_by, state_hash, старые сейвы")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(SEED_A, data, [])
	var w: WorldState = session.world
	var home: Colony = w.colonies_of(1)[0]
	var h0: int = w.state_hash()
	var dump: Dictionary = WorldSerializer.to_dict(w)
	var w2: WorldState = WorldSerializer.from_dict(dump)
	var h1: int = w2.state_hash()
	t.equal(h1, h0, "state_hash совпадает до/после save/load (туман в хеше)")
	var same_vis: bool = true
	var same_exp: bool = true
	for s: Sector in w.planet.sectors:
		for c: SectorCell in s.cells:
			var c2: SectorCell = w2.get_sector(s.id).cell_at_vec(Vector2i(c.x, c.y))
			if c2 == null:
				same_vis = false
				continue
			if c2.visible_by != c.visible_by:
				same_vis = false
			if c2.explored_by != c.explored_by:
				same_exp = false
	t.check(same_vis, "visible_by всех клеток восстановлен")
	t.check(same_exp, "explored_by всех клеток восстановлен (память)")
	t.check(str(w2.visible_cells(1, home.sector_id)) == str(w.visible_cells(1, home.sector_id)), "visible_cells стартового сектора совпадает")
	t.check(str(w2.explored.get(1, {})) == str(w.explored.get(1, {})), "world.explored восстановлен")
	# Старый сейв без visible_by: после загрузки видимость пересчитывается, hash совпадает.
	var old_dump: Dictionary = dump.duplicate(true)
	for raw_s: Variant in (old_dump.get("sectors", []) as Array):
		for raw_c: Variant in ((raw_s as Dictionary).get("cells", []) as Array):
			(raw_c as Dictionary).erase("visible_by")
	var w3: WorldState = WorldSerializer.from_dict(old_dump)
	t.equal(w3.state_hash(), h0, "старый сейв без visible_by: видимость пересчитана, hash совпадает")
	t.check(w3.is_cell_visible(1, home.sector_id, home.cell), "старый сейв: старт снова видим после загрузки")
	# Нормализация: прямая мутация visible_by не ломает hash — видимость пересчитывается из источников.
	var w4: WorldState = WorldSerializer.from_dict(dump)
	var hc: SectorCell = w4.get_sector(home.sector_id).cell_at_vec(home.cell)
	hc.visible_by.clear()
	t.equal(w4.state_hash(), h0, "state_hash нормализует visible_by (прямая мутация → пересчёт из источников)")
	# Перемещение источника без тика: видимость пересчитывается, hash меняется (visible_by в хеше).
	var w5: WorldState = WorldSerializer.from_dict(dump)
	var u5: Unit = w5.units_of(1)[0]
	var old_c5: SectorCell = w5.get_sector(u5.sector_id).cell_at_vec(u5.cell)
	old_c5.remove_unit(u5.id)
	var dest5: Vector2i = u5.cell + Vector2i(0, 1)
	if w5.get_sector(u5.sector_id).cell_at_vec(dest5) == null:
		dest5 = u5.cell + Vector2i(1, 0)
	u5.cell = dest5
	w5.get_sector(u5.sector_id).cell_at_vec(dest5).add_unit(u5.id)
	t.check(w5.state_hash() != h0, "state_hash учитывает visible_by (перемещение источника без тика меняет видимость и hash)")
	# Память: explored_by на разведанной-но-невидимой клетке входит в hash.
	var w6: WorldState = WorldSerializer.from_dict(dump)
	var dark_cell: SectorCell = null
	for s6: Sector in w6.planet.sectors:
		for c6: SectorCell in s6.cells:
			if c6.visible_by.is_empty() and c6.resource == "" and c6.dropped_items.is_empty():
				dark_cell = c6
				break
		if dark_cell != null:
			break
	t.check(dark_cell != null, "найдена тёмная (невидимая) клетка для проверки памяти")
	if dark_cell != null:
		var h6: int = w6.state_hash()
		dark_cell.explored_by.append(1)
		t.check(w6.state_hash() != h6, "state_hash учитывает explored_by (память разведанного)")
	return t.finish()


# ---------------------------------------------------------------- 5. Много юнитов на нескольких клетках

static func _test_many_units_several_cells() -> bool:
	var t: MiniTest = MiniTest.new("Туман: 200 юнитов на 20 клетках — видимость объединяется, без дублей")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var spawned: int = 0
	for row: int in range(2):
		for x: int in range(10):
			for k: int in range(10):
				var uu: Unit = w.spawn_unit(1, 0, Vector2i(x, row), data)
				if uu != null:
					spawned += 1
	t.equal(spawned, 200, "заспавнено 200 юнитов (10 на клетку × 20 клеток)")
	t.equal(w.owner_units_in_sector(1, 0), 200, "owner_units_in_sector == 200")
	w.update_visibility(1, data)
	var vis: Dictionary = w.visible_cells(1, 0)
	t.check(vis.size() > 61, "видимых клеток больше, чем от одного источника (%d)" % vis.size())
	t.check(vis.has(Vector2i(9, 1)) and vis.has(Vector2i(0, 0)), "занятые клетки видимы")
	# Клетка на расстоянии 4 от крайнего юнита (9,1) — видима; дублей visible_by нет.
	t.check(vis.has(Vector2i(5, 1)), "клетка на расстоянии 4 от крайнего юнита видима")
	var dup_bad: int = 0
	for c: SectorCell in w.get_sector(0).cells:
		var cnt: int = 0
		for pid: int in c.visible_by:
			if pid == 1:
				cnt += 1
		if cnt > 1:
			dup_bad += 1
	t.equal(dup_bad, 0, "visible_by не содержит дублей player_id")
	return t.finish()
