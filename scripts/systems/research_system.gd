class_name ResearchSystem
extends SimSystem
## Исследования (этап 5, раздел 3 шаг 9 и раздел 4.6).
##  - дерево технологий у каждого игрока своё (tech_tree.json -> shared: false);
##  - ОЧЕРЕДЬ исследований (WC3-style): world.research_queue[player] = [tech_id, ...];
##    [0] — активная технология, остальные ждут; прогресс активной хранится в
##    world.research[player][tech_id] (секунды);
##  - работает, если у игрока есть готовый research_center с работником (ORDER_PRODUCE рядом,
##    навык intellectual достаточен). Очки research больше НЕ нужны: стоимость технологии —
##    материалы из tech_tree.json, они списываются командой START_RESEARCH при постановке
##    в очередь; отмена возвращает материалы (CommandProcessor.CANCEL_RESEARCH);
##  - скорость прогресса = research_rate здания (сек/сек) * число работников;
##  - итоговая скорость умножается на TechnologyEffects.research_speed_mult
##    (технологии «Письменность» ×1.25 и «Инженерия» ×1.15);
##  - когда прогресс >= time: технология открыта (unlock_tech), удаляется из очереди,
##    следующая становится активной и стартует с прогресса 0 автоматически.

var _data: GameData = null


func _init(data: GameData) -> void:
	_data = data


func system_name() -> String:
	return "research"


func tick(world: WorldState, dt: float) -> void:
	var players: Array = world.research.keys()
	for qkey: Variant in world.research_queue.keys():
		if not players.has(qkey):
			players.append(qkey)
	players.sort()
	for key: Variant in players:
		var pid: int = int(key)
		_tick_player(world, pid, dt)


func _tick_player(world: WorldState, player_id: int, dt: float) -> void:
	var tech_id: String = world.active_research(player_id)
	if tech_id == "":
		return
	var entry: Dictionary = _data.tech_entry(tech_id)
	if entry.is_empty():
		return
	var rate: float = _research_rate(world, player_id) * dt
	if rate <= 0.0:
		return
	var progress: float = world.research_progress(player_id, tech_id) + rate
	var need: float = maxf(float(entry.get("time", 1.0)), 0.001)
	if progress >= need:
		# unlock_tech сам убирает технологию из очереди и обнуляет прогресс следующей:
		# на следующем тике _tick_player возьмёт новую active_research.
		world.unlock_tech(tech_id, player_id)
	else:
		world.set_research_progress(player_id, tech_id, progress)


## Суммарная скорость исследований игрока: research_rate зданий с работниками,
## умноженная на бонус изученных технологий (research_speed_mult).
func _research_rate(world: WorldState, player_id: int) -> float:
	var total: float = 0.0
	for c: Colony in world.colonies_of(player_id):
		for b: Building in c.buildings:
			if not b.complete:
				continue
			var entry: Dictionary = _data.building_entry(b.type_id)
			var rate: float = float(entry.get("research_rate", 0.0))
			if rate <= 0.0:
				continue
			var wr: Dictionary = _data.building_work_requires(b.type_id)
			var skill: String = data_requires_skill(wr)
			var workers: float = 0.0
			for u: Unit in _workers_at(world, b, player_id):
				if skill != "" and _data.requires_failure(wr, u.skill_level(skill)) != "":
					continue
				# Трейт «Книжный червь» и т.п.: индивидуальный множитель исследователя.
				workers += u.trait_research_mult(_data)
			if workers > 0.0:
				total += rate * workers
	return total * TechnologyEffects.research_speed_mult(world, player_id, _data)


## Этап C: учитываются только работники, реально назначенные на это здание
## (ORDER_PRODUCE с order_task_id == b.id), стоящие рядом, той же фракции.
## Раньше считались любые юниты рядом — даже спящие или отдыхающие, и наука шла без труда.
func _workers_at(world: WorldState, b: Building, owner_id: int = -1) -> Array[Unit]:
	var out: Array[Unit] = []
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = world.units[key] as Unit
		if u == null:
			continue
		if u.order_kind != Unit.ORDER_PRODUCE or u.order_task_id != b.id:
			continue
		if owner_id >= 0 and u.owner != owner_id:
			continue
		var beside: bool = maxi(absi(u.cell.x - b.cell.x), absi(u.cell.y - b.cell.y)) <= 1
		if u.sector_id == b.sector_id and beside:
			out.append(u)
	return out


func data_requires_skill(entry: Dictionary) -> String:
	return _data.requires_skill(entry)
