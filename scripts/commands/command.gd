class_name Command
extends RefCounted
## Команда игрока (или ИИ). Это единственный способ изменить состояние мира.
## Сериализуема в Dictionary — на этапе 7 такие команды пойдут по сети.

const MOVE: String = "move"
const STOP: String = "stop"
const ATTACK: String = "attack"
const PATROL: String = "patrol"
const BUILD: String = "build"
const GATHER: String = "gather"
const RESEARCH: String = "research"
## Этап 2: основать колонию и поднять её стадию.
const FOUND_COLONY: String = "found_colony"
const UPGRADE_COLONY: String = "upgrade_colony"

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


static func make_move(player_id: int, units: Array, cell: Vector2i) -> Command:
	var c: Command = Command.new()
	c.type = MOVE
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_cell = cell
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
static func make_gather(player_id: int, units: Array, resource_cell: Vector2i) -> Command:
	var c: Command = Command.new()
	c.type = GATHER
	c.player = player_id
	c.unit_ids = _to_ids(units)
	c.target_cell = resource_cell
	return c


## Патруль: юниты ходят по кругу через указанные точки (по порядку).
static func make_patrol(player_id: int, units: Array, points: Array) -> Command:
	var c: Command = Command.new()
	c.type = PATROL
	c.player = player_id
	c.unit_ids = _to_ids(units)
	var pts: Array = []
	for p: Variant in points:
		if p is Vector2i:
			pts.append([(p as Vector2i).x, (p as Vector2i).y])
	c.params["points"] = pts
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
