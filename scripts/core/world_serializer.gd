class_name WorldSerializer
extends RefCounted
## Сериализация полного WorldState в обычные словари/массивы и обратно (для сейвов и сети).
## НЕ хранит RefCounted-объекты: только примитивы, Array, Dictionary, Vector2i/Vector2.
## Восстановление — WorldSerializer.from_dict(to_dict(world)) -> новый WorldState.
##
## Покрытие: планета (секторы/клетки/биом/hex_pos/столица/норы/владельцы/угрозы),
## юниты (Unit.to_dict + extra-поля будущих версий), колонии/склады/здания/задачи,
## животные/wildlife_initialized, techs/research/research_queue/production,
## explored/loot_cooldowns/alliances, player_ids/slots, clock, command_queue,
## system_rngs + rng (состояния DetRng), state_hashes, decision_log, next_*-счётчики.
## Аккумуляторы систем (ColonySystem/_fert_accum, ResourceRegenSystem/_accum)
## сохраняет SaveSystem через GameSession.sim_state_to_dict().

const SCHEMA_VERSION: int = 1


static func _v2(v: Vector2i) -> Array:
	return [v.x, v.y]


static func _to_v2(raw: Variant, fallback: Vector2i = Vector2i.ZERO) -> Vector2i:
	if raw is Vector2i:
		return raw as Vector2i
	if raw is Array and (raw as Array).size() >= 2:
		return Vector2i(int(raw[0]), int(raw[1]))
	return fallback


static func _v2_list(items: Array[Vector2i]) -> Array:
	var out: Array = []
	for p: Vector2i in items:
		out.append([p.x, p.y])
	return out


# ---------------------------------------------------------------- to_dict

static func to_dict(world: WorldState) -> Dictionary:
	if world == null:
		return {}
	# v17: сохраняем согласованную видимость (в т.ч. после прямых мутаций без тика).
	world.normalize_visibility()
	var d: Dictionary = {}
	d["schema"] = SCHEMA_VERSION
	d["tick"] = world.tick
	d["rng_state"] = world.rng.get_state() if world.rng != null else 0
	d["next_unit_id"] = world.next_unit_id
	d["next_animal_id"] = world.next_animal_id
	d["wildlife_initialized"] = world.wildlife_initialized
	d["next_colony_id"] = world.next_colony_id
	d["next_task_id"] = world.next_task_id
	d["next_building_id"] = world.next_building_id
	d["next_stockpile_id"] = world.next_stockpile_id
	d["next_command_seq"] = world.next_command_seq
	d["next_squad_id"] = world.next_squad_id
	d["next_duel_id"] = world.next_duel_id
	d["planet"] = _planet_to_dict(world.planet)

	# Юниты (по возрастанию id).
	var units: Array = []
	var uids: Array = world.units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = world.units[key] as Unit
		if u != null:
			units.append(_unit_to_dict(u))
	d["units"] = units

	# v16: отряды (id -> Squad) и активные парные дуэли (id -> Dictionary).
	var squads_arr: Array = []
	var sq_ids: Array = world.squads.keys()
	sq_ids.sort()
	for skey: Variant in sq_ids:
		var sq: Squad = world.squads[skey] as Squad
		if sq != null:
			squads_arr.append(sq.to_dict())
	d["squads"] = squads_arr
	d["duels"] = world.duels.duplicate(true)

	# Животные: id -> словарь (cell может быть Vector2i).
	var animals: Dictionary = {}
	for aid: Variant in world.animals.keys():
		var a: Variant = world.animals[aid]
		if a is Dictionary:
			var ad: Dictionary = (a as Dictionary).duplicate(true)
			ad["cell"] = _v2(_to_v2(ad.get("cell", Vector2i(-1, -1)), Vector2i(-1, -1)))
			animals[int(aid)] = ad
	d["animals"] = animals

	# Колонии (с порядком зданий), здания, склады, задачи.
	var colonies: Array = []
	var cids: Array = world.colonies.keys()
	cids.sort()
	for key2: Variant in cids:
		var c: Colony = world.colonies[key2] as Colony
		if c == null:
			continue
		var cb: Array = []
		for b: Building in c.buildings:
			if b != null:
				cb.append(b.id)
		colonies.append({
			"id": c.id,
			"owner": c.owner,
			"sector_id": c.sector_id,
			"cell": _v2(c.cell),
			"stage": c.stage,
			"population": c.population,
			"fertility": c.fertility,
			"stock": c.stock.duplicate(true),
			"harvest_pressure": c.harvest_pressure,
			"buildings": cb,
			"founded_tick": c.founded_tick,
			"stockpile_id": c.stockpile_id,
			"name": c.name,
		})
	d["colonies"] = colonies

	var buildings: Array = []
	var bids: Array = world.buildings.keys()
	bids.sort()
	for key3: Variant in bids:
		var b2: Building = world.buildings[key3] as Building
		if b2 == null:
			continue
		buildings.append({
			"id": b2.id,
			"colony_id": b2.colony_id,
			"type_id": b2.type_id,
			"sector_id": b2.sector_id,
			"cell": _v2(b2.cell),
			"footprint": b2.footprint,
			"cells": _v2_list(BuildingFootprint.building_cells(b2)),
			"complete": b2.complete,
			"work_done": b2.work_done,
			"work_required": b2.work_required,
			"recipe_id": b2.recipe_id,
			"idle_reason": b2.idle_reason,
			"recipe_progress": b2.recipe_progress,
			"exhausted": b2.exhausted,
			"worker_slots": b2.worker_slots,
			"storage_slots": b2.storage_slots,
			"storage": b2.storage.duplicate(true),
		})
	d["buildings"] = buildings

	var stockpiles: Array = []
	var sids: Array = world.stockpiles.keys()
	sids.sort()
	for key4: Variant in sids:
		var sp: Stockpile = world.stockpiles[key4] as Stockpile
		if sp == null:
			continue
		stockpiles.append({
			"id": sp.id,
			"player_id": sp.player_id,
			"colony_id": sp.colony_id,
			"stock": sp.stock.duplicate(true),
			"visibility": sp.visibility,
		})
	d["stockpiles"] = stockpiles

	var tasks: Array = []
	var tids: Array = world.work_tasks.keys()
	tids.sort()
	for key5: Variant in tids:
		var t: WorkTask = world.work_tasks[key5] as WorkTask
		if t == null:
			continue
		tasks.append({
			"id": t.id,
			"kind": t.kind,
			"owner": t.owner,
			"colony_id": t.colony_id,
			"sector_id": t.sector_id,
			"building_id": t.building.id if t.building != null else 0,
			"cell": _v2(t.cell),
			"work_required": t.work_required,
			"work_done": t.work_done,
			"upgrade_to": t.upgrade_to,
		})
	d["work_tasks"] = tasks

	# Игроки, исследования, производство, разведка, дипломатия.
	d["techs"] = world.techs.duplicate(true)
	d["research"] = world.research.duplicate(true)
	d["research_queue"] = world.research_queue.duplicate(true)
	d["production"] = world.production.duplicate(true)
	d["explored"] = world.explored.duplicate(true)
	d["loot_cooldowns"] = world.loot_cooldowns.duplicate(true)
	d["alliances"] = world.alliances.duplicate(true)
	var pids: Array = []
	for pid: int in world.player_ids:
		pids.append(pid)
	d["player_ids"] = pids
	d["slots"] = world.slots.duplicate(true)

	# Часы, ГПСЧ систем, хеши, журнал решений, очередь команд.
	d["clock"] = {
		"speed": world.clock.speed if world.clock != null else 1.0,
		"paused": world.clock.paused if world.clock != null else false,
		"last_speed": world.clock.last_speed if world.clock != null else 1.0,
	}
	var rngs: Dictionary = {}
	for rname: Variant in world.system_rngs.keys():
		var r: DetRng = world.system_rngs[rname] as DetRng
		if r != null:
			rngs[String(rname)] = r.get_state()
	d["system_rngs"] = rngs
	d["state_hashes"] = world.state_hashes.duplicate(true)

	var cmds: Array = []
	for c: Command in world.command_queue.all_sorted():
		if c != null:
			cmds.append(c.to_dict())
	d["command_queue"] = cmds

	var log_entries: Array = []
	for e: Dictionary in world.decision_log.entries():
		log_entries.append(e.duplicate(true))
	d["decision_log"] = log_entries
	return d


static func _planet_to_dict(planet: Planet) -> Dictionary:
	if planet == null:
		return {}
	var sectors: Array = []
	for s: Sector in planet.sectors:
		if s == null:
			continue
		var cells: Array = []
		for c: SectorCell in s.cells:
			if c == null:
				continue
			var uids: Array = []
			for uid: int in c.unit_ids:
				uids.append(uid)
			var exp: Array = []
			for eid: int in c.explored_by:
				exp.append(eid)
			var vis: Array = []
			for vid: int in c.visible_by:
				vis.append(vid)
			cells.append({
				"x": c.x, "y": c.y, "terrain": c.terrain, "height": c.height, "passable": c.passable,
				"resource": c.resource, "amount": c.amount, "max_amount": c.max_amount, "weight": c.weight,
				"occupant_id": c.occupant_id, "occupant_kind": c.occupant_kind,
				"unit_ids": uids, "entry_blocked": c.entry_blocked,
				"explored_by": exp, "visible_by": vis, "dropped_items": c.dropped_items.duplicate(),
			})
		var dens: Array = []
		for den: Dictionary in s.dens:
			var dd: Dictionary = den.duplicate(true)
			dd["cell"] = _v2(_to_v2(dd.get("cell", Vector2i(-1, -1)), Vector2i(-1, -1)))
			dens.append(dd)
		var nb: Array = []
		for n: int in s.neighbors:
			nb.append(n)
		sectors.append({
			"id": s.id, "grid_pos": _v2(s.grid_pos), "hex_pos": _v2(s.hex_pos),
			"biome": s.biome, "width": s.width, "height": s.height, "cells": cells,
			"neighbors": nb, "threat": s.threat, "base_resources": s.base_resources.duplicate(true),
			"is_capital": s.is_capital, "owner": s.owner, "dens": dens,
		})
	return {
		"seed_value": planet.seed_value,
		"columns": planet.columns, "rows": planet.rows,
		"width": planet.width, "height": planet.height,
		"sectors": sectors,
		"capital_sector_id": planet.capital_sector_id,
		"capital_cell": _v2(planet.capital_cell),
	}


## Unit.to_dict() + «extra»-поля скрипта, которых нет в явном to_dict (например traits/origin
## от economy-dev). Так будущие поля Unit сохраняются без правки сериализатора.
static func _unit_to_dict(u: Unit) -> Dictionary:
	var d: Dictionary = u.to_dict()
	var extra: Dictionary = {}
	for prop: Dictionary in u.get_property_list():
		var usage: int = int(prop.get("usage", 0))
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var pname: String = String(prop.get("name", ""))
		if pname == "" or pname.begins_with("_") or d.has(pname):
			continue
		extra[pname] = u.get(pname)
	if not extra.is_empty():
		d["_extra"] = extra
	return d


static func _unit_from_dict(ud: Dictionary) -> Unit:
	var u: Unit = Unit.new()
	u.from_dict(ud)
	var extra: Variant = ud.get("_extra", null)
	if not (extra is Dictionary):
		return u
	# Имена скриптовых свойств, куда можно восстановить extra-поля.
	var names: Dictionary = {}
	for prop: Dictionary in u.get_property_list():
		if (int(prop.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			names[String(prop.get("name", ""))] = true
	for raw_key: Variant in (extra as Dictionary).keys():
		var key: String = String(raw_key)
		if not names.has(key):
			continue
		var val: Variant = (extra as Dictionary)[raw_key]
		var cur: Variant = u.get(key)
		if cur is Array and val is Array:
			# Сохраняем типизацию Array[String]/Array[Vector2i] и т.п.
			var typed: Array = cur as Array
			typed.clear()
			typed.assign(val as Array)
			u.set(key, typed)
		elif cur is Dictionary and val is Dictionary:
			u.set(key, (val as Dictionary).duplicate(true))
		else:
			u.set(key, val)
	return u


# ---------------------------------------------------------------- from_dict

static func from_dict(d: Dictionary) -> WorldState:
	var world: WorldState = WorldState.new()
	if d.is_empty():
		return world
	world.tick = int(d.get("tick", 0))
	world.rng = DetRng.new(int(d.get("rng_state", 1)))
	world.rng.set_state(int(d.get("rng_state", 1)))
	world.next_unit_id = int(d.get("next_unit_id", 1))
	world.next_animal_id = int(d.get("next_animal_id", 1))
	world.wildlife_initialized = bool(d.get("wildlife_initialized", false))
	world.next_colony_id = int(d.get("next_colony_id", 1))
	world.next_task_id = int(d.get("next_task_id", 1))
	world.next_building_id = int(d.get("next_building_id", 1))
	world.next_stockpile_id = int(d.get("next_stockpile_id", 1))
	world.next_command_seq = int(d.get("next_command_seq", 1))
	world.next_squad_id = int(d.get("next_squad_id", 1))
	world.next_duel_id = int(d.get("next_duel_id", 1))

	var pd: Variant = d.get("planet", {})
	world.planet = _planet_from_dict(pd as Dictionary) if pd is Dictionary and not (pd as Dictionary).is_empty() else null

	# Здания и склады — до колоний (нужны ссылки).
	var bmap: Dictionary = {}
	for raw_b: Variant in (d.get("buildings", []) as Array):
		if not (raw_b is Dictionary):
			continue
		var bd: Dictionary = raw_b as Dictionary
		var b: Building = Building.new()
		b.id = int(bd.get("id", 0))
		b.colony_id = int(bd.get("colony_id", 0))
		b.type_id = String(bd.get("type_id", ""))
		b.sector_id = int(bd.get("sector_id", 0))
		b.cell = _to_v2(bd.get("cell", [0, 0]))
		# Старые сейвы без footprint/cells -> footprint 1 / [cell].
		b.footprint = clampi(int(bd.get("footprint", 1)), 1, BuildingFootprint.MAX_SIZE)
		b.cells.clear()
		if bd.get("cells") is Array and not (bd.get("cells") as Array).is_empty():
			for raw_c3: Variant in (bd.get("cells") as Array):
				b.cells.append(_to_v2(raw_c3))
		else:
			b.cells.append(b.cell)
		b.complete = bool(bd.get("complete", false))
		b.work_done = float(bd.get("work_done", 0.0))
		b.work_required = float(bd.get("work_required", 0.0))
		b.recipe_id = String(bd.get("recipe_id", ""))
		b.idle_reason = String(bd.get("idle_reason", ""))
		b.recipe_progress = float(bd.get("recipe_progress", 0.0))
		b.exhausted = bool(bd.get("exhausted", false))
		b.worker_slots = int(bd.get("worker_slots", 1))
		b.storage_slots = int(bd.get("storage_slots", 1))
		b.storage = (bd.get("storage", {}) as Dictionary).duplicate(true)
		world.buildings[b.id] = b
		bmap[b.id] = b

	var colmap: Dictionary = {}
	for raw_c: Variant in (d.get("colonies", []) as Array):
		if not (raw_c is Dictionary):
			continue
		var cd: Dictionary = raw_c as Dictionary
		var c: Colony = Colony.new()
		c.id = int(cd.get("id", 0))
		c.owner = int(cd.get("owner", 1))
		c.sector_id = int(cd.get("sector_id", 0))
		c.cell = _to_v2(cd.get("cell", [0, 0]))
		c.stage = int(cd.get("stage", 0))
		c.population = int(cd.get("population", 1))
		c.fertility = float(cd.get("fertility", 0.5))
		c.stock = (cd.get("stock", {}) as Dictionary).duplicate(true)
		c.harvest_pressure = float(cd.get("harvest_pressure", 0.0))
		c.founded_tick = int(cd.get("founded_tick", 0))
		c.stockpile_id = int(cd.get("stockpile_id", 0))
		c.name = String(cd.get("name", ""))
		for raw_bid: Variant in (cd.get("buildings", []) as Array):
			var bid: int = int(raw_bid)
			if bmap.has(bid):
				c.buildings.append(bmap[bid] as Building)
		world.colonies[c.id] = c
		colmap[c.id] = c

	# Склады: у колонии stock общий с Stockpile.stock (тот же Dictionary).
	for raw_sp: Variant in (d.get("stockpiles", []) as Array):
		if not (raw_sp is Dictionary):
			continue
		var spd: Dictionary = raw_sp as Dictionary
		var sp: Stockpile = Stockpile.new()
		sp.id = int(spd.get("id", 0))
		sp.player_id = int(spd.get("player_id", 1))
		sp.colony_id = int(spd.get("colony_id", 0))
		sp.visibility = String(spd.get("visibility", Stockpile.VISIBILITY))
		var linked: Colony = colmap.get(sp.colony_id, null) as Colony
		if linked != null and linked.stockpile_id == sp.id:
			sp.stock = linked.stock
		else:
			sp.stock = (spd.get("stock", {}) as Dictionary).duplicate(true)
		world.stockpiles[sp.id] = sp
		if linked != null and linked.stock.is_empty() and not sp.stock.is_empty():
			linked.stock = sp.stock

	# Задачи — после зданий (ссылка building).
	for raw_t: Variant in (d.get("work_tasks", []) as Array):
		if not (raw_t is Dictionary):
			continue
		var td: Dictionary = raw_t as Dictionary
		var t: WorkTask = WorkTask.new()
		t.id = int(td.get("id", 0))
		t.kind = String(td.get("kind", WorkTask.CONSTRUCT))
		t.owner = int(td.get("owner", 0))
		t.colony_id = int(td.get("colony_id", 0))
		t.sector_id = int(td.get("sector_id", 0))
		t.cell = _to_v2(td.get("cell", [0, 0]))
		t.work_required = float(td.get("work_required", 0.0))
		t.work_done = float(td.get("work_done", 0.0))
		t.upgrade_to = String(td.get("upgrade_to", ""))
		var bid2: int = int(td.get("building_id", 0))
		t.building = bmap.get(bid2, null) as Building
		world.work_tasks[t.id] = t

	# Юниты.
	for raw_u: Variant in (d.get("units", []) as Array):
		if not (raw_u is Dictionary):
			continue
		var u: Unit = _unit_from_dict(raw_u as Dictionary)
		world.units[u.id] = u

	# v16: отряды — после юнитов; ссылки Unit.squad_id <-> Squad.member_ids восстанавливаются,
	# битые/одиночные отряды распускаются.
	for raw_sq: Variant in (d.get("squads", []) as Array):
		if not (raw_sq is Dictionary):
			continue
		var sq2: Squad = Squad.new()
		sq2.from_dict(raw_sq as Dictionary)
		if sq2.id > 0:
			world.squads[sq2.id] = sq2
	world.rebuild_squad_links()
	# v16: дуэли — после юнитов/отрядов; мёртвые/чужие id вычищаются.
	var raw_duels: Variant = d.get("duels", {})
	if raw_duels is Dictionary:
		for dkey: Variant in (raw_duels as Dictionary).keys():
			var raw_d: Variant = (raw_duels as Dictionary)[dkey]
			if raw_d is Dictionary:
				var duel: Dictionary = (raw_d as Dictionary).duplicate(true)
				if not duel.has("id"):
					duel["id"] = int(dkey)
				world.duels[int(duel.get("id", int(dkey)))] = duel
	world.rebuild_duels()

	# Животные.
	var animals: Variant = d.get("animals", {})
	if animals is Dictionary:
		for aid: Variant in (animals as Dictionary).keys():
			var ad: Variant = (animals as Dictionary)[aid]
			if ad is Dictionary:
				var a2: Dictionary = (ad as Dictionary).duplicate(true)
				a2["cell"] = _to_v2(a2.get("cell", Vector2i(-1, -1)), Vector2i(-1, -1))
				world.animals[int(aid)] = a2

	# Игроки/исследования/производство/разведка.
	world.techs = (d.get("techs", {}) as Dictionary).duplicate(true)
	world.research = (d.get("research", {}) as Dictionary).duplicate(true)
	world.research_queue = (d.get("research_queue", {}) as Dictionary).duplicate(true)
	world.production = (d.get("production", {}) as Dictionary).duplicate(true)
	world.explored = (d.get("explored", {}) as Dictionary).duplicate(true)
	world.loot_cooldowns = (d.get("loot_cooldowns", {}) as Dictionary).duplicate(true)
	world.alliances = (d.get("alliances", {}) as Dictionary).duplicate(true)
	world.player_ids.clear()
	for raw_pid: Variant in (d.get("player_ids", [1]) as Array):
		world.player_ids.append(int(raw_pid))
	world.slots.clear()
	for raw_sl: Variant in (d.get("slots", []) as Array):
		if raw_sl is Dictionary:
			world.slots.append((raw_sl as Dictionary).duplicate(true))

	# Часы.
	var clk: Dictionary = d.get("clock", {}) as Dictionary
	if world.clock == null:
		world.clock = GameClock.new()
	world.clock.speed = float(clk.get("speed", 1.0))
	world.clock.paused = bool(clk.get("paused", false))
	world.clock.last_speed = float(clk.get("last_speed", world.clock.speed))

	# ГПСЧ систем.
	var rngs: Dictionary = d.get("system_rngs", {}) as Dictionary
	for rname: Variant in rngs.keys():
		var r: DetRng = DetRng.new(int(rngs[rname]))
		r.set_state(int(rngs[rname]))
		world.system_rngs[String(rname)] = r
	world.state_hashes = (d.get("state_hashes", {}) as Dictionary).duplicate(true)

	# Очередь команд.
	world.command_queue.clear()
	for raw_cmd: Variant in (d.get("command_queue", []) as Array):
		if raw_cmd is Dictionary:
			world.command_queue.add(Command.from_dict(raw_cmd as Dictionary))

	# Журнал решений (не входит в state_hash; восстанавливаем через публичный add).
	world.decision_log.clear()
	for raw_e: Variant in (d.get("decision_log", []) as Array):
		if raw_e is Dictionary:
			var e: Dictionary = raw_e as Dictionary
			world.decision_log.add(int(e.get("tick", 0)), int(e.get("unit", 0)), String(e.get("kind", "")), String(e.get("reason", "")))
	# v17: туман войны — после загрузки пересчитываем текущую видимость (visible_by) по
	# юнитам/колониям/зданиям; explored_by/explored восстановлены из сейва (старые сейвы — пусто).
	var vis_pids: Array[int] = []
	for pid: int in world.player_ids:
		if not vis_pids.has(pid):
			vis_pids.append(pid)
	for ckey: Variant in world.colonies.keys():
		var col: Colony = world.colonies[ckey] as Colony
		if col != null and not vis_pids.has(col.owner):
			vis_pids.append(col.owner)
	for ukey: Variant in world.units.keys():
		var vu: Unit = world.units[ukey] as Unit
		if vu != null and not vis_pids.has(vu.owner):
			vis_pids.append(vu.owner)
	vis_pids.sort()
	for pid2: int in vis_pids:
		world.update_visibility(pid2)
	return world


static func _planet_from_dict(pd: Dictionary) -> Planet:
	var planet: Planet = Planet.new()
	planet.seed_value = int(pd.get("seed_value", 0))
	planet.columns = int(pd.get("columns", 0))
	planet.rows = int(pd.get("rows", 0))
	planet.width = int(pd.get("width", 0))
	planet.height = int(pd.get("height", 0))
	planet.capital_sector_id = int(pd.get("capital_sector_id", -1))
	planet.capital_cell = _to_v2(pd.get("capital_cell", [0, 0]))
	planet.sectors.clear()
	for raw_s: Variant in (pd.get("sectors", []) as Array):
		if not (raw_s is Dictionary):
			continue
		var sd: Dictionary = raw_s as Dictionary
		var s: Sector = Sector.new()
		s.id = int(sd.get("id", 0))
		s.grid_pos = _to_v2(sd.get("grid_pos", [0, 0]))
		s.hex_pos = _to_v2(sd.get("hex_pos", [0, 0]))
		s.biome = String(sd.get("biome", "plains"))
		s.width = int(sd.get("width", 0))
		s.height = int(sd.get("height", 0))
		s.threat = float(sd.get("threat", 0.0))
		s.base_resources = (sd.get("base_resources", {}) as Dictionary).duplicate(true)
		s.is_capital = bool(sd.get("is_capital", false))
		s.owner = int(sd.get("owner", 0))
		s.neighbors.clear()
		for raw_n: Variant in (sd.get("neighbors", []) as Array):
			s.neighbors.append(int(raw_n))
		s.cells.clear()
		for raw_cell: Variant in (sd.get("cells", []) as Array):
			if not (raw_cell is Dictionary):
				continue
			var cd: Dictionary = raw_cell as Dictionary
			var c: SectorCell = SectorCell.new()
			c.x = int(cd.get("x", 0))
			c.y = int(cd.get("y", 0))
			c.terrain = String(cd.get("terrain", "land"))
			c.height = int(cd.get("height", 0))
			c.passable = bool(cd.get("passable", true))
			c.resource = String(cd.get("resource", ""))
			c.amount = float(cd.get("amount", 0.0))
			c.max_amount = float(cd.get("max_amount", 0.0))
			c.weight = float(cd.get("weight", 1.0))
			c.occupant_id = int(cd.get("occupant_id", 0))
			c.occupant_kind = String(cd.get("occupant_kind", ""))
			c.entry_blocked = bool(cd.get("entry_blocked", false))
			c.unit_ids.clear()
			for raw_uid: Variant in (cd.get("unit_ids", []) as Array):
				c.unit_ids.append(int(raw_uid))
			c.explored_by.clear()
			for raw_eid: Variant in (cd.get("explored_by", []) as Array):
				c.explored_by.append(int(raw_eid))
			c.visible_by.clear()
			for raw_vid: Variant in (cd.get("visible_by", []) as Array):
				c.visible_by.append(int(raw_vid))
			c.dropped_items.clear()
			for raw_item: Variant in (cd.get("dropped_items", []) as Array):
				c.dropped_items.append(String(raw_item))
			s.cells.append(c)
		s.dens.clear()
		for raw_den: Variant in (sd.get("dens", []) as Array):
			if raw_den is Dictionary:
				var den: Dictionary = (raw_den as Dictionary).duplicate(true)
				den["cell"] = _to_v2(den.get("cell", Vector2i(-1, -1)), Vector2i(-1, -1))
				s.dens.append(den)
		planet.sectors.append(s)
	return planet
