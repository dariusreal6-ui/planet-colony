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
const RESEARCH: String = "research"
## Этап 2: основать колонию и поднять её стадию.
const FOUND_COLONY: String = "found_colony"
const UPGRADE_COLONY: String = "upgrade_colony"
## Этап 3: общий темп игры — пауза и скорость x1 / x2 / x4.
## Команда ОТ ЛЮБОГО игрока меняет одни и те же часы мира (см. WorldState.clock).
const TIME_CONTROL: String = "time_control"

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
## Произвольные параметры (например, id здания при построике).
var params: Dictionary = {}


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


## Команда в сериализуемый словарь (для сети/реплеев).
func to_dict() -> Dictionary:
	return {
		"type": type,
		"player": player,
		"units": Array(unit_ids),
		"cell": [target_cell.x, target_cell.y],
		"target": target_id,
		"params": params.duplicate(true),
	}


static func from_dict(d: Dictionary) -> Command:
	var c: Command = Command.new()
	c.type = String(d.get("type", ""))
	c.player = int(d.get("player", 0))
	c.unit_ids.assign(d.get("units", []))
	var cell: Array = d.get("cell", [-1, -1]) as Array
	if cell.size() >= 2:
		c.target_cell = Vector2i(int(cell[0]), int(cell[1]))
	c.target_id = int(d.get("target", 0))
	c.params = (d.get("params", {}) as Dictionary).duplicate(true)
	return c
