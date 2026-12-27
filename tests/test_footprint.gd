class_name TestFootprint
extends RefCounted
## 271 гекс в секторе (19x19, остров радиуса 9), лимит 10 юнитов на клетку (200 на сектор/владельца),
## многоcелочные здания 1..6: формы/валидация/занятость/BUILD/MOVE/DISMANTLE/UPGRADE/
## сериализация/state_hash.

const SEED_A: int = 20261225


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_271_cells_per_sector() and ok
	ok = _test_limit_10() and ok
	ok = _test_shapes_and_table() and ok
	ok = _test_build_move_dismantle() and ok
	ok = _test_upgrade_footprint() and ok
	ok = _test_serialization_and_hash() and ok
	return ok


static func _set_work(session: GameSession) -> void:
	session.world.tick = TestBehavior._hour_tick(session.data, 10) - 1
	session.sim._pending_ticks = 0.0


static func _find_place(world: WorldState, colony: Colony, type_id: String, skip: Array = []) -> Vector2i:
	for r: int in range(1, 6):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var pos: Vector2i = colony.cell + Vector2i(dx, dy)
				if skip.has(pos):
					continue
				if BuildingFootprint.placement_reason(world, colony, type_id, pos) == "":
					return pos
	return Vector2i(-1, -1)


# ---------------------------------------------------------------- 1. 271 клетка в каждом секторе

static func _test_271_cells_per_sector() -> bool:
	var t: MiniTest = MiniTest.new("271 гекс в секторе: 19x19, остров радиуса 9, только внутри острова")
	var data: GameData = GameData.get_instance()
	t.equal(data.sector_width(), 19, "config.json: sector.width == 19")
	t.equal(data.sector_height(), 19, "config.json: sector.height == 19")
	for n: int in [7, 14, 23, 64]:
		var st: WorldGenSettings = WorldGenSettings.from_dict({"sector_count": n, "world_seed": SEED_A})
		var p: Planet = PlanetGenerator.generate(SEED_A, data, st)
		var all_271: bool = true
		var outside_ok: bool = true
		var cells_361: bool = true
		var resources_inside: bool = true
		var dens_inside: bool = true
		var total_island: int = 0
		for s: Sector in p.sectors:
			if s.cells.size() != 361:
				cells_361 = false
			var inside: int = 0
			for c: SectorCell in s.cells:
				var in_isle: bool = PlanetGenerator.in_island(s, c.x, c.y)
				if in_isle:
					inside += 1
					if c.resource != "" and c.resource != "berries" and c.resource != "gold" and c.resource != "wood" and c.resource != "iron":
						pass
				else:
					# Вне острова — вода/непроходимо, без ресурсов.
					if c.passable or c.resource != "":
						outside_ok = false
			if inside != 271:
				all_271 = false
			total_island += inside
			for c2: SectorCell in s.cells:
				if c2.resource != "" and c2.amount > 0.0 and not PlanetGenerator.in_island(s, c2.x, c2.y):
					resources_inside = false
			for d: Dictionary in s.dens:
				var dc: Vector2i = d.get("cell", Vector2i(-1, -1))
				if not PlanetGenerator.in_island(s, dc.x, dc.y):
					dens_inside = false
		t.check(cells_361, "карта %d: в каждом секторе 361 клетка сетки 19x19" % n)
		t.check(all_271, "карта %d: в каждом секторе ровно 271 клетка с _in_island" % n)
		t.check(outside_ok, "карта %d: 90 клеток вне острова — непроходимы и без ресурсов" % n)
		t.check(resources_inside, "карта %d: ресурсы только внутри острова" % n)
		t.check(dens_inside, "карта %d: норы только внутри острова" % n)
		t.check(p.capital_sector() != null and PlanetGenerator.in_island(p.capital_sector(), p.start_cell.x, p.start_cell.y), "карта %d: стартовая клетка внутри острова" % n)
		if n == 14 or n == 64:
			t.equal(total_island, n * 271, "карта %d: всего игровых клеток = %d * 271 = %d" % [n, n, n * 271])
	# Полный мир: все колонисты и якорь — внутри острова; старт с ресурсами рядом.
	var w: WorldState = GameBootstrap.create_world(SEED_A, data)
	var home: Colony = w.colonies_of(1)[0]
	var sec: Sector = w.get_sector(home.sector_id)
	t.check(PlanetGenerator.in_island(sec, home.cell.x, home.cell.y), "якорь колонии внутри острова")
	var all_in: bool = true
	for u: Unit in w.units_of(1):
		if not PlanetGenerator.in_island(sec, u.cell.x, u.cell.y):
			all_in = false
	t.check(all_in, "все стартовые колонисты внутри острова")
	return t.finish()


# ---------------------------------------------------------------- 2. Лимит 10 юнитов на клетку (v16)

static func _test_limit_10() -> bool:
	var t: MiniTest = MiniTest.new("Лимит 10 юнитов на клетку: 10 входят, 11-й нет")
	var data: GameData = GameData.get_instance()
	t.equal(data.max_units_per_cell(), 10, "GameData.max_units_per_cell() == 10")
	t.equal(SectorCell.MAX_UNITS_PER_CELL, 10, "SectorCell.MAX_UNITS_PER_CELL == 10")
	t.equal(int((data.config.get("pathfinding", {}) as Dictionary).get("max_units_per_cell", 0)), 10, "config.pathfinding.max_units_per_cell == 10")
	var cell: SectorCell = SectorCell.new()
	cell.passable = true
	cell.entry_blocked = false
	for i: int in range(1, 11):
		if not cell.add_unit(i):
			t.check(false, "юнит %d не вошёл в клетку (должно влезть 10)" % i)
	t.equal(cell.unit_ids.size(), 10, "в клетке 10 юнитов")
	t.check(not cell.can_unit_enter(), "10 юнитов: клетка полна (can_unit_enter == false)")
	t.check(not cell.add_unit(11), "11-й юнит не входит в заполненную клетку")
	cell.remove_unit(1)
	t.check(cell.can_unit_enter() and cell.add_unit(11, 10), "после ухода одного 11-й входит")
	# Ограничение параметром limit (для UI/тестов): 6/7.
	var c6: SectorCell = SectorCell.new()
	c6.passable = true
	for i: int in range(1, 7):
		c6.add_unit(i, 6)
	t.check(not c6.can_unit_enter(6) and not c6.add_unit(7, 6), "явный limit=6: седьмой не входит")
	# WorldState.spawn_unit: 10 на клетку, 11-й не создаётся (лимит из data); в соседней клетке место есть.
	var flat: GameSession = TestStage5._flat_session()
	var w: WorldState = flat.world
	var spot: Vector2i = Vector2i(8, 8)
	for i2: int in range(10):
		w.spawn_unit(1, 0, spot, data)
	var sc: SectorCell = w.get_sector(0).cell_at_vec(spot)
	t.equal(sc.unit_ids.size(), 10, "spawn_unit: на клетке 10 юнитов")
	t.check(w.spawn_unit(1, 0, spot, data) == null, "11-й spawn_unit отклонён (лимит клетки 10)")
	t.equal(sc.unit_ids.size(), 10, "11-й spawn_unit не добавлен в клетку (лимит 10)")
	var next_cell: Unit = w.spawn_unit(1, 0, Vector2i(9, 8), data)
	t.check(next_cell != null and sc.unit_ids.size() == 10, "в соседней клетке спавн по-прежнему работает")
	# Здание + 10 юнитов: occupant остаётся building.
	sc.occupant_id = 77
	sc.occupant_kind = "building"
	t.equal(sc.unit_ids.size(), 10, "юниты в клетке со зданием — до 10")
	return t.finish()


# ---------------------------------------------------------------- 3. Формы 1..6 и таблица footprint

static func _axial_connected(offs: Array[Vector2i]) -> bool:
	if offs.is_empty():
		return false
	var seen: Dictionary = {offs[0]: true}
	var queue: Array[Vector2i] = [offs[0]]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d: Vector2i in HexGrid.DIRECTIONS:
			var nb: Vector2i = cur + d
			if offs.has(nb) and not seen.has(nb):
				seen[nb] = true
				queue.append(nb)
	return seen.size() == offs.size()


static func _test_shapes_and_table() -> bool:
	var t: MiniTest = MiniTest.new("Footprint 1..6: формы связны/уникальны/внутри, таблица зданий")
	var data: GameData = GameData.get_instance()
	var sector: Sector = TestCore._make_flat_sector(19, 19)
	var center: Vector2i = Vector2i(9, 9)
	for size: int in range(1, 7):
		var offs: Array[Vector2i] = BuildingFootprint.offsets(size)
		t.equal(offs.size(), size, "offsets(%d): ровно %d клеток" % [size, size])
		t.check(offs.has(Vector2i(0, 0)), "offsets(%d): содержит центр (0,0)" % size)
		t.equal(offs[0], Vector2i(0, 0), "offsets(%d): центр первым" % size)
		var uniq: Dictionary = {}
		for o: Vector2i in offs:
			uniq[o] = true
		t.equal(uniq.size(), size, "offsets(%d): без дублей" % size)
		t.check(_axial_connected(offs), "offsets(%d): гексагонально связны" % size)
		var cs: Array[Vector2i] = BuildingFootprint.cells(center, size, sector)
		t.equal(cs.size(), size, "cells(center,%d): %d клеток" % [size, size])
		t.equal(cs[0], center, "cells(center,%d): центр первым" % size)
		var cu: Dictionary = {}
		var all_ok: bool = true
		for p: Vector2i in cs:
			cu[p] = true
			if p.x < 0 or p.y < 0 or p.x >= sector.width or p.y >= sector.height:
				all_ok = false
			elif not PlanetGenerator.in_island(sector, p.x, p.y):
				all_ok = false
		t.check(cu.size() == size and all_ok, "cells(center,%d): уникальны и внутри острова" % size)
		t.equal(BuildingFootprint.cells_for(center, size, sector), cs, "cells_for — alias cells")
		var built: Building = Building.new()
		built.cell = center
		built.footprint = size
		built.cells = cs
		t.check(built.has_cell(cs[size - 1]) and built.footprint_cells().size() == size, "Building.has_cell/footprint_cells для size %d" % size)
	# Формы не зависят от сектора/случайности.
	t.equal(BuildingFootprint.offsets(6), BuildingFootprint.offsets(6), "offsets(6) детерминированы")
	t.equal(BuildingFootprint.cells(center, 6, sector), BuildingFootprint.cells(center, 6, sector), "cells(6) детерминированы")
	# Таблица footprint из buildings.json.
	var table: Dictionary = {
		"house": 1, "farm": 2, "workshop": 2, "research_center": 3, "mine": 1, "sawmill": 2,
		"hunter_hut": 1, "smelter": 2, "tailor": 2, "cookhouse": 1, "tavern": 3,
		"exchange": 1, "warehouse": 2, "town_hall": 6,
	}
	var sizes_seen: Dictionary = {}
	for btype: String in table.keys():
		var e: Dictionary = data.building_entry(btype)
		t.equal(int(e.get("footprint", 0)), int(table[btype]), "%s: footprint == %d" % [btype, int(table[btype])])
		sizes_seen[int(table[btype])] = true
	t.check(sizes_seen.has(1) and sizes_seen.has(2) and sizes_seen.has(3) and sizes_seen.has(6), "набор размеров включает 1,2,3,6")
	t.check(BuildingFootprint.MAX_SIZE == 6, "максимальный footprint == 6")
	# cells() у края: клетки могут выходить за сетку/остров — is_valid это отвергает.
	var corner_cells: Array[Vector2i] = BuildingFootprint.cells(Vector2i(0, 0), 6, sector)
	t.check(corner_cells.size() == 6, "cells у края считается (6 клеток)")
	t.check(not BuildingFootprint.is_valid(_flat_world(), sector, Vector2i(0, 0), 6), "is_valid: footprint у края (вне острова) невалиден")
	return t.finish()


static func _flat_world() -> WorldState:
	var w: WorldState = WorldState.new()
	w.planet = Planet.new()
	w.planet.sectors = [TestCore._make_flat_sector(19, 19)] as Array[Sector]
	w.planet.capital_sector_id = 0
	w.planet.capital_cell = Vector2i(9, 9)
	w.planet.start_cell = Vector2i(9, 9)
	w.planet.start_sector_id = 0
	return w


# ---------------------------------------------------------------- 4. BUILD / MOVE / DISMANTLE footprint

static func _test_build_move_dismantle() -> bool:
	var t: MiniTest = MiniTest.new("Многоcелочные здания: BUILD всех клеток, занятость, ресурсы, MOVE, DISMANTLE")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 300.0)
	col.add_stock("iron", 100.0)
	col.add_stock("planks", 100.0)
	col.add_stock("food", 50.0)
	var builder: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"construction": 4, "mining": 1})
	builder.priorities["construction"] = 4
	_set_work(session)

	# Дом (1): одна клетка.
	var house_cell: Vector2i = _find_place(w, col, "house")
	var rh: Dictionary = session.commands.execute(Command.make_build(1, col.id, "house", house_cell, []))
	t.check(bool(rh.get("ok", false)), "BUILD house принят (%s)" % String(rh.get("reason", "")))
	var house: Building = w.get_building(int(rh.get("building_id", 0)))
	house.complete = true
	house.work_done = house.work_required
	t.equal(house.footprint, 1, "house: footprint 1")
	t.equal(house.cells.size(), 1, "house: 1 клетка")
	var hc: SectorCell = w.get_sector(0).cell_at_vec(house_cell)
	t.check(hc.occupant_id == house.id and hc.occupant_kind == "building", "house: клетка занята зданием")
	t.equal(w.get_building(hc.occupant_id), house, "выбор здания по occupant_id клетки")

	# Мастерская (2): все клетки footprint помечены, по любой клетке находится здание.
	var shop_cell: Vector2i = _find_place(w, col, "workshop")
	var rs: Dictionary = session.commands.execute(Command.make_build(1, col.id, "workshop", shop_cell, []))
	t.check(bool(rs.get("ok", false)), "BUILD workshop принят (%s)" % String(rs.get("reason", "")))
	var shop: Building = w.get_building(int(rs.get("building_id", 0)))
	shop.complete = true
	shop.work_done = shop.work_required
	t.equal(shop.footprint, 2, "workshop: footprint 2")
	t.equal(shop.cells.size(), 2, "workshop: 2 клетки")
	t.equal(shop.cell, shop_cell, "workshop: cell — центр")
	var all_occ: bool = true
	for pos: Vector2i in shop.cells:
		var cc: SectorCell = w.get_sector(0).cell_at_vec(pos)
		if cc.occupant_id != shop.id or cc.occupant_kind != "building":
			all_occ = false
	t.check(all_occ, "workshop: ВСЕ клетки footprint помечены occupant_id/kind здания")
	t.equal(w.get_building(w.get_sector(0).cell_at_vec(shop.cells[1]).occupant_id), shop, "по дальней клетке footprint выбирается то же здание")
	# Нельзя строить на любой клетке чужого footprint.
	var far_cell: Vector2i = shop.cells[1]
	var stock_before: float = col.stock_of("wood")
	var clash: Dictionary = session.commands.execute(Command.make_build(1, col.id, "house", far_cell, []))
	t.equal(String(clash.get("reason", "")), "cell occupied", "BUILD на дальней клетке footprint -> cell occupied")
	t.near(col.stock_of("wood"), stock_before, 1e-6, "при отказе стоимость не списана")
	# Нельзя строить на живой жиле (кроме центра-руды рудника).
	var res_cell: Vector2i = Vector2i(9, 3)
	var rcell: SectorCell = w.get_sector(0).cell_at_vec(res_cell)
	rcell.resource = "wood"
	rcell.amount = 10.0
	rcell.max_amount = 10.0
	rcell.terrain = "forest"
	var r_res: Dictionary = session.commands.execute(Command.make_build(1, col.id, "farm", res_cell + Vector2i(0, 0), []))
	# цель может быть занята/в радиусе; проверяем отдельную свободную клетку с ресурсом во второй клетке footprint
	var base_cell: Vector2i = _find_place(w, col, "farm")
	if base_cell.x >= 0:
		var cells_try: Array[Vector2i] = BuildingFootprint.cells(base_cell, 2, w.get_sector(0))
		var second: Vector2i = cells_try[1]
		var scell: SectorCell = w.get_sector(0).cell_at_vec(second)
		scell.resource = "iron"
		scell.amount = 8.0
		scell.max_amount = 8.0
		var block_res: Dictionary = session.commands.execute(Command.make_build(1, col.id, "farm", base_cell, []))
		t.equal(String(block_res.get("reason", "")), "resources on cell", "жила во второй клетке footprint -> resources on cell")
		scell.resource = ""
		scell.amount = 0.0
	else:
		t.check(false, "не найдена клетка для проверки ресурса во второй клетке")
	# Вне острова/вне радиуса.
	var out_res: Dictionary = session.commands.execute(Command.make_build(1, col.id, "house", Vector2i(0, 0), []))
	t.check(not bool(out_res.get("ok", true)), "BUILD вне радиуса/острова отклонён")
	# Рудник: только центр-руда; footprint 1.
	var gold_cell: Vector2i = Vector2i(-1, -1)
	var plain_cell: Vector2i = Vector2i(-1, -1)
	for dy4: int in range(-4, 5):
		for dx4: int in range(-4, 5):
			var pos4: Vector2i = col.cell + Vector2i(dx4, dy4)
			if not BuildingFootprint.in_island(w.get_sector(0), pos4.x, pos4.y):
				continue
			if BuildingFootprint.placement_reason(w, col, "house", pos4) != "":
				continue
			if plain_cell.x < 0:
				plain_cell = pos4
			elif gold_cell.x < 0:
				gold_cell = pos4
	if plain_cell.x < 0 or gold_cell.x < 0:
		t.check(false, "не найдены свободные клетки под рудник в радиусе колонии")
		return t.finish()
	var gc: SectorCell = w.get_sector(0).cell_at_vec(gold_cell)
	gc.resource = "gold"
	gc.amount = 10.0
	gc.max_amount = 10.0
	var plain_mine: Dictionary = session.commands.execute(Command.make_build(1, col.id, "mine", plain_cell, []))
	t.check(String(plain_mine.get("reason", "")) == "mine requires ore hex", "рудник на обычной клетке -> mine requires ore hex")
	var gold_mine: Dictionary = session.commands.execute(Command.make_build(1, col.id, "mine", gold_cell, []))
	t.check(bool(gold_mine.get("ok", false)), "рудник на золотой жиле принят (%s)" % String(gold_mine.get("reason", "")))
	var mine_b: Building = w.get_building(int(gold_mine.get("building_id", 0)))
	t.check(mine_b != null and mine_b.footprint == 1, "mine: footprint 1")

	# Dismantle: юнит в ДАЛЬНЕЙ клетке footprint блокирует снос.
	var extra: Unit = TestStage5._spawn(data, w, 1, shop.cells[1], {"mining": 1})
	var dis1: Dictionary = session.commands.execute(Command.make_dismantle_building(1, shop.id))
	t.equal(String(dis1.get("reason", "")), "workers inside", "DISMANTLE: юнит в дальней клетке footprint -> workers inside")
	w.remove_unit(extra, false)
	var dis2: Dictionary = session.commands.execute(Command.make_dismantle_building(1, shop.id))
	t.check(bool(dis2.get("ok", false)), "DISMANTLE после ухода юнита принят")
	var freed: bool = true
	for pos2: Vector2i in shop.cells:
		var cc2: SectorCell = w.get_sector(0).cell_at_vec(pos2)
		if cc2.occupant_id != 0 or cc2.occupant_kind != "":
			freed = false
	t.check(freed, "DISMANTLE освободил ВСЕ клетки footprint")
	t.check(w.get_building(shop.id) == null, "DISMANTLE удалил здание")

	# MOVE мастерской (2): занятость/юниты/ресурсы на всех клетках, перенос всех клеток.
	var shop2_cell: Vector2i = _find_place(w, col, "workshop")
	var rs2: Dictionary = session.commands.execute(Command.make_build(1, col.id, "workshop", shop2_cell, []))
	var shop2: Building = w.get_building(int(rs2.get("building_id", 0)))
	if shop2 != null:
		shop2.complete = true
		shop2.work_done = shop2.work_required
	t.check(shop2 != null, "вторая мастерская создана для MOVE")
	var old_cells: Array[Vector2i] = shop2.cells.duplicate()
	# Цель переноса: центр, сдвинутый на 2 клетки, где footprint 2 валиден.
	var new_center: Vector2i = Vector2i(-1, -1)
	for dy3: int in range(-3, 4):
		for dx3: int in range(-3, 4):
			var cand: Vector2i = shop2_cell + Vector2i(dx3, dy3)
			if cand == shop2_cell:
				continue
			if BuildingFootprint.move_reason(w, col, shop2, cand) == "" and BuildingFootprint.placement_reason(w, col, "workshop", cand) == "":
				new_center = cand
				break
		if new_center.x >= 0:
			break
	t.check(new_center.x >= 0, "найдена валидная цель для переноса мастерской")
	if new_center.x >= 0:
		var new_cells: Array[Vector2i] = BuildingFootprint.cells(new_center, 2, w.get_sector(0))
		# Юнит в дальней старой клетке -> workers inside.
		var guard_u: Unit = TestStage5._spawn(data, w, 1, old_cells[1], {"mining": 1})
		var mv_bad: Dictionary = session.commands.execute(Command.make_move_building(1, shop2.id, new_center))
		t.equal(String(mv_bad.get("reason", "")), "workers inside", "MOVE: юнит в дальней старой клетке -> workers inside")
		w.remove_unit(guard_u, false)
		# Жила в новой клетке -> resources on cell.
		var nc_far: SectorCell = w.get_sector(0).cell_at_vec(new_cells[1])
		nc_far.resource = "wood"
		nc_far.amount = 5.0
		nc_far.max_amount = 5.0
		var mv_res: Dictionary = session.commands.execute(Command.make_move_building(1, shop2.id, new_center))
		t.equal(String(mv_res.get("reason", "")), "resources on cell", "MOVE: жила в новой клетке footprint -> resources on cell")
		nc_far.resource = ""
		nc_far.amount = 0.0
		# Успешный перенос.
		var mv_ok: Dictionary = session.commands.execute(Command.make_move_building(1, shop2.id, new_center))
		t.check(bool(mv_ok.get("ok", false)), "MOVE мастерской принят (%s)" % String(mv_ok.get("reason", "")))
		t.equal(shop2.cell, new_center, "MOVE: b.cell — новый центр")
		t.equal(shop2.cells, new_cells, "MOVE: b.cells — новые клетки footprint")
		var old_clear: bool = true
		for op: Vector2i in old_cells:
			if new_cells.has(op):
				continue
			var oc: SectorCell = w.get_sector(0).cell_at_vec(op)
			if oc.occupant_id == shop2.id or oc.occupant_kind == "building":
				old_clear = false
		t.check(old_clear, "MOVE: старые клетки (не входящие в новый footprint) освобождены")
		var new_occ: bool = true
		for np: Vector2i in new_cells:
			var ncc: SectorCell = w.get_sector(0).cell_at_vec(np)
			if ncc.occupant_id != shop2.id or ncc.occupant_kind != "building":
				new_occ = false
		t.check(new_occ, "MOVE: все новые клетки помечены зданием")
	# Снос при юните в центральной клетке тоже блокируется.
	var center_u: Unit = TestStage5._spawn(data, w, 1, house.cell, {"mining": 1})
	var dis_c: Dictionary = session.commands.execute(Command.make_dismantle_building(1, house.id))
	t.equal(String(dis_c.get("reason", "")), "workers inside", "DISMANTLE: юнит в центральной клетке -> workers inside")
	w.remove_unit(center_u, false)
	return t.finish()


# ---------------------------------------------------------------- 5. UPGRADE warehouse(2) -> town_hall(6)

static func _test_upgrade_footprint() -> bool:
	var t: MiniTest = MiniTest.new("UPGRADE_BUILDING footprint: склад (2) -> ратуша (6), резерв доп. клеток, отказы")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 300.0)
	col.add_stock("iron", 100.0)
	col.add_stock("planks", 100.0)
	col.add_stock("food", 50.0)
	_set_work(session)
	# Ищем центр, где помещаются и склад (2), и будущая ратуша (6).
	var wh_cell: Vector2i = Vector2i(-1, -1)
	for r: int in range(1, 5):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var cand: Vector2i = col.cell + Vector2i(dx, dy)
				var ok_wh: bool = BuildingFootprint.placement_reason(w, col, "warehouse", cand) == ""
				var ok_th: bool = BuildingFootprint.placement_reason(w, col, "town_hall", cand, 0, false) == ""
				if ok_wh and ok_th:
					wh_cell = cand
					break
			if wh_cell.x >= 0:
				break
		if wh_cell.x >= 0:
			break
	t.check(wh_cell.x >= 0, "найдено место под склад и будущую ратушу")
	if wh_cell.x < 0:
		return t.finish()
	var builder: Unit = TestStage5._spawn(data, w, 1, Vector2i(2, 7), {"construction": 4, "mining": 1})
	builder.priorities["construction"] = 4
	var rw: Dictionary = session.commands.execute(Command.make_build(1, col.id, "warehouse", wh_cell, []))
	t.check(bool(rw.get("ok", false)), "BUILD warehouse принят (%s)" % String(rw.get("reason", "")))
	var wh: Building = w.get_building(int(rw.get("building_id", 0)))
	var guard: int = 0
	while wh != null and not wh.complete and guard < 600:
		session.sim.step(0.1)
		guard += 1
	t.check(wh != null and wh.complete, "склад достроен (footprint 2)")
	if wh == null or not wh.complete:
		return t.finish()
	t.equal(wh.cells.size(), 2, "склад занимает 2 клетки")
	# Убираем строителя подальше и берём нового — чтобы он не стоял на будущих клетках ратуши.
	w.remove_unit(builder, false)
	var builder2: Unit = TestStage5._spawn(data, w, 1, Vector2i(2, 7), {"construction": 4, "mining": 1})
	builder2.priorities["construction"] = 4
	var sector: Sector = w.get_sector(0)
	var target_cells: Array[Vector2i] = BuildingFootprint.cells(wh_cell, 6, sector)
	var extras: Array[Vector2i] = []
	for pos: Vector2i in target_cells:
		if not wh.cells.has(pos):
			extras.append(pos)
	t.check(extras.size() == 4, "ратуша добавляет 4 клетки к складу (2 -> 6)")
	# Доп. клетка с живой жилой -> resources on cell.
	var extra_res_cell: Vector2i = extras[0]
	var ec: SectorCell = sector.cell_at_vec(extra_res_cell)
	ec.resource = "wood"
	ec.amount = 5.0
	ec.max_amount = 5.0
	var no_money: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh.id))
	t.equal(String(no_money.get("reason", "")), "resources on cell", "апгрейд: жила в доп. клетке -> resources on cell")
	ec.resource = ""
	ec.amount = 0.0
	# Доп. клетка с юнитом -> cell occupied.
	var blocker: Unit = TestStage5._spawn(data, w, 1, extras[1], {"mining": 1})
	var blocked: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh.id))
	t.equal(String(blocked.get("reason", "")), "cell occupied", "апгрейд: юнит в доп. клетке -> cell occupied")
	w.remove_unit(blocker, false)
	# Успех: сразу резервируются все 6 клеток, id/центр сохраняются.
	col.stock["wood"] = 200.0
	col.stock["planks"] = 100.0
	col.stock["iron"] = 100.0
	var up: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh.id))
	t.check(bool(up.get("ok", false)), "UPGRADE_BUILDING склада принят (%s)" % String(up.get("reason", "")))
	t.equal(wh.footprint, 6, "сразу после старта апгрейда footprint = 6 (целевой)")
	t.equal(wh.cells.size(), 6, "сразу после старта апгрейда cells = 6 (доп. клетки зарезервированы)")
	var reserved_ok: bool = true
	for pos2: Vector2i in target_cells:
		var cc: SectorCell = sector.cell_at_vec(pos2)
		if cc.occupant_id != wh.id or cc.occupant_kind != "building":
			reserved_ok = false
	t.check(reserved_ok, "все 6 клеток ратуши заняты зданием сразу при старте апгрейда")
	# Повторный апгрейд / перенос / снос во время апгрейда отклоняются.
	var again: Dictionary = session.commands.execute(Command.make_upgrade_building(1, wh.id))
	t.equal(String(again.get("reason", "")), "upgrade in progress", "повторный апгрейд -> upgrade in progress")
	var mv_busy: Dictionary = session.commands.execute(Command.make_move_building(1, wh.id, Vector2i(1, 1)))
	t.equal(String(mv_busy.get("reason", "")), "upgrade in progress", "MOVE во время апгрейда -> upgrade in progress")
	var dis_busy: Dictionary = session.commands.execute(Command.make_dismantle_building(1, wh.id))
	t.equal(String(dis_busy.get("reason", "")), "upgrade in progress", "DISMANTLE во время апгрейда -> upgrade in progress")
	var old_id: int = wh.id
	guard = 0
	while wh.type_id != "town_hall" and guard < 1500:
		session.sim.step(0.1)
		guard += 1
	t.check(wh.type_id == "town_hall", "после работы склад превратился в town_hall")
	t.equal(wh.id, old_id, "id сохранён")
	t.equal(wh.cell, wh_cell, "центр сохранён")
	t.equal(wh.footprint, 6, "footprint ратуши 6")
	t.equal(wh.cells.size(), 6, "cells ратуши 6")
	t.equal(col.town_hall(), wh, "Colony.town_hall() находит ратушу")
	# Доп. клетка ратуши занята — новое здание туда не поставить.
	var occupied_extra: Vector2i = extras[2]
	var clash: Dictionary = session.commands.execute(Command.make_build(1, col.id, "house", occupied_extra, []))
	t.equal(String(clash.get("reason", "")), "cell occupied", "доп. клетка ратуши занята для новых зданий")
	# Снос ратуши освобождает все 6 клеток (юнитов нет).
	var dis: Dictionary = session.commands.execute(Command.make_dismantle_building(1, wh.id))
	t.check(bool(dis.get("ok", false)), "DISMANTLE ратуши принят (%s)" % String(dis.get("reason", "")))
	var freed: bool = true
	for pos3: Vector2i in target_cells:
		var cc3: SectorCell = sector.cell_at_vec(pos3)
		if cc3.occupant_id != 0 or cc3.occupant_kind != "":
			freed = false
	t.check(freed, "снос ратуши освободил все 6 клеток")
	return t.finish()


# ---------------------------------------------------------------- 6. Сериализация и state_hash

static func _test_serialization_and_hash() -> bool:
	var t: MiniTest = MiniTest.new("Footprint в сохранении/загрузке и state_hash")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 100.0)
	col.add_stock("iron", 50.0)
	col.add_stock("food", 50.0)
	var wh_cell: Vector2i = Vector2i(6, 6)
	var wh: Building = w.add_building(col, "warehouse", 0, wh_cell, 0.0)
	wh.recipe_id = ""
	var shop: Building = w.add_building(col, "workshop", 0, Vector2i(3, 6), 0.0)
	shop.recipe_id = "planks"
	t.equal(wh.cells.size(), 2, "warehouse: 2 клетки до сохранения")
	t.equal(shop.cells.size(), 2, "workshop: 2 клетки до сохранения")
	var hash_before: int = w.state_hash()
	var dump: Dictionary = WorldSerializer.to_dict(w)
	var w2: WorldState = WorldSerializer.from_dict(dump)
	var wh2: Building = w2.get_building(wh.id)
	var shop2: Building = w2.get_building(shop.id)
	t.check(wh2 != null and shop2 != null, "после загрузки оба здания на месте")
	if wh2 != null and shop2 != null:
		t.equal(wh2.footprint, 2, "wh: footprint сохранён")
		t.equal(wh2.cells, wh.cells, "wh: cells сохранены")
		t.equal(shop2.footprint, 2, "shop: footprint сохранён")
		t.equal(shop2.cells, shop.cells, "shop: cells сохранены")
		var occ_ok: bool = true
		for pos: Vector2i in wh2.cells:
			var c: SectorCell = w2.get_sector(0).cell_at_vec(pos)
			if c.occupant_id != wh2.id or c.occupant_kind != "building":
				occ_ok = false
		t.check(occ_ok, "занятость всех клеток footprint восстановлена после загрузки")
	t.equal(w2.state_hash(), hash_before, "state_hash совпадает до/после сохранения (footprint/cells в хеше)")
	# Старый сейв без footprint/cells -> footprint 1 / [cell].
	var old_dump: Dictionary = WorldSerializer.to_dict(w)
	for raw_b: Variant in (old_dump.get("buildings", []) as Array):
		var bd: Dictionary = raw_b as Dictionary
		bd.erase("footprint")
		bd.erase("cells")
	var w_old: WorldState = WorldSerializer.from_dict(old_dump)
	var shop_old: Building = w_old.get_building(shop.id)
	t.check(shop_old != null and shop_old.footprint == 1 and shop_old.cells == [shop.cell], "старый сейв без footprint/cells -> default 1 / [cell]")
	# state_hash различает footprint одного и того же здания.
	var w3: WorldState = WorldSerializer.from_dict(dump)
	var wh3: Building = w3.get_building(wh.id)
	if wh3 != null:
		wh3.footprint = 1
		wh3.cells = [wh3.cell]
		t.check(w3.state_hash() != hash_before, "state_hash учитывает footprint/cells здания")
	return t.finish()
