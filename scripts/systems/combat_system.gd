class_name CombatSystem
extends SimSystem
## v16: парные дуэли 1×1 (до 10×10) с раундами, кубиками, ротацией и резервом.
##
## Модель:
##  - бой идёт дуэлями (WorldState.duels: id -> Dictionary). У дуэли две стороны A/B;
##    A — та, чей юнит первым получил приказ атаки (ORDER_ATTACK / ORDER_ATTACK_MOVE),
##    B — цель и её отряд/соседи. Участники: отряд целиком (в зоне боя) или одиночки
##    в той же/соседней клетке (радиус engagement_radius).
##  - пары позиционные: active_a[i] против active_b[i], где P = min(живых A, живых B, 10).
##    Остальные живые участники — резерв. 10 против 5 => 5 пар + 5 резервов у A;
##    5 против 10 => 5 пар + 5 резервов у B.
##  - раунд каждые combat.round_ticks тиков (по умолчанию 10 = 1 с при 10 тиках/с);
##    первый раунд — на тике формирования дуэли.
##  - В начале раунда: если HP активного < rotation_hp_ratio (20%) и в резерве есть
##    СВЕЖИЙ союзник (HP >= 20%), они меняются местами (активный уходит в резерв).
##    "Меняется на союзного" = замена союзником, НЕ переход на сторону врага.
##    Если свежего резерва нет — юнит продолжает бой.
##  - В раунде каждая пара бьётся: обе стороны бросают d20 на попадание (натуральные
##    20 — критический удар, 1 — промах), при попадании d6 на урон.
##    Формула: d20 + accuracy >= hit_dc + evasion; урон = (stats.damage + d6) * (крит ? crit_multiplier : 1),
##    затем * (1 - сопротивление типу урона цели), затем - armor * armor_absorb, но не меньше min_damage.
##    Броски идут через world.rng_for_system("combat") (DetRng), входят в сейв/сеть.
##  - После раунда мёртвые удаляются из мира (дроп экипировки, чистка отряда) и ростеров;
##    пары/активные/резерв пересобираются детерминированно (fill_duel_views).
##  - in_combat = true у всех участников дуэли (включая резерв) на время боя.
##  - Опыт навыка боя (melee/shooting) = xp_per_damage * нанесённый урон.
##  - Животные — не Unit: охота остаётся в WildlifeSystem, CombatSystem их не трогает.
##
## Наблюдаемость (не входит в state_hash): last_round, last_log, last_hits,
## duel_summary(world), get_pair_info(world, squad_or_id).

var _data: GameData = null
## Статистика для отладочных тестов: число попаданий в последнем тике.
var last_hits: int = 0
## События последнего тика: duel_start / rotation / attack (броски, урон) / death / duel_end.
var last_log: Array[Dictionary] = []
## Сводка последнего тика: {tick, events, rotations, deaths, resolved}.
var last_round: Dictionary = {}


func _init(data: GameData = null) -> void:
	_data = data


func system_name() -> String:
	return "combat"


func tick(world: WorldState, _dt: float) -> void:
	last_hits = 0
	last_log.clear()
	var rotations: Array = []
	var deaths: Array = []
	var resolved: Array = []
	last_round = {
		"tick": world.tick if world != null else 0,
		"events": last_log,
		"rotations": rotations,
		"deaths": deaths,
		"resolved": resolved,
	}
	if world == null:
		return
	# Флаг «в бою» пересчитывается каждый тик (кроме участников текущих дуэлей).
	for key: Variant in world.units.keys():
		var u0: Unit = world.units[key] as Unit
		if u0 != null:
			u0.in_combat = false
	for key2: Variant in world.squads.keys():
		var s0: Squad = world.squads[key2] as Squad
		if s0 != null:
			s0.in_combat = false
	if _data == null:
		return
	var cfg: Dictionary = _data.combat_cfg()
	_validate_attack_orders(world, cfg)
	_prune_duels(world)
	_reinforce_duels(world, cfg)
	_form_new_duels(world, cfg)
	# Раунды, срок которых наступил (детерминированный порядок по id дуэли).
	var dids: Array = world.duels.keys()
	dids.sort()
	for key3: Variant in dids:
		var duel: Dictionary = world.duels.get(key3, {}) as Dictionary
		if duel.is_empty():
			continue
		if world.tick >= int(duel.get("next_round_tick", world.tick)):
			_resolve_round(world, duel, cfg, rotations, deaths, resolved)
	_prune_duels(world)
	_validate_attack_orders(world, cfg)
	_mark_in_combat(world)
	world.refresh_all_squad_orders()


# ---------------------------------------------------------------- Флаги и приказы

func _mark_in_combat(world: WorldState) -> void:
	var dids: Array = world.duels.keys()
	dids.sort()
	for key: Variant in dids:
		var duel: Dictionary = world.duels.get(key, {}) as Dictionary
		if duel.is_empty():
			continue
		for raw: Variant in (duel.get("order_a", []) as Array):
			var ua: Unit = world.units.get(int(raw), null) as Unit
			if ua != null:
				ua.in_combat = true
		for raw2: Variant in (duel.get("order_b", []) as Array):
			var ub: Unit = world.units.get(int(raw2), null) as Unit
			if ub != null:
				ub.in_combat = true
	# Отряд в бою, если хотя бы один его участник (включая резерв) — в дуэли.
	for key2: Variant in world.squads.keys():
		var s: Squad = world.squads.get(key2, null) as Squad
		if s == null:
			continue
		for raw_m: Variant in s.member_ids:
			var m: Unit = world.units.get(int(raw_m), null) as Unit
			if m != null and m.in_combat:
				s.in_combat = true
				break


## Снять приказы ORDER_ATTACK с несуществующей/мёртвой/своей целью.
## Участников живой дуэли не трогаем: бой продолжается по ростеру дуэли, пока сторона не падёт.
func _validate_attack_orders(world: WorldState, _cfg: Dictionary) -> void:
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = world.units.get(key, null) as Unit
		if u == null or u.is_dead() or u.order_kind != Unit.ORDER_ATTACK:
			continue
		var t: Unit = world.units.get(u.order_task_id, null) as Unit
		if t != null and not t.is_dead() and t.owner != u.owner:
			continue
		if _duel_id_of_unit(world, u.id) != 0:
			continue
		u.order_kind = Unit.ORDER_NONE
		u.order_task_id = 0
		u.order_cell = Vector2i(-1, -1)


# ---------------------------------------------------------------- Геометрия боя

func _chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


## Расстояние для ближней атаки: в одном секторе — Чебышёв; через границу соседних
## секторов — мировое осевое расстояние (как в этапе G). -1 — недостижимо.
func _reach_distance(world: WorldState, a: Unit, b: Unit) -> int:
	if a.sector_id == b.sector_id:
		return _chebyshev(a.cell, b.cell)
	var sec: Sector = world.get_sector(a.sector_id)
	if sec == null or not sec.neighbors.has(b.sector_id):
		return -1
	return WorldCoords.axial_distance(world.planet, a.sector_id, a.cell, b.sector_id, b.cell)


## Ближайший враг в радиусе reach (для ORDER_ATTACK_MOVE). Детерминированно: (расстояние, id).
func _enemy_in_reach(world: WorldState, u: Unit, reach: float) -> Unit:
	var best: Unit = null
	var best_d: float = 1e18
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var other: Unit = world.units.get(key, null) as Unit
		if other == null or other == u or other.is_dead() or other.owner == u.owner:
			continue
		var d: float = -1.0
		if other.sector_id == u.sector_id:
			d = float(_chebyshev(other.cell, u.cell))
		else:
			var cur: Sector = world.get_sector(u.sector_id)
			if cur == null or not cur.neighbors.has(other.sector_id):
				continue
			d = float(WorldCoords.axial_distance(world.planet, u.sector_id, u.cell, other.sector_id, other.cell))
		if d >= 0.0 and d <= reach and d < best_d:
			best = other
			best_d = d
	return best


func _engagement_radius(cfg: Dictionary) -> int:
	return maxi(0, int(cfg.get("engagement_radius", 1)))


# ---------------------------------------------------------------- Дуэли: поиск, чистка, усиление

func _duel_id_of_unit(world: WorldState, unit_id: int) -> int:
	var keys: Array = world.duels.keys()
	keys.sort()
	for key: Variant in keys:
		var duel: Dictionary = world.duels.get(key, {}) as Dictionary
		if duel.is_empty():
			continue
		if (duel.get("order_a", []) as Array).has(unit_id) or (duel.get("order_b", []) as Array).has(unit_id):
			return int(key)
	return 0


## Убрать мёртвых/пропавших из ростеров; пустую сторону — завершить дуэль.
func _prune_duels(world: WorldState) -> void:
	var keys: Array = world.duels.keys()
	keys.sort()
	for key: Variant in keys:
		var raw: Variant = world.duels.get(key)
		if not (raw is Dictionary):
			world.duels.erase(key)
			continue
		var duel: Dictionary = raw as Dictionary
		var oa: Array[int] = []
		for raw_a: Variant in (duel.get("order_a", []) as Array):
			var uid: int = int(raw_a)
			var u: Unit = world.units.get(uid, null) as Unit
			if u != null and not u.is_dead() and u.owner == int(duel.get("owner_a", -1)) and not oa.has(uid):
				oa.append(uid)
		var ob: Array[int] = []
		for raw_b: Variant in (duel.get("order_b", []) as Array):
			var uid2: int = int(raw_b)
			var u2: Unit = world.units.get(uid2, null) as Unit
			if u2 != null and not u2.is_dead() and u2.owner == int(duel.get("owner_b", -1)) and not ob.has(uid2):
				ob.append(uid2)
		if oa.is_empty() or ob.is_empty():
			last_log.append({"type": "duel_end", "duel_id": int(duel.get("id", int(key))), "tick": world.tick,
				"round": int(duel.get("round", 0))})
			world.duels.erase(key)
			continue
		duel["order_a"] = oa
		duel["order_b"] = ob
		world.fill_duel_views(duel)
		world.duels[key] = duel


## Подтянуть подошедших союзников к уже идущим дуэлям.
func _reinforce_duels(world: WorldState, cfg: Dictionary) -> void:
	var keys: Array = world.duels.keys()
	keys.sort()
	for key: Variant in keys:
		var duel: Dictionary = world.duels.get(key, {}) as Dictionary
		if duel.is_empty():
			continue
		_reinforce_side(world, duel, "a", cfg)
		_reinforce_side(world, duel, "b", cfg)


func _reinforce_side(world: WorldState, duel: Dictionary, side: String, cfg: Dictionary) -> void:
	var order_key: String = "order_a" if side == "a" else "order_b"
	var order: Array = duel.get(order_key, []) as Array
	if order.is_empty() or order.size() >= 10:
		return
	var anchor: Unit = world.units.get(int(order[0]), null) as Unit
	if anchor == null or anchor.is_dead():
		return
	var owner_id: int = int(duel.get("owner_" + side, -1))
	var radius: int = _engagement_radius(cfg)
	var squad_id: int = int(duel.get("squad_" + side, 0))
	var candidates: Array[Unit] = []
	if squad_id != 0 and anchor.squad_id == squad_id:
		var sq: Squad = world.get_squad(squad_id)
		if sq != null and sq.owner == owner_id and sq.sector_id == anchor.sector_id:
			for m: Unit in world.squad_members(sq):
				if m.id == anchor.id or m.owner != owner_id or m.sector_id != anchor.sector_id:
					continue
				if _duel_id_of_unit(world, m.id) != 0:
					continue
				if _chebyshev(m.cell, anchor.cell) <= radius:
					candidates.append(m)
	else:
		var ids: Array = world.units.keys()
		ids.sort()
		for key: Variant in ids:
			var m2: Unit = world.units.get(key, null) as Unit
			if m2 == null or m2.id == anchor.id or m2.is_dead():
				continue
			if m2.owner != owner_id or m2.sector_id != anchor.sector_id or m2.squad_id != 0:
				continue
			if _duel_id_of_unit(world, m2.id) != 0:
				continue
			if _chebyshev(m2.cell, anchor.cell) <= radius:
				candidates.append(m2)
	candidates.sort_custom(func(a: Unit, b: Unit) -> bool: return a.id < b.id)
	for c: Unit in candidates:
		if order.size() >= 10:
			break
		if not order.has(c.id):
			order.append(c.id)
	duel[order_key] = order
	world.fill_duel_views(duel)


# ---------------------------------------------------------------- Формирование новых дуэлей

func _form_new_duels(world: WorldState, cfg: Dictionary) -> void:
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = world.units.get(key, null) as Unit
		if u == null or u.is_dead():
			continue
		var is_attack: bool = u.order_kind == Unit.ORDER_ATTACK
		var is_attack_move: bool = u.order_kind == Unit.ORDER_ATTACK_MOVE
		if not is_attack and not is_attack_move:
			continue
		if _duel_id_of_unit(world, u.id) != 0:
			continue
		var target: Unit = null
		if is_attack:
			target = world.units.get(u.order_task_id, null) as Unit
			if target == null or target.is_dead() or target.owner == u.owner:
				continue
			var reach: int = maxi(1, int(ceil(float(cfg.get("range_melee", 1.0)))))
			var rd: int = _reach_distance(world, u, target)
			if rd < 0 or rd > reach:
				continue
		else:
			target = _enemy_in_reach(world, u, float(cfg.get("attack_move_range", 1.0)))
			if target == null:
				continue
		# Цель уже в дуэли? Присоединяемся к стороне своего владельца.
		var existing_id: int = _duel_id_of_unit(world, target.id)
		if existing_id != 0:
			var target_duel: Dictionary = world.duels.get(existing_id, {}) as Dictionary
			if not target_duel.is_empty():
				var joined: bool = false
				if int(target_duel.get("owner_a", 0)) == u.owner and not (target_duel.get("order_a", []) as Array).has(u.id):
					(target_duel["order_a"] as Array).append(u.id)
					joined = true
				elif int(target_duel.get("owner_b", 0)) == u.owner and not (target_duel.get("order_b", []) as Array).has(u.id):
					(target_duel["order_b"] as Array).append(u.id)
					joined = true
				if joined:
					world.fill_duel_views(target_duel)
				continue
		var side_a: Array[int] = _attack_side(world, u, cfg)
		var side_b: Array[int] = _defense_side(world, target, cfg)
		if side_a.is_empty() or side_b.is_empty():
			continue
		_create_duel(world, u, target, side_a, side_b)


## Сторона атакующего: его отряд (живые участники в зоне боя) или одиночки рядом с ним.
func _attack_side(world: WorldState, u: Unit, cfg: Dictionary) -> Array[int]:
	if u.squad_id != 0:
		var sq: Squad = world.get_squad(u.squad_id)
		if sq != null and sq.owner == u.owner and sq.sector_id == u.sector_id:
			return _squad_side(world, sq, u, cfg)
	return _adhoc_side(world, u, cfg)


## Сторона цели: её отряд или цель + союзники-одиночки в той же/соседней клетке.
func _defense_side(world: WorldState, target: Unit, cfg: Dictionary) -> Array[int]:
	if target.squad_id != 0:
		var sq: Squad = world.get_squad(target.squad_id)
		if sq != null and sq.owner == target.owner and sq.sector_id == target.sector_id:
			return _squad_side(world, sq, target, cfg)
	return _adhoc_side(world, target, cfg)


## Все живые участники отряда в радиусе engagement_radius от якоря (якорь — первым).
## Остальные участники отряда подтягиваются и вступают через _reinforce_duels.
func _squad_side(world: WorldState, sq: Squad, anchor: Unit, cfg: Dictionary) -> Array[int]:
	var out: Array[int] = [anchor.id]
	var radius: int = _engagement_radius(cfg)
	var others: Array[Unit] = []
	for m: Unit in world.squad_members(sq):
		if m.id == anchor.id or m.sector_id != anchor.sector_id:
			continue
		if _duel_id_of_unit(world, m.id) != 0:
			continue
		if _chebyshev(m.cell, anchor.cell) <= radius:
			others.append(m)
	others.sort_custom(func(a: Unit, b: Unit) -> bool: return a.id < b.id)
	for m2: Unit in others:
		if out.size() >= 10:
			break
		out.append(m2.id)
	return out


## Одиночки: якорь + союзники без отряда в той же/соседней клетке (радиус боя).
func _adhoc_side(world: WorldState, anchor: Unit, cfg: Dictionary) -> Array[int]:
	var out: Array[int] = [anchor.id]
	if anchor.squad_id != 0:
		return out  # отряд не смешиваем с одиночками
	var radius: int = _engagement_radius(cfg)
	var others: Array[Unit] = []
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var m: Unit = world.units.get(key, null) as Unit
		if m == null or m.id == anchor.id or m.is_dead():
			continue
		if m.owner != anchor.owner or m.sector_id != anchor.sector_id or m.squad_id != 0:
			continue
		if _duel_id_of_unit(world, m.id) != 0:
			continue
		if _chebyshev(m.cell, anchor.cell) <= radius:
			others.append(m)
	for m2: Unit in others:
		if out.size() >= 10:
			break
		out.append(m2.id)
	return out


func _create_duel(world: WorldState, u: Unit, target: Unit, side_a: Array[int], side_b: Array[int]) -> Dictionary:
	var did: int = world.next_duel_id
	world.next_duel_id += 1
	var duel: Dictionary = {
		"id": did,
		"sector_id": u.sector_id,
		"owner_a": u.owner,
		"owner_b": target.owner,
		"squad_a": u.squad_id,
		"squad_b": target.squad_id,
		"order_a": side_a,
		"order_b": side_b,
		"round": 0,
		"next_round_tick": world.tick,
		"started_tick": world.tick,
	}
	world.fill_duel_views(duel)
	world.duels[did] = duel
	last_log.append({
		"type": "duel_start", "duel_id": did, "tick": world.tick,
		"side_a": side_a.duplicate(), "side_b": side_b.duplicate(),
		"squad_a": int(duel["squad_a"]), "squad_b": int(duel["squad_b"]),
	})
	return duel


# ---------------------------------------------------------------- Раунд: ротация, броски, урон

func _resolve_round(world: WorldState, duel: Dictionary, cfg: Dictionary, rotations: Array, deaths: Array, resolved: Array) -> void:
	var did: int = int(duel.get("id", 0))
	var round_no: int = int(duel.get("round", 0)) + 1
	var max_pairs: int = clampi(int(cfg.get("max_pairs", 10)), 1, 10)
	var ratio: float = float(cfg.get("rotation_hp_ratio", 0.2))
	var rng: DetRng = world.rng_for_system("combat")
	resolved.append(did)
	# 1) Ротация: активный с HP < 20% уступает место свежему союзнику из резерва.
	var p_now: int = mini(mini((duel.get("order_a", []) as Array).size(), (duel.get("order_b", []) as Array).size()), max_pairs)
	for side: String in ["a", "b"]:
		var order_key: String = "order_a" if side == "a" else "order_b"
		var order: Array = duel.get(order_key, []) as Array
		for i: int in range(p_now):
			if i >= order.size():
				break
			var cur_id: int = int(order[i])
			var cu: Unit = world.units.get(cur_id, null) as Unit
			if cu == null or cu.is_dead():
				continue
			if cu.hp >= cu.max_hp * ratio:
				continue
			var swap_j: int = -1
			for j: int in range(p_now, order.size()):
				var cand: Unit = world.units.get(int(order[j]), null) as Unit
				if cand != null and not cand.is_dead() and cand.hp >= cand.max_hp * ratio:
					swap_j = j
					break
			if swap_j < 0:
				continue  # свежего резерва нет — продолжаем бой
			var fresh_id: int = int(order[swap_j])
			order[i] = fresh_id
			order[swap_j] = cur_id
			var ev: Dictionary = {
				"type": "rotation", "duel_id": did, "round": round_no, "tick": world.tick,
				"side": side, "out": cur_id, "in": fresh_id, "pair_index": i,
			}
			rotations.append(ev)
			last_log.append(ev)
	# 2) Пары и броски. Оба удара пары бросаются по состоянию на начало раунда.
	var p: int = mini(mini((duel.get("order_a", []) as Array).size(), (duel.get("order_b", []) as Array).size()), max_pairs)
	var attacks: Array[Dictionary] = []
	for i: int in range(p):
		var a_id: int = int((duel["order_a"] as Array)[i])
		var b_id: int = int((duel["order_b"] as Array)[i])
		var a: Unit = world.units.get(a_id, null) as Unit
		var b: Unit = world.units.get(b_id, null) as Unit
		if a == null or b == null or a.is_dead() or b.is_dead():
			continue
		attacks.append(_roll_attack(world, a, b, cfg, rng, round_no, did, i))
		attacks.append(_roll_attack(world, b, a, cfg, rng, round_no, did, i))
	# 3) Применяем урон (одновременно: оба удара раунда уже определены).
	var dead_ids: Array[int] = []
	var death_events: Array[Dictionary] = []
	for atk: Dictionary in attacks:
		var target: Unit = world.units.get(int(atk.get("target", 0)), null) as Unit
		if target == null or target.is_dead():
			atk["applied"] = false
			continue
		var dmg: float = float(atk.get("damage", 0.0))
		atk["hp_before"] = target.hp
		target.hp = maxf(target.hp - dmg, 0.0)
		atk["hp_after"] = target.hp
		atk["applied"] = true
		atk["killed"] = target.hp <= 0.0
		if bool(atk.get("hit", false)):
			last_hits += 1
		var attacker: Unit = world.units.get(int(atk.get("attacker", 0)), null) as Unit
		if attacker != null and dmg > 0.0:
			var skill: String = String(atk.get("skill", "melee"))
			if skill != "":
				attacker.add_skill_xp(skill, dmg * float(cfg.get("xp_per_damage", 1.0)), _data)
		if target.hp <= 0.0 and not dead_ids.has(target.id):
			dead_ids.append(target.id)
	# 4) Смерти: удаляем из мира (дроп экипировки, чистка отряда), затем из ростеров.
	for dead_id: int in dead_ids:
		var du: Unit = world.units.get(dead_id, null) as Unit
		if du == null:
			continue
		var dev: Dictionary = {
			"type": "death", "duel_id": did, "round": round_no, "tick": world.tick,
			"unit": dead_id, "owner": du.owner, "sector_id": du.sector_id, "cell": [du.cell.x, du.cell.y],
		}
		death_events.append(dev)
		deaths.append(dev)
		world.remove_unit(du)
	var oa: Array[int] = []
	for raw_a2: Variant in (duel.get("order_a", []) as Array):
		var ua: Unit = world.units.get(int(raw_a2), null) as Unit
		if ua != null and not ua.is_dead():
			oa.append(int(raw_a2))
	var ob: Array[int] = []
	for raw_b2: Variant in (duel.get("order_b", []) as Array):
		var ub: Unit = world.units.get(int(raw_b2), null) as Unit
		if ub != null and not ub.is_dead():
			ob.append(int(raw_b2))
	duel["order_a"] = oa
	duel["order_b"] = ob
	duel["round"] = round_no
	duel["next_round_tick"] = world.tick + maxi(1, int(cfg.get("round_ticks", 10)))
	world.fill_duel_views(duel)
	# 5) Лог: броски/урон, затем смерти.
	for atk2: Dictionary in attacks:
		atk2["type"] = "attack"
		atk2["round"] = round_no
		atk2["tick"] = world.tick
		last_log.append(atk2)
	for dev2: Dictionary in death_events:
		last_log.append(dev2)


## Один бросок атаки: d20 на попадание (20 — крит, 1 — промах), d6 на урон.
## Возвращает словарь-событие (без применения урона).
func _roll_attack(world: WorldState, attacker: Unit, target: Unit, cfg: Dictionary, rng: DetRng, round_no: int, duel_id: int, pair_index: int) -> Dictionary:
	var dice_sides: int = maxi(2, int(cfg.get("dice_sides", 20)))
	var miss_face: int = clampi(int(cfg.get("miss_face", 1)), 1, dice_sides)
	var crit_face: int = clampi(int(cfg.get("crit_face", dice_sides)), 1, dice_sides)
	var atk_stats: Dictionary = attacker.stats(_data, world)
	var def_stats: Dictionary = target.stats(_data, world)
	var roll: int = rng.randi_range(1, dice_sides)
	var accuracy: float = float(atk_stats.get("accuracy", 0.0))
	var dc: float = float(cfg.get("hit_dc", 10)) + float(def_stats.get("evasion", 0.0))
	var hit: bool = false
	var crit: bool = false
	if roll == crit_face:
		hit = true
		crit = true
	elif roll != miss_face and float(roll) + accuracy >= dc:
		hit = true
	var dtype: String = String(atk_stats.get("damage_type", "blunt"))
	var resist: float = clampf(float((def_stats.get("resistances", {}) as Dictionary).get(dtype, 0.0)), 0.0, 0.99)
	var dmg_die: int = 0
	var raw: float = 0.0
	var damage: float = 0.0
	if hit:
		dmg_die = rng.randi_range(1, maxi(1, int(cfg.get("damage_dice", 6))))
		raw = calc_raw(atk_stats, cfg, dmg_die, crit)
		damage = calc_damage(atk_stats, def_stats, cfg, dmg_die, crit)
	return {
		"tick": world.tick, "round": round_no, "duel_id": duel_id, "pair": pair_index,
		"attacker": attacker.id, "target": target.id,
		"skill": String(atk_stats.get("damage_skill", "melee")),
		"damage_type": dtype, "dice_sides": dice_sides, "roll": roll,
		"accuracy": accuracy, "dc": dc, "hit": hit, "crit": crit,
		"damage_die": dmg_die, "raw": raw, "resist": resist,
		"armor": float(def_stats.get("armor", 0.0)), "damage": damage,
	}


## Сырой урон удара до резиста/брони: (stats.damage + d6) * (крит ? crit_multiplier : 1).
static func calc_raw(atk_stats: Dictionary, cfg: Dictionary, damage_die: int, crit: bool) -> float:
	var base: float = float(atk_stats.get("damage", 0.0)) + float(damage_die)
	if crit:
		base *= float(cfg.get("crit_multiplier", 2.0))
	return maxf(base, 0.0)


## Итоговый урон удара: сырой урон -> сопротивление типу -> броня -> минимум min_damage.
## Чистая функция (для тестов/подсказок HUD): не бросает кубики и не меняет мир.
static func calc_damage(atk_stats: Dictionary, def_stats: Dictionary, cfg: Dictionary, damage_die: int, crit: bool) -> float:
	var raw: float = calc_raw(atk_stats, cfg, damage_die, crit)
	if raw <= 0.0:
		return 0.0
	var dtype: String = String(atk_stats.get("damage_type", "blunt"))
	var resist: float = clampf(float((def_stats.get("resistances", {}) as Dictionary).get(dtype, 0.0)), 0.0, 0.99)
	var after_resist: float = raw * (1.0 - resist)
	var armor: float = maxf(float(def_stats.get("armor", 0.0)), 0.0) * float(cfg.get("armor_absorb", 1.0))
	var final: float = maxf(after_resist - armor, float(cfg.get("min_damage", 1.0)))
	return snappedf(final, 0.01)


# ---------------------------------------------------------------- API для HUD

## Сводка всех живых дуэлей: [{id, sector_id, owner_a, owner_b, squad_a, squad_b, round,
##   pairs_count, pairs:[{a,b,a_hp,b_hp}], reserve_a, reserve_b, order_a, order_b}].
## Для строки HUD «Бой: N пар · резерв M»: pairs_count и reserve_a + reserve_b.
func duel_summary(world: WorldState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if world == null:
		return out
	var keys: Array = world.duels.keys()
	keys.sort()
	for key: Variant in keys:
		var duel: Dictionary = world.duels.get(key, {}) as Dictionary
		if duel.is_empty():
			continue
		var oa: Array = duel.get("order_a", []) as Array
		var ob: Array = duel.get("order_b", []) as Array
		var p: int = mini(mini(oa.size(), ob.size()), 10)
		var pairs: Array = []
		for i: int in range(p):
			var a: Unit = world.units.get(int(oa[i]), null) as Unit
			var b: Unit = world.units.get(int(ob[i]), null) as Unit
			pairs.append({
				"a": int(oa[i]), "b": int(ob[i]),
				"a_hp": a.hp if a != null else 0.0,
				"b_hp": b.hp if b != null else 0.0,
			})
		out.append({
			"id": int(duel.get("id", int(key))),
			"sector_id": int(duel.get("sector_id", -1)),
			"owner_a": int(duel.get("owner_a", 0)),
			"owner_b": int(duel.get("owner_b", 0)),
			"squad_a": int(duel.get("squad_a", 0)),
			"squad_b": int(duel.get("squad_b", 0)),
			"round": int(duel.get("round", 0)),
			"pairs_count": p,
			"pairs": pairs,
			"reserve_a": maxi(0, oa.size() - p),
			"reserve_b": maxi(0, ob.size() - p),
			"order_a": oa.duplicate(),
			"order_b": ob.duplicate(),
			"next_round_tick": int(duel.get("next_round_tick", 0)),
			"started_tick": int(duel.get("started_tick", 0)),
		})
	return out


## Информация о дуэли для отряда (Squad или squad_id): кто с кем, активные, резерв, враг.
## Если отряд не в бою — {"in_combat": false, ...}.
func get_pair_info(world: WorldState, squad_or_id: Variant) -> Dictionary:
	var empty: Dictionary = {
		"in_combat": false, "squad_id": 0, "duel_id": 0, "side": "",
		"pairs": [], "active": [], "reserve": [], "enemy_squad_id": 0, "enemy_owner": 0,
		"pairs_count": 0, "reserve_count": 0,
	}
	if world == null:
		return empty
	var sid: int = 0
	if squad_or_id is Squad:
		sid = (squad_or_id as Squad).id
	elif squad_or_id is int or squad_or_id is float:
		sid = int(squad_or_id)
	if sid <= 0:
		return empty
	empty["squad_id"] = sid
	var keys: Array = world.duels.keys()
	keys.sort()
	for key: Variant in keys:
		var duel: Dictionary = world.duels.get(key, {}) as Dictionary
		if duel.is_empty():
			continue
		var sa: int = int(duel.get("squad_a", 0))
		var sb: int = int(duel.get("squad_b", 0))
		if sa != sid and sb != sid:
			continue
		var side: String = "a" if sa == sid else "b"
		var own: Array = (duel.get("order_a", []) as Array) if side == "a" else (duel.get("order_b", []) as Array)
		var foe: Array = (duel.get("order_b", []) as Array) if side == "a" else (duel.get("order_a", []) as Array)
		var p: int = mini(mini((duel.get("order_a", []) as Array).size(), (duel.get("order_b", []) as Array).size()), 10)
		var pairs: Array = []
		for i: int in range(p):
			pairs.append({"a": int((duel["order_a"] as Array)[i]), "b": int((duel["order_b"] as Array)[i])})
		var active: Array = []
		for i2: int in range(mini(p, own.size())):
			active.append(int(own[i2]))
		var reserve: Array = []
		for j: int in range(p, own.size()):
			reserve.append(int(own[j]))
		return {
			"in_combat": true,
			"squad_id": sid,
			"duel_id": int(duel.get("id", int(key))),
			"side": side,
			"pairs": pairs,
			"active": active,
			"reserve": reserve,
			"enemy_squad_id": sb if side == "a" else sa,
			"enemy_owner": int(duel.get("owner_b", 0)) if side == "a" else int(duel.get("owner_a", 0)),
			"pairs_count": p,
			"reserve_count": reserve.size(),
			"foe_active": foe.slice(0, mini(p, foe.size())),
		}
	return empty
