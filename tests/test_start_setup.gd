class_name TestStartSetup
extends RefCounted
## Блок генерации/старта: размер глобальной карты 14..64 (и legacy 7), случайная стартовая
## клетка с wood+iron+berries в радиусе <= 2, ростер кандидатов (происхождения/трейты/очки),
## валидация выбора, применение в GameSession/GameBootstrap, детерминизм.

const SEED_A: int = 20261225


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_map_sizes() and ok
	ok = _test_start_cell_and_resources() and ok
	ok = _test_roster_generate() and ok
	ok = _test_selection_validate() and ok
	ok = _test_apply_origins_and_traits() and ok
	return ok


# ---------------------------------------------------------------- 1. Размер карты: 14/64/кастом/legacy 7

static func _hex_set(sectors: Array[Sector]) -> Dictionary:
	var seen: Dictionary = {}
	for s: Sector in sectors:
		seen[s.hex_pos] = true
	return seen


static func _test_map_sizes() -> bool:
	var t: MiniTest = MiniTest.new("Карта: sector_count 14/64/кастом, связность, симметрия, legacy 7")
	var data: GameData = GameData.get_instance()
	# Настройки: default 7, диапазон 14..64, clamp/validate/to_dict/from_dict.
	var dflt: WorldGenSettings = WorldGenSettings.defaults()
	t.equal(dflt.sector_count, 7, "WorldGenSettings по умолчанию: sector_count == 7 (legacy)")
	t.equal(int(dflt.to_dict().get("sector_count", -1)), 7, "to_dict содержит sector_count")
	t.check(WorldGenSettings.from_dict({"sector_count": 14}).validate().is_empty(), "sector_count 14 валиден")
	t.check(WorldGenSettings.from_dict({"sector_count": 64}).validate().is_empty(), "sector_count 64 валиден")
	t.check(WorldGenSettings.from_dict({"sector_count": 23}).validate().is_empty(), "sector_count 23 валиден")
	t.check(WorldGenSettings.from_dict({}).sector_count == 7, "from_dict без sector_count -> 7 (старые сейвы/вызовы)")
	var bad_sc: WorldGenSettings = WorldGenSettings.new()
	bad_sc.sector_count = 5
	t.check(not bad_sc.validate().is_empty(), "sector_count 5 (не 7 и не 14..64) — ошибка validate")
	t.equal(WorldGenSettings.from_dict({"sector_count": 5}).sector_count, 14, "clamp: 5 -> 14")
	t.equal(WorldGenSettings.from_dict({"sector_count": 100}).sector_count, 64, "clamp: 100 -> 64")
	var rt: WorldGenSettings = WorldGenSettings.from_dict(WorldGenSettings.from_dict({"sector_count": 30, "world_seed": 42}).to_dict())
	t.equal(rt.sector_count, 30, "to_dict -> from_dict сохраняет sector_count")
	var centered: Array[Vector2i] = PlanetGenerator.hex_coords_for_count(19)
	t.equal(centered.size(), 19, "centered 19 (1+3*2*3) -> 19 координат")
	t.equal(centered[0], Vector2i.ZERO, "центрированный порядок начинается с (0,0)")

	for n: int in [14, 23, 30, 64, 7]:
		var st: WorldGenSettings = WorldGenSettings.from_dict({"sector_count": n, "world_seed": SEED_A})
		var p: Planet = PlanetGenerator.generate(SEED_A, data, st)
		var p2: Planet = PlanetGenerator.generate(SEED_A, data, st)
		t.equal(p.sectors.size(), n, "карта %d: sectors.size() == %d" % [n, n])
		var uniq: Dictionary = _hex_set(p.sectors)
		t.equal(uniq.size(), n, "карта %d: hex_pos уникальны" % n)
		var at_hex_ok: bool = true
		for s: Sector in p.sectors:
			if p.sector_at_hex(s.hex_pos) != s:
				at_hex_ok = false
		t.check(at_hex_ok, "карта %d: sector_at_hex находит каждый сектор" % n)
		var sym_ok: bool = true
		for s2: Sector in p.sectors:
			for nb: int in s2.neighbors:
				var ns: Sector = p.get_sector(nb)
				if ns == null or not ns.neighbors.has(s2.id):
					sym_ok = false
		t.check(sym_ok, "карта %d: соседство симметрично" % n)
		# Связность графа секторов (BFS от 0).
		var visited: Dictionary = {0: true}
		var queue: Array[int] = [0]
		while not queue.is_empty():
			var cur: int = queue.pop_front()
			for nb2: int in p.get_sector(cur).neighbors:
				if not visited.has(nb2):
					visited[nb2] = true
					queue.append(nb2)
		t.equal(visited.size(), n, "карта %d: граф секторов связен (BFS посетил все)" % n)
		t.check(p.capital_sector() != null, "карта %d: столичный сектор выбран" % n)
		var cap: Sector = p.capital_sector() if p.capital_sector() != null else null
		if cap != null:
			var cc: SectorCell = cap.cell_at_vec(p.capital_cell)
			t.check(cc != null and cc.passable and cc.resource == "", "карта %d: стартовая клетка — проходимая суша без ресурса" % n)
			t.equal(p.start_cell, p.capital_cell, "карта %d: start_cell == capital_cell" % n)
			t.equal(p.start_sector_id, p.capital_sector_id, "карта %d: start_sector_id == capital_sector_id" % n)
		# Детерминизм.
		t.equal(p.start_cell, p2.start_cell, "карта %d: start_cell детерминирован" % n)
		t.check(str(_hex_set(p.sectors)) == str(_hex_set(p2.sectors)), "карта %d: hex_pos детерминированы" % n)
		# 64 больше 14 (по числу секторов и по размаху координат).
		if n == 14 or n == 64:
			var min_q: int = 999
			var max_q: int = -999
			for s3: Sector in p.sectors:
				min_q = mini(min_q, s3.hex_pos.x)
				max_q = maxi(max_q, s3.hex_pos.x)
			if n == 14:
				t.check(max_q - min_q <= 5, "маленькая карта 14 компактна (размах q = %d)" % (max_q - min_q))
			else:
				t.check(max_q - min_q >= 7, "большая карта 64 шире (размах q = %d)" % (max_q - min_q))
	# WorldCoords/порталы на 14 и 64: мировые координаты секторов по hex_pos*SPAN без коллизий.
	for n2: int in [14, 64]:
		var st2: WorldGenSettings = WorldGenSettings.from_dict({"sector_count": n2, "world_seed": SEED_A})
		var p3: Planet = PlanetGenerator.generate(SEED_A, data, st2)
		var world_pos: Dictionary = {}
		var coords_ok: bool = true
		for s4: Sector in p3.sectors:
			var wx: int = s4.hex_pos.x * WorldCoords.SPAN
			var wy: int = s4.hex_pos.y * WorldCoords.SPAN
			if world_pos.has(Vector2i(wx, wy)):
				coords_ok = false
			world_pos[Vector2i(wx, wy)] = true
		t.check(coords_ok and world_pos.size() == n2, "карта %d: WorldCoords-позиции секторов уникальны" % n2)
	# Legacy: data.sector_count() без settings = 7, как раньше.
	var legacy: Planet = PlanetGenerator.generate(SEED_A, data)
	t.equal(legacy.sectors.size(), data.sector_count(), "без settings — legacy 7 секторов из config.json")
	return t.finish()


# ---------------------------------------------------------------- 2. Стартовая клетка и гарантии ресурсов

static func _count_near(sector: Sector, center: Vector2i, res_id: String, radius: int) -> int:
	var n: int = 0
	for c: SectorCell in sector.cells:
		if c.resource == res_id and c.amount > 0.0:
			if maxi(absi(c.x - center.x), absi(c.y - center.y)) <= radius:
				n += 1
	return n


static func _test_start_cell_and_resources() -> bool:
	var t: MiniTest = MiniTest.new("Старт: случайная клетка с wood+iron+berries в радиусе <= 2")
	var data: GameData = GameData.get_instance()
	var starts: Dictionary = {}
	var sectors_used: Dictionary = {}
	for seed_v: int in [SEED_A, 1, 777, 12345, 424242]:
		var st: WorldGenSettings = WorldGenSettings.from_dict({"sector_count": 14, "world_seed": seed_v})
		var p: Planet = PlanetGenerator.generate(seed_v, data, st)
		var cap: Sector = p.capital_sector()
		var start: Vector2i = p.start_cell
		var sc: SectorCell = cap.cell_at_vec(start)
		t.check(sc != null and sc.passable and sc.resource == "", "seed %d: стартовая клетка проходима, пуста" % seed_v)
		t.check(sc != null and (sc.terrain == "land" or sc.terrain == "lowland"), "seed %d: стартовая клетка — суша (%s)" % [seed_v, (sc.terrain if sc != null else "?")])
		var area_ok: bool = true
		for dy: int in range(-1, 2):
			for dx: int in range(-1, 2):
				var nc: SectorCell = cap.cell_at(start.x + dx, start.y + dy)
				if nc == null or not nc.passable:
					area_ok = false
		t.check(area_ok, "seed %d: площадка 3x3 вокруг старта проходима" % seed_v)
		t.check(_count_near(cap, start, "wood", 2) >= 1, "seed %d: wood в радиусе <= 2 от старта (%d)" % [seed_v, _count_near(cap, start, "wood", 2)])
		t.check(_count_near(cap, start, "iron", 2) >= 1, "seed %d: iron в радиусе <= 2 от старта (%d)" % [seed_v, _count_near(cap, start, "iron", 2)])
		t.check(_count_near(cap, start, "berries", 2) >= 1, "seed %d: berries в радиусе <= 2 от старта (%d)" % [seed_v, _count_near(cap, start, "berries", 2)])
		# Норы не перезаписаны гарантией старта.
		var dens_ok: bool = true
		for d: Dictionary in cap.dens:
			var dc: SectorCell = cap.cell_at_vec(d.get("cell", Vector2i(-1, -1)))
			if dc != null and dc.resource != "":
				dens_ok = false
		t.check(dens_ok, "seed %d: клетки нор не заняты ресурсами" % seed_v)
		starts[start] = true
		sectors_used[p.start_sector_id] = true
		# Полный мир: колония-якорь рядом со стартом (не на ресурсе), 3 колониста, пустой склад.
		var w: WorldState = GameBootstrap.create_world(seed_v, data, [], st)
		var home: Colony = w.colonies_of(1)[0]
		var anchor: SectorCell = w.get_sector(home.sector_id).cell_at_vec(home.cell)
		t.check(anchor != null and anchor.passable and anchor.resource == "", "seed %d: якорь колонии — пустая проходимая клетка" % seed_v)
		t.check(maxi(absi(home.cell.x - start.x), absi(home.cell.y - start.y)) <= 2, "seed %d: колония рядом со стартом (dist %d)" % [seed_v, maxi(absi(home.cell.x - start.x), absi(home.cell.y - start.y))])
		t.equal(w.units_of(1).size(), 3, "seed %d: 3 стартовых колониста" % seed_v)
		t.check(home.buildings.is_empty() and home.stock.is_empty(), "seed %d: без ратуши и без стартовых ресурсов" % seed_v)
		# Старые гарантии столицы сохранены.
		t.check(cap.total_resource("wood") >= 6.0 * 0.5, "seed %d: столица по-прежнему богата лесом" % seed_v)
		t.check(cap.total_resource("iron") > 0.0, "seed %d: столица по-прежнему с железом" % seed_v)
	t.check(starts.size() >= 3, "стартовая клетка действительно случайна от seed (уникальных: %d из 5)" % starts.size())
	t.check(sectors_used.size() >= 2, "столичный/стартовый сектор варьируется от seed (уникальных: %d из 5)" % sectors_used.size())
	# Детерминизм: тот же seed -> та же клетка и те же ресурсы рядом.
	var pa: Planet = PlanetGenerator.generate(SEED_A, data, WorldGenSettings.from_dict({"sector_count": 14, "world_seed": SEED_A}))
	var pb: Planet = PlanetGenerator.generate(SEED_A, data, WorldGenSettings.from_dict({"sector_count": 14, "world_seed": SEED_A}))
	t.equal(pa.start_cell, pb.start_cell, "одинаковый seed -> одинаковая стартовая клетка")
	t.equal(_count_near(pa.capital_sector(), pa.start_cell, "wood", 2), _count_near(pb.capital_sector(), pb.start_cell, "wood", 2), "одинаковый seed -> одинаковые гарантии ресурсов")
	return t.finish()


# ---------------------------------------------------------------- 3. Ростер: 6 кандидатов, детерминизм

static func _test_roster_generate() -> bool:
	var t: MiniTest = MiniTest.new("Ростер: 6 кандидатов, происхождения/трейты/очки, детерминизм")
	var data: GameData = GameData.get_instance()
	t.equal(data.colonist_origin_ids().size(), 6, "в colonist_origins.json 6 происхождений")
	t.check(data.colonist_origins.get("traits", {}).size() >= 8, "трейтов с эффектами >= 8")
	var a: Array[Dictionary] = ColonistRoster.generate(SEED_A, data)
	var b: Array[Dictionary] = ColonistRoster.generate(SEED_A, data)
	var c: Array[Dictionary] = ColonistRoster.generate(777, data)
	var rr: Array[Dictionary] = ColonistRoster.reroll(SEED_A, data)
	t.equal(a.size(), 6, "generate возвращает 6 кандидатов")
	t.check(str(a) == str(b), "generate детерминирован по seed")
	t.check(str(a) != str(c), "другой seed -> другие кандидаты")
	t.check(str(a) != str(rr), "reroll даёт другой набор")
	var skill_ids: Array = data.skill_ids()
	var names: Dictionary = {}
	var origins: Dictionary = {}
	var fields_ok: bool = true
	var traits_ok: bool = true
	var neg_seen: bool = false
	var pos_seen: bool = false
	for cand: Dictionary in a:
		for key: String in ["id", "name", "title", "age", "gender", "origin_id", "origin_title", "origin_desc", "skills", "free_points", "traits", "bonuses", "penalties", "starting_bonus"]:
			if not cand.has(key):
				fields_ok = false
		names[String(cand.get("name", ""))] = true
		origins[String(cand.get("origin_id", ""))] = true
		var sk: Dictionary = cand.get("skills", {}) as Dictionary
		if sk.size() != skill_ids.size():
			fields_ok = false
		for sid: String in skill_ids:
			if not sk.has(sid):
				fields_ok = false
		t.check(int(cand.get("free_points", 0)) >= 5, "кандидат %s: free_points >= 5 (%d)" % [cand.get("id"), int(cand.get("free_points", 0))])
		var trs: Array = cand.get("traits", []) as Array
		t.check(trs.size() >= 1 and trs.size() <= 2, "кандидат %s: 1–2 трейта" % cand.get("id"))
		for tr: Variant in trs:
			var td: Dictionary = tr as Dictionary
			if String(td.get("id", "")) == "" or String(td.get("title", "")) == "" or (td.get("effects", {}) as Dictionary).is_empty():
				traits_ok = false
			for ek: Variant in (td.get("effects", {}) as Dictionary).keys():
				if float(td["effects"][ek]) < 0.0:
					neg_seen = true
				elif float(td["effects"][ek]) > 1.0 or ek == "carry_capacity_add" or ek == "max_hp_add":
					pos_seen = true
	t.check(fields_ok, "все кандидаты содержат поля API и все 12 навыков")
	t.check(names.size() == 6, "имена кандидатов уникальны")
	t.check(origins.size() == 6, "в ростере представлены все 6 происхождений")
	t.check(traits_ok, "у трейтов есть id/title/effects")
	t.check(neg_seen and pos_seen, "среди трейтов есть и бонусы, и дебаффы")
	# Реальные навыки: у лесоруба mining/construction выше базовых; у охотника — animals/shooting.
	var wc: Dictionary = {}
	var hu: Dictionary = {}
	for cand2: Dictionary in a:
		if String(cand2.get("origin_id", "")) == "woodcutter":
			wc = cand2
		if String(cand2.get("origin_id", "")) == "hunter":
			hu = cand2
	t.check(not wc.is_empty() and int((wc.get("skills", {}) as Dictionary).get("mining", 0)) >= 3, "лесоруб: mining >= 3 (база 1 + 2)")
	t.check(not hu.is_empty() and int((hu.get("skills", {}) as Dictionary).get("shooting", 0)) >= 2, "охотник: shooting >= 2")
	var wc_eq: Dictionary = (wc.get("starting_bonus", {}) as Dictionary).get("equipment", {}) as Dictionary
	t.check(not wc.is_empty() and String(wc_eq.get("tool", "")) == "wood_axe", "лесоруб получает стартовый топор")
	return t.finish()


# ---------------------------------------------------------------- 4. Валидация выбора и to_setup

static func _pick_for(cand: Dictionary, skill: String = "mining") -> Dictionary:
	return {"id": String(cand.get("id", "")), "alloc": {skill: int(cand.get("free_points", 0))}}


static func _test_selection_validate() -> bool:
	var t: MiniTest = MiniTest.new("Выбор 3 из 6: валидация очков/навыков/дублей и to_setup")
	var data: GameData = GameData.get_instance()
	var cands: Array[Dictionary] = ColonistRoster.generate(SEED_A, data)
	var pick0: Dictionary = _pick_for(cands[0], "mining")
	var pick1: Dictionary = _pick_for(cands[1], "construction")
	var pick2: Dictionary = _pick_for(cands[2], "crafting")
	var sel: Dictionary = {"seed": SEED_A, "save_name": "Лесной старт", "settings": {"sector_count": 14}, "picks": [pick0, pick1, pick2]}
	var v: Dictionary = ColonistRoster.validate(sel, data)
	t.check(bool(v.get("ok", false)), "корректный выбор 3 кандидатов принят (%s)" % String(v.get("reason", "")))
	var setup: Dictionary = ColonistRoster.to_setup(sel, data)
	t.check(not setup.is_empty(), "to_setup вернул start_setup")
	t.equal(setup.get("save_name", ""), "Лесной старт", "save_name сохранён в start_setup")
	t.equal(int(setup.get("seed", 0)), SEED_A, "seed сохранён в start_setup")
	t.equal(int((setup.get("settings", {}) as Dictionary).get("sector_count", 0)), 14, "settings.sector_count сохранён в start_setup")
	var cols: Array = setup.get("colonists", []) as Array
	t.equal(cols.size(), 3, "в start_setup 3 resolved-колониста")
	if cols.size() == 3:
		var c0: Dictionary = cols[0] as Dictionary
		t.equal(String(c0.get("id", "")), String(cands[0].get("id", "")), "resolved кандидат сохраняет id")
		t.equal(int((c0.get("skills", {}) as Dictionary).get("mining", 0)), int((cands[0].get("skills", {}) as Dictionary).get("mining", 0)) + int(cands[0].get("free_points", 0)), "очки прибавлены к навыку (mining)")
		t.near(float(c0.get("spent_points", 0)), float(cands[0].get("free_points", 0)), 1e-9, "spent_points == free_points")
	# Невалидные выборы.
	t.check(not bool(ColonistRoster.validate({"seed": SEED_A, "picks": [pick0, pick1]}, data).get("ok", true)), "2 кандидата вместо 3 — отказ")
	t.check(not bool(ColonistRoster.validate({"seed": SEED_A, "picks": [pick0, pick0, pick2]}, data).get("ok", true)), "дубль кандидата — отказ")
	t.check(not bool(ColonistRoster.validate({"seed": SEED_A, "picks": [{"id": cands[0]["id"], "alloc": {"mining": 1}}, pick1, pick2]}, data).get("ok", true)), "сумма очков меньше free_points — отказ")
	t.check(not bool(ColonistRoster.validate({"seed": SEED_A, "picks": [{"id": cands[0]["id"], "alloc": {"mining": int(cands[0]["free_points"]) + 1}}, pick1, pick2]}, data).get("ok", true)), "сумма очков больше free_points — отказ")
	t.check(not bool(ColonistRoster.validate({"seed": SEED_A, "picks": [{"id": cands[0]["id"], "alloc": {"mining": -1, "construction": int(cands[0]["free_points"]) + 1}}, pick1, pick2]}, data).get("ok", true)), "отрицательные очки — отказ")
	t.check(not bool(ColonistRoster.validate({"seed": SEED_A, "picks": [{"id": cands[0]["id"], "alloc": {"no_such_skill": int(cands[0]["free_points"])}}, pick1, pick2]}, data).get("ok", true)), "неизвестный навык — отказ")
	t.check(not bool(ColonistRoster.validate({"seed": SEED_A, "picks": [{"id": "cand_99", "alloc": {"mining": 5}}, pick1, pick2]}, data).get("ok", true)), "неизвестный кандидат — отказ")
	t.check(not bool(ColonistRoster.validate({"seed": SEED_A, "picks": [{"id": cands[0]["id"], "alloc": {"mining": 2.5, "construction": 2.5}}, pick1, pick2]}, data).get("ok", true)), "дробные очки — отказ")
	t.check(ColonistRoster.to_setup({"seed": SEED_A, "picks": [pick0, pick1]}, data).is_empty(), "to_setup невалидного выбора -> {}")
	# Навык выше max_level: 10.
	var huge: Dictionary = {"id": cands[0]["id"], "alloc": {"mining": 99}}
	t.check(not bool(ColonistRoster.validate({"seed": SEED_A, "picks": [huge, pick1, pick2]}, data).get("ok", true)), "навык выше max_level — отказ")
	return t.finish()


# ---------------------------------------------------------------- 5. Применение происхождений/трейтов к Unit и миру

static func _test_apply_origins_and_traits() -> bool:
	var t: MiniTest = MiniTest.new("Происхождения/трейты: применение к Unit, stats, экипировке, state_hash")
	var data: GameData = GameData.get_instance()
	var cands: Array[Dictionary] = ColonistRoster.generate(SEED_A, data)
	var by_origin: Dictionary = {}
	for c: Dictionary in cands:
		by_origin[String(c.get("origin_id", ""))] = c
	var wc: Dictionary = by_origin.get("woodcutter", {}) as Dictionary
	var sc: Dictionary = by_origin.get("scientist", {}) as Dictionary
	var cr: Dictionary = by_origin.get("craftsman", {}) as Dictionary
	t.check(not wc.is_empty() and not sc.is_empty() and not cr.is_empty(), "в ростере есть лесоруб, учёный и ремесленник")
	var sel: Dictionary = {
		"seed": SEED_A, "save_name": "Тест происхождений", "settings": {"sector_count": 14},
		"picks": [
			{"id": wc.get("id", ""), "alloc": {"mining": int(wc.get("free_points", 0))}},
			{"id": sc.get("id", ""), "alloc": {"intellectual": int(sc.get("free_points", 0))}},
			{"id": cr.get("id", ""), "alloc": {"crafting": int(cr.get("free_points", 0))}},
		],
	}
	var setup: Dictionary = ColonistRoster.to_setup(sel, data)
	t.check(not setup.is_empty(), "start_setup собран")
	# Старые вызовы (3/4 аргумента) не сломаны.
	var legacy: GameSession = GameSession.new(SEED_A, data, [])
	t.equal(legacy.world.units_of(1).size(), 3, "старый вызов GameSession.new(3 арг): 3 колониста")
	t.check(legacy.world.units_of(1)[0].origin_id == "" and legacy.world.units_of(1)[0].traits.is_empty(), "без start_setup: пустые происхождение/трейты")
	# Новый вызов: 5-й аргумент start_setup; seed/settings берутся из него при seed=-1.
	var session: GameSession = GameSession.new(-1, data, [], null, setup)
	var w: WorldState = session.world
	t.equal(w.planet.sectors.size(), 14, "start_setup.settings.sector_count=14 применён к карте")
	t.equal(w.planet.seed_value, SEED_A, "seed из start_setup применён")
	t.equal(session.save_name, "Тест происхождений", "save_name из start_setup попал в сессию")
	t.check(not session.start_setup.is_empty(), "session.start_setup сохранён")
	var units: Array[Unit] = w.units_of(1)
	t.equal(units.size(), 3, "после apply_choice ровно 3 колониста (стартовые заменены)")
	var seen_origins: Dictionary = {}
	for u: Unit in units:
		seen_origins[u.origin_id] = true
	t.check(seen_origins.has("woodcutter") and seen_origins.has("scientist") and seen_origins.has("craftsman"), "выбранные происхождения применены к Unit")
	# Ищем юнитов по происхождению.
	var u_wc: Unit = null
	var u_sc: Unit = null
	var u_cr: Unit = null
	for u2: Unit in units:
		if u2.origin_id == "woodcutter":
			u_wc = u2
		elif u2.origin_id == "scientist":
			u_sc = u2
		elif u2.origin_id == "craftsman":
			u_cr = u2
	if u_wc == null or u_sc == null or u_cr == null:
		t.check(false, "не найдены юниты выбранных происхождений")
		return t.finish()
	# Имена/возраст/пол из кандидатов.
	t.equal(u_wc.name, String(wc.get("name", "")), "имя лесоруба перенесено из кандидата")
	t.equal(u_wc.gender, String(wc.get("gender", "")), "пол лесоруба перенесён")
	t.equal(u_wc.age, int(wc.get("age", 0)), "возраст лесоруба перенесён")
	t.check(u_wc.traits.has("quick_hands") and u_wc.traits.has("bad_back"), "трейты лесоруба на Unit")
	t.equal(u_wc.trait_points, int(wc.get("free_points", 0)), "trait_points == free_points кандидата")
	# Навыки: база происхождения + очки.
	var wc_skills: Dictionary = wc.get("skills", {}) as Dictionary
	t.equal(u_wc.skill_level("mining"), int(wc_skills.get("mining", 0)) + int(wc.get("free_points", 0)), "лесоруб: mining = база + очки")
	t.check(u_sc.skill_level("intellectual") >= 4, "учёный: intellectual = база (3) + очки (6) >= 4")
	# Эффекты трейтов на «железо»: HP/перенос/скорость/экипировка.
	t.equal(u_wc.max_hp, 60.0 - 4.0, "лесоруб: max_hp 60 - 4 = 56 (Слабая спина)")
	t.equal(u_wc.carry_capacity, 5 - 1, "лесоруб: перенос 5 - 1 = 4")
	t.equal(u_wc.equipment.get("tool", ""), "wood_axe", "лесоруб стартует с топором в слоте tool")
	t.equal(u_cr.equipment.get("footwear", ""), "work_boots", "ремесленник стартует в рабочих сапогах")
	t.equal(u_sc.max_hp, 60.0 - 10.0, "учёный: max_hp 60 - 10 = 50 (Хрупкое здоровье)")
	# Множители трейтов.
	t.near(u_wc.trait_gather_mult(data), 1.15, 1e-9, "лесоруб: gather_speed_mult 1.15 (Ловкие руки)")
	t.near(u_wc.trait_build_mult(data), 1.05, 1e-9, "лесоруб: build_speed_mult 1.05")
	t.near(u_sc.trait_research_mult(data), 1.2, 1e-9, "учёный: research_speed_mult 1.20 (Книжный червь)")
	t.near(u_cr.trait_work_mult(data), 1.06 * 1.10, 1e-6, "ремесленник: work_speed_mult 1.06 * 1.10 (Перфекционист + Усердный)")
	t.near(u_cr.trait_build_mult(data), 0.92, 1e-9, "ремесленник: build_speed_mult 0.92 (медленнее строит)")
	# stats() учитывает work_speed_mult (без экипировки, чтобы не мешали предметы).
	var saved_eq: Dictionary = u_cr.equipment.duplicate(true)
	u_cr.equipment = {"weapon": "", "armour": "", "tool": "", "headwear": "", "footwear": ""}
	var ws: float = float(u_cr.stats(data).get("work_speed", 0.0))
	u_cr.equipment = saved_eq
	t.near(ws, 1.06 * 1.10, 1e-4, "Unit.stats().work_speed ремесленника = 1.166 (трейты учтены)")
	t.near(float(u_wc.stats(data).get("work_speed", 0.0)) * 1.0, 1.0, 1e-4, "Unit.stats().work_speed лесоруба = 1.0 (топор не влияет на work_speed)")
	# Склад и постройки остаются пустыми: происхождения не дают стартовых ресурсов.
	var home: Colony = w.colonies_of(1)[0]
	t.check(home.stock.is_empty() and home.buildings.is_empty(), "склад пуст, ратуши нет (стартовые бонусы — очки/экипировка)")
	# Сериализация Unit.
	var copy: Unit = Unit.new()
	copy.from_dict(u_wc.to_dict())
	t.check(copy.origin_id == u_wc.origin_id and copy.traits == u_wc.traits and copy.trait_points == u_wc.trait_points, "Unit.to_dict/from_dict сохраняют происхождение/трейты/очки")
	t.equal(WorldState.canonical(copy.to_dict()), WorldState.canonical(u_wc.to_dict()), "round-trip Unit канонически совпадает")
	# Детерминизм: одинаковый start_setup + seed -> одинаковый state_hash; без него — другой.
	var s_a: GameSession = GameSession.new(SEED_A, data, [], null, setup)
	var s_b: GameSession = GameSession.new(SEED_A, data, [], null, setup)
	t.equal(s_a.state_hash(), s_b.state_hash(), "одинаковый start_setup -> одинаковый state_hash")
	t.check(s_a.state_hash() != legacy.state_hash(), "выбор колонистов меняет state_hash (происхождения/навыки в хеше)")
	# apply_choice работает и поверх существующей сессии (замена стартовых, не добавление).
	var before: int = legacy.world.units_of(1).size()
	var applied: bool = ColonistRoster.apply_choice(legacy, setup, data)
	t.check(applied, "apply_choice(session, setup) вернул true")
	t.equal(legacy.world.units_of(1).size(), before, "apply_choice заменяет, а не добавляет колонистов (осталось 3)")
	var replaced: bool = false
	for u3: Unit in legacy.world.units_of(1):
		if u3.origin_id == "woodcutter":
			replaced = true
	t.check(replaced, "после apply_choice в сессии есть выбранный лесоруб")
	return t.finish()
