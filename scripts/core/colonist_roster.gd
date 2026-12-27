class_name ColonistRoster
extends RefCounted
## Ростер кандидатов для мастера новой игры (RimWorld/Project Zomboid-style):
##  - generate(seed, data) -> 6 детерминированных кандидатов: имя/пол/возраст, происхождение
##    (data/colonist_origins.json), базовые навыки с учётом происхождения, трейты с эффектами,
##    пул свободных очков навыков (free_points), стартовый бонус (очко/экипировка);
##  - игрок выбирает 3 разных кандидатов и распределяет ВСЕ их free_points по 12 навыкам:
##    selection = {"seed": int, "save_name": "...", "settings": {...}, "picks": [{"id": "cand_N", "alloc": {skill: points}}]} ;
##  - validate(selection) -> {"ok", "reason"}; to_setup(selection) -> start_setup для
##    GameSession.new(..., start_setup) / GameBootstrap.create_world(..., start_setup);
##  - apply_choice(session_or_world, choice) заменяет стартовых колонистов выбранными.
## Дефолтные колонисты (без start_setup) не меняются: origin_id == "", traits == [], множители = 1.0.

const CANDIDATE_COUNT: int = 6
const PICK_COUNT: int = 3


static func _data(data: GameData = null) -> GameData:
	return data if data != null else GameData.get_instance()


static func _rng(seed_value: int, tag: String = "roster") -> DetRng:
	return DetRng.new(WorldState.fnv1a_32("%d|%s" % [seed_value, tag]))


## 6 кандидатов, детерминированно от seed. Формат — см. шапку файла.
static func generate(seed_value: int, data: GameData = null) -> Array[Dictionary]:
	var d: GameData = _data(data)
	var rng: DetRng = _rng(seed_value)
	var out: Array[Dictionary] = []
	var origins: Array[String] = d.colonist_origin_ids()
	if origins.is_empty():
		return out
	# Детерминированное перемешивание происхождений (по одному на кандидата).
	for i: int in range(origins.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: String = origins[i]
		origins[i] = origins[j]
		origins[j] = tmp
	var settler: Dictionary = d.colonist_entry("settler")
	var base_skills: Dictionary = settler.get("skills", {}) as Dictionary
	var base_fp: int = d.colonist_base_free_points()
	var age_range: Array = settler.get("age_range", [18, 40]) as Array
	var age_lo: int = int(age_range[0]) if age_range.size() >= 2 else 18
	var age_hi: int = int(age_range[1]) if age_range.size() >= 2 else 40
	var used_names: Dictionary = {}
	# GameData.skill_ids() возвращает нетипизированный Array — не присваиваем в Array[String]
	# (иначе runtime-ошибка «Trying to assign an array of type Array…»).
	var skill_ids: Array = d.skill_ids()
	for i: int in range(CANDIDATE_COUNT):
		var origin_id: String = origins[i % origins.size()]
		var origin: Dictionary = d.colonist_origin_entry(origin_id)
		var gender: String = "female" if i % 2 == 0 else "male"
		var pool: Array[String] = d.names_for_gender(gender)
		var name: String = "Колонист %d" % (i + 1)
		if not pool.is_empty():
			for attempt: int in range(40):
				var nm: String = pool[rng.randi_range(0, pool.size() - 1)]
				if not used_names.has(nm):
					name = nm
					break
			used_names[name] = true
		var age: int = rng.randi_range(age_lo, age_hi)
		# Базовые навыки + бонусы/штрафы происхождения (0..max_level).
		var skill_bonus: Dictionary = origin.get("skills", {}) as Dictionary
		var skills: Dictionary = {}
		for sid: String in skill_ids:
			var lvl: int = int(base_skills.get(sid, 0)) + int(skill_bonus.get(sid, 0))
			skills[sid] = clampi(lvl, 0, d.skill_max_level(sid))
		# Трейты (id -> полное описание + эффекты) и человекочитаемые бонусы/штрафы.
		var trait_ids: Array = origin.get("traits", []) as Array
		var traits_out: Array[Dictionary] = []
		var bonuses: Array[String] = []
		var penalties: Array[String] = []
		for tr: Variant in trait_ids:
			var tid: String = String(tr)
			var te: Dictionary = d.colonist_trait_entry(tid)
			if te.is_empty():
				continue
			var effects: Dictionary = (te.get("effects", {}) as Dictionary).duplicate(true)
			traits_out.append({
				"id": tid,
				"title": String(te.get("title", tid)),
				"description": String(te.get("description", "")),
				"effects": effects,
			})
			var negative: bool = false
			for ek: Variant in effects.keys():
				if float(effects[ek]) < 0.0:
					negative = true
			var line: String = "%s — %s" % [String(te.get("title", tid)), String(te.get("description", ""))]
			if negative:
				penalties.append(line)
			else:
				bonuses.append(line)
		# Стартовый бонус: +очки навыков и/или экипировка (не трогает пустой склад колонии).
		var starting_bonus: Dictionary = (origin.get("starting_bonus", {}) as Dictionary).duplicate(true)
		var bonus_fp: int = int(starting_bonus.get("free_points", 0))
		if bonus_fp > 0:
			bonuses.append("+%d свободное очко навыков" % bonus_fp)
		var eq: Dictionary = starting_bonus.get("equipment", {}) as Dictionary
		for slot: Variant in eq.keys():
			var item_id: String = String(eq[slot])
			var ie: Dictionary = d.item_entry(item_id)
			if not ie.is_empty():
				bonuses.append("%s (слот %s)" % [String(ie.get("title", item_id)), String(slot)])
		out.append({
			"id": "cand_%d" % i,
			"name": name,
			"title": "%s, %d" % [name, age],
			"age": age,
			"gender": gender,
			"origin_id": origin_id,
			"origin_title": String(origin.get("title", origin_id)),
			"origin_desc": String(origin.get("description", "")),
			"skills": skills,
			"free_points": base_fp + bonus_fp,
			"traits": traits_out,
			"bonuses": bonuses,
			"penalties": penalties,
			"starting_bonus": starting_bonus,
		})
	return out


## Перегенерировать кандидатов (другой детерминированный набор для того же мира).
static func reroll(seed_value: int, data: GameData = null) -> Array[Dictionary]:
	return generate(WorldState.fnv1a_32("%d|reroll" % seed_value), data)


## Проверка выбора: 3 разных кандидата, известные навыки, целые >= 0 очки,
## сумма очков каждого кандидата ровно == его free_points, навык не выше max_level.
static func validate(selection: Dictionary, data: GameData = null) -> Dictionary:
	var d: GameData = _data(data)
	if not selection.has("picks") or not (selection.get("picks") is Array):
		return {"ok": false, "reason": "no picks"}
	var picks: Array = selection.get("picks") as Array
	if picks.size() != PICK_COUNT:
		return {"ok": false, "reason": "need 3 colonists, got %d" % picks.size()}
	var seed_value: int = int(selection.get("seed", d.default_seed()))
	var candidates: Array[Dictionary] = generate(seed_value, d)
	var by_id: Dictionary = {}
	for c: Dictionary in candidates:
		by_id[String(c.get("id", ""))] = c
	var seen: Dictionary = {}
	var skill_ids: Array = d.skill_ids()
	for p: Variant in picks:
		if not (p is Dictionary):
			return {"ok": false, "reason": "bad pick"}
		var pd: Dictionary = p as Dictionary
		var pid: String = String(pd.get("id", ""))
		if pid == "" or not by_id.has(pid):
			return {"ok": false, "reason": "unknown candidate: " + pid}
		if seen.has(pid):
			return {"ok": false, "reason": "duplicate candidate: " + pid}
		seen[pid] = true
		var cand: Dictionary = by_id[pid] as Dictionary
		var alloc_v: Variant = pd.get("alloc", {})
		if not (alloc_v is Dictionary):
			return {"ok": false, "reason": "bad alloc: " + pid}
		var alloc: Dictionary = alloc_v as Dictionary
		var total: int = 0
		for k: Variant in alloc.keys():
			var sk: String = String(k)
			if not skill_ids.has(sk):
				return {"ok": false, "reason": "unknown skill: " + sk}
			var raw: Variant = alloc[k]
			if typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT:
				return {"ok": false, "reason": "bad points: " + sk}
			var iv: int = int(raw)
			if float(raw) != float(iv) or iv < 0:
				return {"ok": false, "reason": "bad points: " + sk}
			if int((cand.get("skills", {}) as Dictionary).get(sk, 0)) + iv > d.skill_max_level(sk):
				return {"ok": false, "reason": "skill too high: " + sk}
			total += iv
		if total != int(cand.get("free_points", 0)):
			return {"ok": false, "reason": "points mismatch for %s: %d != %d" % [pid, total, int(cand.get("free_points", 0))]}
	return {"ok": true, "reason": ""}


## Собрать start_setup: {"save_name","seed","settings","colonists":[resolved x3],"picks"}.
## Невалидный выбор -> {}. skills resolved-кандидата = базовые + alloc (итоговые уровни).
static func to_setup(selection: Dictionary, data: GameData = null) -> Dictionary:
	var d: GameData = _data(data)
	var v: Dictionary = validate(selection, d)
	if not bool(v.get("ok", false)):
		return {}
	var seed_value: int = int(selection.get("seed", d.default_seed()))
	var candidates: Array[Dictionary] = generate(seed_value, d)
	var by_id: Dictionary = {}
	for c: Dictionary in candidates:
		by_id[String(c.get("id", ""))] = c
	var resolved: Array[Dictionary] = []
	for p: Variant in (selection.get("picks", []) as Array):
		var pd: Dictionary = p as Dictionary
		var cand: Dictionary = (by_id[String(pd.get("id", ""))] as Dictionary).duplicate(true)
		var alloc: Dictionary = (pd.get("alloc", {}) as Dictionary).duplicate(true)
		var final_skills: Dictionary = (cand.get("skills", {}) as Dictionary).duplicate(true)
		for sk: Variant in alloc.keys():
			final_skills[String(sk)] = int(final_skills.get(String(sk), 0)) + int(alloc[sk])
		cand["skills"] = final_skills
		cand["alloc"] = alloc
		cand["spent_points"] = int(cand.get("free_points", 0))
		resolved.append(cand)
	var settings: Dictionary = {}
	if selection.get("settings") is Dictionary:
		settings = (selection.get("settings", {}) as Dictionary).duplicate(true)
	elif selection.has("sector_count"):
		settings = {"sector_count": int(selection.get("sector_count", 7))}
	return {
		"save_name": String(selection.get("save_name", "")),
		"seed": seed_value,
		"settings": settings,
		"colonists": resolved,
		"picks": (selection.get("picks", []) as Array).duplicate(true),
	}


## Применить выбор к миру/сессии: убрать стартовых колонистов колонии игрока 1 и создать
## выбранных 3 с их именами, происхождением, трейтами, навыками, очками и экипировкой.
## choice — start_setup (с "colonists") или selection (с "picks").
static func apply_choice(session_or_world: Variant, choice: Dictionary, data: GameData = null) -> bool:
	var d: GameData = _data(data)
	var world: WorldState = null
	if session_or_world is GameSession:
		world = (session_or_world as GameSession).world
	elif session_or_world is WorldState:
		world = session_or_world as WorldState
	if world == null or choice == null or choice.is_empty():
		return false
	var setup: Dictionary = choice
	if not setup.has("colonists"):
		setup = to_setup(choice, d)
		if setup.is_empty():
			return false
	var cols_v: Variant = setup.get("colonists", [])
	if not (cols_v is Array) or (cols_v as Array).size() != PICK_COUNT:
		return false
	var cols: Array = cols_v as Array
	# Колония игрока 1 (первый слот).
	var colony: Colony = null
	for pid: int in world.player_ids:
		var cs: Array[Colony] = world.colonies_of(pid)
		if not cs.is_empty():
			colony = cs[0]
			break
	if colony == null:
		return false
	var sector: Sector = world.get_sector(colony.sector_id)
	if sector == null:
		return false
	# Убираем стартовых колонистов этой колонии (без выпадения предметов).
	var old_ids: Array = world.units.keys().duplicate()
	for key: Variant in old_ids:
		var u: Unit = world.units.get(key, null) as Unit
		if u != null and u.is_colonist() and u.owner == colony.owner and u.colony_id == colony.id:
			world.remove_unit(u, false)
	# Свободные клетки рядом с центром колонии (сначала без ресурсов, затем любые свободные).
	var spots: Array[Vector2i] = _spawn_spots(sector, colony.cell, PICK_COUNT, d)
	for i: int in range(cols.size()):
		var cand: Dictionary = cols[i] as Dictionary
		var spot: Vector2i = spots[i] if i < spots.size() else colony.cell
		var nu: Unit = world.spawn_colonist(colony.owner, colony.sector_id, spot, d, i)
		if nu == null:
			continue
		nu.colony_id = colony.id
		_apply_candidate(nu, cand, d)
	return true


static func _spawn_spots(sector: Sector, center: Vector2i, count: int, d: GameData) -> Array[Vector2i]:
	var limit: int = d.max_units_per_cell()
	var out: Array[Vector2i] = []
	for pass_no: int in range(2):
		for r: int in range(1, maxi(sector.width, sector.height)):
			if out.size() >= count:
				break
			for dy: int in range(-r, r + 1):
				if out.size() >= count:
					break
				for dx: int in range(-r, r + 1):
					if out.size() >= count:
						break
					if maxi(absi(dx), absi(dy)) != r:
						continue
					var spot: Vector2i = Vector2i(center.x + dx, center.y + dy)
					if out.has(spot):
						continue
					var c: SectorCell = sector.cell_at_vec(spot)
					if c == null or not c.passable or c.entry_blocked:
						continue
					if pass_no == 0 and c.resource != "":
						continue
					if not c.can_unit_enter(limit):
						continue
					out.append(spot)
		if out.size() >= count:
			break
	return out


## Перенести данные кандидата в Unit (вызывается после spawn_colonist).
static func _apply_candidate(u: Unit, cand: Dictionary, d: GameData) -> void:
	u.name = String(cand.get("name", u.name))
	u.gender = String(cand.get("gender", u.gender))
	u.age = int(cand.get("age", u.age))
	u.origin_id = String(cand.get("origin_id", ""))
	u.origin_title = String(cand.get("origin_title", ""))
	u.traits.clear()
	for tr: Variant in (cand.get("traits", []) as Array):
		if tr is Dictionary:
			u.traits.append(String((tr as Dictionary).get("id", "")))
		else:
			u.traits.append(String(tr))
	u.trait_points = int(cand.get("free_points", 0))
	u.starting_bonus = (cand.get("starting_bonus", {}) as Dictionary).duplicate(true)
	# Итоговые навыки (база происхождения + распределённые очки).
	var skills: Dictionary = cand.get("skills", {}) as Dictionary
	u.skills.clear()
	u.skill_xp.clear()
	for sid: String in d.skill_ids():
		var lvl: int = clampi(int(skills.get(sid, 0)), 0, d.skill_max_level(sid))
		if lvl > 0:
			u.skills[sid] = lvl
	# Эффекты трейтов, зависящие от «железа»: HP, вместимость переноса, скорость ходьбы.
	u.max_hp = maxf(1.0, u.max_hp + float(u.trait_hp_add(d)))
	u.hp = u.max_hp
	u.carry_capacity = maxi(1, u.carry_capacity + u.trait_carry_add(d))
	u.speed = maxf(0.1, u.speed * u.trait_movement_mult(d))
	# Стартовая экипировка происхождения (не списывается со склада; склад остаётся пустым).
	var eq: Dictionary = u.starting_bonus.get("equipment", {}) as Dictionary
	for slot: Variant in eq.keys():
		var item_id: String = String(eq[slot])
		if not d.item_entry(item_id).is_empty() and u.equipment.has(String(slot)):
			u.equipment[String(slot)] = item_id
