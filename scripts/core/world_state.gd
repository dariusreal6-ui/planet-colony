class_name WorldState
extends RefCounted
## Полное состояние мира: планета, тик, юниты, колонии, склады, исследования по игрокам.
## Не зависит от узлов сцены: логика работает с этим объектом напрямую.
##
## Этап 5 (мультиплеер-заготовка):
##  - techs / research / production / запись склада хранятся ПО player_id (раздел 2.9);
##  - command_queue — очередь команд по тикам (раздел 2.2), входит в state_hash;
##  - state_hash() / player_state_hash(player) — хеш состояния (раздел 2.7);
##  - system_rngs — отдельный DetRng каждой системы (раздел 2.5).

var planet: Planet = null
var rng: DetRng = DetRng.new(1)
var tick: int = 0

## Юниты: id -> Unit.
var units: Dictionary = {}
var next_unit_id: int = 1
## v16: отряды: id -> Squad (см. scripts/core/squad.gd). Юнит состоит максимум в одном отряде.
var squads: Dictionary = {}
var next_squad_id: int = 1
## v16: активные парные дуэли: id -> Dictionary (см. CombatSystem). Входят в state_hash и сейв.
var duels: Dictionary = {}
var next_duel_id: int = 1
## v17: автосбор отряда. Сколько тиков подряд (при 10 тик/с) юниты должны простоять
## без дела в одной клетке, чтобы автоматически собраться в отряд: 5 с = 50 тиков.
const AUTO_SQUAD_TICKS: int = 50
## Этап В: случайный автосбор отряда после 5 с стоянки для мирных колонистов
## ОТКЛЮЧЁН. Отряд собирается только явно («Собрать отряд» / G). Флаг оставлен
## для боевых сценариев/тестов самой механики и не входит в state_hash/сейв.
var auto_squad_for_colonists: bool = false
## Событие последнего автосбора (наблюдаемость для HUD/логов; НЕ входит в state_hash и сейв):
## {squad_id, tick, sector_id, cell:[x,y], owner, member_ids:[...]}. Пусто до первого автосбора.
var last_auto_squad: Dictionary = {}
## Дикая природа: животные id -> {id, species, sector_id, cell: Vector2i, den_id,
## state, hp, max_hp, timer, hop_timer}. Норы живут в Sector.dens (генерируются с картой).
var animals: Dictionary = {}
var next_animal_id: int = 1
## true — стартовые зайцы уже выпущены из нор (первый тик WildlifeSystem).
var wildlife_initialized: bool = false

## Колонии: id -> Colony.
var colonies: Dictionary = {}
var next_colony_id: int = 1
## Задачи на работу: id -> WorkTask.
var work_tasks: Dictionary = {}
var next_task_id: int = 1
## Постройки: id -> Building (владелец — colony_id в самом здании).
var buildings: Dictionary = {}
var next_building_id: int = 1
## Склады поселений: id -> Stockpile (у колонии один склад; stock общий с Colony.stock).
var stockpiles: Dictionary = {}
var next_stockpile_id: int = 1

## Технологии: player_id -> {tech_id: true} (дерево у каждого игрока своё, shared = false).
var techs: Dictionary = {}
## Активные исследования: player_id -> {tech_id: progress_seconds} (очереди нет — допущение).
var research: Dictionary = {}
## Очередь исследований (WC3-style): player_id -> Array[String]; [0] — активная технология.
## Прогресс хранится в research[player_id][tech_id] только у активной; остальные ждут с 0.
## Очередь входит в player_state_hash/state_hash.
var research_queue: Dictionary = {}
## Очередь производства: player_id -> {building_id: {"recipe": recipe_id, "progress": float}}.
var production: Dictionary = {}

## Очередь команд по тикам (раздел 2.2).
var command_queue: CommandQueue = CommandQueue.new()
## Порядковый номер команд (seq): сквозной счётчик мира, входит в хеш состояния.
var next_command_seq: int = 1
## Хеши состояния по расписанию: tick -> hash (раздел 2.7).
var state_hashes: Dictionary = {}
## ГПСЧ систем: system_name -> DetRng (раздел 2.5).
var system_rngs: Dictionary = {}

## Этап 6 (глобальная карта): разведанные секторы по игроку: player_id -> {sector_id: true}.
## Заготовка тумана войны: видно только то, что открыто игроку.
var explored: Dictionary = {}
## Кулдаун грабежа: colony_id -> тик, до которого грабить нельзя (включительно).
var loot_cooldowns: Dictionary = {}
## Союзы (заготовка): player_id -> {other_player_id: true}. В этой версии не создаются.
var alliances: Dictionary = {}

## Игроки (id фракций): 1..N. Слоты из лобби задают порядок.
var player_ids: Array[int] = [1]
## Слоты лобби: [{index, player_id, faction, nickname}] (раздел 2.10).
var slots: Array[Dictionary] = []

## Игровые часы (скорость и пауза). ЧАСТЬ СОСТОЯНИЯ МИРА, а не отдельного экрана:
## темп игры общий для всех игроков, поэтому смена скорости — это команда TIME_CONTROL,
## которая меняет этот объект, а симуляция читает его же.
var clock: GameClock = GameClock.new()

## Журнал решений (этап 2, отладка): последние ≤ 50 записей «почему колонист так делает».
## НЕ входит в state_hash и не влияет на симуляцию — чисто отладочная подсказка.
var decision_log: DecisionLog = DecisionLog.new()


## Часы игры (общие для всех игроков).
func time_clock() -> GameClock:
	return clock


## Записать причину решения колониста в журнал отладки (не в state_hash).
func log_decision(unit: Unit, kind: String, reason: String) -> void:
	if unit == null or reason == "":
		return
	decision_log.add(tick, unit.id, kind, reason)


func get_sector(sector_id: int) -> Sector:
	if planet == null:
		return null
	return planet.get_sector(sector_id)


func get_colony(colony_id: int) -> Colony:
	return colonies.get(colony_id, null) as Colony


func get_building(building_id: int) -> Building:
	return buildings.get(building_id, null) as Building


func get_animal(animal_id: int) -> Dictionary:
	return animals.get(animal_id, {}) as Dictionary


func get_den(den_id: int) -> Dictionary:
	if planet == null:
		return {}
	var sids: Array = []
	for s: Sector in planet.sectors:
		sids.append(s.id)
	sids.sort()
	for sid: Variant in sids:
		var s: Sector = get_sector(int(sid))
		if s == null:
			continue
		for den: Dictionary in s.dens:
			if int(den.get("id", 0)) == den_id:
				return den
	return {}


## Норы сектора (пустой массив, если сектора нет).
func dens_in_sector(sector_id: int) -> Array[Dictionary]:
	var s: Sector = get_sector(sector_id)
	if s == null:
		return []
	return s.dens


## Животные сектора в детерминированном порядке id.
func animals_in_sector(sector_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids: Array = animals.keys()
	ids.sort()
	for key: Variant in ids:
		var a: Dictionary = animals[key] as Dictionary
		if int(a.get("sector_id", -1)) == sector_id:
			out.append(a)
	return out


## Животные в конкретной клетке сектора (по возрастанию id).
func animals_at(sector_id: int, cell: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a: Dictionary in animals_in_sector(sector_id):
		if a.get("cell", Vector2i(-1, -1)) == cell:
			out.append(a)
	return out


## Нора в клетке сектора ({} — нет).
func den_at(sector_id: int, cell: Vector2i) -> Dictionary:
	for den: Dictionary in dens_in_sector(sector_id):
		if den.get("cell", Vector2i(-1, -1)) == cell:
			return den
	return {}


func get_task(task_id: int) -> WorkTask:
	return work_tasks.get(task_id, null) as WorkTask


func get_stockpile(stockpile_id: int) -> Stockpile:
	return stockpiles.get(stockpile_id, null) as Stockpile


## Колонии фракции в порядке id (детерминированный обход).
func colonies_of(owner: int) -> Array[Colony]:
	var out: Array[Colony] = []
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.owner == owner:
			out.append(c)
	return out


## Колония, которой принадлежит клетка (та же секторная клетка центра колонии).
func colony_at(sector_id: int, cell: Vector2i) -> Colony:
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.sector_id == sector_id and c.cell == cell:
			return c
	return null


## Создать колонию в клетке сектора. Не проверяет валидность места — это делает команда.
## Вместе с колонией создаётся её склад (Stockpile) с player_id и общим stock.
func create_colony(owner: int, sector_id: int, cell: Vector2i) -> Colony:
	var c: Colony = Colony.new()
	c.id = next_colony_id
	next_colony_id += 1
	c.owner = owner
	c.sector_id = sector_id
	c.cell = cell
	c.founded_tick = tick
	c.name = "Поселение %d" % c.id
	colonies[c.id] = c
	var sp: Stockpile = Stockpile.new()
	sp.id = next_stockpile_id
	next_stockpile_id += 1
	sp.player_id = owner
	sp.colony_id = c.id
	sp.stock = c.stock  # один и тот же Dictionary
	stockpiles[sp.id] = sp
	c.stockpile_id = sp.id
	# v17: колония разведывает свой сектор и светит радиус 4 вокруг себя.
	mark_explored(owner, sector_id)
	update_visibility(owner)
	return c


## Склады игрока (по возрастанию id).
func stockpiles_of(player_id: int) -> Array[Stockpile]:
	var out: Array[Stockpile] = []
	var ids: Array = stockpiles.keys()
	ids.sort()
	for key: Variant in ids:
		var sp: Stockpile = stockpiles[key]
		if sp.player_id == player_id:
			out.append(sp)
	return out


## Сколько ресурса у игрока суммарно по всем его складам.
func player_stock_of(player_id: int, res_id: String) -> float:
	var sum: float = 0.0
	for sp: Stockpile in stockpiles_of(player_id):
		sum += sp.stock_of(res_id)
	return sum


## Суммарное количество ресурса по всем складам всех игроков.
func total_stock_of(res_id: String) -> float:
	var sum: float = 0.0
	for key: Variant in stockpiles.keys():
		sum += (stockpiles[key] as Stockpile).stock_of(res_id)
	return sum


## Хватает ли складов игрока на cost (ничего не меняет).
func player_can_pay(player_id: int, cost: Dictionary) -> bool:
	for res_id: Variant in cost.keys():
		if player_stock_of(player_id, String(res_id)) + 1e-6 < float(cost[res_id]):
			return false
	return true


## Списать cost со складов игрока (по порядку id). Если не хватает — false и ничего не меняется.
func player_pay(player_id: int, cost: Dictionary) -> bool:
	for res_id: Variant in cost.keys():
		if player_stock_of(player_id, String(res_id)) + 1e-6 < float(cost[res_id]):
			return false
	for res_id: Variant in cost.keys():
		var left: float = float(cost[res_id])
		for sp: Stockpile in stockpiles_of(player_id):
			if left <= 0.0:
				break
			var have: float = sp.stock_of(String(res_id))
			var take: float = minf(have, left)
			sp.stock[String(res_id)] = have - take
			left -= take
	return true


## Поставить задачу на работу над зданием/стадией/основанием колонии.
func add_work_task(kind: String, colony_id: int, cell: Vector2i, work_required: float, building: Building = null, sector_id: int = -1, owner: int = 0) -> WorkTask:
	var task: WorkTask = WorkTask.new()
	task.id = next_task_id
	next_task_id += 1
	task.kind = kind
	task.colony_id = colony_id
	task.cell = cell
	task.work_required = maxf(work_required, 0.0)
	task.building = building
	task.owner = owner
	var colony: Colony = get_colony(colony_id)
	if sector_id >= 0:
		task.sector_id = sector_id
	elif colony != null:
		task.sector_id = colony.sector_id
	elif building != null:
		task.sector_id = building.sector_id
	work_tasks[task.id] = task
	return task


## Создать стройплощадку здания в колонии (без оплаты — оплата в команде).
## Добавить здание. footprint/cells берутся из buildings.json (1..6) и считаются
## BuildingFootprint от центра cell (можно передать готовые cells). Все клетки footprint
## помечаются occupant_id=building.id / occupant_kind="building" (центр тоже).
func add_building(colony: Colony, type_id: String, sector_id: int, cell: Vector2i, work_required: float, cells_in: Array = []) -> Building:
	var b: Building = Building.new()
	b.id = next_building_id
	next_building_id += 1
	b.colony_id = colony.id
	b.type_id = type_id
	b.sector_id = sector_id
	b.cell = cell
	b.work_required = maxf(work_required, 0.0)
	b.complete = b.work_required <= 0.0
	var be: Dictionary = GameData.get_instance().building_entry(type_id)
	b.footprint = clampi(int(be.get("footprint", 1)), 1, BuildingFootprint.MAX_SIZE)
	var sector: Sector = get_sector(sector_id)
	if not cells_in.is_empty():
		b.cells.clear()
		for p: Variant in cells_in:
			b.cells.append(p as Vector2i)
		b.footprint = maxi(b.footprint, b.cells.size())
	else:
		b.cells = BuildingFootprint.cells(cell, b.footprint, sector)
	if b.cells.is_empty():
		b.cells.append(cell)
	b.worker_slots = maxi(1, int(be.get("worker_slots", 1)))
	b.storage_slots = maxi(0, int(be.get("storage_slots", 1)))
	buildings[b.id] = b
	colony.buildings.append(b)
	# Занимаем все клетки footprint (центральная — тоже). Юниты на клетках остаются.
	if sector != null:
		for pos: Vector2i in b.cells:
			var c: SectorCell = sector.cell_at_vec(pos)
			if c != null:
				c.occupant_id = b.id
				c.occupant_kind = "building"
	return b


## Убрать задачу по id.
func remove_task(task_id: int) -> void:
	work_tasks.erase(task_id)


# ---------------------------------------------------------------- Технологии и исследования (по player_id)

func _player_techs(player_id: int) -> Dictionary:
	if not techs.has(player_id):
		techs[player_id] = {}
	return techs[player_id] as Dictionary


func has_tech(tech_id: String, player_id: int = 1) -> bool:
	return bool(_player_techs(player_id).get(tech_id, false))


func unlock_tech(tech_id: String, player_id: int = 1) -> void:
	_player_techs(player_id)[tech_id] = true
	(research.get(player_id, {}) as Dictionary).erase(tech_id)
	var q: Array = research_queue.get(player_id, []) as Array
	var idx: int = q.find(tech_id)
	if idx >= 0:
		var was_active: bool = idx == 0
		q.remove_at(idx)
		if was_active and not q.is_empty():
			if not research.has(player_id):
				research[player_id] = {}
			(research[player_id] as Dictionary)[String(q[0])] = 0.0


## Очередь исследований игрока (копия): [0] — активная, далее — ожидающие.
## ВАЖНО: поле-словарь называется research_queue, поэтому метод — get_research_queue().
func get_research_queue(player_id: int) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = research_queue.get(player_id, [])
	if raw is Array:
		for t: Variant in (raw as Array):
			out.append(String(t))
	return out


## Внутренняя ссылка на очередь игрока (создаёт пустой массив при отсутствии).
func _queue_ref(player_id: int) -> Array:
	if not research_queue.has(player_id) or not (research_queue[player_id] is Array):
		research_queue[player_id] = []
	return research_queue[player_id] as Array


func is_research_queued(player_id: int, tech_id: String) -> bool:
	return _queue_ref(player_id).has(tech_id)


## Активная (изучаемая сейчас) технология игрока — первая в очереди ("" — очередь пуста).
func active_research(player_id: int) -> String:
	var q: Array = research_queue.get(player_id, []) as Array
	if q.is_empty():
		return ""
	return String(q[0])


func research_progress(player_id: int, tech_id: String) -> float:
	var r: Dictionary = research.get(player_id, {}) as Dictionary
	return float(r.get(tech_id, 0.0))


## Доля прогресса технологии 0..1 (для UI; 1.0 — уже изучена).
func research_progress_frac(player_id: int, tech_id: String) -> float:
	if has_tech(tech_id, player_id):
		return 1.0
	var entry: Dictionary = GameData.get_instance().tech_entry(tech_id)
	var need: float = maxf(float(entry.get("time", 1.0)), 0.001)
	return clampf(research_progress(player_id, tech_id) / need, 0.0, 1.0)


func start_research(player_id: int, tech_id: String) -> void:
	# Совместимость со старым API: постановка в очередь (если ещё не изучена/не в очереди).
	enqueue_research(player_id, tech_id)


## Добавить технологию в конец очереди. Первая в очереди становится активной.
## Стоимость списывает команда START_RESEARCH ДО вызова; здесь только состояние.
## false — уже изучена или уже в очереди.
func enqueue_research(player_id: int, tech_id: String) -> bool:
	if tech_id == "" or has_tech(tech_id, player_id):
		return false
	var q: Array = _queue_ref(player_id)
	if q.has(tech_id):
		return false
	q.append(tech_id)
	if not research.has(player_id):
		research[player_id] = {}
	(research[player_id] as Dictionary)[tech_id] = 0.0
	return true


## Убрать технологию из очереди (активную тоже). Прогресс удаляется.
## Если убрана активная — следующая становится активной с прогрессом 0.
## true — технология была в очереди. Возврат материалов — в CommandProcessor.
func remove_research(player_id: int, tech_id: String) -> bool:
	var q: Array = research_queue.get(player_id, []) as Array
	var idx: int = q.find(tech_id)
	if idx < 0:
		return false
	var old_active: String = String(q[0])
	q.remove_at(idx)
	(research.get(player_id, {}) as Dictionary).erase(tech_id)
	if not q.is_empty() and String(q[0]) != old_active:
		if not research.has(player_id):
			research[player_id] = {}
		(research[player_id] as Dictionary)[String(q[0])] = 0.0
	return true


## Синонимы для UI/тестов: отмена/удаление из очереди.
func remove_from_queue(player_id: int, tech_id: String) -> bool:
	return remove_research(player_id, tech_id)


func cancel_research(player_id: int, tech_id: String) -> bool:
	return remove_research(player_id, tech_id)


## Сдвинуть технологию в очереди на delta позиций (-1 — выше, +1 — ниже).
## Если меняется активная (голова очереди), прогресс прежней активной сбрасывается,
## новая активная стартует с 0. Перестановка внутри хвоста прогресс не трогает.
func move_research(player_id: int, tech_id: String, delta: int) -> bool:
	var q: Array = research_queue.get(player_id, []) as Array
	var idx: int = q.find(tech_id)
	if idx < 0 or delta == 0:
		return false
	var target: int = clampi(idx + delta, 0, q.size() - 1)
	if target == idx:
		return false
	var old_active: String = String(q[0])
	q.remove_at(idx)
	q.insert(target, tech_id)
	var new_active: String = String(q[0])
	if new_active != old_active:
		if not research.has(player_id):
			research[player_id] = {}
		(research[player_id] as Dictionary).erase(old_active)
		(research[player_id] as Dictionary)[new_active] = 0.0
	return true


func move_research_up(player_id: int, tech_id: String) -> bool:
	return move_research(player_id, tech_id, -1)


func move_research_down(player_id: int, tech_id: String) -> bool:
	return move_research(player_id, tech_id, 1)


## Доступна ли технология для постановки в очередь: существует, не изучена, не в очереди,
## все requires изучены. Наличие материалов проверяет команда/UI отдельно.
func tech_available(player_id: int, tech_id: String) -> bool:
	if tech_id == "" or has_tech(tech_id, player_id) or is_research_queued(player_id, tech_id):
		return false
	var entry: Dictionary = GameData.get_instance().tech_entry(tech_id)
	if entry.is_empty():
		return false
	for req: Variant in (entry.get("requires", []) as Array):
		if not has_tech(String(req), player_id):
			return false
	return true


## Сохранение/восстановление research-состояния игрока (round-trip для сейва/сети).
## Формат: {"queue": Array[String], "progress": {tech_id: seconds}}.
func research_to_dict(player_id: int) -> Dictionary:
	return {
		"queue": get_research_queue(player_id),
		"progress": (research.get(player_id, {}) as Dictionary).duplicate(true),
	}


func research_from_dict(player_id: int, state: Dictionary) -> void:
	var q: Array = []
	for t: Variant in (state.get("queue", []) as Array):
		q.append(String(t))
	research_queue[player_id] = q
	research[player_id] = (state.get("progress", {}) as Dictionary).duplicate(true)


func set_research_progress(player_id: int, tech_id: String, value: float) -> void:
	if not research.has(player_id):
		research[player_id] = {}
	(research[player_id] as Dictionary)[tech_id] = value


func _player_production(player_id: int) -> Dictionary:
	if not production.has(player_id):
		production[player_id] = {}
	return production[player_id] as Dictionary


## Доступен ли ресурс для добычи (учитывает requires_tech из resources.json и технологии игрока).
func is_resource_unlocked(res_id: String, data: GameData, player_id: int = 1) -> bool:
	var entry: Dictionary = data.resource_entry(res_id)
	var tech: String = String(entry.get("requires_tech", ""))
	if tech == "":
		return true
	return has_tech(tech, player_id)


# ---------------------------------------------------------------- Этап 6: глобальная карта

## Поселение в секторе (первое по id) или null.
func colony_in_sector(sector_id: int) -> Colony:
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.sector_id == sector_id:
			return c
	return null


## Юниты игрока owner_id в секторе (живые защитники / атакующие).
func units_in_sector(sector_id: int, owner_id: int = -1) -> Array[Unit]:
	var out: Array[Unit] = []
	var ids: Array = units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = units[key]
		if u == null or u.sector_id != sector_id:
			continue
		if owner_id >= 0 and u.owner != owner_id:
			continue
		out.append(u)
	return out


## Открыт ли сектор игроку (разведан). Свои секторы видны всегда.
func is_sector_known(player_id: int, sector_id: int) -> bool:
	var s: Sector = get_sector(sector_id)
	if s != null and s.owner == player_id:
		return true
	var e: Dictionary = explored.get(player_id, {}) as Dictionary
	return bool(e.get(sector_id, false))


func mark_explored(player_id: int, sector_id: int) -> void:
	if not explored.has(player_id):
		explored[player_id] = {}
	(explored[player_id] as Dictionary)[sector_id] = true


# ---------------------------------------------------------------- v17: туман войны / видимость

static var _visibility_ring_cache: Dictionary = {}


## Axial-офсеты в пределах hex-расстояния radius (включая 0,0). Кэшируется.
func _visibility_ring(radius: int) -> Array[Vector2i]:
	if _visibility_ring_cache.has(radius):
		return _visibility_ring_cache[radius] as Array[Vector2i]
	var out: Array[Vector2i] = []
	for dq: int in range(-radius, radius + 1):
		for dr: int in range(-radius, radius + 1):
			if maxi(absi(dq), maxi(absi(dr), absi(dq + dr))) <= radius:
				out.append(Vector2i(dq, dr))
	_visibility_ring_cache[radius] = out
	return out


func _mark_visible_radius(sector: Sector, center: Vector2i, radius: int, player_id: int) -> void:
	if sector == null or radius < 0:
		return
	var c_ax: Vector2i = HexGrid.offset_to_axial(center.x, center.y)
	for off: Vector2i in _visibility_ring(radius):
		var pos: Vector2i = HexGrid.axial_to_offset(c_ax + off)
		var c: SectorCell = sector.cell_at_vec(pos)
		if c == null:
			continue
		if not c.visible_by.has(player_id):
			c.visible_by.append(player_id)
		if not c.explored_by.has(player_id):
			c.explored_by.append(player_id)


## v17: пересчитать ТЕКУЩУЮ видимость игрока по всем секторам.
## Источники обзора (радиусы из config.visibility, по умолчанию 4 гекса по hex distance):
##  - все живые юниты владельца;
##  - колонии владельца (центр; лагерь виден, даже если все ушли);
##  - здания колоний владельца (центр).
## Клетки, попавшие в обзор, помечаются explored_by (память) и explored[player][sector].
## Чужие владельцы клетки игроку не подсвечивают. Детерминировано, без RNG.
func update_visibility(player_id: int, data: GameData = null) -> void:
	if planet == null:
		return
	var d: GameData = data if data != null else GameData.get_instance()
	var unit_radius: int = d.visibility_cfg("unit_radius", 4) if d != null else 4
	var colony_radius: int = d.visibility_cfg("colony_radius", 4) if d != null else 4
	var building_radius: int = d.visibility_cfg("building_radius", 4) if d != null else 4
	# Снимаем прошлую текущую видимость этого игрока во всех секторах (память explored_by остаётся).
	for s: Sector in planet.sectors:
		for c: SectorCell in s.cells:
			var idx: int = c.visible_by.find(player_id)
			if idx >= 0:
				c.visible_by.remove_at(idx)
	var touched: Dictionary = {}
	var uids: Array = units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = units[key] as Unit
		if u == null or u.owner != player_id or u.is_dead():
			continue
		var us: Sector = get_sector(u.sector_id)
		if us == null:
			continue
		_mark_visible_radius(us, u.cell, unit_radius, player_id)
		touched[us.id] = true
	var cids: Array = colonies.keys()
	cids.sort()
	for key2: Variant in cids:
		var col: Colony = colonies[key2] as Colony
		if col == null or col.owner != player_id:
			continue
		var cs: Sector = get_sector(col.sector_id)
		if cs == null:
			continue
		_mark_visible_radius(cs, col.cell, colony_radius, player_id)
		touched[cs.id] = true
	var bids: Array = buildings.keys()
	bids.sort()
	for key3: Variant in bids:
		var b: Building = buildings[key3] as Building
		if b == null:
			continue
		var bc: Colony = get_colony(b.colony_id)
		if bc == null or bc.owner != player_id:
			continue
		var bs: Sector = get_sector(b.sector_id)
		if bs == null:
			continue
		_mark_visible_radius(bs, b.cell, building_radius, player_id)
		touched[bs.id] = true
	for sid: Variant in touched.keys():
		mark_explored(player_id, int(sid))


## v17: видна ли клетка игроку СЕЙЧАС (текущая видимость, visible_by).
func is_cell_visible(player_id: int, sector_id: int, cell: Vector2i) -> bool:
	var s: Sector = get_sector(sector_id)
	if s == null:
		return false
	var c: SectorCell = s.cell_at_vec(cell)
	return c != null and c.visible_by.has(player_id)


## v17: разведана ли клетка игроком (память explored_by или текущая видимость).
func is_cell_explored(player_id: int, sector_id: int, cell: Vector2i) -> bool:
	var s: Sector = get_sector(sector_id)
	if s == null:
		return false
	var c: SectorCell = s.cell_at_vec(cell)
	if c == null:
		return false
	return c.explored_by.has(player_id) or c.visible_by.has(player_id)


## v17: словарь видимых клеток игрока в секторе: {Vector2i: true}.
func visible_cells(player_id: int, sector_id: int) -> Dictionary:
	var out: Dictionary = {}
	var s: Sector = get_sector(sector_id)
	if s == null:
		return out
	for c: SectorCell in s.cells:
		if c.visible_by.has(player_id):
			out[Vector2i(c.x, c.y)] = true
	return out


## v17: разведан ли сектор игроком (для глобальной карты). Свой сектор — всегда да.
func sector_explored(player_id: int, sector_id: int) -> bool:
	return is_sector_known(player_id, sector_id)


## v17: нормализовать видимость всех игроков (юниты/колонии/здания — источники).
## Вызывается перед state_hash/сохранением, чтобы состояние было согласованным даже
## после прямых мутаций units/buildings/colonies без тика симуляции.
func normalize_visibility(data: GameData = null) -> void:
	if planet == null:
		return
	var pids: Array[int] = []
	for pid: int in player_ids:
		if not pids.has(pid):
			pids.append(pid)
	for ckey: Variant in colonies.keys():
		var col: Colony = colonies[ckey] as Colony
		if col != null and not pids.has(col.owner):
			pids.append(col.owner)
	for ukey: Variant in units.keys():
		var vu: Unit = units[ukey] as Unit
		if vu != null and not pids.has(vu.owner):
			pids.append(vu.owner)
	pids.sort()
	for pid2: int in pids:
		update_visibility(pid2, data)


## Активен ли кулдаун грабежа у поселения на текущем тике.
func loot_blocked(colony_id: int) -> bool:
	return tick < int(loot_cooldowns.get(colony_id, -1))


func set_loot_cooldown(colony_id: int, until_tick: int) -> void:
	loot_cooldowns[colony_id] = until_tick


## Расстояние в переходах по графу соседей между сектором и ближайшим поселением игрока.
## -1 — недостижимо.
func settlement_distance(player_id: int, sector_id: int) -> int:
	var starts: Array[int] = []
	var ids: Array = colonies.keys()
	ids.sort()
	for key: Variant in ids:
		var c: Colony = colonies[key]
		if c.owner == player_id:
			starts.append(c.sector_id)
	if starts.is_empty():
		return -1
	if starts.has(sector_id):
		return 0
	var dist: Dictionary = {}
	var queue: Array[int] = []
	for s0: int in starts:
		dist[s0] = 0
		queue.append(s0)
	var head: int = 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		var sector: Sector = get_sector(cur)
		if sector == null:
			continue
		for nb: int in sector.neighbors:
			if dist.has(nb):
				continue
			dist[nb] = int(dist[cur]) + 1
			if nb == sector_id:
				return int(dist[nb])
			queue.append(nb)
	return -1


## Можно ли основать поселение в секторе: "" — можно, иначе причина.
## cost и sector_min_distance — из colony.json -> found (вспомогательное, применяется в команде).
func found_failure(player_id: int, sector_id: int, cost: Dictionary, sector_min_distance: int) -> String:
	var s: Sector = get_sector(sector_id)
	if s == null:
		return "no sector"
	if colony_in_sector(sector_id) != null:
		return "sector_occupied"
	if s.owner != 0:
		return "sector_owned"
	var hops: int = settlement_distance(player_id, sector_id)
	if hops < 0 or hops < sector_min_distance:
		return "too_close"
	if not player_can_pay(player_id, cost):
		return "not enough resources"
	if s.passable_count() <= 0:
		return "no passable cell"
	return ""


# ---------------------------------------------------------------- Спавн и удаление юнитов

func spawn_unit(owner: int, sector_id: int, cell: Vector2i, data: GameData = null) -> Unit:
	# v16: лимиты — не больше 10 юнитов в клетке и не больше 200 юнитов ОДНОГО владельца
	# в секторе. Если спавн нарушил бы лимит — юнит не создаётся (возвращаем null,
	# next_unit_id не расходуется). У разных владельцев счётчики сектора раздельные.
	var sector_pre: Sector = get_sector(sector_id)
	if sector_pre == null:
		return null
	var c_pre: SectorCell = sector_pre.cell_at_vec(cell)
	if c_pre == null or not c_pre.passable or c_pre.entry_blocked:
		return null
	if not c_pre.can_unit_enter(max_units_per_cell(data)):
		return null
	if not can_owner_enter_sector(owner, sector_id, data):
		return null
	var u: Unit = Unit.new()
	u.id = next_unit_id
	next_unit_id += 1
	u.owner = owner
	u.sector_id = sector_id
	u.cell = cell
	u.render_pos = Vector2(cell.x, cell.y)
	if data != null:
		u.satiety = float(data.needs_cfg("satiety").get("start", 1.0))
	units[u.id] = u
	c_pre.add_unit(u.id, max_units_per_cell(data))
	# v17: спавн сразу обновляет текущую видимость владельца (радиус 4).
	update_visibility(owner)
	return u


func max_units_per_cell(data: GameData = null) -> int:
	if data == null:
		data = GameData.get_instance()
	return data.max_units_per_cell() if data != null else 10


func max_units_per_sector(data: GameData = null) -> int:
	if data == null:
		data = GameData.get_instance()
	return data.max_units_per_sector() if data != null else 200


## v16: сколько живых юнитов владельца owner_id находится в секторе sector_id.
func owner_units_in_sector(owner_id: int, sector_id: int) -> int:
	var count: int = 0
	for key: Variant in units.keys():
		var u: Unit = units[key] as Unit
		if u != null and u.owner == owner_id and u.sector_id == sector_id and not u.is_dead():
			count += 1
	return count


## v16: можно ли владельцу owner_id добавить ещё одного юнита в сектор sector_id.
## Лимит 200 на (владелец, сектор); юниты других владельцев не считаются.
## exclude_unit_id — не считать этого юнита (для перехода/переноса уже находящегося там).
func can_owner_enter_sector(owner_id: int, sector_id: int, data: GameData = null, exclude_unit_id: int = 0) -> bool:
	var count: int = 0
	for key: Variant in units.keys():
		var u: Unit = units[key] as Unit
		if u == null or u.is_dead() or u.owner != owner_id or u.sector_id != sector_id:
			continue
		if exclude_unit_id > 0 and u.id == exclude_unit_id:
			continue
		count += 1
		if count >= max_units_per_sector(data):
			return false
	return true


## Спавн колониста: поля из colonists.json (type_id), стартовые навыки из colonists.json.
## Старые id навыков (gather/build) мигрируют в новые (mining/construction).
## Этап A: профиль (пол/возраст) и имя, расписание и приоритеты работ.
##  - profile_index >= 0 — стартовый колонист: пол и возраст берутся из colonists.json -> profiles[profile_index];
##  - иначе (рождение в игре и любые другие) — пол, возраст и имя через DetRng, засеянный
##    FNV-1a от seed мира и id юнита: результат одинаков на всех машинах.
func spawn_colonist(owner: int, sector_id: int, cell: Vector2i, data: GameData, profile_index: int = -1) -> Unit:
	if data == null:
		return null
	var type_id: String = "settler"
	if data.colonist_entry(type_id).is_empty():
		var ids: Array[String] = data.colonist_ids()
		if ids.is_empty():
			return null
		type_id = ids[0]
	var entry: Dictionary = data.colonist_entry(type_id)
	var u: Unit = spawn_unit(owner, sector_id, cell, data)
	if u == null:
		return null  # v16: клетка/сектор заполнены (10 на клетку, 200 на владельца в секторе)
	u.type_id = type_id
	u.max_hp = float(entry.get("hp", 60.0))
	u.hp = u.max_hp
	u.speed = float(entry.get("speed", 2.0))
	u.carry_capacity = maxi(1, int(entry.get("carry_capacity", 5)))
	var start_skills: Dictionary = entry.get("skills", {}) as Dictionary
	for key: Variant in start_skills.keys():
		u.skills[Unit.migrate_skill_id(String(key))] = int(start_skills[key])
	u.schedule = Unit.default_schedule(data)
	u.priorities = Unit.default_priorities(data)
	_assign_profile(u, entry, data, profile_index)
	return u


## Пол, возраст и имя колониста. Стартовый профиль — из colonists.json (profiles[index]),
## остальные — детерминированно через DetRng(FNV-1a(seed мира | id юнита)).
func _assign_profile(u: Unit, entry: Dictionary, data: GameData, profile_index: int) -> void:
	var world_seed: int = planet.seed_value if planet != null else 0
	var rng: DetRng = DetRng.new(fnv1a_32("%d|unit|%d" % [world_seed, u.id]))
	var profile: Dictionary = {}
	var profiles: Array = entry.get("profiles", []) as Array
	if profile_index >= 0 and profile_index < profiles.size():
		profile = profiles[profile_index] as Dictionary
	var genders: Array = entry.get("genders", []) as Array
	if genders.is_empty():
		genders = data.gender_ids()
	var gender: String = String(profile.get("gender", ""))
	if gender == "" and not genders.is_empty():
		gender = String(genders[rng.randi_range(0, genders.size() - 1)])
	var age: int = int(profile.get("age", 0))
	if age <= 0:
		var age_range: Array = entry.get("age_range", [18, 40]) as Array
		var lo: int = int(age_range[0]) if age_range.size() >= 2 else 18
		var hi: int = int(age_range[1]) if age_range.size() >= 2 else 40
		if hi < lo:
			hi = lo
		age = rng.randi_range(lo, hi)
	u.gender = gender
	u.age = age
	var pool_names: Array[String] = data.names_for_gender(gender)
	if not pool_names.is_empty():
		u.name = pool_names[rng.randi_range(0, pool_names.size() - 1)]


## Удалить юнита. Если drop_items = true, экипировка остаётся на клетке (этап 5, п. 4.5).
func remove_unit(unit: Unit, drop_items: bool = true) -> void:
	if unit == null:
		return
	# v16: смерть/удаление участника чистит отряд (отряд <2 участников распускается).
	detach_from_squad(unit)
	var sector: Sector = get_sector(unit.sector_id)
	if sector != null:
		var c: SectorCell = sector.cell_at_vec(unit.cell)
		if c != null:
			c.remove_unit(unit.id)
			if drop_items:
				for item_id: String in unit.equipped_items():
					c.dropped_items.append(item_id)
	unit.equipment = {"weapon": "", "armour": "", "tool": "", "headwear": "", "footwear": ""}
	units.erase(unit.id)
	# v17: ушедший юнит больше не светит (видимость пересчитывается).
	update_visibility(unit.owner)


func units_of(owner: int) -> Array[Unit]:
	var out: Array[Unit] = []
	var ids: Array = units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = units[key]
		if u.owner == owner:
			out.append(u)
	return out


# ---------------------------------------------------------------- v16: отряды

func get_squad(squad_id_value: int) -> Squad:
	return squads.get(squad_id_value, null) as Squad


## Отряд юнита по его id (null — юнит без отряда/не найден).
func squad_of_unit(unit_id: int) -> Squad:
	var u: Unit = units.get(unit_id, null) as Unit
	if u == null or u.squad_id == 0:
		return null
	var s: Squad = squads.get(u.squad_id, null) as Squad
	if s == null or not s.member_ids.has(unit_id):
		return null
	return s


## Универсальный хелпер: принимает Unit, Squad или id юнита. null — отряда нет.
func squad_of(unit_or_id: Variant) -> Squad:
	if unit_or_id is Squad:
		return squads.get((unit_or_id as Squad).id, null) as Squad
	if unit_or_id is Unit:
		return squad_of_unit((unit_or_id as Unit).id)
	if unit_or_id is int or unit_or_id is float:
		return squad_of_unit(int(unit_or_id))
	return null


func _resolve_squad(squad_or_id: Variant) -> Squad:
	if squad_or_id is Squad:
		var s0: Squad = squad_or_id as Squad
		return squads.get(s0.id, null) as Squad
	if squad_or_id is int or squad_or_id is float:
		return squads.get(int(squad_or_id), null) as Squad
	return null


## Живые участники отряда (по возрастанию id). Мёртвые/пропавшие пропускаются.
func squad_members(squad_or_id: Variant) -> Array[Unit]:
	var out: Array[Unit] = []
	var s: Squad = _resolve_squad(squad_or_id)
	if s == null:
		return out
	var ids: Array[int] = []
	for raw: Variant in s.member_ids:
		ids.append(int(raw))
	ids.sort()
	for mid: int in ids:
		var u: Unit = units.get(mid, null) as Unit
		if u != null and not u.is_dead() and u.owner == s.owner and u.squad_id == s.id:
			out.append(u)
	return out


## Общая полоса HP отряда: сумма живых участников. {hp, max_hp, frac(0..1), members}.
func squad_hp(squad_or_id: Variant) -> Dictionary:
	var members: Array[Unit] = squad_members(squad_or_id)
	var hp_sum: float = 0.0
	var max_sum: float = 0.0
	for u: Unit in members:
		hp_sum += maxf(u.hp, 0.0)
		max_sum += maxf(u.max_hp, 0.0)
	return {
		"hp": hp_sum,
		"max_hp": max_sum,
		"frac": (hp_sum / max_sum) if max_sum > 0.0 else 0.0,
		"members": members.size(),
	}


func squads_of(owner_id: int) -> Array[Squad]:
	var out: Array[Squad] = []
	var ids: Array = squads.keys()
	ids.sort()
	for key: Variant in ids:
		var s: Squad = squads[key] as Squad
		if s != null and s.owner == owner_id:
			out.append(s)
	return out


func squad_in_combat(squad_id_value: int) -> bool:
	var s: Squad = get_squad(squad_id_value)
	return s != null and s.in_combat


## Проверка состава для FORM_SQUAD. "" — можно; иначе понятная причина отказа.
## 2..10 своих ЖИВЫХ юнитов; допустим только один сектор (одна клетка желательна, не обязательна).
func form_squad_failure(owner_id: int, unit_ids: Array) -> String:
	if unit_ids.size() > 10:
		return "too many units"
	var seen: Array[int] = []
	for raw: Variant in unit_ids:
		var uid: int = int(raw)
		if not seen.has(uid):
			seen.append(uid)
	if seen.size() < 2:
		return "not enough units"
	var sector_set: int = -1
	for uid2: int in seen:
		var u: Unit = units.get(uid2, null) as Unit
		if u == null or u.owner != owner_id:
			return "not your unit"
		if u.is_dead():
			return "dead unit"
		if sector_set == -1:
			sector_set = u.sector_id
		elif u.sector_id != sector_set:
			return "different sector"
	return ""


## Сформировать (или переформировать) отряд. Вызывающий уже проверил form_squad_failure().
## Юниты вынимаются из прежних отрядов; опустевшие/одиночные старые отряды распускаются.
func form_squad(owner_id: int, unit_ids: Array, squad_name: String = "") -> Squad:
	var ids: Array[int] = []
	for raw: Variant in unit_ids:
		var uid: int = int(raw)
		if not ids.has(uid):
			ids.append(uid)
	for uid0: int in ids:
		detach_from_squad(units.get(uid0, null))
	var s: Squad = Squad.new()
	s.id = next_squad_id
	next_squad_id += 1
	s.owner = owner_id
	s.member_ids.assign(ids)
	s.leader_id = ids[0]
	s.name = squad_name
	var leader: Unit = units.get(ids[0], null) as Unit
	if leader != null:
		s.sector_id = leader.sector_id
		s.cell = leader.cell
	for uid1: int in ids:
		var u: Unit = units.get(uid1, null) as Unit
		if u != null:
			u.squad_id = s.id
			# v17: участник отряда не копит таймер автосбора; после роспуска нужны новые 5 с.
			u.idle_ticks = 0
			u.idle_cell = u.cell
	squads[s.id] = s
	return s


## Убрать юнита из отряда. Если осталось <2 участников — отряд распускается (оставшиеся соло).
func detach_from_squad(unit_or_id: Variant) -> void:
	var u: Unit = null
	if unit_or_id is Unit:
		u = unit_or_id as Unit
	elif unit_or_id is int or unit_or_id is float:
		u = units.get(int(unit_or_id), null) as Unit
	if u == null:
		return
	var sid: int = u.squad_id
	if sid == 0:
		return
	u.squad_id = 0
	# v17: вышедший из отряда (или распущенного) начинает 5-секундный отсчёт заново.
	u.idle_ticks = 0
	u.idle_cell = u.cell
	var s: Squad = squads.get(sid, null) as Squad
	if s == null:
		return
	s.member_ids.erase(u.id)
	if s.leader_id == u.id:
		s.leader_id = 0
	_fix_squad_leader(s)
	if s.member_ids.size() < 2:
		_dissolve_squad(s)


## Переход в другой сектор разрывает отряд (отряд существует только в одном секторе).
func leave_squad_on_sector_change(unit: Unit) -> void:
	if unit != null and unit.squad_id != 0:
		detach_from_squad(unit)


func _dissolve_squad(s: Squad) -> void:
	if s == null:
		return
	for raw: Variant in s.member_ids:
		var m: Unit = units.get(int(raw), null) as Unit
		if m != null and m.squad_id == s.id:
			m.squad_id = 0
			m.idle_ticks = 0
			m.idle_cell = m.cell
	s.member_ids.clear()
	s.leader_id = 0
	squads.erase(s.id)


## Почистить состав отряда: убрать мёртвых/пропавших, выбрать лидера, обновить клетку.
## Возвращает true, если отряд ещё жив (>=2 участников).
func _fix_squad_leader(s: Squad) -> bool:
	if s == null:
		return false
	var alive: Array[int] = []
	for raw: Variant in s.member_ids:
		var mid: int = int(raw)
		var u: Unit = units.get(mid, null) as Unit
		if u != null and not u.is_dead() and u.owner == s.owner and not alive.has(mid):
			alive.append(mid)
	s.member_ids = alive
	if s.member_ids.is_empty():
		s.leader_id = 0
		return false
	if s.leader_id == 0 or not s.member_ids.has(s.leader_id):
		s.leader_id = s.member_ids[0]
	var leader: Unit = units.get(s.leader_id, null) as Unit
	if leader != null:
		s.sector_id = leader.sector_id
		s.cell = leader.cell
	return s.member_ids.size() >= 2


## Пересчитать агрегированные поля всех отрядов (order_kind/cell/target, лидер, клетка).
## Вызывается после команд и каждый тик боя; не трогает in_combat и не меняет мир иначе.
func refresh_all_squad_orders() -> void:
	var ids: Array = squads.keys()
	ids.sort()
	for key: Variant in ids:
		var s: Squad = squads.get(key, null) as Squad
		if s == null:
			continue
		if not _fix_squad_leader(s):
			_dissolve_squad(s)
			continue
		_refresh_squad_order(s)


func _refresh_squad_order(s: Squad) -> void:
	var n_attack: int = 0
	var n_attack_move: int = 0
	var n_move: int = 0
	var n_hold: int = 0
	var attack_target: int = 0
	var attack_cell: Vector2i = Vector2i(-1, -1)
	var am_cell: Vector2i = Vector2i(-1, -1)
	var move_cell: Vector2i = Vector2i(-1, -1)
	for raw: Variant in s.member_ids:
		var u: Unit = units.get(int(raw), null) as Unit
		if u == null or u.is_dead():
			continue
		if u.order_kind == Unit.ORDER_ATTACK:
			n_attack += 1
			if attack_target == 0:
				attack_target = u.order_task_id
				attack_cell = u.order_cell
		elif u.order_kind == Unit.ORDER_ATTACK_MOVE:
			if n_attack_move == 0:
				am_cell = u.order_cell
			n_attack_move += 1
		elif u.order_kind == Unit.ORDER_MOVE:
			if n_move == 0:
				move_cell = u.order_cell
			n_move += 1
		elif u.order_kind == Unit.ORDER_HOLD:
			n_hold += 1
	if n_attack > 0:
		s.order_kind = Unit.ORDER_ATTACK
		s.target_unit_id = attack_target
		s.order_cell = attack_cell
	elif n_attack_move > 0:
		s.order_kind = Unit.ORDER_ATTACK_MOVE
		s.target_unit_id = 0
		s.order_cell = am_cell
	elif n_move > 0:
		s.order_kind = Unit.ORDER_MOVE
		s.target_unit_id = 0
		s.order_cell = move_cell
	elif n_hold > 0:
		s.order_kind = Unit.ORDER_HOLD
		s.target_unit_id = 0
		s.order_cell = s.cell
	else:
		s.order_kind = ""
		s.target_unit_id = 0
		s.order_cell = Vector2i(-1, -1)


# ---------------------------------------------------------------- v17: автосбор отряда (5 секунд стоянки)

func auto_squad_ticks() -> int:
	return AUTO_SQUAD_TICKS


## Подходит ли юнит для автосбора: жив, не в отряде, не движется, не в бою, без патруля/
## очереди приказов и с приказом ORDER_NONE или ORDER_HOLD (не спит/не работает).
func auto_squad_eligible(u: Unit) -> bool:
	if u == null or u.is_dead() or u.squad_id != 0 or u.in_combat:
		return false
	# Этап В: мирные колонисты больше не собираются в отряд сами по таймеру.
	if u.is_colonist() and not auto_squad_for_colonists:
		return false
	if u.owner <= 0:
		return false
	if u.is_moving():
		return false
	if not u.patrol_points.is_empty() or not u.order_queue.is_empty():
		return false
	if u.order_kind != Unit.ORDER_NONE and u.order_kind != Unit.ORDER_HOLD:
		return false
	return true


## Есть ли в клетке (sector_id, cell) хотя бы один живой участник какого-либо отряда.
## Пока в клетке стоит отряд, автосбор новых отрядов там не срабатывает (не дублируем/не смешиваем).
func cell_has_squad(sector_id: int, cell: Vector2i) -> bool:
	var ids: Array = squads.keys()
	ids.sort()
	for key: Variant in ids:
		var s: Squad = squads.get(key, null) as Squad
		if s == null or s.sector_id != sector_id:
			continue
		for raw: Variant in s.member_ids:
			var m: Unit = units.get(int(raw), null) as Unit
			if m != null and not m.is_dead() and m.squad_id == s.id and m.sector_id == sector_id and m.cell == cell:
				return true
	return false


## Один шаг таймера автосбора (вызывается SquadSystem в конце тика, после всех систем).
## 1) обновляет idle_ticks/idle_cell каждого юнита; 2) в клетках, где нет отряда, при
## наличии 2..10 подходящих юнитов одного владельца, КАЖДЫЙ из которых простоял >= 50 тиков,
## создаёт отряд (лидер — минимальный id, первые 10 по id). Возвращает id созданных отрядов.
func auto_squad_tick() -> Array[int]:
	var formed: Array[int] = []
	var groups: Dictionary = {}
	var uids: Array = units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = units.get(key, null) as Unit
		if u == null or u.is_dead():
			continue
		if not auto_squad_eligible(u):
			u.idle_ticks = 0
			continue
		if u.idle_cell != u.cell:
			u.idle_cell = u.cell
			u.idle_ticks = 0
		u.idle_ticks += 1
		var gkey: String = "%d|%d|%d|%d" % [u.sector_id, u.cell.x, u.cell.y, u.owner]
		var g: Dictionary = groups.get(gkey, {}) as Dictionary
		if g.is_empty():
			g = {"sector_id": u.sector_id, "cell": u.cell, "owner": u.owner, "ids": []}
			groups[gkey] = g
		(g["ids"] as Array).append(u.id)
	var gkeys: Array = groups.keys()
	gkeys.sort()
	for gk: Variant in gkeys:
		var grp: Dictionary = groups[gk] as Dictionary
		var all_ids: Array = grp["ids"] as Array  # уже по возрастанию id (units.keys() отсортированы)
		if all_ids.size() < 2:
			continue
		var sector_id: int = int(grp["sector_id"])
		var cell: Vector2i = grp["cell"] as Vector2i
		var owner: int = int(grp["owner"])
		if cell_has_squad(sector_id, cell):
			continue
		var chosen: Array[int] = []
		for raw: Variant in all_ids:
			if chosen.size() >= 10:
				break
			chosen.append(int(raw))
		if chosen.size() < 2:
			continue
		var ready: bool = true
		for uid2: int in chosen:
			var cu: Unit = units.get(uid2, null) as Unit
			if cu == null or cu.idle_ticks < AUTO_SQUAD_TICKS:
				ready = false
				break
		if not ready:
			continue
		var s: Squad = form_squad(owner, chosen, "")
		s.auto_formed = true
		# Сброс таймеров у всех кандидатов клетки (включая не вошедших в первые 10).
		for raw2: Variant in all_ids:
			var cu2: Unit = units.get(int(raw2), null) as Unit
			if cu2 != null:
				cu2.idle_ticks = 0
				cu2.idle_cell = cu2.cell
		refresh_all_squad_orders()
		last_auto_squad = {
			"squad_id": s.id, "tick": tick, "sector_id": sector_id,
			"cell": [cell.x, cell.y], "owner": owner,
			"member_ids": Array(s.member_ids),
		}
		formed.append(s.id)
	return formed


## v16: отступление из боя (STOP / новый MOVE / TRAVEL): убрать юнитов из ростеров дуэлей.
## Если сторона опустела — дуэль завершается. in_combat пересчитывается по оставшимся дуэлям.
func withdraw_units_from_duels(unit_ids: Array) -> void:
	if unit_ids.is_empty() or duels.is_empty():
		return
	var ids: Array[int] = []
	for raw: Variant in unit_ids:
		ids.append(int(raw))
	var keys: Array = duels.keys()
	keys.sort()
	for key: Variant in keys:
		var raw_d: Variant = duels.get(key)
		if not (raw_d is Dictionary):
			continue
		var duel: Dictionary = raw_d as Dictionary
		var changed: bool = false
		for side: String in ["a", "b"]:
			var okey: String = "order_a" if side == "a" else "order_b"
			var order: Array = duel.get(okey, []) as Array
			for i: int in range(order.size() - 1, -1, -1):
				if ids.has(int(order[i])):
					order.remove_at(i)
					changed = true
			duel[okey] = order
		if not changed:
			continue
		if (duel.get("order_a", []) as Array).is_empty() or (duel.get("order_b", []) as Array).is_empty():
			duels.erase(key)
		else:
			fill_duel_views(duel)
			duels[key] = duel
	# Полный пересчёт флагов «в бою» по оставшимся дуэлям и отрядам.
	for ukey: Variant in units.keys():
		var u: Unit = units.get(ukey, null) as Unit
		if u != null:
			u.in_combat = false
	for skey: Variant in squads.keys():
		var s: Squad = squads.get(skey, null) as Squad
		if s != null:
			s.in_combat = false
	var dkeys: Array = duels.keys()
	dkeys.sort()
	for dk: Variant in dkeys:
		var d: Dictionary = duels.get(dk, {}) as Dictionary
		for raw_a: Variant in (d.get("order_a", []) as Array):
			var ua: Unit = units.get(int(raw_a), null) as Unit
			if ua != null:
				ua.in_combat = true
		for raw_b: Variant in (d.get("order_b", []) as Array):
			var ub: Unit = units.get(int(raw_b), null) as Unit
			if ub != null:
				ub.in_combat = true
	for skey2: Variant in squads.keys():
		var s2: Squad = squads.get(skey2, null) as Squad
		if s2 == null:
			continue
		for raw_m: Variant in s2.member_ids:
			var m: Unit = units.get(int(raw_m), null) as Unit
			if m != null and m.in_combat:
				s2.in_combat = true
				break


## Восстановить двусторонние ссылки Unit.squad_id <-> Squad.member_ids после загрузки.
## Битая/одиночная ссылка отряда распускается; next_squad_id поднимается выше max id.
func rebuild_squad_links() -> void:
	for key: Variant in units.keys():
		var u0: Unit = units[key] as Unit
		if u0 != null:
			u0.squad_id = 0
	var max_id: int = 0
	var sids: Array = squads.keys()
	sids.sort()
	for key2: Variant in sids:
		var s: Squad = squads[key2] as Squad
		if s == null:
			squads.erase(key2)
			continue
		var alive: Array[int] = []
		for raw: Variant in s.member_ids:
			var mid: int = int(raw)
			var u: Unit = units.get(mid, null) as Unit
			if u == null or u.is_dead() or u.owner != s.owner or alive.has(mid):
				continue
			if u.squad_id != 0:
				continue  # уже занят другим (восстановленным ранее) отрядом
			alive.append(mid)
		if alive.size() < 2:
			squads.erase(key2)
			continue
		s.member_ids = alive
		if not alive.has(s.leader_id):
			s.leader_id = alive[0]
		var leader: Unit = units.get(s.leader_id, null) as Unit
		if leader != null:
			s.sector_id = leader.sector_id
			s.cell = leader.cell
		for mid2: int in alive:
			var m: Unit = units.get(mid2, null) as Unit
			if m != null:
				m.squad_id = s.id
		max_id = maxi(max_id, s.id)
	next_squad_id = maxi(next_squad_id, max_id + 1)


## Пересчитать представление дуэли (active/reserve/pairs) из order_a/order_b.
## Пары позиционные: active_a[i] против active_b[i]; P = min(живых A, живых B, 10).
func fill_duel_views(duel: Dictionary) -> void:
	var oa: Array = duel.get("order_a", []) as Array
	var ob: Array = duel.get("order_b", []) as Array
	var p: int = mini(mini(oa.size(), ob.size()), 10)
	var active_a: Array[int] = []
	var active_b: Array[int] = []
	var reserve_a: Array[int] = []
	var reserve_b: Array[int] = []
	var pairs: Array = []
	for i: int in range(oa.size()):
		var uid: int = int(oa[i])
		if i < p:
			active_a.append(uid)
		else:
			reserve_a.append(uid)
	for j: int in range(ob.size()):
		var uid2: int = int(ob[j])
		if j < p:
			active_b.append(uid2)
		else:
			reserve_b.append(uid2)
	for k: int in range(p):
		pairs.append({"a": active_a[k], "b": active_b[k]})
	duel["active_a"] = active_a
	duel["active_b"] = active_b
	duel["reserve_a"] = reserve_a
	duel["reserve_b"] = reserve_b
	duel["pairs"] = pairs


## Восстановить/почистить дуэли после загрузки (мёртвые и чужие id убираются).
func rebuild_duels() -> void:
	var keys: Array = duels.keys()
	keys.sort()
	var max_id: int = 0
	for key: Variant in keys:
		var raw: Variant = duels.get(key)
		if not (raw is Dictionary):
			duels.erase(key)
			continue
		var duel: Dictionary = raw as Dictionary
		var did: int = int(duel.get("id", int(key)))
		var oa: Array[int] = []
		for raw_a: Variant in (duel.get("order_a", []) as Array):
			var uid: int = int(raw_a)
			var u: Unit = units.get(uid, null) as Unit
			if u != null and not u.is_dead() and u.owner == int(duel.get("owner_a", -1)) and not oa.has(uid):
				oa.append(uid)
		var ob: Array[int] = []
		for raw_b: Variant in (duel.get("order_b", []) as Array):
			var uid2: int = int(raw_b)
			var u2: Unit = units.get(uid2, null) as Unit
			if u2 != null and not u2.is_dead() and u2.owner == int(duel.get("owner_b", -1)) and not ob.has(uid2):
				ob.append(uid2)
		if oa.is_empty() or ob.is_empty():
			duels.erase(key)
			continue
		duel["id"] = did
		duel["order_a"] = oa
		duel["order_b"] = ob
		fill_duel_views(duel)
		duels.erase(key)
		duels[did] = duel
		max_id = maxi(max_id, did)
	next_duel_id = maxi(next_duel_id, max_id + 1)


# ---------------------------------------------------------------- ГПСЧ систем и хеш состояния

## FNV-1a (32 бита) — своя реализация вместо String.hash(): поведение встроенного
## хеша может меняться между версиями движка.
static func fnv1a_32(text: String, seed_value: int = 2166136261) -> int:
	var h: int = seed_value & 0xFFFFFFFF
	for i: int in range(text.length()):
		h = (h ^ (text.unicode_at(i) & 0xFF)) & 0xFFFFFFFF
		h = (h * 16777619) & 0xFFFFFFFF
	return h


## Seed ГПСЧ системы: FNV-1a(world seed, system name).
static func system_seed(world_seed: int, system_name_value: String) -> int:
	return fnv1a_32("%d|%s" % [world_seed, system_name_value])


## Свой DetRng для системы (создаётся при первом обращении; последовательности
## существующих систем не зависят от появления новых).
func rng_for_system(system_name_value: String) -> DetRng:
	if system_rngs.has(system_name_value):
		return system_rngs[system_name_value] as DetRng
	var world_seed: int = planet.seed_value if planet != null else 0
	var r: DetRng = DetRng.new(system_seed(world_seed, system_name_value))
	system_rngs[system_name_value] = r
	return r


## Каноническая запись значения: ключи словарей сортируются, float округляется до 1e-4.
static func canonical(value: Variant) -> String:
	if value is Dictionary:
		var d: Dictionary = value
		var keys: Array[String] = []
		for k: Variant in d.keys():
			keys.append(String(k))
		keys.sort()
		var parts: Array[String] = []
		for k: String in keys:
			parts.append(k + "=" + canonical(d.get(k)))
		return "{" + ",".join(parts) + "}"
	if value is Array:
		var parts2: Array[String] = []
		for item: Variant in (value as Array):
			parts2.append(canonical(item))
		return "[" + ",".join(parts2) + "]"
	if value is bool:
		return "1" if bool(value) else "0"
	if value is float:
		return "%.4f" % float(value)
	if value is Vector2i:
		var v: Vector2i = value
		return "%d:%d" % [v.x, v.y]
	return str(value)


## Часть хеша, относящаяся только к игроку player_id: его юниты, склады, колонии,
## здания, технологии/исследования и производство. Прогресс исследований другого
## игрока эту часть не меняет (раздел 2.9).
func player_state_hash(player_id: int) -> int:
	var lines: Array[String] = []
	var uids: Array = units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = units[key]
		if u.owner != player_id:
			continue
		var sk: Dictionary = {}
		for k: Variant in u.skills.keys():
			sk[String(k)] = int(u.skills[k])
		var xp: Dictionary = {}
		for k: Variant in u.skill_xp.keys():
			xp[String(k)] = float(u.skill_xp[k])
		lines.append("u %d sect=%d cell=%d:%d owner=%d hp=%.4f s=%.4f skills=%s xp=%s eq=%s order=%s at=%s in_combat=%d squad=%d idle=%d:%d:%d job=%s skill=%s prof=%s sched=%s week=%s prio=%s auto=%d carry=%s:%d/%d travel=%d:%d hides=%d cd=%.4f debt=%.4f" % [
			u.id, u.sector_id, u.cell.x, u.cell.y, u.owner, u.hp, u.satiety,
			canonical(sk), canonical(xp), canonical(u.equipment), u.order_kind,
			"%d:%d" % [u.order_cell.x, u.order_cell.y], 1 if u.in_combat else 0,
			u.squad_id, u.idle_ticks, u.idle_cell.x, u.idle_cell.y,
			u.order_job, u.order_skill,
			"%s|%s|%d" % [u.name, u.gender, u.age], canonical(u.schedule), canonical(u.weekly_schedule), canonical(u.priorities),
			1 if u.auto_order else 0, u.carry_type, u.carry_amount, u.carry_capacity, u.travel_target_sector, u.travel_target_cell.x,
			u.hunt_hides_pending, u.hunt_cooldown, u.sleep_debt])
		lines.append("u_origin %d origin=%s traits=%s tp=%d" % [
			u.id, u.origin_id, ",".join(PackedStringArray(u.traits)), u.trait_points])
	# v16: отряды игрока (порядок участников важен для ротации в бою).
	var squad_keys: Array = squads.keys()
	squad_keys.sort()
	for key: Variant in squad_keys:
		var s: Squad = squads[key] as Squad
		if s == null or s.owner != player_id:
			continue
		var mem_parts: PackedStringArray = PackedStringArray()
		for raw_mid: Variant in s.member_ids:
			mem_parts.append(str(int(raw_mid)))
		lines.append("squad %d owner=%d sector=%d leader=%d cell=%d:%d members=%s name=%s order=%s at=%d:%d target=%d in_combat=%d auto=%d" % [
			s.id, s.owner, s.sector_id, s.leader_id, s.cell.x, s.cell.y, ",".join(mem_parts), s.name,
			s.order_kind, s.order_cell.x, s.order_cell.y, s.target_unit_id, 1 if s.in_combat else 0,
			1 if s.auto_formed else 0])
	for sp: Stockpile in stockpiles_of(player_id):
		lines.append("stockpile %d colony=%d %s" % [sp.id, sp.colony_id, canonical(sp.stock)])
	for key: Variant in colonies.keys():
		var c: Colony = colonies[key]
		if c.owner != player_id:
			continue
		lines.append("colony %d sector=%d cell=%d:%d stage=%d pop=%d fert=%.4f stock=%s" % [
			c.id, c.sector_id, c.cell.x, c.cell.y, c.stage, c.population, c.fertility, canonical(c.stock)])
		for b: Building in c.buildings:
			lines.append("b %d %s %d:%d done=%d w=%.4f/%.4f recipe=%s status=%s" % [
				b.id, b.type_id, b.cell.x, b.cell.y, 1 if b.complete else 0,
				b.work_done, b.work_required, b.recipe_id, b.idle_reason])
			# Многоcелочность: footprint и список клеток входят в состояние.
			var fp_parts: PackedStringArray = PackedStringArray()
			for fp_cell: Vector2i in BuildingFootprint.building_cells(b):
				fp_parts.append("%d:%d" % [fp_cell.x, fp_cell.y])
			lines.append("b_footprint %d fp=%d cells=%s" % [b.id, b.footprint, ",".join(fp_parts)])
	lines.append("techs " + canonical(_player_techs(player_id)))
	lines.append("research " + canonical(research.get(player_id, {}) as Dictionary))
	lines.append("research_queue " + canonical(research_queue.get(player_id, []) as Array))
	lines.append("production " + canonical(_player_production(player_id)))
	return fnv1a_32("\n".join(lines))


## Полный хеш состояния мира (раздел 2.7): сортированные ключи, float округляются до 1e-4.
## Включает: seed, tick, часы, ресурсы клеток, юнитов (позиция, сытость, навыки,
## экипировка, здоровье), склады/колонии/здания/технологии по player_id, очередь команд.
func state_hash() -> int:
	var lines: Array[String] = []
	# v17: видимость/память нормализуются перед хешированием (детерминированно от состояния).
	normalize_visibility()
	lines.append("seed=%d" % (planet.seed_value if planet != null else 0))
	lines.append("tick=%d" % tick)
	lines.append("clock=%s" % canonical({"speed": clock.speed, "paused": clock.paused}))
	if planet != null:
		var sectors: Array[Sector] = planet.sectors.duplicate()
		sectors.sort_custom(func(a: Sector, b: Sector) -> bool: return a.id < b.id)
		for s: Sector in sectors:
			lines.append("sector %d biome=%s threat=%.4f owner=%d" % [s.id, s.biome, s.threat, s.owner])
			for c: SectorCell in s.cells:
				if c.resource == "" and c.dropped_items.is_empty():
					continue
				lines.append("cell %d:%d %s %.4f/%d %s" % [
					c.x, c.y, c.resource, c.amount, c.height, ",".join(c.dropped_items)])
			var dens: Array[Dictionary] = s.dens.duplicate()
			dens.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("id", 0)) < int(b.get("id", 0)))
			for den: Dictionary in dens:
				var dc: Vector2i = den.get("cell", Vector2i(-1, -1)) as Vector2i
				lines.append("den %d sector=%d cell=%d:%d timer=%.4f" % [
					int(den.get("id", 0)), s.id, dc.x, dc.y, float(den.get("spawn_timer", 0.0))])
			var sector_animals: Array[Dictionary] = animals_in_sector(s.id)
			for animal: Dictionary in sector_animals:
				var ac: Vector2i = animal.get("cell", Vector2i(-1, -1)) as Vector2i
				lines.append("animal %d %s sector=%d cell=%d:%d den=%d state=%s hp=%.4f/%.4f timer=%.4f hop=%.4f" % [
					int(animal.get("id", 0)), String(animal.get("species", "")), s.id, ac.x, ac.y,
					int(animal.get("den_id", 0)), String(animal.get("state", "")),
					float(animal.get("hp", 0.0)), float(animal.get("max_hp", 0.0)),
					float(animal.get("timer", 0.0)), float(animal.get("hop_timer", 0.0))])
	var uids: Array = units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = units[key]
		lines.append("unit %d owner=%d sector=%d cell=%d:%d hp=%.4f s=%.4f joy=%.4f type=%s squad=%d in_combat=%d idle=%d:%d:%d carry=%s:%d hides=%d hunt_cd=%.4f debt=%.4f" % [
			u.id, u.owner, u.sector_id, u.cell.x, u.cell.y, u.hp, u.satiety, u.joy, u.type_id,
			u.squad_id, 1 if u.in_combat else 0,
			u.idle_ticks, u.idle_cell.x, u.idle_cell.y,
			u.carry_type, u.carry_amount, u.hunt_hides_pending, u.hunt_cooldown, u.sleep_debt])
		lines.append("unit_extra %d prof=%s|%s|%d sched=%s week=%s prio=%s" % [
			u.id, u.name, u.gender, u.age, canonical(u.schedule), canonical(u.weekly_schedule), canonical(u.priorities)])
		lines.append("unit_origin %d origin=%s traits=%s tp=%d" % [
			u.id, u.origin_id, ",".join(PackedStringArray(u.traits)), u.trait_points])
	# v16: отряды и парные дуэли — состояние симуляции (входят в state_hash и сейв).
	var squad_keys: Array = squads.keys()
	squad_keys.sort()
	for key: Variant in squad_keys:
		var s: Squad = squads[key] as Squad
		if s == null:
			continue
		var mem_parts: PackedStringArray = PackedStringArray()
		for raw_mid: Variant in s.member_ids:
			mem_parts.append(str(int(raw_mid)))
		lines.append("squad %d owner=%d sector=%d leader=%d cell=%d:%d members=%s name=%s order=%s at=%d:%d target=%d in_combat=%d auto=%d" % [
			s.id, s.owner, s.sector_id, s.leader_id, s.cell.x, s.cell.y, ",".join(mem_parts), s.name,
			s.order_kind, s.order_cell.x, s.order_cell.y, s.target_unit_id, 1 if s.in_combat else 0,
			1 if s.auto_formed else 0])
	var duel_keys: Array = duels.keys()
	duel_keys.sort()
	for key: Variant in duel_keys:
		var duel: Dictionary = duels[key] as Dictionary
		if duel.is_empty():
			continue
		var oa_parts: PackedStringArray = PackedStringArray()
		for raw_a: Variant in (duel.get("order_a", []) as Array):
			oa_parts.append(str(int(raw_a)))
		var ob_parts: PackedStringArray = PackedStringArray()
		for raw_b: Variant in (duel.get("order_b", []) as Array):
			ob_parts.append(str(int(raw_b)))
		lines.append("duel %d sector=%d owners=%d,%d squads=%d,%d order_a=%s order_b=%s round=%d next=%d started=%d" % [
			int(duel.get("id", int(key))), int(duel.get("sector_id", -1)),
			int(duel.get("owner_a", 0)), int(duel.get("owner_b", 0)),
			int(duel.get("squad_a", 0)), int(duel.get("squad_b", 0)),
			",".join(oa_parts), ",".join(ob_parts),
			int(duel.get("round", 0)), int(duel.get("next_round_tick", 0)), int(duel.get("started_tick", 0))])
	for key: Variant in work_tasks.keys():
		var t: WorkTask = world_task(key)
		if t != null:
			lines.append("task %d %s %d %.4f/%.4f" % [t.id, t.kind, t.colony_id, t.work_done, t.work_required])
	# Этап 6: разведка и кулдауны грабежа — состояние симуляции (команды EXPLORE/LOOT_SETTLEMENT).
	var exp_ids: Array = explored.keys()
	exp_ids.sort()
	for key: Variant in exp_ids:
		var secs: Array = (explored[key] as Dictionary).keys()
		secs.sort()
		var parts: PackedStringArray = PackedStringArray()
		for sid: Variant in secs:
			if bool((explored[key] as Dictionary)[sid]):
				parts.append(str(int(sid)))
		lines.append("explored %d %s" % [int(key), ",".join(parts)])
	# v17: туман войны — текущая видимость и память клеток (входят в state_hash).
	if planet != null:
		var vis_sectors: Array[Sector] = planet.sectors.duplicate()
		vis_sectors.sort_custom(func(a: Sector, b: Sector) -> bool: return a.id < b.id)
		for vs: Sector in vis_sectors:
			for vc: SectorCell in vs.cells:
				if vc.visible_by.is_empty() and vc.explored_by.is_empty():
					continue
				var vids: Array = vc.visible_by.duplicate()
				vids.sort()
				var eids: Array = vc.explored_by.duplicate()
				eids.sort()
				var vp: PackedStringArray = PackedStringArray()
				for vi: Variant in vids:
					vp.append(str(int(vi)))
				var ep: PackedStringArray = PackedStringArray()
				for ei: Variant in eids:
					ep.append(str(int(ei)))
				lines.append("vis %d %d:%d v=%s e=%s" % [vs.id, vc.x, vc.y, ",".join(vp), ",".join(ep)])
	var cd_ids: Array = loot_cooldowns.keys()
	cd_ids.sort()
	for key: Variant in cd_ids:
		lines.append("loot_cd %d %d" % [int(key), int(loot_cooldowns[key])])
	lines.append("wildlife ready=%d next_animal_id=%d" % [1 if wildlife_initialized else 0, next_animal_id])
	# ГПСЧ систем (включая "combat") — состояние симуляции; нужно для детерминизма сети/сейвов.
	var rng_names: Array = system_rngs.keys()
	rng_names.sort()
	var rng_parts: PackedStringArray = PackedStringArray()
	for rname: Variant in rng_names:
		var rng_obj: DetRng = system_rngs[rname] as DetRng
		if rng_obj != null:
			rng_parts.append("%s=%d" % [String(rname), rng_obj.get_state()])
	lines.append("rngs " + ",".join(rng_parts))
	lines.append("next_ids=%d,%d,%d,%d,%d,%d,%d,%d,%d,%d" % [next_unit_id, next_colony_id, next_task_id, next_building_id, next_stockpile_id, command_queue.count, next_command_seq, next_animal_id, next_squad_id, next_duel_id])
	var pids: Array[int] = player_ids.duplicate()
	pids.sort()
	for pid: int in pids:
		lines.append("player %d part=%d" % [pid, player_state_hash(pid)])
	# Игроки, которых нет в player_ids, но чьи данные есть в состоянии (страховка).
	for key: Variant in techs.keys():
		if not pids.has(int(key)):
			lines.append("extra player %d part=%d" % [int(key), player_state_hash(int(key))])
	for key: Variant in research_queue.keys():
		if not pids.has(int(key)) and not (research_queue[key] as Array).is_empty():
			lines.append("extra queue player %d part=%d" % [int(key), player_state_hash(int(key))])
	for c: Command in command_queue.all_sorted():
		lines.append("cmd " + canonical(c.to_dict()) + " issued=%d exec=%d seq=%d" % [c.issued_tick, c.execute_tick, c.seq])
	return fnv1a_32("\n".join(lines))


## Хелпер для state_hash: задача по ключу словаря work_tasks.
func world_task(key: Variant) -> WorkTask:
	return work_tasks.get(key, null) as WorkTask


## Короткая подпись состояния планеты (для отладки и консольных тестов).
func describe_planet() -> String:
	var lines: PackedStringArray = PackedStringArray()
	if planet == null:
		return "<нет планеты>"
	lines.append("Planet seed=%d grid=%dx%d sector=%dx%d sectors=%d" % [
		planet.seed_value, planet.columns, planet.rows, planet.width, planet.height, planet.sectors.size()])
	for s: Sector in planet.sectors:
		lines.append("  sector %d (%d,%d) biome=%s threat=%.2f passable=%d capital=%s neighbors=%s" % [
			s.id, s.grid_pos.x, s.grid_pos.y, s.biome, s.threat, s.passable_count(),
			str(s.is_capital), str(s.neighbors)])
	return "\n".join(lines)
