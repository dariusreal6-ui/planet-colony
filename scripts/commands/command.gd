class_name Command
extends RefCounted
## Команда игрока (или ИИ). Это единственный способ изменить состояние мира.
## Сериализуема в Dictionary — на этапе 7 такие команды пойдут по сети.

const MOVE: String = "move"
const STOP: String = "stop"
const ATTACK: String = "attack"
const PATROL: String = "patrol"
## Этап 4 (схема управления): атака-марш и удержание позиции.
## ATTACK_MOVE — идти в точку и атаковать встреченных врагов (бой — этап 3).
## HOLD_POSITION — стоять на месте и не преследовать отступающих.
const ATTACK_MOVE: String = "attack_move"
const HOLD_POSITION: String = "hold_position"
const BUILD: String = "build"
const GATHER: String = "gather"
## Наполнение мира: ручной приказ охоты на зайца в клетке (ПКМ по животному).
const HUNT: String = "hunt"
const RESEARCH: String = "research"
## Этап 2: основать колонию и поднять её стадию.
const FOUND_COLONY: String = "found_colony"
const UPGRADE_COLONY: String = "upgrade_colony"
## Улучшение готового здания (склад -> ратуша) на той же клетке; id здания сохраняется.
const UPGRADE_BUILDING: String = "upgrade_building"
## Этап 3: общий темп игры — пауза и скорость x1 / x2 / x4.
## Команда ОТ ЛЮБОГО игрока меняет одни и те же часы мира (см. WorldState.clock).
const TIME_CONTROL: String = "time_control"
## Этап 5: обучение, экипировка, рецепт здания, исследование, разовое задание.
const TEACH: String = "teach"
const EQUIP_ITEM: String = "equip_item"
const UNEQUIP_ITEM: String = "unequip_item"
const START_RESEARCH: String = "start_research"
## Очередь исследований: отмена/удаление из очереди (с возвратом материалов) и сдвиг позиции.
const CANCEL_RESEARCH: String = "cancel_research"
## Синоним CANCEL_RESEARCH (для UI/сетевых клиентов, приславших remove_research).
const REMOVE_RESEARCH: String = "remove_research"
const MOVE_RESEARCH: String = "move_research"
const SET_RECIPE: String = "set_recipe"
const ODD_JOB: String = "odd_job"
## Этап 6 (глобальная карта): команды поселений и разведки.
## FOUND_SETTLEMENT — основать поселение в пустом секторе (colony.json -> found);
## DESTROY_SETTLEMENT — уничтожить своё поселение; RENAME_SETTLEMENT — переименовать (не в state_hash);
## LOOT_SETTLEMENT — разграбить чужое поселение (loot_share/кулдаун из settlement_actions.json);
## INVADE_SETTLEMENT — вторжение в чужое поселение (через существующий CombatSystem);
## SEND_RESOURCES и SET_ALLIANCE — явные отказы "not_implemented" в этой версии;
## EXPLORE — разведать сектор (заготовка тумана войны).
const FOUND_SETTLEMENT: String = "found_settlement"
const DESTROY_SETTLEMENT: String = "destroy_settlement"
const RENAME_SETTLEMENT: String = "rename_settlement"
const LOOT_SETTLEMENT: String = "loot_settlement"
const INVADE_SETTLEMENT: String = "invade_settlement"
const SEND_RESOURCES: String = "send_resources"
const SET_ALLIANCE: String = "set_alliance"
const EXPLORE: String = "explore"
## Этап A (управление колонистами): приоритет вида работы и блок расписания.
## SET_PRIORITY — приоритет work_type (0 — выключено, 1..4) для одного колониста;
## SET_SCHEDULE — блок расписания (sleep/work/rest/free) в час hour для вида дня day_kind.
const SET_PRIORITY: String = "set_priority"
const SET_SCHEDULE: String = "set_schedule"
## Этап D: ПКМ по своей недостроенной постройке — назначить выбранных колонистов на её задачу.
const ASSIGN_BUILD: String = "assign_build"
## Этап D: переопределить блок недельного графика для дня week_day (0=Пн..6=Вс), hour.
const SET_WEEKLY_BLOCK: String = "set_weekly_block"
## Этап E: автоматический многошаговый маршрут в целевой сектор (params["sector_id"]).
const TRAVEL: String = "travel"
## Этап R: разобрать своё готовое здание (внутри не должно быть колонистов).
const DISMANTLE_BUILDING: String = "dismantle_building"
## Этап R2: перенести своё готовое здание на свободную клетку (без потери типа/рецепта/прогресса).
const MOVE_BUILDING: String = "move_building"
## v16: отряды (2..10 юнитов одного владельца в одном секторе).
## FORM_SQUAD — собрать/переформировать отряд из unit_ids; DISBAND_SQUAD — распустить;
## SQUAD_MOVE / SQUAD_ATTACK_MOVE / SQUAD_ATTACK / SQUAD_STOP / SQUAD_HOLD — приказы отряду
## (params["squad_id"]; у атаки — params["target_unit_id"] и/или target_cell).
const FORM_SQUAD: String = "form_squad"
const DISBAND_SQUAD: String = "disband_squad"
const SQUAD_MOVE: String = "squad_move"
const SQUAD_ATTACK_MOVE: String = "squad_attack_move"
const SQUAD_ATTACK: String = "squad_attack"
const SQUAD_STOP: String = "squad_stop"
const SQUAD_HOLD: String = "squad_hold"

## Типы целей команды (target_type) для проверки авторитета (раздел 2.3).
const TARGET_UNIT: String = "unit"
const TARGET_BUILDING: String = "building"
const TARGET_COLONY: String = "colony"
const TARGET_STOCKPILE: String = "stockpile"
const TARGET_SECTOR: String = "sector"
const TARGET_TECH: String = "tech"
const TARGET_JOB: String = "job"

## Действия команды TIME_CONTROL (params["action"]).
const TIME_PAUSE: String = "pause"
const TIME_RESUME: String = "resume"
const TIME_TOGGLE_PAUSE: String = "toggle_pause"
const TIME_SET_SPEED: String = "set_speed"
const TIME_SPEED_UP: String = "speed_up"
const TIME_SPEED_DOWN: String = "speed_down"

var type: String = ""
## Инициатор: id фракции (игрока).
var player: int = 0
## Отряд (id юнитов).
var unit_ids: Array[int] = []
## Целевая позиция (клетка в секторе unit.sector_id) / целевая клетка ресурса.
var target_cell: Vector2i = Vector2i(-1, -1)
var target_id: int = 0
## Тип целевой сущности (target_type, раздел 2.1/2.3): "" | unit | building | colony | ...
var target_type: String = ""
## Произвольные параметры (например, id здания при построике).
var params: Dictionary = {}
## Этап 5 (раздел 2.1): тик нажатия, тик применения и порядковый номер команды.
## issued_tick/execute_tick = -1 — «не задано»: тик подставит CommandProcessor/транспорт.
var issued_tick: int = -1
var execute_tick: int = -1
var seq: int = 0


static func _to_ids(units: Array) -> Array[int]:
	var ids: Array[int] = []
	for u: Variant in units:
		ids.append(int(u))
	return ids


## append = true (клавиша Shift): приказ НЕ заменяет текущий, а встаёт в очередь юнита
## и выполняется после окончания предыдущего.
static func make_move(player_id: int, units: Array, cell: Vector2i, append: bool = false) -> Command:
	var c: Command = Command.new()
	c.type = MOVE
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_cell = cell
	if append:
		c.params["append"] = true
	return c


## Атака-марш: идти в точку, атакуя врагов на пути.
static func make_attack_move(player_id: int, units: Array, cell: Vector2i, append: bool = false) -> Command:
	var c: Command = Command.new()
	c.type = ATTACK_MOVE
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_cell = cell
	if append:
		c.params["append"] = true
	return c


## Удержание позиции: остановиться и не преследовать врагов.
static func make_hold_position(player_id: int, units: Array, append: bool = false) -> Command:
	var c: Command = Command.new()
	c.type = HOLD_POSITION
	c.player = player_id
	c.unit_ids = _to_ids(units)
	if append:
		c.params["append"] = true
	return c


static func make_stop(player_id: int, units: Array) -> Command:
	var c: Command = Command.new()
	c.type = STOP
	c.player = player_id
	c.unit_ids = _to_ids(units)
	return c


static func make_attack(player_id: int, units: Array, target_unit_id: int) -> Command:
	var c: Command = Command.new()
	c.type = ATTACK
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_id = target_unit_id
	return c


## Добыча: колонисты идут к клетке с ресурсом и собирают его на склад колонии.
static func make_gather(player_id: int, units: Array, resource_cell: Vector2i, append: bool = false) -> Command:
	var c: Command = Command.new()
	c.type = GATHER
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_cell = resource_cell
	if append:
		c.params["append"] = true
	return c


## Охота: колонисты идут к зайцу в клетке target_cell и добывают мясо/шкуры.
static func make_hunt(player_id: int, units: Array, target_cell: Vector2i, append: bool = false) -> Command:
	var c: Command = Command.new()
	c.type = HUNT
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_cell = target_cell
	if append:
		c.params["append"] = true
	return c


## Патруль: юниты ходят по кругу через указанные точки (по порядку).
static func make_patrol(player_id: int, units: Array, points: Array, append: bool = false) -> Command:
	var c: Command = Command.new()
	c.type = PATROL
	c.player = player_id
	c.unit_ids = _to_ids(units)
	var pts: Array = []
	for p: Variant in points:
		if p is Vector2i:
			pts.append([(p as Vector2i).x, (p as Vector2i).y])
	c.params["points"] = pts
	if append:
		c.params["append"] = true
	return c


## Постройка здания в колонии: colony_id — в какой колонии, type_id — тип из buildings.json,
## cell — клетка стройплощадки.
static func make_build(player_id: int, colony_id: int, type_id: String, cell: Vector2i, units: Array = []) -> Command:
	var c: Command = Command.new()
	c.type = BUILD
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_cell = cell
	c.params["colony_id"] = colony_id
	c.params["type_id"] = type_id
	return c


## Присоединить выбранных колонистов к уже существующей стройке (ПКМ по зданию).
static func make_assign_build(player_id: int, units: Array, building_id: int) -> Command:
	var c: Command = Command.new()
	c.type = ASSIGN_BUILD
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_id = building_id
	c.target_type = TARGET_BUILDING
	c.params["building_id"] = building_id
	return c


## Улучшить готовое своё здание (например, warehouse -> town_hall). Стоимость/работа/цель —
## из buildings.json: entry["upgrade_to"], затем entry целевого типа.
static func make_upgrade_building(player_id: int, building_id: int, units: Array = []) -> Command:
	var c: Command = Command.new()
	c.type = UPGRADE_BUILDING
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_id = building_id
	c.target_type = TARGET_BUILDING
	c.params["building_id"] = building_id
	return c


static func make_set_weekly_block(player_id: int, unit_id: int, week_day: int, hour: int, block: String) -> Command:
	var c: Command = Command.new()
	c.type = SET_WEEKLY_BLOCK
	c.player = player_id
	c.unit_ids = _to_ids([unit_id])
	c.target_id = unit_id
	c.target_type = TARGET_UNIT
	c.params["unit_id"] = unit_id
	c.params["week_day"] = week_day
	c.params["hour"] = hour
	c.params["block"] = block
	return c


static func make_travel(player_id: int, units: Array, target_sector: int, target_cell: Vector2i = Vector2i(-1, -1)) -> Command:
	var c: Command = Command.new()
	c.type = TRAVEL
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.params["sector_id"] = target_sector
	c.params["target_cell"] = [target_cell.x, target_cell.y]
	return c


static func make_dismantle_building(player_id: int, building_id: int) -> Command:
	var c: Command = Command.new()
	c.type = DISMANTLE_BUILDING
	c.player = player_id
	c.target_id = building_id
	c.target_type = TARGET_BUILDING
	c.params["building_id"] = building_id
	return c


## Перенести готовое своё здание building_id в клетку cell (та же колония/сектор).
static func make_move_building(player_id: int, building_id: int, cell: Vector2i) -> Command:
	var c: Command = Command.new()
	c.type = MOVE_BUILDING
	c.player = player_id
	c.target_id = building_id
	c.target_type = TARGET_BUILDING
	c.target_cell = cell
	c.params["building_id"] = building_id
	return c


# ---------------------------------------------------------------- v16: отряды

## Собрать отряд из 2..10 своих живых юнитов одного сектора (желательно одной клетки).
## name — необязательное имя отряда. Результат: {ok, squad_id, ...}.
static func make_form_squad(player_id: int, units: Array, name: String = "") -> Command:
	var c: Command = Command.new()
	c.type = FORM_SQUAD
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.params["name"] = name
	return c


## Распустить свой отряд squad_id (участники остаются соло, их приказы не меняются).
static func make_disband_squad(player_id: int, squad_id: int) -> Command:
	var c: Command = Command.new()
	c.type = DISBAND_SQUAD
	c.player = player_id
	c.target_id = squad_id
	c.params["squad_id"] = squad_id
	return c


## Приказ отряду идти в клетку cell (append=true — поставить в очередь каждому участнику).
static func make_squad_move(player_id: int, squad_id: int, cell: Vector2i, append: bool = false) -> Command:
	var c: Command = Command.new()
	c.type = SQUAD_MOVE
	c.player = player_id
	c.target_cell = cell
	c.target_id = squad_id
	c.params["squad_id"] = squad_id
	if append:
		c.params["append"] = true
	return c


## Атака-марш отряда: все участники идут к клетке cell и атакуют встреченных врагов.
static func make_squad_attack_move(player_id: int, squad_id: int, cell: Vector2i) -> Command:
	var c: Command = Command.new()
	c.type = SQUAD_ATTACK_MOVE
	c.player = player_id
	c.target_cell = cell
	c.target_id = squad_id
	c.params["squad_id"] = squad_id
	return c


## Атака отрядом. target_unit_id > 0 — конкретный враг (все участники получают ORDER_ATTACK;
## его отряд/соседи становятся второй стороной дуэли). target_unit_id == 0 и cell задана —
## атаковать ближайшего врага в клетке/рядом, иначе attack-move к клетке.
static func make_squad_attack(player_id: int, squad_id: int, target_unit_id: int = 0, cell: Vector2i = Vector2i(-1, -1)) -> Command:
	var c: Command = Command.new()
	c.type = SQUAD_ATTACK
	c.player = player_id
	c.target_id = target_unit_id
	c.target_cell = cell
	c.params["squad_id"] = squad_id
	c.params["target_unit_id"] = target_unit_id
	return c


## Остановить отряд: все участники получают STOP (очистка приказов и пути).
static func make_squad_stop(player_id: int, squad_id: int) -> Command:
	var c: Command = Command.new()
	c.type = SQUAD_STOP
	c.player = player_id
	c.target_id = squad_id
	c.params["squad_id"] = squad_id
	return c


## Удержание позиции отрядом: все участники получают ORDER_HOLD.
static func make_squad_hold(player_id: int, squad_id: int) -> Command:
	var c: Command = Command.new()
	c.type = SQUAD_HOLD
	c.player = player_id
	c.target_id = squad_id
	c.params["squad_id"] = squad_id
	return c


## Основать колонию: колонисты (unit_ids) должны стоять в клетке cell.
static func make_found_colony(player_id: int, units: Array, cell: Vector2i) -> Command:
	var c: Command = Command.new()
	c.type = FOUND_COLONY
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_cell = cell
	return c


## Поднять стадию колонии (стоимость и работа — из colony.json, stages[stage+1]).
static func make_upgrade_colony(player_id: int, colony_id: int, units: Array = []) -> Command:
	var c: Command = Command.new()
	c.type = UPGRADE_COLONY
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.params["colony_id"] = colony_id
	return c


## Управление общим темпом игры: пауза и скорость.
## Отряд не нужен — команду может подать любой игрок.
static func _make_time(player_id: int, action: String) -> Command:
	var c: Command = Command.new()
	c.type = TIME_CONTROL
	c.player = player_id
	c.params["action"] = action
	return c


static func make_time_pause(player_id: int) -> Command:
	return _make_time(player_id, TIME_PAUSE)


static func make_time_resume(player_id: int) -> Command:
	return _make_time(player_id, TIME_RESUME)


static func make_time_toggle_pause(player_id: int) -> Command:
	return _make_time(player_id, TIME_TOGGLE_PAUSE)


static func make_time_set_speed(player_id: int, speed: float) -> Command:
	var c: Command = _make_time(player_id, TIME_SET_SPEED)
	c.params["speed"] = speed
	return c


static func make_time_speed_up(player_id: int) -> Command:
	return _make_time(player_id, TIME_SPEED_UP)


static func make_time_speed_down(player_id: int) -> Command:
	return _make_time(player_id, TIME_SPEED_DOWN)


# ---------------------------------------------------------------- Этап 5: новые команды

## Обучение: учитель (teacher_id) учит ученика (student_id) навыку skill.
## Проверки (уровень учителя, разница уровней, одно поселение) — в CommandProcessor и SkillsSystem.
static func make_teach(player_id: int, teacher_id: int, student_id: int, skill: String = "") -> Command:
	var c: Command = Command.new()
	c.type = TEACH
	c.player = player_id
	c.unit_ids = _to_ids([teacher_id])
	c.target_id = student_id
	c.target_type = TARGET_UNIT
	c.params["skill"] = skill
	return c


## Надеть предмет item_id на колониста unit_id (предмет списывается со склада игрока).
static func make_equip_item(player_id: int, unit_id: int, item_id: String) -> Command:
	var c: Command = Command.new()
	c.type = EQUIP_ITEM
	c.player = player_id
	c.unit_ids = _to_ids([unit_id])
	c.target_id = unit_id
	c.target_type = TARGET_UNIT
	c.params["item_id"] = item_id
	return c


## Снять предмет из слота slot (weapon / armour / tool / headwear) — он вернётся на склад.
static func make_unequip_item(player_id: int, unit_id: int, slot: String) -> Command:
	var c: Command = Command.new()
	c.type = UNEQUIP_ITEM
	c.player = player_id
	c.unit_ids = _to_ids([unit_id])
	c.target_id = unit_id
	c.target_type = TARGET_UNIT
	c.params["slot"] = slot
	return c


## Начать исследование технологии tech_id (дерево у каждого игрока своё, shared: false).
## Теперь ДОБАВЛЯЕТ технологию в конец очереди; первая в очереди становится активной.
static func make_start_research(player_id: int, tech_id: String) -> Command:
	var c: Command = Command.new()
	c.type = START_RESEARCH
	c.player = player_id
	c.params["tech_id"] = tech_id
	c.target_type = TARGET_TECH
	return c


## Убрать технологию из очереди исследований (активную тоже); материалы возвращаются.
static func make_cancel_research(player_id: int, tech_id: String) -> Command:
	var c: Command = Command.new()
	c.type = CANCEL_RESEARCH
	c.player = player_id
	c.params["tech_id"] = tech_id
	c.target_type = TARGET_TECH
	return c


## Синоним make_cancel_research (команда REMOVE_RESEARCH).
static func make_remove_research(player_id: int, tech_id: String) -> Command:
	var c: Command = make_cancel_research(player_id, tech_id)
	c.type = REMOVE_RESEARCH
	return c


## Сдвинуть технологию в очереди: delta = -1 (выше) / +1 (ниже).
static func make_move_research(player_id: int, tech_id: String, delta: int) -> Command:
	var c: Command = Command.new()
	c.type = MOVE_RESEARCH
	c.player = player_id
	c.params["tech_id"] = tech_id
	c.params["delta"] = delta
	c.target_type = TARGET_TECH
	return c


static func make_move_research_up(player_id: int, tech_id: String) -> Command:
	return make_move_research(player_id, tech_id, -1)


static func make_move_research_down(player_id: int, tech_id: String) -> Command:
	return make_move_research(player_id, tech_id, 1)


## Задать рецепт здания building_id и (необязательно) назначить работников unit_ids.
static func make_set_recipe(player_id: int, building_id: int, recipe_id: String, units: Array = []) -> Command:
	var c: Command = Command.new()
	c.type = SET_RECIPE
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_id = building_id
	c.target_type = TARGET_BUILDING
	c.params["building_id"] = building_id
	c.params["recipe_id"] = recipe_id
	return c


## Разовое задание без требования навыка (needs.json odd_jobs: перенос, уборка).
static func make_odd_job(player_id: int, units: Array, job_id: String) -> Command:
	var c: Command = Command.new()
	c.type = ODD_JOB
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.params["job_id"] = job_id
	c.target_type = TARGET_JOB
	return c


## Этап 6: основать поселение в секторе (игрок — владелец).
static func make_found_settlement(player_id: int, sector_id: int, unit_ids_in: Array = []) -> Command:
	var c: Command = Command.new()
	c.type = FOUND_SETTLEMENT
	c.player = player_id
	c.unit_ids = _to_ids(unit_ids_in)
	c.params["sector_id"] = sector_id
	return c


## Этап 6: уничтожить своё поселение (target_id = colony_id, target_type = colony -> not_owner для чужого).
static func make_destroy_settlement(player_id: int, colony_id: int) -> Command:
	var c: Command = Command.new()
	c.type = DESTROY_SETTLEMENT
	c.player = player_id
	c.target_id = colony_id
	c.target_type = TARGET_COLONY
	return c


## Этап 6: переименовать своё поселение (отображаемое имя, в state_hash не входит).
static func make_rename_settlement(player_id: int, colony_id: int, new_name: String) -> Command:
	var c: Command = Command.new()
	c.type = RENAME_SETTLEMENT
	c.player = player_id
	c.target_id = colony_id
	c.target_type = TARGET_COLONY
	c.params["name"] = new_name
	return c


## Этап 6: разграбить чужое поселение (target_id = colony_id чужого игрока).
static func make_loot_settlement(player_id: int, colony_id: int) -> Command:
	var c: Command = Command.new()
	c.type = LOOT_SETTLEMENT
	c.player = player_id
	c.target_id = colony_id
	c.params["colony_id"] = colony_id
	return c


## Этап 6: вторжение в чужое поселение отрядом unit_ids (target_id = colony_id чужого игрока).
static func make_invade_settlement(player_id: int, colony_id: int, units: Array = []) -> Command:
	var c: Command = Command.new()
	c.type = INVADE_SETTLEMENT
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_id = colony_id
	c.params["colony_id"] = colony_id
	return c


## Этап 6: отправить ресурсы (в этой версии — явный отказ "not_implemented").
static func make_send_resources(player_id: int, colony_id: int, target_colony_id: int, resources: Dictionary = {}) -> Command:
	var c: Command = Command.new()
	c.type = SEND_RESOURCES
	c.player = player_id
	c.target_id = colony_id
	c.target_type = TARGET_COLONY
	c.params["target_colony_id"] = target_colony_id
	c.params["resources"] = resources.duplicate(true)
	return c


## Этап 6: предложить союз (в этой версии — явный отказ "not_implemented").
static func make_set_alliance(player_id: int, other_player_id: int) -> Command:
	var c: Command = Command.new()
	c.type = SET_ALLIANCE
	c.player = player_id
	c.params["other_player_id"] = other_player_id
	return c


## Этап 6: разведать сектор (заготовка тумана войны).
static func make_explore(player_id: int, sector_id: int) -> Command:
	var c: Command = Command.new()
	c.type = EXPLORE
	c.player = player_id
	c.params["sector_id"] = sector_id
	return c


## Этап A: приоритет вида работы work_type для колониста unit_id.
## value: 0 — выключено, 1..work_priority_max (4).
static func make_set_priority(player_id: int, unit_id: int, work_type: String, value: int) -> Command:
	var c: Command = Command.new()
	c.type = SET_PRIORITY
	c.player = player_id
	c.unit_ids = _to_ids([unit_id])
	c.target_id = unit_id
	c.target_type = TARGET_UNIT
	c.params["unit_id"] = unit_id
	c.params["work_type"] = work_type
	c.params["value"] = value
	return c


## Этап A: блок расписания block в час hour (0..hours_per_day-1) вида дня day_kind.
static func make_set_schedule(player_id: int, unit_id: int, day_kind: String, hour: int, block: String) -> Command:
	var c: Command = Command.new()
	c.type = SET_SCHEDULE
	c.player = player_id
	c.unit_ids = _to_ids([unit_id])
	c.target_id = unit_id
	c.target_type = TARGET_UNIT
	c.params["unit_id"] = unit_id
	c.params["day_kind"] = day_kind
	c.params["hour"] = hour
	c.params["block"] = block
	return c


## Команда в сериализуемый словарь (для сети/реплеев).
func to_dict() -> Dictionary:
	return {
		"type": type,
		"player_id": player,
		"units": Array(unit_ids),
		"cell": [target_cell.x, target_cell.y],
		"target_id": target_id,
		"target_type": target_type,
		"params": params.duplicate(true),
		"issued_tick": issued_tick,
		"execute_tick": execute_tick,
		"seq": seq,
	}


## Полный round-trip без потерь (раздел 2.1). from_dict понимает и старые ключи
## ("player", "target") — на случай сохранённых команд.
static func from_dict(d: Dictionary) -> Command:
	var c: Command = Command.new()
	c.type = String(d.get("type", ""))
	c.player = int(d.get("player_id", d.get("player", 0)))
	c.unit_ids.assign(d.get("units", []))
	var cell: Array = d.get("cell", [-1, -1]) as Array
	if cell.size() >= 2:
		c.target_cell = Vector2i(int(cell[0]), int(cell[1]))
	c.target_id = int(d.get("target_id", d.get("target", 0)))
	c.target_type = String(d.get("target_type", ""))
	c.params = (d.get("params", {}) as Dictionary).duplicate(true)
	c.issued_tick = int(d.get("issued_tick", -1))
	c.execute_tick = int(d.get("execute_tick", -1))
	c.seq = int(d.get("seq", 0))
	return c
